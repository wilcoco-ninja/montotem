import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/core/theme/totem_icons.dart';

void main() {
  CustomPainter? painterOf(WidgetTester tester) => tester
      .widget<CustomPaint>(
        find.descendant(
          of: find.byType(TotemIcon),
          matching: find.byType(CustomPaint),
        ),
      )
      .painter;

  bool pulseIsAnimating(WidgetTester tester) {
    final dynamic painter = painterOf(tester);
    return painter.pulse.isAnimating as bool;
  }

  // Les pictogrammes sont dessinés en code : on vérifie que chaque glyphe se
  // peint sans exception (le switch du peintre doit rester exhaustif).
  testWidgets('chaque TotemGlyph se peint sans exception', (tester) async {
    for (final glyph in TotemGlyph.values) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: TotemIcon(
                glyph,
                size: 48,
                semanticLabel: 'pictogramme ${glyph.name}',
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(TotemIcon), findsOneWidget);
    }
  });

  testWidgets('le pulse SOS s’arrête dès que le glyph change', (tester) async {
    const key = ValueKey<String>('totem-icon');
    Widget app(TotemGlyph glyph) => MaterialApp(
      home: Scaffold(body: TotemIcon(glyph, key: key)),
    );

    await tester.pumpWidget(app(TotemGlyph.sos));
    expect(pulseIsAnimating(tester), isTrue);

    await tester.pumpWidget(app(TotemGlyph.depannage));
    expect(pulseIsAnimating(tester), isFalse);

    await tester.pumpWidget(app(TotemGlyph.sos));
    expect(pulseIsAnimating(tester), isTrue);
  });

  testWidgets('disableAnimations bloque puis autorise le pulse SOS', (
    tester,
  ) async {
    const key = ValueKey<String>('totem-icon');
    Widget app(bool disableAnimations) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: const Scaffold(body: TotemIcon(TotemGlyph.sos, key: key)),
      ),
    );

    await tester.pumpWidget(app(true));
    expect(pulseIsAnimating(tester), isFalse);

    await tester.pumpWidget(app(false));
    expect(pulseIsAnimating(tester), isTrue);
  });
}
