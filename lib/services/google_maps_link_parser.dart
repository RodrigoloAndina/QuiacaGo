import 'package:latlong2/latlong.dart';

class GoogleMapsLinkParser {
  static LatLng? parse(String input) {
    final value = Uri.decodeFull(input.trim());
    if (value.isEmpty) return null;

    final exact =
        RegExp(r'!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)').firstMatch(value);
    if (exact != null) {
      return _validated(exact.group(1), exact.group(2));
    }

    final camera =
        RegExp(r'@(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)').firstMatch(value);
    if (camera != null) {
      return _validated(camera.group(1), camera.group(2));
    }

    final query = RegExp(
            r'(?:[?&](?:q|query|destination)=)(-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)',
            caseSensitive: false)
        .firstMatch(value);
    if (query != null) {
      return _validated(query.group(1), query.group(2));
    }
    return null;
  }

  static LatLng? _validated(String? latitude, String? longitude) {
    final lat = double.tryParse(latitude ?? '');
    final lng = double.tryParse(longitude ?? '');
    if (lat == null ||
        lng == null ||
        lat < -90 ||
        lat > 90 ||
        lng < -180 ||
        lng > 180) {
      return null;
    }
    return LatLng(lat, lng);
  }

  static bool isInOperatingRegion(LatLng point) =>
      point.latitude >= -24.8 &&
      point.latitude <= -21.6 &&
      point.longitude >= -67.5 &&
      point.longitude <= -63.7;
}
