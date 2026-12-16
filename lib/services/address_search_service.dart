import 'package:latlong2/latlong.dart';

import 'supabase_service.dart';

class PlaceSuggestion {
  const PlaceSuggestion({
    required this.id,
    required this.name,
    required this.address,
    this.selectedStreetAddress,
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

  String get completion =>
      selectedStreetAddress?.split(',').first.trim() ?? name;
}

class AddressSearchService {
  static const currentLocationLabel = 'Ubicación actual';
  static const pickupPinLabel = 'Punto de recogida indicado en el mapa';
  static const destinationPinLabel = 'Punto de destino indicado en el mapa';

  static Future<List<String?>> reverse(List<LatLng> points) async {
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
      if (addresses.length == points.length) return addresses;
    } catch (_) {
      // The confirmed coordinates are still usable if Google has no address.
    }
    return List<String?>.filled(points.length, null);
  }

  static Future<({LatLng point, String? address})?> resolvePlace(
      String placeId) async {
    try {
      final response = await SupabaseService().client.functions.invoke(
        'search-destination',
        body: {'operation': 'place_position', 'placeId': placeId},
      ).timeout(const Duration(seconds: 8));
      final data = response.data as Map<String, dynamic>;
      final location = data['location'] as Map<String, dynamic>;
      return (
        point: LatLng((location['latitude'] as num).toDouble(),
            (location['longitude'] as num).toDouble()),
        address: data['formattedAddress'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<List<PlaceSuggestion>> search(
    String query, {
    required LatLng near,
    bool autocomplete = false,
  }) async {
    final response = await SupabaseService().client.functions.invoke(
      'search-destination',
      body: {
        'query': query,
        'near': {'latitude': near.latitude, 'longitude': near.longitude},
        if (autocomplete) 'operation': 'autocomplete',
      },
    ).timeout(const Duration(seconds: 12));
    final data = response.data as Map<String, dynamic>;
    return (data['places'] as List)
        .cast<Map<String, dynamic>>()
        .map(PlaceSuggestion.fromJson)
        .toList();
  }
}
