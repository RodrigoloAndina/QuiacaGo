import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:latlong2/latlong.dart';
import 'current_trip_session.dart';
import 'driver_location_service.dart';
import 'driver_background_service.dart';
import 'driver_session_service.dart';
import 'location_service.dart';
import 'screen_awake_service.dart';
import 'runtime_policy.dart';

class DriverTrackingService {
  static final DriverTrackingService _instance = DriverTrackingService._();
  factory DriverTrackingService() => _instance;
  DriverTrackingService._();

  StreamSubscription<LatLng>? _subscription;
  Timer? _timer;
  Timer? _movementTimer;
  Future<bool>? _writeInFlight;
  final _lastMovementWrite = Stopwatch();
  LatLng? _latest;
  bool get isRunning => _timer != null;
  static String? lastStartError;

  Future<bool> start() async {
    lastStartError = null;
    if (isRunning) {
      await DriverBackgroundService.start();
      await ScreenAwakeService.enable();
      return true;
    }
    final unavailableReason = await LocationService.trackingUnavailableReason();
    if (unavailableReason != null) {
      lastStartError = unavailableReason;
      return false;
    }
    _latest = await LocationService.getFreshLocation();
    if (_latest == null) {
      lastStartError = 'No se pudo obtener una ubicación GPS actual.';
      return false;
    }
    if (!await _publish()) return false;
    _subscription = LocationService.getRealtimeLocationStream().listen((p) {
      if (p == _latest) return;
      _latest = p;
      _scheduleMovementPublish();
    });
    _timer =
        Timer.periodic(AppRuntimePolicy.locationHeartbeat, (_) => _publish());
    await DriverBackgroundService.start();
    await ScreenAwakeService.enable();
    return true;
  }

  /// Fuerza un heartbeat antes de consultar pedidos. Así la disponibilidad no
  /// depende únicamente del Timer, que Android puede demorar temporalmente.
  Future<bool> publishNow() async {
    await ScreenAwakeService.enable();
    _latest ??= await LocationService.getFreshLocation();
    return _publish();
  }

  bool get _hasActiveTrip => const {'accepted', 'arrived', 'in_progress'}
      .contains(CurrentTripSession().currentTrip?.status);

  bool get _publishMovementInForeground =>
      _hasActiveTrip &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  Future<void> publishOnAssignment() async {
    if (!isRunning || !_hasActiveTrip) return;
    // The GPS stream already has a position. Do not wait for a new fix to
    // send the first update for the accepted trip.
    await _writeInFlight;
    if (isRunning && _hasActiveTrip) await _publish();
  }

  void _scheduleMovementPublish() {
    if (!_publishMovementInForeground || _movementTimer != null) return;
    // Diez segundos mantienen un seguimiento suficientemente fluido en el
    // radio urbano sin convertir cada cambio del GPS en una escritura.
    const minimumInterval = Duration(seconds: 10);
    final remaining = minimumInterval - _lastMovementWrite.elapsed;
    _movementTimer =
        Timer(remaining.isNegative ? Duration.zero : remaining, () async {
      await _writeInFlight;
      _movementTimer = null;
      if (isRunning && _publishMovementInForeground) await _publish();
    });
  }

  Future<bool> _publish() async {
    final inFlight = _writeInFlight;
    if (inFlight != null) return inFlight;
    final p = _latest;
    final session = DriverSessionService();
    if (p == null || session.id.isEmpty) return false;
    _lastMovementWrite
      ..reset()
      ..start();
    final write = DriverLocationService.publicarUbicacion(
      driverId: session.id,
      latitude: p.latitude,
      longitude: p.longitude,
      driverName: session.fullName,
      vehicleInfo: session.vehicleInfo,
      plate: session.plate,
    );
    _writeInFlight = write;
    try {
      return await write;
    } finally {
      _writeInFlight = null;
    }
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    _movementTimer?.cancel();
    _movementTimer = null;
    await _subscription?.cancel();
    _subscription = null;
    await DriverBackgroundService.stop();
    await ScreenAwakeService.disable();
    await _writeInFlight;
    final id = DriverSessionService().id;
    if (id.isNotEmpty) await DriverLocationService.desconectar(id);
  }
}
