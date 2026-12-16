/// Shared resource budget for the closed pilot. Backend presence TTL is 45 s.
class AppRuntimePolicy {
  // La ciudad tiene un radio operativo reducido. Un taxi libre solo necesita
  // confirmar presencia una vez por minuto; durante un viaje el movimiento
  // dispara actualizaciones adicionales.
  static const locationHeartbeat = Duration(seconds: 60);
  static const locationFreshness = Duration(seconds: 150);
  static const connectivityProbe = Duration(seconds: 30);
  static const connectivityCache = Duration(seconds: 5);
  static const fareCache = Duration(minutes: 5);
}
