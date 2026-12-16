import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:quiaca_go_conductor/features/pasajero/campo_direccion_sugerida.dart';
import 'package:quiaca_go_conductor/services/address_search_service.dart';

void main() {
  testWidgets('la flecha completa la calle sin seleccionar el pin',
      (tester) async {
    const street = 'Avenida Coronel Mariano Santibáñez';
    const result = PlaceSuggestion(
      id: 'place-test',
      name: street,
      address: 'San Salvador de Jujuy',
    );
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    PlaceSuggestion? selected;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CampoDireccionSugerida(
          controller: controller,
          decoration: const InputDecoration(),
          enabled: true,
          near: const LatLng(-24.18, -65.30),
          onChanged: (_) {},
          onSearch: () {},
          onSelected: (value) => selected = value,
          loadSuggestions: (_, __) async => [result],
        ),
      ),
    ));
    await tester.enterText(find.byType(TextField), 'Coronel Mariano');
    await tester.pump(CampoDireccionSugerida.suggestionDelay);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Completar para seguir escribiendo'));
    await tester.pump();
    expect(controller.text, '$street ');
    expect(controller.selection.baseOffset, controller.text.length);
    expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue);
    expect(selected, isNull);
    await tester.enterText(find.byType(TextField), '$street 1268');
    await tester.pump(CampoDireccionSugerida.suggestionDelay);
    await tester.pumpAndSettle();
    expect(controller.text, '$street 1268');
    await tester.tap(find.widgetWithText(ListTile, street));
    expect(selected, result);
  });
}
