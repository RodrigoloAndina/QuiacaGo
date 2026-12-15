import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quiaca_go_conductor/core/theme/tokens.dart';
import 'package:quiaca_go_conductor/core/widgets/brand.dart';

void main() {
  test('Text and main button colors meet AA contrast', () {
    for (final (foreground, background) in [
      (BrandColors.ink, BrandColors.surface),
      (BrandColors.inkSoft, BrandColors.surface),
      (BrandColors.ink, BrandColors.accent),
      (BrandColors.ink, BrandColors.accentPressed),
      (BrandColors.card, BrandColors.secondary),
      (BrandColors.card, BrandColors.danger),
      (BrandColors.primaryPressed, BrandColors.surface),
    ]) {
      final first = foreground.computeLuminance();
      final second = background.computeLuminance();
      final contrast = first > second
          ? (first + .05) / (second + .05)
          : (second + .05) / (first + .05);
      expect(contrast, greaterThanOrEqualTo(4.5));
    }
  });

  testWidgets('The Cardón SVG renders at all supported sizes', (tester) async {
    const sizes = [24.0, 40.0, 64.0, 128.0];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Column(
      children: [for (final size in sizes) CardonLogo(size: size)],
    ))));
    await tester.pumpAndSettle();
    for (var i = 0; i < sizes.length; i++) {
      final image = find.byType(SvgPicture).at(i);
      expect(tester.getSize(image), Size.square(sizes[i]));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Primary action keeps its size and handles disabled state',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Column(children: [
      BrandButton(
          height: 56,
          onPressed: () => taps++,
          child: const Text('Pedir viaje')),
      const BrandButton(onPressed: null, child: Text('Ocupado')),
    ]))));
    final primary = find.widgetWithText(FilledButton, 'Pedir viaje');
    expect(tester.getSize(primary).height, 56);
    await tester.tap(primary);
    await tester.tap(find.text('Ocupado'), warnIfMissed: false);
    expect(taps, 1);
  });
}
