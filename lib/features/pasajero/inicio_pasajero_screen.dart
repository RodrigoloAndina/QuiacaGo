import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/map_bottom_panel.dart';
import '../../core/widgets/google_pilot_map.dart';
import '../../core/constants/app_constants.dart';
import '../../services/location_service.dart';
import '../../services/tariff_service.dart';
import '../../services/trip_service.dart';
import '../../services/driver_location_service.dart';
import '../../services/auth_service.dart';
import '../../services/routing_service.dart';
import '../../services/offline_sync_service.dart';
import '../../services/current_trip_session.dart';
import '../../services/passenger_background_service.dart';
import '../../services/payment_dispute_service.dart';
import '../../services/address_search_service.dart';
import '../../services/supabase_service.dart';
import '../trips/cancellation_dialog.dart';
import 'buscar_direccion_screen.dart';
import 'campo_direccion_sugerida.dart';
import 'perfil_chofer_viaje_screen.dart';

enum EstadoPasajero {
  inicio,
  buscandoTaxi,
  taxiEnCamino,
  taxiLlego,
  enViaje,
  codigoFinalizacion,
  pagoPendiente,
  pagoReclamado,
  viajeFinalizado,
  cancelado
}

class InicioPasajeroScreen extends StatefulWidget {
  // Datos del pasajero logueado (se llenan desde el login)
  static String passengerName = 'Pasajero';
  static String passengerPhone = '';

  const InicioPasajeroScreen({super.key});

  @override
  State<InicioPasajeroScreen> createState() => _InicioPasajeroScreenState();
}

class _InicioPasajeroScreenState extends State<InicioPasajeroScreen>
    with WidgetsBindingObserver {
  EstadoPasajero _estado = EstadoPasajero.inicio;

  LatLng _pasajeroPos =
      const LatLng(AppConstants.laQuiacaLat, AppConstants.laQuiacaLng);
  LatLng _destinoPos = const LatLng(-22.1085, -65.5940);
  LatLng? _conductorPosRealtime;
  List<LatLng> _rutaViaje = [];

  final TextEditingController _origenCtrl = TextEditingController();
  final TextEditingController _destinoCtrl = TextEditingController();
  final MapController _mapController = MapController();
  StreamSubscription<LatLng>? _gpsSubscription;
  StreamSubscription<TripModel>? _tripStreamSub;
  StreamSubscription<bool>? _connectivitySub;
  Timer? _driverTrackingTimer;
  Timer? _driversRefreshTimer;

  TripModel? _viajeActual;
  bool _isPanelMinimized = false;
  bool _selectingPickup = false;
  bool _pickupConfirmed = false;
  bool _destinationConfirmed = false;
  bool _editingAddress = false;
  bool _manualMapReady = false;
  int _mapCameraRevision = 0;
  bool _creatingTrip = false;
  bool _confirmingPayment = false;
  bool _cancellingTrip = false;
  bool _submittingRating = false;
  bool _ratingSubmitted = false;
  int _rating = 5;
  final TextEditingController _ratingCommentCtrl = TextEditingController();
  int? _availableDrivers;
  Map<String, dynamic>? _openPaymentDispute;

  String get _pickupAddress => _origenCtrl.text.trim().isEmpty
      ? AddressSearchService.pickupPinLabel
      : _origenCtrl.text.trim();
  String get _destinationAddress => _destinoCtrl.text.trim().isEmpty
      ? AddressSearchService.destinationPinLabel
      : _destinoCtrl.text.trim();
  bool get _googleMaps => SupabaseService().usesGoogleMaps;
  bool get _showGoogleRoute =>
      !_isPanelMinimized &&
      (_estado == EstadoPasajero.buscandoTaxi || _viajeActual != null);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cargarTarifasVigentes();
    _iniciarGPSReal();
    _cargarConductoresDisponibles();
    _restaurarViajeActivo();
    _checkPaymentDispute();
    _connectivitySub = OfflineSyncService().statusStream.listen((online) {
      if (online) _sincronizarAlReconectar();
    });
    _driversRefreshTimer = Timer.periodic(
        const Duration(seconds: 20), (_) => _cargarConductoresDisponibles());
  }

  Future<void> _checkPaymentDispute() async {
    try {
      final dispute = await PaymentDisputeService().myOpenDispute();
      if (!mounted) return;
      setState(() {
        _openPaymentDispute = dispute;
        if (dispute != null && _viajeActual == null) {
          _estado = EstadoPasajero.pagoReclamado;
        } else if (dispute == null && _estado == EstadoPasajero.pagoReclamado) {
          _estado = EstadoPasajero.inicio;
        }
      });
    } catch (_) {
      // La validación definitiva se repite en Supabase al solicitar un viaje.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _sincronizarAlReconectar();
    }
  }

  Future<void> _cargarTarifasVigentes() async {
    await TariffService.cargarTarifas();
    if (mounted) setState(() {});
  }

  Future<void> _restaurarViajeActivo() async {
    final profile = await AuthService().currentProfile();
    if (profile != null) {
      InicioPasajeroScreen.passengerName =
          profile['full_name']?.toString() ?? 'Pasajero';
      InicioPasajeroScreen.passengerPhone = profile['phone']?.toString() ?? '';
    }
    final trip = await CurrentTripSession().restore();
    if (!mounted) return;
    if (trip == null) return;
    setState(() {
      _viajeActual = trip;
      _pasajeroPos = LatLng(trip.pickupLat, trip.pickupLng);
      _destinoPos = LatLng(trip.destinationLat, trip.destinationLng);
      _origenCtrl.text = trip.pickupAddress;
      _destinoCtrl.text = trip.destinationAddress;
      _estado = switch (trip.status) {
        'accepted' => EstadoPasajero.taxiEnCamino,
        'arrived' => EstadoPasajero.taxiLlego,
        'in_progress' => EstadoPasajero.enViaje,
        'awaiting_finish_code' => EstadoPasajero.codigoFinalizacion,
        'payment_pending' => EstadoPasajero.pagoPendiente,
        _ => EstadoPasajero.buscandoTaxi,
      };
    });
    _escucharEstadoViaje(trip.id);
    await PassengerBackgroundService.start(trip.id);
    _cargarRutaSimplificada(trip);
    if (trip.driverId != null) _iniciarSeguimientoConductor(trip.driverId!);
  }

  Future<void> _sincronizarAlReconectar() async {
    await OfflineSyncService().syncPendingActions();
    final tripId = _viajeActual?.id;
    if (tripId == null) {
      await _restaurarViajeActivo();
      return;
    }
    final updated = await TripService.obtenerViaje(tripId);
    if (!mounted || updated == null) return;
    _aplicarEstadoViaje(updated);
  }

  Future<void> _iniciarGPSReal() async {
    final posGps = await LocationService.getCurrentLocation();
    if (mounted) {
      const destinoDefecto = LatLng(-22.1085, -65.5940);
      final distLat = (posGps.latitude - destinoDefecto.latitude).abs();

      setState(() {
        if (!_pickupConfirmed &&
            !_selectingPickup &&
            _estado == EstadoPasajero.inicio) {
          _pasajeroPos = posGps;
          _mapCameraRevision++;
        }
        if (distLat > 0.5 && _destinoCtrl.text.isEmpty) {
          _destinoPos =
              LatLng(posGps.latitude + 0.005, posGps.longitude + 0.005);
        }
      });
      if (!_googleMaps &&
          !_pickupConfirmed &&
          !_isPanelMinimized &&
          _estado == EstadoPasajero.inicio) {
        _mapController.move(posGps, 16.2);
      }
    }
    _gpsSubscription =
        LocationService.getRealtimeLocationStream().listen((pos) {
      if (mounted &&
          _estado == EstadoPasajero.inicio &&
          !_pickupConfirmed &&
          !_selectingPickup) {
        setState(() => _pasajeroPos = pos);
      }
    });
  }

  Future<void> _cargarConductoresDisponibles() async {
    if (_estado != EstadoPasajero.inicio ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused)
      return;
    final count = await DriverLocationService.availableCount();
    if (mounted) setState(() => _availableDrivers = count);
  }

  Future<void> _cargarRutaSimplificada(TripModel trip) async {
    if (_googleMaps) return;
    if (trip.pickupLat == 0 ||
        trip.pickupLng == 0 ||
        trip.destinationLat == 0 ||
        trip.destinationLng == 0) {
      return;
    }
    final pickup = LatLng(trip.pickupLat, trip.pickupLng);
    final destination = LatLng(trip.destinationLat, trip.destinationLng);
    final points = await RoutingService.getRoutePoints(pickup, destination);
    if (!mounted || _viajeActual?.id != trip.id) return;
    setState(() => _rutaViaje = points);

    const distance = Distance();
    final meters = distance.as(LengthUnit.Meter, pickup, destination);
    final zoom = meters < 1500
        ? 14.5
        : meters < 5000
            ? 13.0
            : meters < 20000
                ? 10.5
                : 8.0;
    final center = LatLng(
      (pickup.latitude + destination.latitude) / 2,
      (pickup.longitude + destination.longitude) / 2,
    );
    _mapController.move(center, zoom);
  }

  void _tocarPuntoEnMapa(LatLng punto) {
    if (_estado != EstadoPasajero.inicio || !_isPanelMinimized) return;
    setState(() {
      if (_selectingPickup) {
        _pasajeroPos = punto;
        _pickupConfirmed = false;
      } else {
        _destinoPos = punto;
        _destinationConfirmed = false;
      }
      _isPanelMinimized = true;
    });
    _mapController.move(punto, _mapController.camera.zoom);
  }

  void _seleccionarEnMapa({required bool recogida}) {
    FocusScope.of(context).unfocus();
    setState(() {
      _selectingPickup = recogida;
      _isPanelMinimized = true;
      _manualMapReady = false;
    });
    if (!_googleMaps) {
      _mapController.move(recogida ? _pasajeroPos : _destinoPos, 16.2);
    }
  }

  Future<void> _editarDireccion({
    required bool recogida,
    bool buscarAhora = false,
    PlaceSuggestion? suggestion,
  }) async {
    if (_editingAddress || _creatingTrip) return;
    _editingAddress = true;
    FocusScope.of(context).unfocus();
    final controller = recogida ? _origenCtrl : _destinoCtrl;
    final DireccionElegida? selection;
    try {
      selection = await Navigator.of(context).push<DireccionElegida>(
        MaterialPageRoute(
          builder: (_) => suggestion == null
              ? BuscarDireccionScreen(
                  initialAddress: controller.text,
                  searchOnOpen: buscarAhora,
                  isPickup: recogida,
                  near: _pasajeroPos,
                )
              : ConfirmarPinScreen(
                  placeId: suggestion.id,
                  title: suggestion.name,
                  isPickup: recogida,
                ),
        ),
      );
    } finally {
      _editingAddress = false;
    }
    if (!mounted || selection == null || _estado != EstadoPasajero.inicio) {
      return;
    }
    final point = selection.point;
    final address = selection.address;
    setState(() {
      controller.text = address;
      _isPanelMinimized = false;
      _selectingPickup = false;
      if (recogida) {
        _pickupConfirmed = point != null;
        if (point != null) _pasajeroPos = point;
      } else {
        _destinationConfirmed = point != null;
        if (point != null) _destinoPos = point;
      }
    });
    if (point == null) {
      _seleccionarEnMapa(recogida: recogida);
    } else {
      if (_googleMaps) {
        unawaited(_mostrarDireccionDelPin(point, recogida: recogida));
      }
      if (recogida && !_destinationConfirmed) {
        await _editarDireccion(recogida: false, buscarAhora: true);
      }
    }
  }

  Future<void> _mostrarDireccionDelPin(LatLng point,
      {required bool recogida}) async {
    final address = (await AddressSearchService.reverse([point])).single;
    if (!mounted || _estado != EstadoPasajero.inicio || address == null) return;
    final stillConfirmed = recogida
        ? _pickupConfirmed && _pasajeroPos == point
        : _destinationConfirmed && _destinoPos == point;
    if (stillConfirmed) {
      (recogida ? _origenCtrl : _destinoCtrl).text = address;
    }
  }

  Future<void> _confirmarPuntoDelMapa() async {
    if (_googleMaps && !_manualMapReady) return;
    if (_selectingPickup) {
      setState(() {
        _pickupConfirmed = true;
        if (_googleMaps) _origenCtrl.clear();
        _selectingPickup = false;
        _isPanelMinimized = false;
      });
      if (_googleMaps) {
        unawaited(_mostrarDireccionDelPin(_pasajeroPos, recogida: true));
      }
      if (!_destinationConfirmed) {
        await _editarDireccion(recogida: false, buscarAhora: true);
      }
      return;
    }
    if (!_googleMaps && _destinoCtrl.text.trim().isEmpty) {
      await _editarDireccion(recogida: false);
      return;
    }
    setState(() {
      _destinationConfirmed = true;
      if (_googleMaps) _destinoCtrl.clear();
      _isPanelMinimized = false;
    });
    if (_googleMaps) {
      unawaited(_mostrarDireccionDelPin(_destinoPos, recogida: false));
    }
  }

  Widget _campoDireccion({required bool recogida}) {
    final confirmed = recogida ? _pickupConfirmed : _destinationConfirmed;
    final controller = recogida ? _origenCtrl : _destinoCtrl;
    return CampoDireccionSugerida(
      controller: controller,
      enabled: !_creatingTrip,
      near: _pasajeroPos,
      onChanged: (_) {
        if (!confirmed) return;
        setState(() {
          if (recogida) {
            _pickupConfirmed = false;
          } else {
            _destinationConfirmed = false;
          }
        });
      },
      onSearch: () => _editarDireccion(recogida: recogida, buscarAhora: true),
      onSelected: (option) =>
          _editarDireccion(recogida: recogida, suggestion: option),
      decoration: InputDecoration(
        counterText: '',
        floatingLabelBehavior: FloatingLabelBehavior.always,
        labelText: recogida
            ? (confirmed ? 'Recogida confirmada' : 'Buscar recogida')
            : (confirmed ? 'Destino confirmado' : 'Buscar destino'),
        hintText: recogida
            ? 'Escribí dónde te recogemos'
            : 'Escribí una dirección o lugar',
        suffixIcon: IconButton(
          tooltip: recogida
              ? 'Buscar dirección de recogida'
              : 'Buscar dirección de destino',
          icon: const Icon(Icons.arrow_forward, color: AppColors.primary),
          onPressed: _creatingTrip
              ? null
              : () => _editarDireccion(recogida: recogida, buscarAhora: true),
        ),
        prefixIcon: Icon(recogida ? Icons.my_location : Icons.search,
            color: recogida ? const Color(0xFF10B981) : AppColors.primary),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  Future<void> _confirmarSolicitud() async {
    if (_creatingTrip) return;
    await _checkPaymentDispute();
    if (_openPaymentDispute != null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Tenés un reclamo de pago pendiente. Soporte debe resolverlo antes de otro viaje.'),
        ));
      }
      return;
    }
    if (!_pickupConfirmed) {
      if (_origenCtrl.text.trim().length < 3) {
        _seleccionarEnMapa(recogida: true);
      } else {
        await _editarDireccion(recogida: true, buscarAhora: true);
      }
      return;
    }
    if (!_destinationConfirmed) {
      await _editarDireccion(recogida: false, buscarAhora: true);
      return;
    }
    if (!await OfflineSyncService().checkNow()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Sin conexión. El viaje no fue enviado; reintentá cuando vuelva internet.'),
        ));
      }
      return;
    }
    await TariffService.cargarTarifas();
    final precio = TariffService.calcularPrecio();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar viaje'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Te recogemos en:',
                style: TextStyle(fontWeight: FontWeight.bold)),
            Text(_pickupAddress),
            const SizedBox(height: 12),
            const Text('Te llevamos a:',
                style: TextStyle(fontWeight: FontWeight.bold)),
            Text(_destinationAddress),
            const SizedBox(height: 16),
            Text('Total: ${TariffService.formatearMonto(precio)}',
                style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: AppColors.primary)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('EDITAR')),
          ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('CONFIRMAR Y PEDIR')),
        ],
      ),
    );
    if (confirmed == true) await _solicitarTaxi();
  }

  Future<void> _solicitarTaxi() async {
    if (_creatingTrip) return;
    if (!_pickupConfirmed || !_destinationConfirmed) {
      await _confirmarSolicitud();
      return;
    }
    if (!await OfflineSyncService().checkNow()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Sin conexión. No se creó ninguna solicitud.')));
      }
      return;
    }
    _creatingTrip = true;

    final precio = TariffService.calcularPrecio();
    setState(() {
      _estado = EstadoPasajero.buscandoTaxi;
      _isPanelMinimized = false;
    });

    TripModel? trip;
    Object? requestError;
    try {
      trip = await TripService.solicitarViaje(
        passengerName: InicioPasajeroScreen.passengerName,
        passengerPhone: InicioPasajeroScreen.passengerPhone,
        pickupAddress:
            _googleMaps ? AddressSearchService.pickupPinLabel : _pickupAddress,
        pickupLat: _pasajeroPos.latitude,
        pickupLng: _pasajeroPos.longitude,
        destinationAddress: _googleMaps
            ? AddressSearchService.destinationPinLabel
            : _destinationAddress,
        destinationLat: _destinoPos.latitude,
        destinationLng: _destinoPos.longitude,
        fareAmount: precio,
      );
    } catch (error) {
      requestError = error;
    }

    if (trip != null && mounted) {
      print(
          '[Pasajero] Viaje creado exitosamente con ID: ${trip.id}, status: ${trip.status}');
      setState(() => _viajeActual = trip);
      CurrentTripSession().setTrip(trip);
      _escucharEstadoViaje(trip.id);
      await PassengerBackgroundService.start(trip.id);
      _cargarRutaSimplificada(trip);
    } else if (mounted) {
      print('[Pasajero] ERROR: No se pudo crear el viaje en Supabase');
      setState(() => _estado = EstadoPasajero.inicio);
      final detail = requestError?.toString() ?? 'Respuesta vacía de Supabase';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('No se pudo crear el viaje: $detail'),
        backgroundColor: Colors.red,
        duration: const Duration(seconds: 10),
      ));
    }
    _creatingTrip = false;
  }

  void _escucharEstadoViaje(String tripId) {
    _tripStreamSub?.cancel();
    _tripStreamSub =
        TripService.escucharViaje(tripId).listen((tripActualizado) {
      if (!mounted) return;
      _aplicarEstadoViaje(tripActualizado);
    });
  }

  Future<void> _refreshTripCodes() async {
    final id = _viajeActual?.id;
    if (id == null) return;
    final trip = await TripService.obtenerViaje(id);
    if (mounted && trip != null && _viajeActual?.id == id) {
      _aplicarEstadoViaje(trip);
    }
  }

  void _aplicarEstadoViaje(TripModel tripActualizado) {
    if (!mounted) return;
    final hadAssignedDriver = _viajeActual?.driverId?.isNotEmpty == true;
    setState(() => _viajeActual = tripActualizado);
    CurrentTripSession().setTrip(tripActualizado);
    switch (tripActualizado.status) {
      case 'requested':
        _detenerSeguimientoConductor();
        setState(() => _estado = EstadoPasajero.buscandoTaxi);
        if (hadAssignedDriver) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'El conductor canceló. Estamos buscando otro taxi automáticamente.'),
          ));
        }
        break;
      case 'accepted':
        setState(() => _estado = EstadoPasajero.taxiEnCamino);
        _iniciarSeguimientoConductor(tripActualizado.driverId ?? '');
        break;
      case 'arrived':
        setState(() => _estado = EstadoPasajero.taxiLlego);
        break;
      case 'in_progress':
        setState(() => _estado = EstadoPasajero.enViaje);
        break;
      case 'awaiting_finish_code':
        setState(() => _estado = EstadoPasajero.codigoFinalizacion);
        break;
      case 'payment_pending':
        setState(() => _estado = EstadoPasajero.pagoPendiente);
        break;
      case 'completed':
        _detenerSeguimientoConductor();
        setState(() => _estado = tripActualizado.paymentStatus == 'disputed'
            ? EstadoPasajero.pagoReclamado
            : EstadoPasajero.viajeFinalizado);
        CurrentTripSession().clear();
        PassengerBackgroundService.stop();
        if (tripActualizado.paymentStatus == 'disputed') {
          _checkPaymentDispute();
        }
        break;
      case 'cancelled':
        _detenerSeguimientoConductor();
        setState(() => _estado = EstadoPasajero.cancelado);
        CurrentTripSession().clear();
        PassengerBackgroundService.stop();
        break;
    }
  }

  void _iniciarSeguimientoConductor(String driverId) {
    if (driverId.isEmpty) return;
    _driverTrackingTimer =
        Timer.periodic(const Duration(seconds: 3), (_) async {
      final loc =
          await DriverLocationService.obtenerUbicacionConductor(driverId);
      if (mounted && loc != null) {
        setState(() => _conductorPosRealtime = loc.posicion);
      }
    });
  }

  void _detenerSeguimientoConductor() {
    _driverTrackingTimer?.cancel();
    _driverTrackingTimer = null;
  }

  Future<void> _confirmarPago() async {
    final trip = _viajeActual;
    if (trip == null || _confirmingPayment) return;
    setState(() => _confirmingPayment = true);
    final ok = await TripService.confirmarPagoEfectivo(trip.id);
    if (!mounted) return;
    setState(() => _confirmingPayment = false);
    if (ok) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(TripService.lastActionQueued
          ? 'Sin conexión. La confirmación quedó pendiente y se enviará automáticamente.'
          : 'No se pudo confirmar el pago. Intentá nuevamente.'),
    ));
  }

  Future<void> _cerrarSesion() async {
    if (!{
      EstadoPasajero.inicio,
      EstadoPasajero.viajeFinalizado,
      EstadoPasajero.cancelado
    }.contains(_estado)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No podés cerrar sesión mientras hay un viaje activo.'),
      ));
      return;
    }
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Cerrar sesión'),
              content: const Text('¿Querés salir de QuiacaGo Pasajero?'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('CANCELAR')),
                ElevatedButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('CERRAR SESIÓN')),
              ],
            ));
    if (confirmed != true) return;
    await PassengerBackgroundService.stop();
    await AuthService().logout();
    InicioPasajeroScreen.passengerName = 'Pasajero';
    InicioPasajeroScreen.passengerPhone = '';
    if (mounted) context.go('/login-pasajero');
  }

  Future<void> _cancelarViaje() async {
    if (_cancellingTrip) return;
    final trip = _viajeActual;
    if (trip == null) return;
    final choice = await showTripCancellationDialog(
      context,
      isDriver: false,
    );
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
            'No se pudo confirmar la cancelación.'),
      ));
      return;
    }
    _detenerSeguimientoConductor();
    _tripStreamSub?.cancel();
    CurrentTripSession().clear();
    await PassengerBackgroundService.stop();
    setState(() {
      _estado = EstadoPasajero.cancelado;
    });
  }

  Widget _buildCancelButton() => OutlinedButton.icon(
        onPressed: _cancellingTrip ? null : _cancelarViaje,
        icon: _cancellingTrip
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.cancel_outlined),
        label: Text(_cancellingTrip ? 'CANCELANDO...' : 'CANCELAR VIAJE'),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.statusCancelled,
          side: const BorderSide(color: AppColors.statusCancelled),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      );

  Future<void> _enviarCalificacion() async {
    final trip = _viajeActual;
    if (trip == null || _submittingRating || _ratingSubmitted) return;
    setState(() => _submittingRating = true);
    final ok = await TripService.calificarViaje(
      tripId: trip.id,
      rating: _rating,
      comment: _ratingCommentCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      _submittingRating = false;
      _ratingSubmitted = ok;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok
          ? 'Gracias. Tu calificación fue guardada.'
          : 'No se pudo guardar. Revisá la conexión e intentá nuevamente.'),
    ));
  }

  void _volverAlInicio() {
    setState(() {
      _estado = EstadoPasajero.inicio;
      _viajeActual = null;
      _conductorPosRealtime = null;
      _rutaViaje = [];
      _pickupConfirmed = false;
      _destinationConfirmed = false;
      _rating = 5;
      _ratingSubmitted = false;
      _ratingCommentCtrl.clear();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _gpsSubscription?.cancel();
    _tripStreamSub?.cancel();
    _connectivitySub?.cancel();
    _driverTrackingTimer?.cancel();
    _driversRefreshTimer?.cancel();
    _mapController.dispose();
    _origenCtrl.dispose();
    _destinoCtrl.dispose();
    _ratingCommentCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final precio = TariffService.calcularPrecio();
    final descTarifa = TariffService.getDescripcionTarifa();

    // Construir marcadores dinámicos
    final List<Marker> markers = [];

    final ajustandoRecogida = _estado == EstadoPasajero.inicio &&
        _isPanelMinimized &&
        _selectingPickup;
    if (!ajustandoRecogida) {
      markers.add(Marker(
        point: _pasajeroPos,
        width: 44,
        height: 44,
        alignment: Alignment.center,
        child: Container(
          decoration: BoxDecoration(
              color: const Color(0xFF10B981),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withValues(alpha: 0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 3))
              ]),
          child: const Center(
              child:
                  Icon(Icons.person_pin_circle, color: Colors.white, size: 26)),
        ),
      ));
    }

    // Marcador del conductor asignado en seguimiento en tiempo real
    if (_conductorPosRealtime != null &&
        (_estado == EstadoPasajero.taxiEnCamino ||
            _estado == EstadoPasajero.taxiLlego ||
            _estado == EstadoPasajero.enViaje)) {
      markers.add(Marker(
        point: _conductorPosRealtime!,
        width: 48,
        height: 48,
        alignment: Alignment.center,
        child: Container(
          decoration: BoxDecoration(
              color: AppColors.primary,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withValues(alpha: 0.4),
                    blurRadius: 12,
                    offset: const Offset(0, 4))
              ]),
          child: const Center(
              child: Icon(Icons.directions_car, color: Colors.white, size: 26)),
        ),
      ));
    }

    // Destino elegido, visible también durante el seguimiento del viaje.
    if (!_isPanelMinimized &&
        (_destinationConfirmed || _rutaViaje.isNotEmpty)) {
      markers.add(Marker(
        point: _destinoPos,
        width: 44,
        height: 44,
        alignment: Alignment.center,
        child: Container(
          decoration: BoxDecoration(
              color: const Color(0xFFEF4444),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withValues(alpha: 0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 3))
              ]),
          child: const Center(
              child: Icon(Icons.location_on, color: Colors.white, size: 26)),
        ),
      ));
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          if (_googleMaps)
            Positioned.fill(
              right: MapBottomPanel.sideInsetOf(context),
              bottom: _isPanelMinimized &&
                      MapBottomPanel.sideInsetOf(context) == 0
                  ? (MediaQuery.sizeOf(context).height * .30).clamp(0.0, 182.0)
                  : 0,
              key: ValueKey(_isPanelMinimized
                  ? (_selectingPickup ? 'pickup-pin' : 'destination-pin')
                  : 'trip-map'),
              child: GooglePilotMap(
                points: _isPanelMinimized
                    ? [_selectingPickup ? _pasajeroPos : _destinoPos]
                    : [
                        if (_conductorPosRealtime != null)
                          _conductorPosRealtime!,
                        if (_estado != EstadoPasajero.enViaje ||
                            _conductorPosRealtime == null)
                          _pasajeroPos,
                        if (_destinationConfirmed || _viajeActual != null)
                          _destinoPos,
                      ],
                showRoute: _showGoogleRoute,
                routePoints:
                    _showGoogleRoute ? [_pasajeroPos, _destinoPos] : null,
                labels: _isPanelMinimized
                    ? const []
                    : [
                        if (_conductorPosRealtime != null) 'C',
                        if (_estado != EstadoPasajero.enViaje ||
                            _conductorPosRealtime == null)
                          'R',
                        if (_destinationConfirmed || _viajeActual != null) 'D',
                      ],
                selectAtCenter: _isPanelMinimized,
                cameraRevision: _mapCameraRevision,
                onPointChanged: _isPanelMinimized
                    ? (point) => setState(() {
                          _manualMapReady = true;
                          if (_selectingPickup) {
                            _pasajeroPos = point;
                            _pickupConfirmed = false;
                          } else {
                            _destinoPos = point;
                            _destinationConfirmed = false;
                          }
                        })
                    : null,
              ),
            )
          else
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _pasajeroPos,
                initialZoom: 16.0,
                onTap: (_, point) => _tocarPuntoEnMapa(point),
                onPositionChanged: (pos, gesture) {
                  if (_estado == EstadoPasajero.inicio &&
                      _isPanelMinimized &&
                      gesture &&
                      pos.center != null) {
                    setState(() {
                      if (_selectingPickup) {
                        _pasajeroPos = pos.center!;
                        _pickupConfirmed = false;
                      } else {
                        _destinoPos = pos.center!;
                        _destinationConfirmed = false;
                      }
                    });
                  }
                },
              ),
              children: [
                TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.quiacago.pasajero'),
                const RichAttributionWidget(attributions: [
                  TextSourceAttribution('© OpenStreetMap contributors'),
                ]),
                if (_rutaViaje.isNotEmpty &&
                    _estado != EstadoPasajero.inicio &&
                    _estado != EstadoPasajero.cancelado)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: _rutaViaje,
                        strokeWidth: 4,
                        color: AppColors.primary.withValues(alpha: 0.7),
                        strokeCap: StrokeCap.round,
                        strokeJoin: StrokeJoin.round,
                      ),
                    ],
                  ),
                MarkerLayer(markers: markers),
              ],
            ),

          // La punta del pin marca el centro del mapa.
          if (!_googleMaps &&
              _isPanelMinimized &&
              _estado == EstadoPasajero.inicio)
            IgnorePointer(
              child: Center(
                child: FractionalTranslation(
                  translation: const Offset(0, -0.5),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                              color: Colors.black,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.3),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4))
                              ]),
                          child: const Center(
                              child: Icon(Icons.square,
                                  color: Colors.white, size: 12))),
                      Container(width: 3, height: 22, color: Colors.black),
                    ],
                  ),
                ),
              ),
            ),

          // La pantalla principal es la raíz de la app: no debe ofrecer un
          // "volver" sin destino. La flecha sólo cierra el selector del mapa.
          if (_isPanelMinimized && _estado == EstadoPasajero.inicio)
            Positioned(
              top: 44,
              left: 16,
              child: Container(
                decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withValues(alpha: 0.15),
                          blurRadius: 10,
                          offset: const Offset(0, 3))
                    ]),
                child: IconButton(
                  tooltip: 'Volver a configurar el viaje',
                  icon: const Icon(Icons.arrow_back, color: Colors.black),
                  onPressed: () => setState(() {
                    _isPanelMinimized = false;
                    _selectingPickup = false;
                  }),
                ),
              ),
            ),

          // Botón GPS
          if (_isPanelMinimized)
            Positioned(
              right: 16,
              top: 104,
              child: Container(
                decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withValues(alpha: 0.15),
                          blurRadius: 10,
                          offset: const Offset(0, 3))
                    ]),
                child: IconButton(
                    icon: const Icon(Icons.my_location, color: Colors.black),
                    onPressed: () async {
                      if (_selectingPickup) {
                        final current =
                            await LocationService.getCurrentLocation();
                        if (!mounted ||
                            !_selectingPickup ||
                            !_isPanelMinimized) {
                          return;
                        }
                        setState(() {
                          _pasajeroPos = current;
                          _origenCtrl.clear();
                          _pickupConfirmed = false;
                          _mapCameraRevision++;
                        });
                        if (!_googleMaps) _mapController.move(current, 16.2);
                      } else {
                        if (_googleMaps) {
                          setState(() => _mapCameraRevision++);
                        } else {
                          _mapController.move(_destinoPos, 16.2);
                        }
                      }
                    }),
              ),
            ),

          Positioned(
            top: 44,
            left:
                _isPanelMinimized && _estado == EstadoPasajero.inicio ? 76 : 16,
            child: Container(
              decoration: const BoxDecoration(
                  color: Colors.white, shape: BoxShape.circle),
              child: PopupMenuButton<String>(
                tooltip: 'Mi cuenta y ayuda',
                icon: const Icon(Icons.account_circle_outlined,
                    color: AppColors.primary),
                onSelected: (value) {
                  if (value == 'account') context.push('/cuenta-pasajero');
                  if (value == 'support') context.push('/soporte-pasajero');
                  if (value == 'logout') _cerrarSesion();
                },
                itemBuilder: (context) => [
                  if ({
                    EstadoPasajero.inicio,
                    EstadoPasajero.viajeFinalizado,
                    EstadoPasajero.cancelado
                  }.contains(_estado)) ...[
                    const PopupMenuItem(
                        value: 'account', child: Text('Mi cuenta')),
                    const PopupMenuItem(
                        value: 'logout', child: Text('Cerrar sesión')),
                  ],
                  const PopupMenuItem(
                      value: 'support', child: Text('Ayuda y emergencia')),
                ],
              ),
            ),
          ),

          // Cantidad de taxis disponibles
          if (_estado == EstadoPasajero.inicio && _availableDrivers != null)
            Positioned(
              top: 44,
              right: 16,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withValues(alpha: 0.1),
                          blurRadius: 8,
                          offset: const Offset(0, 2))
                    ]),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.local_taxi,
                        color: AppColors.primary, size: 18),
                    const SizedBox(width: 6),
                    Text(
                        '$_availableDrivers disponible${_availableDrivers == 1 ? "" : "s"}',
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary)),
                  ],
                ),
              ),
            ),

          // Panel inferior
          Positioned.fill(
            child: MapBottomPanel(
              child: _panelConPerfil(precio, descTarifa),
            ),
          ),
        ],
      ),
    );
  }

  Widget _panelConPerfil(double precio, String descTarifa) {
    final trip = _viajeActual;
    final panel = _buildPanel(precio, descTarifa);
    if (trip == null ||
        trip.driverId?.isNotEmpty != true ||
        !const {
          'accepted',
          'arrived',
          'in_progress',
          'awaiting_finish_code',
          'payment_pending',
          'completed',
        }.contains(trip.status)) {
      return panel;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        panel,
        Material(
          color: Colors.white,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.person_outline),
              label: const Text('Ver perfil del chofer'),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => PerfilChoferViajeScreen(tripId: trip.id),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPanel(double precio, String descTarifa) {
    switch (_estado) {
      case EstadoPasajero.inicio:
        if (_isPanelMinimized) {
          return Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black12,
                      blurRadius: 20,
                      offset: Offset(0, -6))
                ]),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2))),
                const SizedBox(height: 14),
                Text(
                    _selectingPickup
                        ? 'Marca dónde te recogemos'
                        : 'Marca tu destino',
                    style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Colors.black)),
                const SizedBox(height: 4),
                const Text('Arrastra el mapa para mover el marcador',
                    style: TextStyle(
                        fontSize: 14,
                        color: Colors.black54,
                        fontWeight: FontWeight.w500)),
                const SizedBox(height: 16),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                      color: const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    children: [
                      Container(
                          width: 14,
                          height: 14,
                          decoration: const BoxDecoration(
                              color: Colors.black, shape: BoxShape.rectangle)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Text(
                              _selectingPickup
                                  ? _pickupAddress
                                  : _destinationAddress,
                              style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.black),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis)),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _googleMaps && !_manualMapReady
                        ? null
                        : _confirmarPuntoDelMapa,
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.black,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12))),
                    child: Text(
                        _selectingPickup
                            ? 'CONFIRMAR RECOGIDA'
                            : 'CONFIRMAR DESTINO',
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white)),
                  ),
                ),
              ],
            ),
          );
        }
        // Panel completo
        return Container(
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              boxShadow: [
                BoxShadow(
                    color: Colors.black12,
                    blurRadius: 20,
                    offset: Offset(0, -6))
              ]),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('¿A dónde vas?',
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary)),
              const SizedBox(height: 4),
              const SizedBox(height: 10),
              _campoDireccion(recogida: true),
              TextButton.icon(
                icon: const Icon(Icons.pin_drop_outlined),
                label: const Text('Elegir recogida en el mapa o por GPS'),
                onPressed: _creatingTrip
                    ? null
                    : () => _seleccionarEnMapa(recogida: true),
              ),
              const SizedBox(height: 10),
              _campoDireccion(recogida: false),
              const SizedBox(height: 14),
              const Divider(),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('TARIFA DIURNA',
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: AppColors.outline)),
                        Text(descTarifa,
                            style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textSecondary)),
                      ]),
                  Text(TariffService.formatearMonto(precio),
                      style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: AppColors.primary)),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton.icon(
                  onPressed: _creatingTrip ? null : _confirmarSolicitud,
                  icon: _creatingTrip
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.local_taxi,
                          color: Colors.white, size: 22),
                  label: Text(
                      _creatingTrip
                          ? 'ENVIANDO SOLICITUD...'
                          : !_pickupConfirmed
                              ? 'ELEGIR DÓNDE ME RECOGEN'
                              : !_destinationConfirmed
                                  ? 'BUSCAR DESTINO'
                                  : 'REVISAR Y CONFIRMAR (${TariffService.formatearMonto(precio)})',
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18))),
                ),
              ),
            ],
          ),
        );

      case EstadoPasajero.buscandoTaxi:
        return Container(
          padding: const EdgeInsets.all(24),
          decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              boxShadow: [
                BoxShadow(
                    color: Colors.black12,
                    blurRadius: 20,
                    offset: Offset(0, -6))
              ]),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                  width: 48,
                  height: 48,
                  child: CircularProgressIndicator(
                      color: AppColors.primary, strokeWidth: 3.5)),
              const SizedBox(height: 16),
              const Text('Buscando taxi habilitado...',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary)),
              const SizedBox(height: 6),
              Text(
                  'Solicitud enviada (${TariffService.formatearMonto(precio)})',
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary)),
              const SizedBox(height: 20),
              if (_viajeActual?.pinCode == '----')
                TextButton(
                    onPressed: _refreshTripCodes,
                    child: const Text('REINTENTAR CARGA DEL CÓDIGO')),
              _buildCancelButton(),
            ],
          ),
        );

      case EstadoPasajero.taxiEnCamino:
        return Container(
          padding: const EdgeInsets.all(22),
          decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              boxShadow: [
                BoxShadow(
                    color: Colors.black12,
                    blurRadius: 20,
                    offset: Offset(0, -6))
              ]),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(children: [
                Container(
                    padding: const EdgeInsets.all(12),
                    decoration: const BoxDecoration(
                        color: AppColors.primary, shape: BoxShape.circle),
                    child: const Icon(Icons.directions_car,
                        color: Colors.white, size: 28)),
                const SizedBox(width: 14),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      const Text('TU TAXI ESTÁ EN CAMINO',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppColors.statusAvailable)),
                      Text(_viajeActual?.vehicleInfo ?? '',
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary)),
                      Text('Conductor: ${_viajeActual?.driverName ?? ""}',
                          style: const TextStyle(
                              fontSize: 13, color: AppColors.textSecondary)),
                    ])),
              ]),
              const SizedBox(height: 16),
              const Text(
                  'Seguí la ubicación del taxi en el mapa en tiempo real',
                  style: TextStyle(fontSize: 12, color: AppColors.outline)),
              const SizedBox(height: 14),
              _buildCancelButton(),
            ],
          ),
        );

      case EstadoPasajero.taxiLlego:
        return Container(
          padding: const EdgeInsets.all(22),
          decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              boxShadow: [
                BoxShadow(
                    color: Colors.black12,
                    blurRadius: 20,
                    offset: Offset(0, -6))
              ]),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.check_circle,
                  color: AppColors.statusAvailable, size: 40),
              const SizedBox(height: 10),
              const Text('TU TAXI LLEGÓ',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary)),
              Text(_viajeActual?.vehicleInfo ?? '',
                  style: const TextStyle(
                      fontSize: 14, color: AppColors.textSecondary)),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                    color: AppColors.codeBoxBackground,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.primaryFixedDim)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('CÓDIGO PIN',
                              style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.outline)),
                          Text('Decile este código al taxista',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary)),
                        ]),
                    Text(_viajeActual?.pinCode ?? '----',
                        style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                            color: AppColors.primary,
                            letterSpacing: 6)),
                  ],
                ),
              ),
              if (_viajeActual?.pinCode == '----')
                TextButton(
                    onPressed: _refreshTripCodes,
                    child: const Text('REINTENTAR CARGA DEL CÓDIGO')),
              const SizedBox(height: 14),
              _buildCancelButton(),
            ],
          ),
        );

      case EstadoPasajero.enViaje:
        return Container(
          padding: const EdgeInsets.all(22),
          decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              boxShadow: [
                BoxShadow(
                    color: Colors.black12,
                    blurRadius: 20,
                    offset: Offset(0, -6))
              ]),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('EN VIAJE',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.statusAvailable)),
                  Text(_destinoCtrl.text,
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary)),
                ]),
                Text(
                    TariffService.formatearMonto(
                        _viajeActual?.fareAmount ?? precio),
                    style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary)),
              ]),
            ],
          ),
        );

      case EstadoPasajero.codigoFinalizacion:
        return Container(
          padding: const EdgeInsets.all(22),
          decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              boxShadow: [
                BoxShadow(
                    color: Colors.black12,
                    blurRadius: 20,
                    offset: Offset(0, -6))
              ]),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.flag_circle, color: AppColors.primary, size: 46),
            const SizedBox(height: 10),
            const Text('LLEGASTE A DESTINO',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const Text(
                'Decile este segundo código al conductor para cerrar el viaje.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 14),
            Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                decoration: BoxDecoration(
                    color: AppColors.codeBoxBackground,
                    borderRadius: BorderRadius.circular(16)),
                child: Text(_viajeActual?.finishCode ?? '----',
                    style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        color: AppColors.primary,
                        letterSpacing: 8))),
            const SizedBox(height: 8),
            const Text('Código de un solo uso',
                style: TextStyle(fontSize: 11, color: AppColors.outline)),
            if (_viajeActual?.finishCode == '----')
              TextButton(
                  onPressed: _refreshTripCodes,
                  child: const Text('REINTENTAR CARGA DEL CÓDIGO')),
          ]),
        );

      case EstadoPasajero.pagoPendiente:
        return Container(
          padding: const EdgeInsets.all(22),
          decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              boxShadow: [
                BoxShadow(
                    color: Colors.black12,
                    blurRadius: 20,
                    offset: Offset(0, -6))
              ]),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.payments_outlined,
                color: AppColors.statusAvailable, size: 48),
            const Text('PAGO EN EFECTIVO',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(
                TariffService.formatearMonto(
                    _viajeActual?.fareAmount ?? precio),
                style: const TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w900,
                    color: AppColors.primary)),
            const Text(
                'Entregá el importe al conductor y confirmá únicamente después del pago.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 16),
            SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _confirmingPayment ||
                          _viajeActual?.passengerPaidAt != null
                      ? null
                      : _confirmarPago,
                  icon: _confirmingPayment
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.check_circle_outline),
                  label: Text(_confirmingPayment
                      ? 'CONFIRMANDO...'
                      : _viajeActual?.passengerPaidAt != null
                          ? 'ESPERANDO CONFIRMACIÓN DEL CHOFER'
                          : 'YA ENTREGUÉ EL EFECTIVO'),
                )),
          ]),
        );

      case EstadoPasajero.pagoReclamado:
        final amount = (_openPaymentDispute?['amount'] as num?)?.toDouble() ??
            _viajeActual?.fareAmount ??
            0;
        return Container(
          padding: const EdgeInsets.all(22),
          decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              boxShadow: [
                BoxShadow(
                    color: Colors.black12,
                    blurRadius: 20,
                    offset: Offset(0, -6))
              ]),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.report_problem_outlined,
                color: AppColors.statusPending, size: 48),
            const Text('PAGO EN REVISIÓN',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(TariffService.formatearMonto(amount),
                style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    color: AppColors.primary)),
            const Text(
                'El conductor informó que no recibió el pago. No podrás pedir otro viaje hasta que soporte revise el caso.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => context.push('/soporte-pasajero'),
                icon: const Icon(Icons.support_agent_outlined),
                label: const Text('CONTACTAR A SOPORTE'),
              ),
            ),
            TextButton.icon(
              onPressed: _checkPaymentDispute,
              icon: const Icon(Icons.refresh),
              label: const Text('VERIFICAR RESOLUCIÓN'),
            ),
          ]),
        );

      case EstadoPasajero.viajeFinalizado:
        return Container(
          padding: const EdgeInsets.all(22),
          decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              boxShadow: [
                BoxShadow(
                    color: Colors.black12,
                    blurRadius: 20,
                    offset: Offset(0, -6))
              ]),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.check_circle,
                  color: AppColors.statusAvailable, size: 48),
              const SizedBox(height: 10),
              const Text('Viaje Finalizado',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary)),
              Text(
                  'Monto: ${TariffService.formatearMonto(_viajeActual?.fareAmount ?? precio)}',
                  style: const TextStyle(
                      fontSize: 13, color: AppColors.textSecondary)),
              const SizedBox(height: 18),
              if (!_ratingSubmitted) ...[
                const Divider(),
                const Text('¿Cómo estuvo tu viaje?',
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                const Text('Tu opinión ayuda a mejorar el servicio.',
                    style: TextStyle(
                        fontSize: 12, color: AppColors.textSecondary)),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(5, (index) {
                    final value = index + 1;
                    return IconButton(
                      tooltip: '$value estrellas',
                      onPressed: _submittingRating
                          ? null
                          : () => setState(() => _rating = value),
                      icon: Icon(
                        value <= _rating ? Icons.star : Icons.star_border,
                        color: const Color(0xFFF59E0B),
                        size: 34,
                      ),
                    );
                  }),
                ),
                TextField(
                  controller: _ratingCommentCtrl,
                  enabled: !_submittingRating,
                  maxLength: 500,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Comentario opcional',
                    helperText:
                        'Puede aparecer sin tu nombre en el perfil. Evitá datos personales.',
                    helperMaxLines: 2,
                    hintText: 'Contanos qué salió bien o qué podemos mejorar',
                    prefixIcon: Icon(Icons.chat_bubble_outline),
                  ),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: _submittingRating ? null : _enviarCalificacion,
                  icon: _submittingRating
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.send_outlined),
                  label: Text(_submittingRating
                      ? 'ENVIANDO...'
                      : 'ENVIAR CALIFICACIÓN'),
                ),
                TextButton(
                  onPressed: _submittingRating ? null : _volverAlInicio,
                  child: const Text('OMITIR POR AHORA'),
                ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.check_circle,
                          color: AppColors.statusAvailable),
                      SizedBox(width: 8),
                      Text('Calificación enviada',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: _volverAlInicio,
                  child: const Text('PEDIR OTRO VIAJE'),
                ),
              ],
            ],
          ),
        );

      case EstadoPasajero.cancelado:
        return Container(
          padding: const EdgeInsets.all(22),
          decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              boxShadow: [
                BoxShadow(
                    color: Colors.black12,
                    blurRadius: 20,
                    offset: Offset(0, -6))
              ]),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cancel_outlined,
                  color: AppColors.statusCancelled, size: 44),
              const SizedBox(height: 10),
              const Text('Viaje Cancelado',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.statusCancelled)),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => setState(() {
                  _estado = EstadoPasajero.inicio;
                  _viajeActual = null;
                  _conductorPosRealtime = null;
                  _rutaViaje = [];
                  _pickupConfirmed = false;
                  _destinationConfirmed = false;
                }),
                style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14))),
                child: const Text('VOLVER AL INICIO',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        );
    }
  }
}
