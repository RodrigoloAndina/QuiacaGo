import 'package:lucide_icons/lucide_icons.dart';
import '../theme/tokens.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as maps;
import 'package:latlong2/latlong.dart';

import '../../services/routing_service.dart';
import '../../services/supabase_service.dart';

class NativeGoogleMap extends StatefulWidget {
  const NativeGoogleMap({
    super.key,
    required this.points,
    required this.routePoints,
    this.routeGeometry,
    required this.labels,
    required this.showRoute,
    required this.selectAtCenter,
    required this.cameraRevision,
    required this.followFirstPoint,
    this.placeId,
    this.onPointChanged,
  });

  final List<LatLng> points;
  final List<LatLng>? routePoints;
  final List<LatLng>? routeGeometry;
  final List<String> labels;
  final bool showRoute;
  final bool selectAtCenter;
  final int cameraRevision;
  final bool followFirstPoint;
  final String? placeId;
  final ValueChanged<LatLng>? onPointChanged;

  @override
  State<NativeGoogleMap> createState() => _NativeGoogleMapState();
}

class _NativeGoogleMapState extends State<NativeGoogleMap> {
  maps.GoogleMapController? _map;
  LatLng? _selected;
  maps.LatLng? _cameraTarget;
  bool _placeUnavailable = false;
  bool _requestedRoute = false;
  bool _routeUnavailable = false;
  int _routeRevision = 0;
  Set<maps.Polyline> _lines = {};

  @override
  void initState() {
    super.initState();
    if (widget.placeId != null) unawaited(_resolvePlace());
    if (widget.showRoute) unawaited(_loadRoute());
  }

  @override
  void didUpdateWidget(covariant NativeGoogleMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.followFirstPoint &&
        widget.points.isNotEmpty &&
        !listEquals(widget.points, oldWidget.points)) {
      _move(_googlePoint(widget.points.first));
    } else if (widget.cameraRevision != oldWidget.cameraRevision &&
        widget.points.isNotEmpty) {
      final target = _googlePoint(widget.points.first);
      if (widget.selectAtCenter) {
        final revision = widget.cameraRevision;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              !widget.selectAtCenter ||
              widget.cameraRevision != revision) return;
          _centerSelection(target);
        });
      } else {
        _move(target);
      }
    } else if (!widget.selectAtCenter &&
        widget.points.length >= 2 &&
        (oldWidget.points.length < 2 ||
            (!oldWidget.labels.contains('C') && widget.labels.contains('C')))) {
      _fitPoints();
    }
    if ((widget.routeGeometry == null) != (oldWidget.routeGeometry == null) ||
        !listEquals(widget.routePoints ?? widget.points,
            oldWidget.routePoints ?? oldWidget.points)) {
      _routeRevision++;
      _requestedRoute = false;
      _routeUnavailable = false;
      _lines = {};
    }
    if (widget.showRoute && !_requestedRoute) unawaited(_loadRoute());
  }

  Future<void> _resolvePlace() async {
    setState(() => _placeUnavailable = false);
    try {
      final response = await _invoke('search-destination', {
        'operation': 'place_position',
        'placeId': widget.placeId,
      });
      final location = response['location'] as Map<String, dynamic>;
      final locationPoint = LatLng(
        (location['latitude'] as num).toDouble(),
        (location['longitude'] as num).toDouble(),
      );
      if (!mounted) return;
      setState(() => _selected = locationPoint);
    } catch (_) {
      if (mounted) setState(() => _placeUnavailable = true);
    }
  }

  Future<void> _loadRoute() async {
    final points = widget.routePoints ?? widget.points;
    if (_requestedRoute ||
        !widget.showRoute ||
        widget.routeGeometry != null ||
        points.length < 2) return;
    _requestedRoute = true;
    final revision = _routeRevision;
    try {
      // Prefer the open routing service. Google Routes remains a fallback
      // only when that service cannot provide a usable route.
      if (points.length == 2) {
        final path = await RoutingService.getRoutePoints(points[0], points[1]);
        if (!mounted || revision != _routeRevision) return;
        if (path.length >= 2) {
          setState(() {
            _lines = {
              maps.Polyline(
                polylineId: const maps.PolylineId('osrm'),
                points: path.map(_googlePoint).toList(),
                color: BrandColors.primary,
                width: 5,
              ),
            };
          });
          return;
        }
      }
      final response = await _invoke('pilot-trip-route', {
        'points': points
            .map((p) => {'latitude': p.latitude, 'longitude': p.longitude})
            .toList(),
      });
      final legs = response['legs'] as List;
      final lines = <maps.Polyline>{};
      for (var i = 0; i < legs.length; i++) {
        final encoded = legs[i]['polyline']['encodedPolyline'] as String;
        lines.add(maps.Polyline(
          polylineId: maps.PolylineId('leg-$i'),
          points: decodeNativePolyline(encoded),
          color: BrandColors.primary,
          width: 5,
        ));
      }
      if (mounted && revision == _routeRevision) setState(() => _lines = lines);
    } catch (_) {
      if (mounted && revision == _routeRevision) {
        setState(() => _routeUnavailable = true);
      }
    }
  }

  Future<Map<String, dynamic>> _invoke(
      String name, Map<String, dynamic> body) async {
    final response = await SupabaseService()
        .client
        .functions
        .invoke(name, body: body)
        .timeout(const Duration(seconds: 12));
    return Map<String, dynamic>.from(response.data as Map);
  }

  maps.LatLng _googlePoint(LatLng point) =>
      maps.LatLng(point.latitude, point.longitude);
  LatLng _latLng(maps.LatLng point) => LatLng(point.latitude, point.longitude);

  Future<void> _move(maps.LatLng point) async {
    try {
      await _map?.moveCamera(maps.CameraUpdate.newLatLng(point));
    } catch (_) {
      // The route may have closed during a platform view update.
    }
  }

  void _centerSelection(maps.LatLng point) {
    _cameraTarget = point;
    widget.onPointChanged?.call(_latLng(point));
    unawaited(_move(point));
  }

  Future<void> _fitPoints() async {
    final points = widget.points.map(_googlePoint).toList();
    if (points.length < 2) return;
    var south = points.first.latitude, north = south;
    var west = points.first.longitude, east = west;
    for (final point in points.skip(1)) {
      if (point.latitude < south) south = point.latitude;
      if (point.latitude > north) north = point.latitude;
      if (point.longitude < west) west = point.longitude;
      if (point.longitude > east) east = point.longitude;
    }
    if (south == north && west == east) return;
    try {
      await _map?.moveCamera(maps.CameraUpdate.newLatLngBounds(
        maps.LatLngBounds(
            southwest: maps.LatLng(south, west),
            northeast: maps.LatLng(north, east)),
        34,
      ));
    } catch (_) {
      // A platform view is briefly unable to fit bounds before layout.
    }
  }

  void _select(maps.LatLng point) {
    final selected = _latLng(point);
    setState(() => _selected = selected);
    widget.onPointChanged?.call(selected);
  }

  maps.BitmapDescriptor _markerIcon(int index) {
    final label = index < widget.labels.length ? widget.labels[index] : '';
    return maps.BitmapDescriptor.defaultMarkerWithHue(switch (label) {
      'C' => HSVColor.fromColor(BrandColors.accent).hue,
      'U' => HSVColor.fromColor(BrandColors.secondary).hue,
      'I' => HSVColor.fromColor(BrandColors.success).hue,
      _ => HSVColor.fromColor(BrandColors.primary).hue,
    });
  }

  @override
  Widget build(BuildContext context) {
    final isPlace = widget.placeId != null;
    final selected = _selected;
    if (isPlace && selected == null) {
      return Center(
        child: _placeUnavailable
            ? TextButton(
                onPressed: _resolvePlace,
                child: const Text('Reintentar ubicación'))
            : const CircularProgressIndicator(),
      );
    }
    final first = _googlePoint(selected ?? widget.points.first);
    return Stack(fit: StackFit.expand, children: [
      maps.GoogleMap(
        initialCameraPosition: maps.CameraPosition(
          target: first,
          zoom: isPlace || widget.selectAtCenter ? 17 : 15,
        ),
        myLocationButtonEnabled: false,
        mapToolbarEnabled: false,
        compassEnabled: false,
        onMapCreated: (controller) {
          _map = controller;
          if (widget.selectAtCenter || isPlace) {
            widget.onPointChanged?.call(_latLng(first));
          } else {
            _fitPoints();
          }
        },
        onTap: isPlace
            ? _select
            : (widget.selectAtCenter ? _centerSelection : null),
        onCameraMove: widget.selectAtCenter
            ? (position) => _cameraTarget = position.target
            : null,
        onCameraIdle: widget.selectAtCenter
            ? () => widget.onPointChanged?.call(_latLng(_cameraTarget ?? first))
            : null,
        markers: {
          if (isPlace)
            maps.Marker(
                markerId: const maps.MarkerId('selection'),
                position: first,
                draggable: true,
                onDragEnd: _select)
          else if (!widget.selectAtCenter)
            for (var i = 0; i < widget.points.length; i++)
              maps.Marker(
                  markerId: maps.MarkerId(
                      i < widget.labels.length && widget.labels[i].isNotEmpty
                          ? 'label-${widget.labels[i]}'
                          : 'point-$i'),
                  position: _googlePoint(widget.points[i]),
                  icon: _markerIcon(i)),
        },
        polylines: !widget.showRoute
            ? const {}
            : widget.routeGeometry == null
                ? _lines
                : {
                    if (widget.routeGeometry!.length >= 2)
                      maps.Polyline(
                        polylineId: const maps.PolylineId('navigation'),
                        points:
                            widget.routeGeometry!.map(_googlePoint).toList(),
                        color: BrandColors.primary,
                        width: 5,
                      ),
                  },
      ),
      if (widget.selectAtCenter)
        const IgnorePointer(
            child: Center(
          child: FractionalTranslation(
            translation: Offset(0, -.5),
            child: Icon(LucideIcons.mapPin, size: 42, color: BrandColors.ink),
          ),
        )),
      if (widget.showRoute && _routeUnavailable)
        Positioned(
            top: 8,
            left: 8,
            child: Material(
              borderRadius: BorderRadius.circular(8),
              child: TextButton(
                onPressed: () {
                  setState(() {
                    _requestedRoute = false;
                    _routeUnavailable = false;
                  });
                  _loadRoute();
                },
                child: const Text('Reintentar ruta'),
              ),
            )),
    ]);
  }
}

@visibleForTesting
List<maps.LatLng> decodeNativePolyline(String encoded) {
  var index = 0, latitude = 0, longitude = 0;
  int delta() {
    var value = 0, shift = 0;
    while (index < encoded.length && shift <= 30) {
      final unit = encoded.codeUnitAt(index++) - 63;
      if (unit < 0 || unit > 63) break;
      value |= (unit & 31) << shift;
      if (unit < 32) return value.isOdd ? ~(value >> 1) : value >> 1;
      shift += 5;
    }
    throw const FormatException('Geometría de ruta inválida');
  }

  final result = <maps.LatLng>[];
  while (index < encoded.length) {
    latitude += delta();
    longitude += delta();
    result.add(maps.LatLng(latitude / 1e5, longitude / 1e5));
  }
  return result;
}
