import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quiaca_go_conductor/features/pasajero/buscar_direccion_screen.dart';

void main() {
  testWidgets('el destino muestra el inicio por GPS y enfoca la búsqueda',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: BuscarDireccionScreen(
        initialAddress: '',
        pickupAddress: 'Ubicación actual',
      ),
    ));

    expect(find.text('Inicio de viaje'), findsOneWidget);
    expect(find.text('Ubicación actual'), findsOneWidget);
    expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue);
  });

  testWidgets(
      'el destino se puede marcar en el mapa sin escribir una dirección',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: BuscarDireccionScreen(initialAddress: ''),
    ));

    final button = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Marcar punto en el mapa'));
    expect(button.onPressed, isNotNull);
  });

  testWidgets('el inicio conserva la dirección al elegir el pin manual',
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
    expect(find.text('Buscar inicio de viaje'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Patricias Argentinas 185');
    await tester.tap(find.text('Marcar punto en el mapa'));
    await tester.pumpAndSettle();
    expect(selected?.address, 'Patricias Argentinas 185');
    expect(selected?.point, isNull);
  });
}
