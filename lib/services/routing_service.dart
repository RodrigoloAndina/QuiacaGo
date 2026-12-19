import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class NavigationStep {
  const NavigationStep({
    required this.instruction,
    required this.distanceMeters,
    this.location,
  });

  final String instruction;
  final double distanceMeters;
  final LatLng? location;
}

class NavigationRoute {
  const NavigationRoute({
    required this.points,
    required this.steps,
    required this.distanceMeters,
    required this.durationSeconds,
  });

  final List<LatLng> points;
  final List<NavigationStep> steps;
  final double distanceMeters;
  final double durationSeconds;
}

class RoutingService {
  static const hasConfiguredEndpoint = bool.hasEnvironment('ROUTING_URL') &&
      endpoint != '' &&
      endpoint != 'https://router.project-osrm.org';
  static const endpoint = String.fromEnvironment('ROUTING_URL',
      defaultValue: 'https://router.project-osrm.org');
  static final _cache = <String, List<LatLng>>{};

  static Future<NavigationRoute?> getNavigationRoute(
      LatLng start, LatLng end) async {
    try {
      final url = Uri.parse(
        '$endpoint/route/v1/driving/'
        '${start.longitude},${start.latitude};${end.longitude},${end.latitude}'
        '?overview=full&geometries=geojson&steps=true&language=es',
      );
      final response = await http.get(url).timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final routes = data['routes'] as List?;
      if (routes == null || routes.isEmpty) return null;
      final route = Map<String, dynamic>.from(routes.first as Map);
      final geometry = route['geometry'] as Map<String, dynamic>?;
      final coordinates = geometry?['coordinates'] as List? ?? const [];
      final points = coordinates
          .map((coord) => LatLng(
                ((coord as List)[1] as num).toDouble(),
                (coord[0] as num).toDouble(),
              ))
          .toList();
      final legs = route['legs'] as List? ?? const [];
      final steps = <NavigationStep>[];
      for (final rawLeg in legs) {
        for (final rawStep
            in (rawLeg as Map<String, dynamic>)['steps'] as List? ?? const []) {
          final step = Map<String, dynamic>.from(rawStep as Map);
          final maneuver =
              Map<String, dynamic>.from(step['maneuver'] as Map? ?? const {});
          final rawLocation = maneuver['location'] as List?;
          steps.add(NavigationStep(
            instruction: _instructionFor(
              maneuver['type']?.toString() ?? '',
              maneuver['modifier']?.toString() ?? '',
              step['name']?.toString() ?? '',
            ),
            distanceMeters: (step['distance'] as num?)?.toDouble() ?? 0,
            location: rawLocation != null && rawLocation.length >= 2
                ? LatLng(
                    (rawLocation[1] as num).toDouble(),
                    (rawLocation[0] as num).toDouble(),
                  )
                : null,
          ));
        }
      }
      return NavigationRoute(
        points: points,
        steps: steps,
        distanceMeters: (route['distance'] as num?)?.toDouble() ?? 0,
        durationSeconds: (route['duration'] as num?)?.toDouble() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  static String _instructionFor(String type, String modifier, String street) {
    final road = street.trim().isEmpty ? '' : ' por $street';
    final direction = switch (modifier) {
      'left' => 'a la izquierda',
      'slight left' => 'levemente a la izquierda',
      'sharp left' => 'cerrado a la izquierda',
      'right' => 'a la derecha',
      'slight right' => 'levemente a la derecha',
      'sharp right' => 'cerrado a la derecha',
      'uturn' => 'en U',
      _ => '',
    };
    return switch (type) {
      'depart' => 'Comenzá$road',
      'arrive' => 'Llegaste al punto de inicio del viaje',
      'roundabout' || 'rotary' => 'Entrá a la rotonda$road',
      'merge' => 'Incorporate$road',
      'fork' => 'Mantenete $direction$road',
      'continue' =>
        direction.isEmpty ? 'Continuá$road' : 'Continuá $direction$road',
      'turn' => direction.isEmpty ? 'Girá$road' : 'Girá $direction$road',
      _ => direction.isEmpty ? 'Seguí$road' : 'Seguí $direction$road',
    };
  }

  /// Obtiene la geometría exacta de las calles desde la API de OSRM (Open Source Routing Machine)
  static Future<List<LatLng>> getRoutePoints(LatLng start, LatLng end) async {
    final key =
        '${start.latitude.toStringAsFixed(4)},${start.longitude.toStringAsFixed(4)};${end.latitude.toStringAsFixed(4)},${end.longitude.toStringAsFixed(4)}';
    if (_cache.containsKey(key)) return _cache[key]!;
    try {
      final url = Uri.parse(
        '$endpoint/route/v1/driving/'
        '${start.longitude},${start.latitude};${end.longitude},${end.latitude}'
        '?overview=full&geometries=geojson',
      );

      final response = await http.get(url).timeout(const Duration(seconds: 4));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['routes'] != null && (data['routes'] as List).isNotEmpty) {
          final coordinates =
              data['routes'][0]['geometry']['coordinates'] as List;
          final result = coordinates.map((coord) {
            return LatLng(
              (coord[1] as num).toDouble(),
              (coord[0] as num).toDouble(),
            );
          }).toList();
          if (_cache.length >= 32) _cache.remove(_cache.keys.first);
          _cache[key] = result;
          return result;
        }
      }
    } catch (_) {
      // Fallback si no hay conexión a la API OSRM
    }

    return [];
  }
}
