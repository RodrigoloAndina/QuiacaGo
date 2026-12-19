import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:quiaca_go_conductor/features/pasajero/buscar_direccion_screen.dart';
import 'package:flutter/services.dart';
import 'package:quiaca_go_conductor/services/address_search_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quiaca_go_conductor/services/trip_service.dart';
import 'package:quiaca_go_conductor/services/driver_location_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/shared_preferences'),
          (call) async => call.method == 'getAll' ? <String, Object>{} : true);
  const passenger = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  var owner = passenger;
  var codesFail = false;
  var countFail = false;
  final paths = <String>[];
  setUpAll(() async {
    String part(Object v) =>
        base64Url.encode(utf8.encode(jsonEncode(v))).replaceAll('=', '');
    final token = '${part({'alg': 'HS256'})}.${part({
          'sub': passenger,
          'exp': 4102444800
        })}.signature';
    await Supabase.initialize(
        url: 'https://test.invalid',
        publishableKey: 'test-key',
        authOptions: const FlutterAuthClientOptions(
            persistSession: false,
            autoRefreshToken: false,
            detectSessionInUri: false),
        httpClient: MockClient((request) async {
          final path = request.url.path;
          paths.add(path);
          Object? body;
          var status = 200;
          if (path == '/auth/v1/token') {
            body = {
              'access_token': token,
              'refresh_token': 'refresh',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': {
                'id': passenger,
                'aud': 'authenticated',
                'role': 'authenticated',
                'email': 'test@example.test',
                'app_metadata': {},
                'user_metadata': {},
                'created_at': '2026-01-01T00:00:00Z'
              }
            };
          } else if (path.endsWith('/public_location_catalog')) {
            final offset = request.url.queryParameters['offset'];
            body = List.generate(
                offset == '500' ? 1 : 500,
                (index) => {
                      'id': '${offset}_$index',
                      'name': offset == '500'
                          ? 'Terminal de Ómnibus'
                          : 'Lugar $index',
                      'address': 'La Quiaca',
                      'latitude': -22.1,
                      'longitude': -65.6,
                    });
          } else if (path.endsWith('/passenger_saved_places')) {
            body = [];
          } else if (path.endsWith('/search-destination')) {
            body = {'places': []};
          } else if (path == '/rest/v1/trips') {
            body = [
              {
                'id': 'trip-test',
                'passenger_id': owner,
                'status': 'arrived',
                'destination_address': 'Belgrano 123',
                'destination_lat': -22.103,
                'destination_lng': -65.59,
                'pin_code': '0000',
                'finish_code': '0000'
              }
            ];
          } else if (path.endsWith('get_my_trip_codes')) {
            body = codesFail
                ? {'message': 'unavailable'}
                : {'pin_code': '1234', 'finish_code': '5678'};
            status = codesFail ? 403 : 200;
          } else if (path.endsWith('available_driver_count')) {
            body = countFail ? {'message': 'unavailable'} : 3;
            status = countFail ? 403 : 200;
          } else {
            body = {};
          }
          return http.Response(jsonEncode(body), status,
              request: request, headers: {'content-type': 'application/json'});
        }));
    await Supabase.instance.client.auth
        .signInWithPassword(email: 'test@example.test', password: 'test');
  });
  setUp(() {
    paths.clear();
    owner = passenger;
    codesFail = false;
    countFail = false;
  });
  tearDownAll(() async => Supabase.instance.dispose());
  test('busca sin tildes más allá del punto 500 y reutiliza el catálogo',
      () async {
    final matches = await AddressSearchService.localSuggestions('omnibus');
    expect(matches.single.address, 'Terminal de Ómnibus, La Quiaca');
    expect(matches.single.point, isNotNull);
    AddressSearchService.invalidateLocalCatalog();
    final recent = await AddressSearchService.localSuggestions('belgrano');
    expect(recent.single.address, 'Belgrano 123');
    expect(recent.single.point?.latitude, -22.103);
    expect(
        await AddressSearchService.localSuggestions('otra dirección'), isEmpty);
    expect(paths.where((p) => p.endsWith('/public_location_catalog')),
        hasLength(2));
    expect(paths, isNot(contains('/functions/v1/search-destination')));
  });
  testWidgets('el buscador usa Google solo si falta una coincidencia local',
      (tester) async {
    await tester
        .runAsync(() => AddressSearchService.localSuggestions('omnibus'));
    await tester.pumpWidget(
        const MaterialApp(home: BuscarDireccionScreen(initialAddress: '')));
    Future<void> search(String value) async {
      await tester.enterText(find.byType(TextField), value);
      await tester.pump();
      final searchButton = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Buscar dirección'));
      await tester.runAsync(() async {
        final callback = searchButton.onPressed! as Future<void> Function();
        await callback();
      });
      await tester.pumpAndSettle();
    }

    await search('omnibus');
    expect(find.text('Terminal de Ómnibus, La Quiaca'), findsOneWidget);
    expect(paths, isNot(contains('/functions/v1/search-destination')));
    await search('otra dirección');
    expect(paths.where((p) => p.endsWith('/search-destination')), hasLength(1));
  });
  test('passenger receives only the start PIN from a legacy codes response',
      () async {
    final trip = await TripService.obtenerViaje('trip-test');
    expect(trip?.pinCode, '1234');
    expect(trip?.finishCode, '----');
    expect(paths, contains('/rest/v1/rpc/get_my_trip_codes'));
  });
  test('driver view never requests passenger codes', () async {
    owner = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
    final trip = await TripService.obtenerViaje('trip-test');
    expect(trip?.pinCode, '----');
    expect(paths, isNot(contains('/rest/v1/rpc/get_my_trip_codes')));
  });
  test('failed code lookup preserves trip and retries on refresh', () async {
    codesFail = true;
    expect((await TripService.obtenerViaje('trip-test'))?.pinCode, '----');
    codesFail = false;
    expect((await TripService.obtenerViaje('trip-test'))?.pinCode, '1234');
  });
  test('availability uses aggregate and distinguishes error from zero',
      () async {
    expect(await Supabase.instance.client.rpc('available_driver_count'), 3);
    paths.clear();
    expect(await DriverLocationService.availableCount(), 3);
    expect(paths, ['/rest/v1/rpc/available_driver_count']);
    countFail = true;
    expect(await DriverLocationService.availableCount(), isNull);
  });
}
