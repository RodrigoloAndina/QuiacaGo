import '../../core/widgets/brand.dart';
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
import '../../services/offline_sync_service.dart';
import '../../services/tariff_service.dart';
import '../../core/constants/app_constants.dart';
import '../../core/widgets/map_bottom_panel.dart';
import '../../core/widgets/google_pilot_map.dart';
import '../../services/supabase_service.dart';
import '../../services/map_tile_service.dart';

class ViajeEnCursoScreen extends StatefulWidget {
  const ViajeEnCursoScreen({super.key});

  @override
  State<ViajeEnCursoScreen> createState() => _ViajeEnCursoScreenState();
}

class _ViajeEnCursoScreenState extends State<ViajeEnCursoScreen> {
  LatLng _conductorPos = const LatLng(0, 0);
  LatLng _destinoPos = const LatLng(0, 0);
  List<LatLng>? _routeEndpoints;
  List<LatLng> _rutaPuntos = [];
  bool _isLoadingRoute = true;
  bool _finishing = false;
  String? _pinAddress;
  String get _destinationAddress =>
      _pinAddress ??
      CurrentTripSession().currentTrip?.destinationAddress ??
      AddressSearchService.destinationPinLabel;
  final MapController _mapController = MapController();
  StreamSubscription<LatLng>? _locationSub;

  @override
  void initState() {
    super.initState();
    _cargarUbicaciones();
    _locationSub = LocationService.getRealtimeLocationStream().listen((point) {
      if (mounted) setState(() => _conductorPos = point);
    });
  }

  Future<void> _cargarUbicaciones() async {
    final trip = CurrentTripSession().currentTrip;
    final posGps = await LocationService.getCurrentLocation();

    LatLng destinoReal = posGps;
    if (trip != null &&
        trip.destinationLat != 0.0 &&
        trip.destinationLng != 0.0) {
      destinoReal = LatLng(trip.destinationLat, trip.destinationLng);
    } else {
      destinoReal = LatLng(posGps.latitude + 0.005, posGps.longitude + 0.005);
    }

    final googleMaps = SupabaseService().usesGoogleMaps;
    final puntos = googleMaps
        ? <LatLng>[]
        : await RoutingService.getRoutePoints(posGps, destinoReal);

    if (mounted) {
      setState(() {
        _conductorPos = posGps;
        _destinoPos = destinoReal;
        _routeEndpoints = [posGps, destinoReal];
        _rutaPuntos = puntos;
        _isLoadingRoute = false;
      });
      if (!googleMaps) _enfocarRuta(posGps, destinoReal);
      if (googleMaps &&
          trip?.destinationAddress ==
              AddressSearchService.destinationPinLabel) {
        unawaited(_resolveDestination(destinoReal));
      }
    }
  }

  Future<void> _resolveDestination(LatLng point) async {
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
    final Uri url = Uri.https('wa.me', '/$phone', {
      'text':
          'Hola ${trip.passengerName}, estamos llegando a $_destinationAddress.',
    });
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _llegueAlDestino() async {
    final trip = CurrentTripSession().currentTrip;
    if (trip == null || _finishing) return;
    if (!await OfflineSyncService().checkNow()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Sin conexión. El viaje sigue activo; reintentá al recuperar internet.'),
        ));
      }
      return;
    }
    setState(() => _finishing = true);
    final ok = await TripService.finalizarRecorridoParaCobro(trip.id);
    if (!mounted) return;
    setState(() => _finishing = false);
    if (ok) {
      CurrentTripSession().setTrip(trip.copyWithStatus('payment_pending'));
      context.go('/finalizacion-viaje');
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo pasar el viaje a cobro.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // MAPA DE NAVEGACIÓN OSRM ALINEADO 100% SOBRE EL ASFALTO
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
                    if (_destinoPos.latitude != 0) _destinoPos,
                  ],
                  labels: const ['C', 'D'],
                  routePoints: _routeEndpoints,
                  showRoute: _routeEndpoints != null,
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
                if (_rutaPuntos.isNotEmpty)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: _rutaPuntos,
                        strokeWidth: 6.5,
                        color: BrandColors.primary,
                        strokeCap: StrokeCap.round,
                        strokeJoin: StrokeJoin.round,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: _conductorPos,
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      child: const BrandMapMarker(type: MapMarkerType.driver),
                    ),
                    Marker(
                      point: _destinoPos,
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      child: const BrandMapMarker(type: MapMarkerType.pickup),
                    ),
                  ],
                ),
              ],
            ),

          // BARRA SUPERIOR SLATE DARK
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
                    child: const Icon(LucideIcons.mapPin,
                        color: BrandColors.card, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isLoadingRoute
                              ? 'Calculando ruta por calles...'
                              : 'Hacia el destino',
                          style: const TextStyle(
                            color: BrandColors.card,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _destinationAddress,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: BrandColors.inkSoft,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          Positioned(
            top: 128,
            right: 16,
            child: FloatingActionButton.small(
              heroTag: 'support-trip-in-progress',
              tooltip: 'Ayuda y emergencia',
              onPressed: () => context.push('/soporte'),
              child: const Icon(LucideIcons.headphones),
            ),
          ),

          // PANEL INFERIOR DE FINALIZACIÓN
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
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Destino final',
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: BrandColors.inkSoft),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _destinationAddress,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    color: BrandColors.ink),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 6),
                          decoration: BoxDecoration(
                            color: BrandColors.secondarySoft,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            TariffService.formatearMonto(
                                CurrentTripSession().currentTrip?.fareAmount ??
                                    TariffService.calcularPrecio()),
                            style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: BrandColors.secondary),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Divider(height: 1),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const Icon(LucideIcons.user,
                            color: BrandColors.secondary, size: 20),
                        const SizedBox(width: 8),
                        Text(
                            CurrentTripSession().currentTrip?.passengerName ??
                                'Pasajero',
                            style: const TextStyle(
                                color: BrandColors.ink,
                                fontSize: 14,
                                fontWeight: FontWeight.bold)),
                        const Spacer(),
                        IconButton.filledTonal(
                          icon: const Icon(LucideIcons.phone,
                              color: BrandColors.secondary, size: 20),
                          onPressed: _hacerLlamada,
                          style: IconButton.styleFrom(
                              backgroundColor: BrandColors.secondarySoft),
                        ),
                        const SizedBox(width: 6),
                        IconButton.filledTonal(
                          icon: const Icon(LucideIcons.messageCircle,
                              color: BrandColors.success, size: 20),
                          onPressed: _abrirWhatsApp,
                          style: IconButton.styleFrom(
                              backgroundColor: BrandColors.successSoft),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: ElevatedButton.icon(
                        onPressed: _finishing ? null : _llegueAlDestino,
                        icon: const Icon(LucideIcons.flag,
                            color: BrandColors.ink, size: 22),
                        label: Text(
                          'LLEGUÉ AL DESTINO · COBRAR ${TariffService.formatearMonto(CurrentTripSession().currentTrip?.fareAmount ?? 0)}',
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.5),
                        ),
                        style: BrandButton.style(BrandButtonVariant.primary),
                      ),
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
