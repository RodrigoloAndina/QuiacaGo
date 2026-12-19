import 'package:latlong2/latlong.dart';

import 'supabase_service.dart';

class PlaceSuggestion {
  const PlaceSuggestion({
    required this.id,
    required this.name,
    required this.address,
    this.selectedStreetAddress,
    this.point,
    this.searchText,
  });

  factory PlaceSuggestion.fromJson(Map<String, dynamic> json) {
    final name = json['displayName'] as Map<String, dynamic>?;
    return PlaceSuggestion(
      id: json['id'] as String,
      name: name?['text'] as String? ?? 'Lugar encontrado',
      address: json['formattedAddress'] as String? ?? '',
      selectedStreetAddress: json['selectedStreetAddress'] as String?,
    );
  }

  final String id;
  final String name;
  final String address;
  final String? selectedStreetAddress;
  final LatLng? point;
  final String? searchText;

  String get completion =>
      selectedStreetAddress?.split(',').first.trim() ?? name;
}

class AddressSearchService {
  static const currentLocationLabel = 'Ubicación actual';
  static const pickupPinLabel = 'Inicio de viaje indicado en el mapa';
  static const _legacyPickupPinLabel = 'Punto de recogida indicado en el mapa';
  static const destinationPinLabel = 'Punto de destino indicado en el mapa';

  static String pickupLabel(String address) =>
      address == _legacyPickupPinLabel ? pickupPinLabel : address;
  static bool isPlaceholder(String address) => const {
        currentLocationLabel,
        pickupPinLabel,
        _legacyPickupPinLabel,
        destinationPinLabel,
      }.contains(address.trim());

  static const _searchTtl = Duration(minutes: 10);
  static const _locationTtl = Duration(minutes: 30);
  static const _localCatalogTtl = Duration(minutes: 5);
  static const _maxCacheEntries = 64;
  static final _searchCache = <String, _TimedValue<List<PlaceSuggestion>>>{};
  static final _placeCache =
      <String, _TimedValue<({LatLng point, String? address})>>{};
  static final _reverseCache = <String, _TimedValue<String?>>{};
  static _TimedValue<List<PlaceSuggestion>>? _localCatalog;
  static _TimedValue<List<Map<String, dynamic>>>? _publicCatalog;
  static String? _localCatalogUserId;

  static String _normalized(String value) => value
      .trim()
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll(RegExp('[úü]'), 'u')
      .replaceAll(RegExp(r'\s+'), ' ');

  static void invalidateLocalCatalog() {
    _localCatalog = null;
  }

  static Future<List<Map<String, dynamic>>> _publicPlaces() async {
    final cached = _publicCatalog;
    if (cached != null &&
        DateTime.now().difference(cached.createdAt) < cached.ttl) {
      return cached.value;
    }
    final rows = <Map<String, dynamic>>[];
    const pageSize = 500;
    try {
      while (true) {
        final page = await SupabaseService()
            .client
            .from('public_location_catalog')
            .select('id,name,address,aliases,category,latitude,longitude')
            .eq('enabled', true)
            .order('priority', ascending: false)
            .order('id')
            .range(rows.length, rows.length + pageSize - 1)
            .timeout(const Duration(seconds: 5));
        rows.addAll(page);
        if (page.length < pageSize) break;
      }
      _publicCatalog = _TimedValue(rows, const Duration(hours: 1));
    } catch (_) {
      return cached?.value ?? rows;
    }
    return rows;
  }

  static Future<List<PlaceSuggestion>> localSuggestions(String query) async {
    final client = SupabaseService().client;
    final user = client.auth.currentUser;
    if (user == null) return const [];
    var catalog = _localCatalog;
    if (_localCatalogUserId != user.id ||
        catalog == null ||
        DateTime.now().difference(catalog.createdAt) > catalog.ttl) {
      if (_localCatalogUserId != user.id) {
        catalog = null;
        _localCatalog = null;
        _localCatalogUserId = user.id;
      }
      try {
        final publicRows = await _publicPlaces();
        List<dynamic> savedRows = const [];
        List<dynamic> tripRows = const [];
        try {
          savedRows = await client
              .from('passenger_saved_places')
              .select('id,label,address,latitude,longitude')
              .eq('passenger_id', user.id)
              .order('created_at', ascending: false)
              .limit(50)
              .timeout(const Duration(seconds: 4));
        } catch (_) {}
        try {
          tripRows = await client
              .from('trips')
              .select(
                  'pickup_address,pickup_lat,pickup_lng,destination_address,destination_lat,destination_lng')
              .eq('passenger_id', user.id)
              .order('created_at', ascending: false)
              .limit(50)
              .timeout(const Duration(seconds: 4));
        } catch (_) {}
        final results = <PlaceSuggestion>[];
        final seen = <String>{};
        void add(String id, String name, String address, num? lat, num? lng,
            {String? searchText}) {
          if (lat == null ||
              lng == null ||
              address.trim().isEmpty ||
              (id.startsWith('recent:') && isPlaceholder(address))) return;
          final key =
              '${_normalized(address)}|${lat.toStringAsFixed(4)},${lng.toStringAsFixed(4)}';
          if (!id.startsWith('saved:') && !seen.add(key)) return;
          results.add(PlaceSuggestion(
            id: id,
            name: name,
            address: address,
            point: LatLng(lat.toDouble(), lng.toDouble()),
            searchText: searchText,
          ));
        }

        for (final row in publicRows) {
          final aliases = (row['aliases'] as List?)?.join(' ') ?? '';
          add(
              'public:${row['id']}',
              row['name']?.toString() ?? 'Punto público',
              _publicAddress(row),
              row['latitude'] as num?,
              row['longitude'] as num?,
              searchText: '${row['category'] ?? ''} $aliases');
        }
        for (final raw in savedRows) {
          final row = Map<String, dynamic>.from(raw as Map);
          add(
              'saved:${row['id']}',
              row['label']?.toString() ?? 'Guardado',
              row['address']?.toString() ?? '',
              row['latitude'] as num?,
              row['longitude'] as num?);
        }
        var index = 0;
        for (final raw in tripRows) {
          final row = Map<String, dynamic>.from(raw as Map);
          add(
              'recent:p:${index++}',
              'Inicio de viaje reciente',
              row['pickup_address']?.toString() ?? '',
              row['pickup_lat'] as num?,
              row['pickup_lng'] as num?);
          add(
              'recent:d:${index++}',
              'Destino reciente',
              row['destination_address']?.toString() ?? '',
              row['destination_lat'] as num?,
              row['destination_lng'] as num?);
        }
        if (client.auth.currentUser?.id != user.id ||
            _localCatalogUserId != user.id) return const [];
        catalog = _TimedValue(results, _localCatalogTtl);
        _localCatalog = catalog;
      } catch (_) {
        return const [];
      }
    }
    final words = _normalized(query).split(' ');
    final matches = catalog.value.where((place) {
      final candidate = _normalized(
          '${place.name} ${place.address} ${place.searchText ?? ''}');
      return words.every(candidate.contains);
    }).toList();
    final term = _normalized(query);
    final exact = matches.where((place) => _normalized(place.name) == term);
    return [
      ...exact,
      ...matches.where((place) => _normalized(place.name) != term)
    ].take(6).toList();
  }

  static String _publicAddress(Map<String, dynamic> row) {
    final name = row['name'].toString().trim();
    final address = row['address'].toString().trim();
    return _normalized(address).contains(_normalized(name))
        ? address
        : '$name, $address';
  }

  static T? _cached<T>(Map<String, _TimedValue<T>> cache, String key) {
    final value = cache[key];
    if (value == null) return null;
    if (DateTime.now().difference(value.createdAt) > value.ttl) {
      cache.remove(key);
      return null;
    }
    return value.value;
  }

  static void _store<T>(
      Map<String, _TimedValue<T>> cache, String key, T value, Duration ttl) {
    if (cache.length >= _maxCacheEntries) cache.remove(cache.keys.first);
    cache[key] = _TimedValue(value, ttl);
  }

  static Future<List<String?>> reverse(List<LatLng> points) async {
    final keys = points
        .map((point) =>
            '${point.latitude.toStringAsFixed(4)},${point.longitude.toStringAsFixed(4)}')
        .toList();
    final cached = keys.map((key) => _cached(_reverseCache, key)).toList();
    if (cached.every((value) => value != null)) return cached;
    try {
      final response = await SupabaseService().client.functions.invoke(
        'search-destination',
        body: {
          'operation': 'reverse',
          'points': points
              .map((point) => {
                    'latitude': point.latitude,
                    'longitude': point.longitude,
                  })
              .toList(),
        },
      ).timeout(const Duration(seconds: 8));
      final data = response.data as Map<String, dynamic>;
      final addresses = (data['addresses'] as List).cast<String?>();
      if (addresses.length == points.length) {
        for (var index = 0; index < addresses.length; index++) {
          _store(_reverseCache, keys[index], addresses[index], _locationTtl);
        }
        return addresses;
      }
    } catch (_) {
      // The confirmed coordinates are still usable if Google has no address.
    }
    return List<String?>.filled(points.length, null);
  }

  static Future<({LatLng point, String? address})?> resolvePlace(
      String placeId) async {
    final cached = _cached(_placeCache, placeId);
    if (cached != null) return cached;
    try {
      final response = await SupabaseService().client.functions.invoke(
        'search-destination',
        body: {'operation': 'place_position', 'placeId': placeId},
      ).timeout(const Duration(seconds: 8));
      final data = response.data as Map<String, dynamic>;
      final location = data['location'] as Map<String, dynamic>;
      final result = (
        point: LatLng((location['latitude'] as num).toDouble(),
            (location['longitude'] as num).toDouble()),
        address: data['formattedAddress'] as String?,
      );
      _store(_placeCache, placeId, result, _locationTtl);
      return result;
    } catch (_) {
      return null;
    }
  }

  static Future<List<PlaceSuggestion>> search(
    String query, {
    required LatLng near,
    bool autocomplete = false,
  }) async {
    final normalized = query.trim().toLowerCase();
    final key = '$autocomplete|$normalized|'
        '${near.latitude.toStringAsFixed(2)},${near.longitude.toStringAsFixed(2)}';
    final cached = _cached(_searchCache, key);
    if (cached != null) return cached;
    final response = await SupabaseService().client.functions.invoke(
      'search-destination',
      body: {
        'query': query,
        'near': {'latitude': near.latitude, 'longitude': near.longitude},
        if (autocomplete) 'operation': 'autocomplete',
      },
    ).timeout(const Duration(seconds: 12));
    final data = response.data as Map<String, dynamic>;
    final result = (data['places'] as List)
        .cast<Map<String, dynamic>>()
        .map(PlaceSuggestion.fromJson)
        .toList();
    _store(_searchCache, key, result, _searchTtl);
    return result;
  }
}

class _TimedValue<T> {
  _TimedValue(this.value, this.ttl) : createdAt = DateTime.now();

  final T value;
  final Duration ttl;
  final DateTime createdAt;
}
