import 'package:lucide_icons/lucide_icons.dart';
import '../../core/theme/tokens.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/location_service.dart';
import '../../services/routing_service.dart';
import '../../services/address_search_service.dart';

import '../../services/current_trip_session.dart';
import '../../services/trip_service.dart';
import '../../core/constants/app_constants.dart';
import '../../core/widgets/map_bottom_panel.dart';
import '../../core/widgets/google_pilot_map.dart';
import '../../services/supabase_service.dart';
import '../../services/map_tile_service.dart';
import 'cancellation_dialog.dart';

class TaxiAsignadoScreen extends StatefulWidget {
  const TaxiAsignadoScreen({super.key});

  @override
  State<TaxiAsignadoScreen> createState() => _TaxiAsignadoScreenState();
}

class _TaxiAsignadoScreenState extends State<TaxiAsignadoScreen> {
  LatLng _conductorPos = const LatLng(0, 0);
  LatLng _pasajeroPos = const LatLng(0, 0);
  List<LatLng> _rutaPuntos = [];
  bool _isLoadingRoute = true;
  StreamSubscription<LatLng>? _locationSub;
  StreamSubscription<TripModel>? _tripSub;
  bool _markingArrival = false;
  bool _cancellingTrip = false;
  bool _refreshingNavigation = false;
  LatLng? _routeOrigin;
  LatLng? _routeDestination;
  DateTime? _lastRouteRefreshAt;
  List<NavigationStep> _navigationSteps = [];
  double _secondsPerMeter = 0;
  String _nextInstruction = 'Seguí la ruta hacia la recogida';
  double _nextStepMeters = 0;
  double _remainingMeters = 0;
  double _remainingSeconds = 0;
  String? _pinAddress;
  String get _pickupAddress =>
      _pinAddress ??
      CurrentTripSession().currentTrip?.pickupAddress ??
      AddressSearchService.pickupPinLabel;
  String get _navigationSummary {
    final distance = _remainingMeters < 1000
        ? '${_remainingMeters.round()} m'
        : '${(_remainingMeters / 1000).toStringAsFixed(1)} km';
    final minutes = (_remainingSeconds / 60).ceil().clamp(1, 99);
    return '$distance · $minutes min';
  }

  String get _navigationInstruction {
    if (_nextStepMeters < 20 ||
        _nextInstruction == 'Llegaste al punto de recogida') {
      return _nextInstruction;
    }
    final distance = _nextStepMeters < 1000
        ? '${_nextStepMeters.round()} m'
        : '${(_nextStepMeters / 1000).toStringAsFixed(1)} km';
    return 'En $distance · $_nextInstruction';
  }

  final MapController _mapController = MapController();

  @override
  void initState() {
    super.initState();
    _cargarRutaReal();
    _iniciarSincronizacionGPS();
    _escucharViaje();
  }

  void _escucharViaje() {
    final trip = CurrentTripSession().currentTrip;
    if (trip == null) return;
    _tripSub = TripService.escucharViaje(trip.id).listen((updated) {
      if (!mounted) return;
      if (updated.status == 'cancelled' || updated.status == 'requested') {
        if (_cancellingTrip) return;
        CurrentTripSession().clear();
        context.go('/home');
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('El pasajero canceló el viaje. Ya estás disponible.'),
        ));
      } else {
        CurrentTripSession().setTrip(updated);
        _actualizarRecogidaEnVivo(updated);
      }
    });
  }

  Future<void> _actualizarRecogidaEnVivo(TripModel trip) async {
    if (trip.pickupLat == 0 || trip.pickupLng == 0) return;
    final next = LatLng(trip.pickupLat, trip.pickupLng);
    if (next == _pasajeroPos) return;
    if (mounted) setState(() => _pasajeroPos = next);
    if (trip.pickupAddress == AddressSearchService.currentLocationLabel ||
        trip.pickupAddress == AddressSearchService.pickupPinLabel) {
      unawaited(_resolvePickup(next));
    }
    if (_conductorPos.latitude != 0) {
      final destinationShift = _routeDestination == null
          ? double.infinity
          : const Distance().as(LengthUnit.Meter, _routeDestination!, next);
      final elapsed = _lastRouteRefreshAt == null
          ? const Duration(days: 1)
          : DateTime.now().difference(_lastRouteRefreshAt!);
      if (destinationShift >= 60 && elapsed >= const Duration(seconds: 60)) {
        unawaited(_actualizarNavegacion(_conductorPos, force: true));
      }
    }
  }

  void _iniciarSincronizacionGPS() {
    _locationSub =
        LocationService.getRealtimeLocationStream().listen((nuevaPos) {
      if (mounted) {
        setState(() {
          _conductorPos = nuevaPos;
        });
        _actualizarProgresoLocal(nuevaPos);
        unawaited(_actualizarNavegacion(nuevaPos));
        if (!SupabaseService().usesGoogleMaps) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            try {
              _mapController.move(nuevaPos, 16);
            } catch (_) {
              // El mapa puede estar terminando de asociar su controlador.
            }
          });
        }
      }
    });
  }

  Future<void> _actualizarNavegacion(LatLng current,
      {bool force = false}) async {
    if (_pasajeroPos.latitude == 0 || _refreshingNavigation) return;
    final now = DateTime.now();
    final elapsed = _lastRouteRefreshAt == null
        ? const Duration(days: 1)
        : now.difference(_lastRouteRefreshAt!);
    if (!force) {
      if (!_isOffRoute(current) || elapsed < const Duration(seconds: 90)) {
        return;
      }
    }
    _refreshingNavigation = true;
    _lastRouteRefreshAt = now;
    final route =
        await RoutingService.getNavigationRoute(current, _pasajeroPos);
    if (!mounted) return;
    _refreshingNavigation = false;
    if (route == null) return;
    final usefulSteps =
        route.steps.where((step) => step.instruction.isNotEmpty).toList();
    final pendingSteps =
        usefulSteps.length > 1 ? usefulSteps.skip(1).toList() : usefulSteps;
    final nextStep = pendingSteps.isEmpty ? null : pendingSteps.first;
    setState(() {
      _routeOrigin = current;
      _routeDestination = _pasajeroPos;
      _rutaPuntos = route.points;
      _navigationSteps = pendingSteps;
      _secondsPerMeter = route.distanceMeters <= 0
          ? 0
          : route.durationSeconds / route.distanceMeters;
      _remainingMeters = route.distanceMeters;
      _remainingSeconds = route.durationSeconds;
      _nextInstruction =
          nextStep?.instruction ?? 'Seguí la ruta hacia la recogida';
      _nextStepMeters = nextStep?.distanceMeters ?? 0;
      _isLoadingRoute = false;
    });
  }

  void _actualizarProgresoLocal(LatLng current) {
    if (_rutaPuntos.length < 2) return;
    final nearest = _nearestRoutePoint(current);
    const distance = Distance();
    var remaining =
        distance.as(LengthUnit.Meter, current, _rutaPuntos[nearest.index]);
    for (var index = nearest.index; index < _rutaPuntos.length - 1; index++) {
      remaining += distance.as(
          LengthUnit.Meter, _rutaPuntos[index], _rutaPuntos[index + 1]);
    }

    final pending = List<NavigationStep>.of(_navigationSteps);
    while (pending.isNotEmpty && pending.first.location != null) {
      final meters =
          distance.as(LengthUnit.Meter, current, pending.first.location!);
      if (meters > 25) break;
      pending.removeAt(0);
    }
    final next = pending.isEmpty ? null : pending.first;
    final nextMeters = next?.location == null
        ? next?.distanceMeters ?? 0
        : distance.as(LengthUnit.Meter, current, next!.location!);
    if (!mounted) return;
    setState(() {
      _navigationSteps = pending;
      _remainingMeters = remaining;
      if (_secondsPerMeter > 0) {
        _remainingSeconds = remaining * _secondsPerMeter;
      }
      _nextInstruction = next?.instruction ??
          (remaining < 40
              ? 'Llegaste al punto de recogida'
              : 'Continuá hacia la recogida');
      _nextStepMeters = nextMeters;
    });
  }

  ({int index, double meters}) _nearestRoutePoint(LatLng current) {
    const distance = Distance();
    var nearestIndex = 0;
    var nearestMeters = double.infinity;
    final stride = (_rutaPuntos.length / 160).ceil().clamp(1, 16);
    for (var index = 0; index < _rutaPuntos.length; index += stride) {
      final meters = distance.as(LengthUnit.Meter, current, _rutaPuntos[index]);
      if (meters < nearestMeters) {
        nearestMeters = meters;
        nearestIndex = index;
      }
    }
    return (index: nearestIndex, meters: nearestMeters);
  }

  bool _isOffRoute(LatLng current) {
    if (_rutaPuntos.length < 2) return false;
    return _nearestRoutePoint(current).meters > 55;
  }

  Future<void> _cargarRutaReal() async {
    final trip = CurrentTripSession().currentTrip;
    final posGps = await LocationService.getCurrentLocation();

    LatLng pasajeroPosReal = posGps;
    if (trip != null && trip.pickupLat != 0.0 && trip.pickupLng != 0.0) {
      pasajeroPosReal = LatLng(trip.pickupLat, trip.pickupLng);
    } else {
      pasajeroPosReal =
          LatLng(posGps.latitude + 0.003, posGps.longitude + 0.003);
    }

    final googleMaps = SupabaseService().usesGoogleMaps;
    final navigation =
        await RoutingService.getNavigationRoute(posGps, pasajeroPosReal);
    final puntosCalculados = navigation?.points ?? <LatLng>[];

    if (mounted) {
      setState(() {
        _conductorPos = posGps;
        _pasajeroPos = pasajeroPosReal;
        _rutaPuntos = puntosCalculados;
        _routeOrigin = posGps;
        _routeDestination = pasajeroPosReal;
        _lastRouteRefreshAt = DateTime.now();
        _navigationSteps = navigation?.steps.length == 1
            ? navigation!.steps
            : navigation?.steps.skip(1).toList() ?? [];
        _secondsPerMeter = (navigation?.distanceMeters ?? 0) <= 0
            ? 0
            : navigation!.durationSeconds / navigation.distanceMeters;
        _remainingMeters = navigation?.distanceMeters ?? 0;
        _remainingSeconds = navigation?.durationSeconds ?? 0;
        _nextInstruction = _navigationSteps.isNotEmpty
            ? _navigationSteps.first.instruction
            : 'Seguí la ruta hacia la recogida';
        _nextStepMeters = _navigationSteps.isNotEmpty
            ? _navigationSteps.first.distanceMeters
            : 0;
        _isLoadingRoute = false;
      });
      if (!googleMaps) _enfocarRuta(posGps, pasajeroPosReal);
      if (googleMaps &&
          (trip?.pickupAddress == AddressSearchService.pickupPinLabel ||
              trip?.pickupAddress ==
                  AddressSearchService.currentLocationLabel)) {
        unawaited(_resolvePickup(pasajeroPosReal));
      }
    }
  }

  Future<void> _resolvePickup(LatLng point) async {
    final address = (await AddressSearchService.reverse([point])).single;
    if (mounted && address != null) setState(() => _pinAddress = address);
  }

  void _enfocarRuta(LatLng inicio, LatLng fin) {
    const distance = Distance();
    final meters = distance.as(LengthUnit.Meter, inicio, fin);
    final zoom = meters < 1500
        ? 15.5
        : meters < 5000
            ? 13.5
            : meters < 20000
                ? 11.0
                : 8.0;
    final center = LatLng((inicio.latitude + fin.latitude) / 2,
        (inicio.longitude + fin.longitude) / 2);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _mapController.move(center, zoom);
    });
  }

  @override
  void dispose() {
    _locationSub?.cancel();
    _tripSub?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _hacerLlamada() async {
    final trip = CurrentTripSession().currentTrip;
    if (trip == null) return;
    final contact = await TripService.preferenciasContacto(trip.id);
    final phone = contact?['phone']?.toString() ?? '';
    if (phone.isEmpty) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('El pasajero no comparte su teléfono.')));
      return;
    }
    final Uri url = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(url)) {
      await launchUrl(url);
    }
  }

  Future<void> _abrirWhatsApp() async {
    final trip = CurrentTripSession().currentTrip;
    if (trip == null) return;
    final contact = await TripService.preferenciasContacto(trip.id);
    final phone =
        (contact?['phone']?.toString() ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    if (contact?['whatsapp_enabled'] != true || phone.isEmpty) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('El pasajero no habilitó WhatsApp.')));
      return;
    }
    final message =
        'Hola ${trip.passengerName}, soy tu conductor de QuiacaGo. Estoy en camino a $_pickupAddress.';
    final Uri url = Uri.https('wa.me', '/$phone', {'text': message});
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _marcarLlegada() async {
    final trip = CurrentTripSession().currentTrip;
    if (trip == null || _markingArrival) return;
    setState(() => _markingArrival = true);
    final ok = await TripService.marcarLlegada(trip.id);
    if (!mounted) return;
    setState(() => _markingArrival = false);
    if (ok) {
      CurrentTripSession().setTrip(trip.copyWithStatus('arrived'));
      context.go('/confirmacion-llegada');
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('No se pudo notificar la llegada. Revisá la conexión.')));
    }
  }

  Future<void> _cancelarYReasignar() async {
    final trip = CurrentTripSession().currentTrip;
    if (trip == null || _cancellingTrip) return;
    final choice = await showTripCancellationDialog(context, isDriver: true);
    if (choice == null || !mounted) return;
    setState(() => _cancellingTrip = true);
    final result = await TripService.cancelarViaje(
      tripId: trip.id,
      reasonCode: choice.code,
      reasonDetail: choice.detail,
    );
    if (!mounted) return;
    setState(() => _cancellingTrip = false);
    if (result == null || !result.success) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(TripService.lastCancellationError ??
            'No se pudo cancelar el viaje.'),
      ));
      return;
    }
    await _tripSub?.cancel();
    CurrentTripSession().clear();
    if (mounted) {
      context.go('/home');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // MAPA DE NAVEGACIÓN OSRM POR CALLES
          if (SupabaseService().usesGoogleMaps)
            Positioned.fill(
                right: MapBottomPanel.sideInsetOf(context),
                child: GooglePilotMap(
                  points: [
                    if (_conductorPos.latitude != 0)
                      _conductorPos
                    else
                      const LatLng(
                          AppConstants.laQuiacaLat, AppConstants.laQuiacaLng),
                    if (_pasajeroPos.latitude != 0) _pasajeroPos,
                  ],
                  labels: const ['C', 'R'],
                  routePoints: _pasajeroPos.latitude == 0
                      ? null
                      : [
                          _routeOrigin ?? _conductorPos,
                          _routeDestination ?? _pasajeroPos,
                        ],
                  followFirstPoint: true,
                ))
          else
            FlutterMap(
              mapController: _mapController,
              options: const MapOptions(
                initialCenter:
                    LatLng(AppConstants.laQuiacaLat, AppConstants.laQuiacaLng),
                initialZoom: 16.0,
              ),
              children: [
                TileLayer(
                  urlTemplate: MapTileService.urlTemplate,
                  userAgentPackageName: 'com.quiacago.quiaca_go_conductor',
                ),
                const RichAttributionWidget(attributions: [
                  TextSourceAttribution(MapTileService.attribution),
                ]),
                // Línea de Ruta Neón OSRM alineada 100% sobre el asfalto de las calles
                if (_rutaPuntos.isNotEmpty)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: _rutaPuntos,
                        strokeWidth: 6.5,
                        color: BrandColors.secondary,
                        strokeCap: StrokeCap.round,
                        strokeJoin: StrokeJoin.round,
                      ),
                    ],
                  ),
                // Marcadores de Ubicación GPS Real del Vehículo y Pasajero
                MarkerLayer(
                  markers: [
                    Marker(
                      point: _conductorPos,
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      child: Container(
                        decoration: const BoxDecoration(
                          color: BrandColors.secondary,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BrandShadow.card,
                          ],
                        ),
                        child: const Center(
                            child: Icon(LucideIcons.car,
                                color: BrandColors.card, size: 24)),
                      ),
                    ),
                    Marker(
                      point: _pasajeroPos,
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      child: Container(
                        decoration: const BoxDecoration(
                          color: BrandColors.success,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BrandShadow.card,
                          ],
                        ),
                        child: const Center(
                            child: Icon(LucideIcons.mapPin,
                                color: BrandColors.card, size: 26)),
                      ),
                    ),
                  ],
                ),
              ],
            ),

          // Resumen del viaje hacia la recogida.
          Positioned(
            top: 44,
            left: 16,
            right: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: BrandColors.ink,
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [
                  BrandShadow.card,
                ],
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: BrandColors.secondary,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(LucideIcons.locateFixed,
                        color: BrandColors.card, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isLoadingRoute
                              ? 'Calculando ruta GPS...'
                              : _navigationInstruction,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: BrandColors.card,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _remainingMeters > 0
                              ? '$_navigationSummary · $_pickupAddress'
                              : _pickupAddress,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: BrandColors.inkSoft,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!SupabaseService().usesGoogleMaps)
                    Builder(
                      builder: (context) {
                        final distM = const Distance()
                            .as(LengthUnit.Meter, _conductorPos, _pasajeroPos);
                        final distStr = distM < 1000
                            ? '${distM.round()} m'
                            : '${(distM / 1000).toStringAsFixed(1)} km';
                        final minStr =
                            '${(distM / 400).ceil().clamp(1, 60)} min';
                        return Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: BrandColors.ink,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            children: [
                              Text(
                                minStr,
                                style: const TextStyle(
                                    color: BrandColors.card,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14),
                              ),
                              Text(
                                distStr,
                                style: const TextStyle(
                                    color: BrandColors.inkSoft, fontSize: 12),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),

          Positioned(
            top: 128,
            right: 16,
            child: FloatingActionButton.small(
              heroTag: 'support-taxi-assigned',
              tooltip: 'Ayuda y emergencia',
              onPressed: () => context.push('/soporte'),
              child: const Icon(LucideIcons.headphones),
            ),
          ),

          // PANEL INFERIOR CON DATOS DEL PASAJERO
          Positioned.fill(
            child: MapBottomPanel(
              horizontalMargin: 16,
              bottomMargin: 24,
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: BrandColors.card,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: const [
                    BrandShadow.card,
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: BrandColors.secondary,
                          child: Text(
                            (CurrentTripSession()
                                        .currentTrip
                                        ?.passengerName
                                        .isNotEmpty ==
                                    true)
                                ? CurrentTripSession()
                                    .currentTrip!
                                    .passengerName
                                    .substring(0, 1)
                                    .toUpperCase()
                                : 'P',
                            style: const TextStyle(
                                color: BrandColors.card,
                                fontWeight: FontWeight.bold,
                                fontSize: 16),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                CurrentTripSession()
                                            .currentTrip
                                            ?.passengerName
                                            .isNotEmpty ==
                                        true
                                    ? CurrentTripSession()
                                        .currentTrip!
                                        .passengerName
                                    : 'Pasajero QuiacaGo',
                                style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    color: BrandColors.ink),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  const Icon(LucideIcons.star,
                                      color: BrandColors.warning, size: 16),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      CurrentTripSession()
                                                  .currentTrip
                                                  ?.passengerPhone
                                                  .isNotEmpty ==
                                              true
                                          ? CurrentTripSession()
                                              .currentTrip!
                                              .passengerPhone
                                          : 'Pasajero Registrado',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 14,
                                          color: BrandColors.inkSoft),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        IconButton.filledTonal(
                          icon: const Icon(LucideIcons.phone,
                              color: BrandColors.secondary),
                          onPressed: _hacerLlamada,
                          style: IconButton.styleFrom(
                              backgroundColor: BrandColors.secondarySoft),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          icon: const Icon(LucideIcons.messageCircle,
                              color: BrandColors.success),
                          onPressed: _abrirWhatsApp,
                          style: IconButton.styleFrom(
                              backgroundColor: BrandColors.successSoft),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Divider(height: 1),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const Icon(LucideIcons.mapPin,
                            color: BrandColors.success, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'PUNTO DE RECOGIDA (GPS ACTIVO)',
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: BrandColors.inkSoft),
                              ),
                              Text(
                                _pickupAddress,
                                style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: BrandColors.ink),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: ElevatedButton.icon(
                        onPressed: _markingArrival ? null : _marcarLlegada,
                        icon: const Icon(LucideIcons.checkCircle2,
                            color: BrandColors.card, size: 22),
                        label: const Text(
                          'He llegado / notificar',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.5),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: BrandColors.success,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: _cancellingTrip ? null : _cancelarYReasignar,
                      icon: const Icon(LucideIcons.xCircle),
                      label: Text(_cancellingTrip
                          ? 'Cancelando...'
                          : 'No puedo realizar este viaje'),
                      style: TextButton.styleFrom(
                          foregroundColor: BrandColors.danger),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
