import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/theme/totem_palette.dart';
import 'package:montotem/features/emergency/domain/emergency_models.dart';
import 'package:montotem/features/emergency/presentation/sos_screen.dart';

double _contrast(Color first, Color second) {
  final luminance = [first.computeLuminance(), second.computeLuminance()]
    ..sort();
  return (luminance.last + 0.05) / (luminance.first + 0.05);
}

void main() {
  for (final brightness in Brightness.values) {
    for (final locale in const [Locale('fr'), Locale('en')]) {
      testWidgets(
        'tuiles d’urgence accessibles en ${locale.languageCode}/${brightness.name} à 360 dp, texte 1.3',
        (tester) async {
          final semantics = tester.ensureSemantics();
          tester.view
            ..devicePixelRatio = 1
            ..physicalSize = const Size(360, 800);
          addTearDown(tester.view.reset);
          var tapped = false;
          final scheme = ColorScheme.fromSeed(
            seedColor: Totem.lagune,
            brightness: brightness,
          );

          await tester.pumpWidget(
            AppLocalizationsScope(
              locale: locale,
              child: MaterialApp(
                theme: ThemeData(colorScheme: scheme, brightness: brightness),
                home: MediaQuery(
                  data: const MediaQueryData(
                    textScaler: TextScaler.linear(1.3),
                  ),
                  child: Scaffold(
                    body: SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          for (final type in EmergencyType.values)
                            EmergencyTypeTile(
                              type: type,
                              onTap: () => tapped = true,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          for (final type in EmergencyType.values) {
            final finder = find.byWidgetPredicate(
              (widget) =>
                  widget is Material &&
                  widget.shape is RoundedRectangleBorder &&
                  (widget.shape as RoundedRectangleBorder).side.width == 1.5,
            );
            expect(finder, findsNWidgets(EmergencyType.values.length));
            final tile = tester.widget<Material>(
              find
                  .ancestor(of: find.text(type.libelle).first, matching: finder)
                  .first,
            );
            final border = (tile.shape as RoundedRectangleBorder).side;
            expect(border.color, Totem.urgenceBordure);
            expect(
              _contrast(border.color, tile.color!),
              greaterThanOrEqualTo(3),
            );
            expect(
              find.byWidgetPredicate(
                (widget) =>
                    widget is Semantics &&
                    widget.properties.button == true &&
                    widget.properties.label == type.libelle,
              ),
              findsOneWidget,
            );
          }

          final firstTile = find.byType(EmergencyTypeTile).first;
          expect(tester.getSize(firstTile).height, greaterThanOrEqualTo(48));
          await tester.tap(firstTile);
          expect(tapped, isTrue);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          semantics.dispose();
        },
      );
    }
  }
}
