import 'package:lucide_icons/lucide_icons.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/map_bottom_panel.dart';
import '../../core/widgets/google_pilot_map.dart';
import '../../services/supabase_service.dart';
import '../../services/map_tile_service.dart';

import '../../services/current_trip_session.dart';
import '../../services/location_service.dart';
import '../../services/trip_service.dart';

class ConfirmacionLlegadaScreen extends StatefulWidget {
  const ConfirmacionLlegadaScreen({super.key});

  @override
  State<ConfirmacionLlegadaScreen> createState() =>
      _ConfirmacionLlegadaScreenState();
}

class _ConfirmacionLlegadaScreenState extends State<ConfirmacionLlegadaScreen> {
  LatLng _lugarEncuentro = const LatLng(0, 0);
  StreamSubscription<TripModel>? _tripSub;
  Timer? _waitTimer;
  Duration _remainingWait = const Duration(minutes: 10);
  DateTime? _arrivalDeadline;
  bool _autoCancelling = false;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _cargarUbicacionReal();
    _escucharViaje();
    _startAutomaticWait();
  }

  void _startAutomaticWait() {
    void update() {
      final trip = CurrentTripSession().currentTrip;
      if (trip == null || trip.status != 'arrived' || _closing) return;
      _arrivalDeadline ??= (trip.arrivedAt ?? DateTime.now().toUtc())
          .add(const Duration(minutes: 10));
      final remaining = _arrivalDeadline!.difference(DateTime.now().toUtc());
      if (remaining <= Duration.zero) {
        if (mounted) setState(() => _remainingWait = Duration.zero);
        _cancelAfterWait();
      } else if (mounted) {
        setState(() => _remainingWait = remaining);
      }
    }

    update();
    _waitTimer = Timer.periodic(const Duration(seconds: 1), (_) => update());
  }

  Future<void> _cancelAfterWait() async {
    final trip = CurrentTripSession().currentTrip;
    if (trip == null || _autoCancelling || _closing) return;
    setState(() => _autoCancelling = true);
    final result = await TripService.cancelarPorEsperaAgotada(trip.id);
    if (!mounted) return;
    setState(() => _autoCancelling = false);
    if (result == null || !result.success) return;
    _closing = true;
    await _tripSub?.cancel();
    CurrentTripSession().clear();
    if (!mounted) return;
    context.go('/home');
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('Viaje cancelado automáticamente por espera agotada.')),
    );
  }

  void _escucharViaje() {
    final trip = CurrentTripSession().currentTrip;
    if (trip == null) return;
    _tripSub = TripService.escucharViaje(trip.id).listen((updated) {
      if (!mounted) return;
      if (updated.status == 'cancelled' || updated.status == 'requested') {
        if (_closing) return;
        _closing = true;
        CurrentTripSession().clear();
        context.go('/home');
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('El viaje fue cancelado. Ya estás disponible.'),
        ));
      } else {
        if (updated.arrivedAt != null) {
          _arrivalDeadline =
              updated.arrivedAt!.add(const Duration(minutes: 10));
        }
        CurrentTripSession().setTrip(updated);
      }
    });
  }

  @override
  void dispose() {
    _waitTimer?.cancel();
    _tripSub?.cancel();
    super.dispose();
  }

  Future<void> _cargarUbicacionReal() async {
    final trip = CurrentTripSession().currentTrip;
    if (trip != null && trip.pickupLat != 0.0 && trip.pickupLng != 0.0) {
      if (mounted)
        setState(
            () => _lugarEncuentro = LatLng(trip.pickupLat, trip.pickupLng));
    } else {
      final pos = await LocationService.getCurrentLocation();
      if (mounted) setState(() => _lugarEncuentro = pos);
    }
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
    final name = trip.passengerName;
    final addr = trip.pickupAddress;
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
          'Hola $name, soy tu conductor de QuiacaGo. Ya estoy afuera esperándote en $addr.',
    });
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Esperando al pasajero'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            tooltip: 'Ayuda y emergencia',
            onPressed: () => context.push('/soporte'),
            icon: const Icon(LucideIcons.headphones),
          ),
        ],
      ),
      body: Stack(
        children: [
          // Mapa Enfocado en el Punto de Encuentro
          if (SupabaseService().usesGoogleMaps)
            Positioned.fill(
                right: MapBottomPanel.sideInsetOf(context),
                child: GooglePilotMap(
                  points: [
                    _lugarEncuentro.latitude == 0
                        ? const LatLng(-22.1024, -65.5998)
                        : _lugarEncuentro
                  ],
                  labels: const ['I'],
                  showRoute: false,
                ))
          else
            FlutterMap(
              options: MapOptions(
                initialCenter: _lugarEncuentro.latitude == 0
                    ? const LatLng(-22.1024, -65.5998)
                    : _lugarEncuentro,
                initialZoom: 17.5,
              ),
              children: [
                TileLayer(
                  urlTemplate: MapTileService.urlTemplate,
                  userAgentPackageName: 'com.quiacago.quiaca_go_conductor',
                ),
                const RichAttributionWidget(attributions: [
                  TextSourceAttribution(MapTileService.attribution),
                ]),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: _lugarEncuentro,
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: const BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(color: BrandColors.border, blurRadius: 10)
                          ],
                        ),
                        child: const Icon(LucideIcons.car,
                            color: BrandColors.card, size: 30),
                      ),
                    ),
                  ],
                ),
              ],
            ),

          // Sheet Inferior de Notificación al Pasajero
          Positioned.fill(
            child: MapBottomPanel(
              horizontalMargin: 16,
              bottomMargin: 24,
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: BrandColors.card,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: const [
                    BrandShadow.card,
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Tag de Estado
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppColors.statusPending.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.clock,
                              color: AppColors.statusPending, size: 18),
                          SizedBox(width: 8),
                          Text(
                            'Esperando en el punto de inicio del viaje',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: AppColors.statusPending,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),
                    Text(
                      CurrentTripSession().currentTrip?.pickupAddress ??
                          'Inicio de viaje',
                      style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Pasajero: ${CurrentTripSession().currentTrip?.passengerName ?? 'Pasajero'}',
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary),
                    ),

                    const SizedBox(height: 20),

                    // BOTONES DE LLAMADA Y MENSAJE DIRECTO AL PASAJERO
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _hacerLlamada,
                            icon: const Icon(LucideIcons.phone,
                                color: AppColors.primary),
                            label: const Text('Llamar',
                                style: TextStyle(fontWeight: FontWeight.bold)),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              side: const BorderSide(color: AppColors.primary),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _abrirWhatsApp,
                            icon: const Icon(LucideIcons.messageCircle,
                                color: BrandColors.card),
                            label: const Text('WHATSAPP',
                                style: TextStyle(fontWeight: FontWeight.bold)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.statusAvailable,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        _autoCancelling
                            ? 'Cancelando viaje por espera agotada…'
                            : 'Cancelación automática en ${_remainingWait.inMinutes.toString().padLeft(2, '0')}:${(_remainingWait.inSeconds % 60).toString().padLeft(2, '0')}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),

                    const SizedBox(height: 12),

                    // Botón ingresar PIN para iniciar viaje
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton.icon(
                        onPressed: () => context.push('/codigo-seguridad'),
                        icon: const Icon(LucideIcons.unlock,
                            color: BrandColors.card),
                        label: const Text(
                          'Ingresar PIN e iniciar viaje',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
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
