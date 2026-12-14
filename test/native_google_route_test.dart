import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:quiaca_go_conductor/core/widgets/native_google_map.dart';

void main() {
  test('dibuja la geometría de Google respetando latitud y longitud', () {
    expect(
      decodeNativePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@'),
      const [
        LatLng(38.5, -120.2),
        LatLng(40.7, -120.95),
        LatLng(43.252, -126.453),
      ],
    );
    expect(() => decodeNativePolyline('_'), throwsFormatException);
  });
}
