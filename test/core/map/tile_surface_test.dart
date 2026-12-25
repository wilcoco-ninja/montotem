import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/map/tuiles_osm.dart';
import 'package:montotem/core/theme/totem_palette.dart';

void main() {
  testWidgets('le fond opaque reste hors du voile nocturne des tuiles', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CarteTileSurface(
            tiles: SizedBox.expand(key: Key('tiles')),
            nuit: true,
          ),
        ),
      ),
    );

    expect(
      find.byWidgetPredicate(
        (widget) => widget is ColoredBox && widget.color == Totem.sable,
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(ColorFiltered),
        matching: find.byKey(const Key('tiles')),
      ),
      findsOneWidget,
    );

    final filter = tester.widget<ColorFiltered>(find.byType(ColorFiltered));
    expect(
      filter.colorFilter,
      const ColorFilter.mode(Color(0x5A0E1A2B), BlendMode.srcATop),
    );
  });
}
