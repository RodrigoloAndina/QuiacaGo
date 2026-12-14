import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quiaca_go_conductor/core/widgets/map_bottom_panel.dart';

void main() {
  for (final height in [760.0, 540.0]) {
    testWidgets('mantiene la acción sobre la navegación a ${height.toInt()} px',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(347, height));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(347, 760),
              viewPadding: EdgeInsets.only(bottom: 24),
              padding: EdgeInsets.only(bottom: 24),
            ),
            child: Scaffold(
              body: Stack(
                children: [
                  const ColoredBox(color: Colors.blue),
                  Positioned.fill(
                    child: MapBottomPanel(
                      child: Container(
                        color: Colors.white,
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(height: 500),
                            ElevatedButton(
                              onPressed: () {},
                              child: const Text('INICIAR VIAJE'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      final button = find.text('INICIAR VIAJE');
      expect(button, findsOneWidget);
      expect(tester.getBottomLeft(button).dy, lessThanOrEqualTo(height - 24));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('en una ventana apaisada el panel deja libre el lado del mapa',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 430));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const panelContent = Key('panel-content');
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Stack(children: [
          Positioned.fill(
            child:
                MapBottomPanel(child: SizedBox(key: panelContent, height: 220)),
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.byKey(panelContent));
    expect(rect.width, MapBottomPanel.widePanelWidth);
    expect(rect.right, 1000);
    expect(rect.left, greaterThan(500));
    expect(tester.takeException(), isNull);
  });
}
