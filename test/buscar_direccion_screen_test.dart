import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quiaca_go_conductor/features/pasajero/buscar_direccion_screen.dart';

void main() {
  testWidgets('la recogida conserva la dirección al elegir el pin manual',
      (tester) async {
    DireccionElegida? selected;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              selected = await Navigator.of(context).push<DireccionElegida>(
                MaterialPageRoute(
                  builder: (_) => const BuscarDireccionScreen(
                    initialAddress: '',
                    isPickup: true,
                  ),
                ),
              );
            },
            child: const Text('Abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Buscar recogida'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Patricias Argentinas 185');
    await tester.tap(find.text('Marcar punto en el mapa'));
    await tester.pumpAndSettle();
    expect(selected?.address, 'Patricias Argentinas 185');
    expect(selected?.point, isNull);
  });
}
