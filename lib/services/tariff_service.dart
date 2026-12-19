import 'package:intl/intl.dart';
import 'supabase_service.dart';

class TariffService {
  static const double tarifaDiurnaRespaldo = 3000.0;
  static const double tarifaNocturnaRespaldo = 3500.0;

  // Feriados de fecha fija nacionales y provinciales de Jujuy.
  static const _feriadosFijos = <int>{
    101,
    324,
    402,
    427,
    501,
    525,
    620,
    709,
    823,
    1208,
    1225,
  };
  static Set<String> _feriadosCalendario = {};

  static double _tarifaDiurna = tarifaDiurnaRespaldo;
  static double _tarifaNocturna = tarifaNocturnaRespaldo;

  static double get tarifaDiurna => _tarifaDiurna;
  static double get tarifaNocturna => _tarifaNocturna;

  /// Actualiza la caché local desde Supabase. Si no hay conexión, conserva los
  /// últimos valores conocidos (o los valores de respaldo al primer inicio).
  static Future<bool> cargarTarifas() async {
    try {
      final data = await SupabaseService()
          .client
          .from('fare_settings')
          .select('day_amount,night_amount,holiday_dates')
          .eq('id', 'current')
          .single();
      final feriados = (data['holiday_dates'] as List).cast<String>().toSet();
      _tarifaDiurna = _toDouble(data['day_amount'], tarifaDiurnaRespaldo);
      _tarifaNocturna = _toDouble(data['night_amount'], tarifaNocturnaRespaldo);
      _feriadosCalendario = feriados;
      return true;
    } catch (_) {
      return false;
    }
  }

  static double _toDouble(dynamic value, double fallback) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? fallback;
  }

  /// Obtiene la hora actual ajustada a GMT-3 (Hora Oficial Argentina / Jujuy)
  static DateTime getHoraArgentina() {
    final utc = DateTime.now().toUtc();
    // Argentina está en GMT-3 (-3 horas sobre UTC)
    return utc.subtract(const Duration(hours: 3));
  }

  /// Calcula el precio del viaje automáticamente en base al horario oficial de Argentina
  static double calcularPrecio({DateTime? dateTime, bool esFeriado = false}) {
    return _aplicaTarifaEspecial(dateTime ?? getHoraArgentina(), esFeriado)
        ? _tarifaNocturna
        : _tarifaDiurna;
  }

  static bool _aplicaTarifaEspecial(DateTime fecha, bool esFeriado) {
    return fecha.hour < 5 ||
        fecha.weekday == DateTime.sunday ||
        esFeriado ||
        _feriadosFijos.contains(fecha.month * 100 + fecha.day) ||
        _feriadosCalendario.contains(fecha.toIso8601String().split('T').first);
  }

  /// Retorna la descripción oficial de la tarifa actual basada en la hora de Argentina
  static String getDescripcionTarifa(
      {DateTime? dateTime, bool esFeriado = false}) {
    final especial =
        _aplicaTarifaEspecial(dateTime ?? getHoraArgentina(), esFeriado);
    final tipo = especial ? 'especial' : 'general';
    final precio = especial ? _tarifaNocturna : _tarifaDiurna;
    return 'Tarifa $tipo (${formatearMonto(precio)})';
  }

  /// Formatea un monto numérico a formato moneda argentina ($ 2.500)
  static String formatearMonto(double monto) {
    final formatter =
        NumberFormat.currency(locale: 'es_AR', symbol: '\$', decimalDigits: 0);
    return formatter.format(monto);
  }
}
