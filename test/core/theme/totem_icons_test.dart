import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/core/theme/totem_icons.dart';

void main() {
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

  testWidgets('les deux glyphes tricycle existent et sont distincts', (
    tester,
  ) async {
    expect(TotemGlyph.values, contains(TotemGlyph.clobotoPassager));
    expect(TotemGlyph.values, contains(TotemGlyph.klobotoColis));
    expect(TotemGlyph.clobotoPassager, isNot(TotemGlyph.klobotoColis));
    // L'ancien glyphe kloboto reste présent (alias historique, non cassé).
    expect(TotemGlyph.values, contains(TotemGlyph.kloboto));
  });

  test('alias klobotoPassager / klobotoFret présents (spécification)', () {
    expect(TotemGlyph.values, contains(TotemGlyph.klobotoPassager));
    expect(TotemGlyph.values, contains(TotemGlyph.klobotoFret));
    expect(TotemGlyph.klobotoPassager, isNot(TotemGlyph.klobotoFret));
    // TotemGlyph.zemidjan conservé à l'identique.
    expect(TotemGlyph.values.first, TotemGlyph.zemidjan);
  });
}
