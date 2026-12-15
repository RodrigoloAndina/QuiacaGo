import '../theme/tokens.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../services/supabase_service.dart';
import 'native_google_map.dart';

class GooglePilotMap extends StatefulWidget {
  const GooglePilotMap({
    super.key,
    this.placeId,
    this.points = const [],
    this.routePoints,
    this.onPointChanged,
    this.selectAtCenter = false,
    this.showRoute = true,
    this.labels = const [],
    this.cameraRevision = 0,
    this.followFirstPoint = false,
  }) : assert(placeId != null || points.length > 0);

  final String? placeId;
  final List<LatLng> points;
  final List<LatLng>? routePoints;
  final ValueChanged<LatLng>? onPointChanged;
  final bool selectAtCenter;
  final bool showRoute;
  final List<String> labels;
  final int cameraRevision;
  final bool followFirstPoint;

  @override
  State<GooglePilotMap> createState() => _GooglePilotMapState();
}

class _GooglePilotMapState extends State<GooglePilotMap> {
  bool get _native =>
      SupabaseService.useNativeGoogleMaps &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android;

  WebViewController? _controller;
  Timer? _timeout;
  bool _ready = false;
  bool _failed = false;
  bool _routeLoaded = false;
  int _routeRevision = 0;

  List<Map<String, double>> _encodePoints([List<LatLng>? points]) => (points ??
          widget.points)
      .map(
          (point) => {'latitude': point.latitude, 'longitude': point.longitude})
      .toList();

  Future<List<dynamic>> _getPaths(List<Map<String, double>> points) async {
    if (!widget.showRoute || points.length < 2) return [];
    try {
      final response = await SupabaseService().client.functions.invoke(
        'pilot-trip-route',
        body: {'points': points},
      );
      final legs = response.data['legs'] as List<dynamic>;
      return legs.map((leg) => leg['polyline']['encodedPolyline']).toList();
    } catch (_) {
      return [];
    }
  }

  @override
  void initState() {
    super.initState();
    if (_native) return;
    _timeout = Timer(const Duration(seconds: 14), _showFailure);
    _load();
  }

  @override
  void didUpdateWidget(covariant GooglePilotMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_native) return;
    final recenter = oldWidget.cameraRevision != widget.cameraRevision;
    final labelsChanged = !listEquals(oldWidget.labels, widget.labels);
    final routeChanged = oldWidget.showRoute != widget.showRoute ||
        !listEquals(oldWidget.routePoints, widget.routePoints);
    if (routeChanged) {
      _routeRevision++;
      _routeLoaded = false;
    }
    if (_ready &&
        widget.placeId == null &&
        (recenter ||
            routeChanged ||
            (!widget.selectAtCenter &&
                (labelsChanged ||
                    !listEquals(oldWidget.points, widget.points))))) {
      _updatePoints(recenter: recenter, clearRoute: routeChanged);
    }
  }

  Future<void> _updatePoints(
      {bool recenter = false, bool clearRoute = false}) async {
    if (widget.placeId != null || _controller == null) return;
    final points = _encodePoints();
    final payload = jsonEncode({
      'points': points,
      'labels': widget.labels,
      'recenter': recenter,
    });
    try {
      await _controller!.runJavaScript('window.updatePilotPoints($payload)');
      if (clearRoute) {
        await _controller!.runJavaScript('window.updatePilotPaths([])');
      }
      final routePoints = _encodePoints(widget.routePoints);
      if (!_routeLoaded && widget.showRoute && routePoints.length >= 2) {
        final revision = _routeRevision;
        _routeLoaded = true;
        final paths = await _getPaths(routePoints);
        if (mounted && revision == _routeRevision && paths.isNotEmpty) {
          await _controller!
              .runJavaScript('window.updatePilotPaths(${jsonEncode(paths)})');
        }
      }
    } catch (_) {
      // The web view may be closing when a background location update arrives.
    }
  }

  Future<void> _load() async {
    try {
      final client = SupabaseService().client;
      final points = _encodePoints();
      final labels = List<String>.of(widget.labels);
      final routePoints = _encodePoints(widget.routePoints);
      final revision = _routeRevision;
      final requestedRoute = widget.showRoute && routePoints.length >= 2;
      final configFuture = client.functions
          .invoke('pilot-trip-route', body: {'operation': 'browser_config'});
      final routeFuture = _getPaths(routePoints);
      final results = await Future.wait([configFuture, routeFuture]);
      if (!mounted || _failed) return;
      final config = (results[0] as dynamic).data as Map<String, dynamic>;
      final paths =
          revision == _routeRevision ? results[1] as List<dynamic> : [];
      _routeLoaded = revision == _routeRevision && requestedRoute;
      final data = {
        'brand': {
          'route': _cssColor(BrandColors.primary),
          'driver': _cssColor(BrandColors.accent),
          'user': _cssColor(BrandColors.secondary),
          'pickup': _cssColor(BrandColors.success),
          'paper': _cssColor(BrandColors.surface),
          'card': _cssColor(BrandColors.card),
          'ink': _cssColor(BrandColors.ink),
        },
        'key': config['browserKey'] as String,
        'placeId': widget.placeId,
        'points': points,
        'paths': paths,
        'selectAtCenter': widget.selectAtCenter,
        'showRoute': widget.showRoute,
        'labels': labels,
        'followFirstPoint': widget.followFirstPoint,
      };
      final encoded = base64Encode(utf8.encode(jsonEncode(data)));
      final origin = Uri.parse(SupabaseService.supabaseUrl).origin;
      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.addJavaScriptChannel('PilotMap',
          onMessageReceived: _message);
      await controller.setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) => request.isMainFrame &&
                request.url != 'about:blank' &&
                request.url != '$origin/quiacago-pilot'
            ? NavigationDecision.prevent
            : NavigationDecision.navigate,
        onWebResourceError: (error) {
          if (error.isForMainFrame == true) _showFailure();
        },
      ));
      await controller.loadHtmlString(
          _mapHtml.replaceFirst('%CONFIG%', encoded),
          baseUrl: '$origin/quiacago-pilot');
      if (mounted && !_failed) {
        setState(() => _controller = controller);
        if (_ready && !widget.selectAtCenter) _updatePoints();
      }
    } catch (_) {
      _showFailure();
    }
  }

  void _message(JavaScriptMessage event) {
    if (!mounted || _failed) return;
    final data = jsonDecode(event.message) as Map<String, dynamic>;
    if (data['type'] == 'error') {
      _showFailure();
    } else if (data['type'] == 'ready') {
      _timeout?.cancel();
      setState(() => _ready = true);
      if (!widget.selectAtCenter) _updatePoints();
    } else if (data['type'] == 'point') {
      final lat = data['lat'];
      final lng = data['lng'];
      if (lat is num &&
          lng is num &&
          lat >= -90 &&
          lat <= 90 &&
          lng >= -180 &&
          lng <= 180) {
        widget.onPointChanged?.call(LatLng(lat.toDouble(), lng.toDouble()));
      }
    }
  }

  void _showFailure() {
    if (!mounted || _failed) return;
    _timeout?.cancel();
    setState(() => _failed = true);
  }

  void _retry() {
    setState(() {
      _controller = null;
      _failed = false;
      _ready = false;
      _routeLoaded = false;
    });
    _timeout = Timer(const Duration(seconds: 14), _showFailure);
    _load();
  }

  @override
  void dispose() {
    _timeout?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_native) {
      return NativeGoogleMap(
        points: widget.points,
        routePoints: widget.routePoints,
        labels: widget.labels,
        selectAtCenter: widget.selectAtCenter,
        showRoute: widget.showRoute,
        cameraRevision: widget.cameraRevision,
        followFirstPoint: widget.followFirstPoint,
        placeId: widget.placeId,
        onPointChanged: widget.onPointChanged,
      );
    }
    if (_failed) {
      return Center(
        child: TextButton.icon(
          onPressed: _retry,
          icon: const Icon(LucideIcons.refreshCw),
          label: const Text('Reintentar Google Maps'),
        ),
      );
    }
    return Stack(fit: StackFit.expand, children: [
      if (_controller != null) WebViewWidget(controller: _controller!),
      if (!_ready) const Center(child: CircularProgressIndicator()),
    ]);
  }
}

String _cssColor(Color color) =>
    '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';

const _mapHtml = '''
<!doctype html>
<html lang="es"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>
html,body,#map { height:100%; margin:0; }
#notice { position:absolute; top:8px; left:8px; right:46px; width:fit-content;
background:var(--card); border-radius:6px; padding:6px; font:14px sans-serif; }
#pin { position:absolute; top:50%; left:50%; transform:translate(-50%,-100%);
pointer-events:none; width:30px; height:46px; }
#pin::before { content:"■"; display:grid; place-items:center; width:30px; height:30px;
color:var(--card); font:14px sans-serif; background:var(--route); border-radius:50%; }
#pin::after { content:""; display:block; width:3px; height:16px; margin:auto; background:var(--route); }
</style>
<div id="map"></div><div id="pin" hidden></div><div id="notice" hidden>Ruta no disponible</div>
<script>
const config = JSON.parse(atob('%CONFIG%'));
const brand = config.brand;
Object.entries(brand).forEach(([key,value]) =>
  document.documentElement.style.setProperty('--' + key, value));
function send(type, extra = {}) {
  PilotMap.postMessage(JSON.stringify({ type, ...extra }));
}
window.gm_authFailure = () => send('error');
window.startPilot = async function () {
  try {
    const {Map} = await google.maps.importLibrary('maps');
    const options = {mapTypeControl:false, streetViewControl:false,
      fullscreenControl:false, gestureHandling:'greedy',
      styles:[{featureType:'poi',elementType:'labels',stylers:[{visibility:'off'}]},
        {elementType:'geometry',stylers:[{saturation:-65}]}]};
    let publishPoint;
    let map;
    if (config.placeId) {
      const {Place} = await google.maps.importLibrary('places');
      const place = new Place({id: config.placeId});
      await place.fetchFields({fields:['location']});
      if (!place.location) throw Error('missing location');
      map = new Map(document.getElementById('map'), {
        ...options, center:place.location, zoom:17
      });
      const marker = new google.maps.Marker({
        map, position:place.location, draggable:true, title:'Punto seleccionado'
      });
      publishPoint = point => send('point', point.toJSON());
      marker.addListener('dragend', event => publishPoint(event.latLng));
      map.addListener('click', event => {
        marker.setPosition(event.latLng);
        publishPoint(event.latLng);
      });
      publishPoint = publishPoint.bind(null, place.location);
    } else {
      const points = config.points.map((p) => ({lat:p.latitude, lng:p.longitude}));
      map = new Map(document.getElementById('map'), {...options, center:points[0], zoom:15});
      let markers = [];
      let showedDriver = false;
      window.updatePilotPoints = ({points: updated, labels, recenter}) => {
        const coordinates = updated.map(p => ({lat:p.latitude, lng:p.longitude}));
        if (config.selectAtCenter) {
          if (recenter) map.panTo(coordinates[0]);
          return;
        }
        const addedStop = markers.length === 1 && coordinates.length > 1;
        const names = labels?.length ? labels :
          coordinates.length === 3 ? ['C','R','D'] : ['R','D'];
        const addedDriver = !showedDriver && names.includes('C');
        showedDriver = names.includes('C');
        coordinates.forEach((point, i) => {
          const previous = markers[i]?.getPosition();
          if (!markers[i]) markers[i] = new google.maps.Marker({map});
          markers[i].setPosition(point);
          const label = names[i];
          const color = ({C:brand.driver, U:brand.user, R:brand.pickup})[label] || brand.route;
          let rotation = 0;
          if (label === 'C' && previous) {
            const fromLat = previous.lat() * Math.PI / 180;
            const toLat = point.lat * Math.PI / 180;
            const deltaLng = (point.lng - previous.lng()) * Math.PI / 180;
            const y = Math.sin(deltaLng) * Math.cos(toLat);
            const x = Math.cos(fromLat) * Math.sin(toLat) -
              Math.sin(fromLat) * Math.cos(toLat) * Math.cos(deltaLng);
            rotation = Math.atan2(y, x) * 180 / Math.PI;
          }
          markers[i].setIcon({
            path: label === 'D' ? 'M 0,0 C -4,-6 -8,-10 -8,-15 A 8,8 0 0 1 8,-15 C 8,-10 4,-6 0,0 Z'
              : label === 'C' ? google.maps.SymbolPath.FORWARD_CLOSED_ARROW
              : google.maps.SymbolPath.CIRCLE,
            fillColor: color, fillOpacity: 1, strokeColor:brand.card,
            strokeWeight:1, scale:label === 'D' ? 1 : label === 'C' ? 7 : 7,
            rotation
          });
        });
        markers.splice(coordinates.length).forEach(marker => marker.setMap(null));
        if (recenter || (config.followFirstPoint && names[0] === 'C')) {
          map.panTo(coordinates[0]);
          if (config.followFirstPoint && map.getZoom() < 16) map.setZoom(16);
        }
        else if (addedStop || (addedDriver && coordinates.length >= 2)) {
          const bounds = new google.maps.LatLngBounds();
          coordinates.forEach(point => bounds.extend(point));
          map.fitBounds(bounds, 28);
        }
      };
      let lines = [];
      let routeAnimationTimer;
      let routeAnimationOffset = 0;
      window.updatePilotPaths = async paths => {
        if (routeAnimationTimer) clearInterval(routeAnimationTimer);
        lines.forEach(line => line.setMap(null));
        lines = [];
        if (!paths.length) return;
        const {encoding} = await google.maps.importLibrary('geometry');
        lines = paths.map(encoded => {
          const path = encoding.decodePath(encoded);
          return new google.maps.Polyline({
            map, path, strokeColor:brand.route, strokeWeight:5,
            strokeOpacity:.58,
            icons:[{
              icon:{path:google.maps.SymbolPath.CIRCLE, scale:3,
                fillColor:brand.route, fillOpacity:1,
                strokeColor:brand.card, strokeWeight:1},
              offset:'0px', repeat:'26px'
            }]
          });
        });
        routeAnimationOffset = 0;
        routeAnimationTimer = setInterval(() => {
          routeAnimationOffset = (routeAnimationOffset + 1) % 26;
          lines.forEach(line => {
            const icons = line.get('icons');
            if (icons?.length) {
              icons[0].offset = routeAnimationOffset + 'px';
              line.set('icons', icons);
            }
          });
        }, 70);
        document.getElementById('notice').hidden = true;
      };
      if (config.selectAtCenter) {
        document.getElementById('pin').hidden = false;
        map.addListener('click', event => map.panTo(event.latLng));
        map.addListener('idle', () => send('point', map.getCenter().toJSON()));
      } else {
        window.updatePilotPoints({points:config.points, labels:config.labels, recenter:false});
        if (config.showRoute && points.length >= 2 && !config.paths.length) {
          document.getElementById('notice').hidden = false;
        }
        await window.updatePilotPaths(config.paths);
        if (points.length > 1) {
          const bounds = new google.maps.LatLngBounds();
          points.forEach(point => bounds.extend(point));
          lines.forEach(line => line.getPath().forEach(point => bounds.extend(point)));
          map.fitBounds(bounds, 28);
        }
      }
    }
    google.maps.event.addListenerOnce(map, 'idle', () => {
      send('ready');
      if (publishPoint) publishPoint();
    });
  } catch (_) { send('error'); }
};
const script = document.createElement('script');
script.src = 'https://maps.googleapis.com/maps/api/js?key=' +
  encodeURIComponent(config.key) + '&loading=async&callback=startPilot&language=es&region=AR';
script.async = true;
script.onerror = () => send('error');
document.head.append(script);
</script>
''';
