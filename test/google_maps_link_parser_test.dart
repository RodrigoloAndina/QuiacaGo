import 'package:flutter_test/flutter_test.dart';
import 'package:quiaca_go_conductor/services/google_maps_link_parser.dart';

void main() {
  test('prefiere las coordenadas exactas del lugar sobre la camara', () {
    final point = GoogleMapsLinkParser.parse(
        'https://www.google.com/maps/place/Hospital+Dr.+Jorge+Uro/'
        '@-22.1106886,-65.5980314,359m/data=!4m6!3m5!1sabc!8m2!3d-22.1103984!4d-65.5977078');
    expect(point?.latitude, -22.1103984);
    expect(point?.longitude, -65.5977078);
    expect(GoogleMapsLinkParser.isInOperatingRegion(point!), isTrue);
  });

  test('acepta enlaces con coordenadas de camara', () {
    final point = GoogleMapsLinkParser.parse(
        'https://www.google.com/maps/@-22.105,-65.595,16z');
    expect(point?.latitude, -22.105);
    expect(point?.longitude, -65.595);
  });

  test('acepta enlaces de directions con destino numerico', () {
    final point = GoogleMapsLinkParser.parse(
        'https://www.google.com/maps/dir/?api=1&destination=-22.1,-65.6');
    expect(point?.latitude, -22.1);
    expect(point?.longitude, -65.6);
  });

  test('rechaza enlaces sin coordenadas', () {
    expect(GoogleMapsLinkParser.parse('https://maps.app.goo.gl/abc'), isNull);
  });
}
