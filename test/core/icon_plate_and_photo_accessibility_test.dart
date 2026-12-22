import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/theme/totem_palette.dart';
import 'package:montotem/features/auth/presentation/widgets/photo_picker_field.dart';
import 'package:montotem/core/widgets/metier_icon.dart';

Uint8List _pixelPng() => base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jbgAAAABJRU5ErkJggg==',
);

void main() {
  for (final brightness in Brightness.values) {
    for (final locale in const [Locale('fr'), Locale('en')]) {
      testWidgets(
        'pastille et suppression photo accessibles en ${locale.languageCode}/${brightness.name} à 360 dp, texte 1.3',
        (tester) async {
          final semantics = tester.ensureSemantics();
          tester.view
            ..devicePixelRatio = 1
            ..physicalSize = const Size(360, 800);
          addTearDown(tester.view.reset);
          final photo = _pixelPng();
          Uint8List? changedPhoto = photo;
          final theme = ThemeData(
            brightness: brightness,
            colorScheme: ColorScheme.fromSeed(
              seedColor: Totem.lagune,
              brightness: brightness,
            ),
          );

          await tester.pumpWidget(
            AppLocalizationsScope(
              locale: locale,
              child: MaterialApp(
                theme: theme,
                home: MediaQuery(
                  data: const MediaQueryData(
                    textScaler: TextScaler.linear(1.3),
                  ),
                  child: Scaffold(
                    body: Center(
                      child: SizedBox(
                        width: 320,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const MetierIcon('Mécanicien', size: 28),
                            PhotoPickerField(
                              label: 'Photo de profil',
                              icon: Icons.person_outline,
                              bytes: photo,
                              onChanged: (value) => changedPhoto = value,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));

          final plate = tester.widget<DecoratedBox>(
            find.descendant(
              of: find.byType(MetierIcon),
              matching: find.byType(DecoratedBox),
            ),
          );
          expect((plate.decoration as BoxDecoration).color, Totem.iconPlate);
          expect(find.bySemanticsLabel('Mécanicien'), findsOneWidget);

          final photoField = find.byType(PhotoPickerField);
          expect(tester.getSize(photoField).height, greaterThan(140));
          final removeButton = find.byKey(const Key('photo_remove_button'));
          expect(removeButton, findsOneWidget);
          expect(tester.getSize(removeButton).width, greaterThanOrEqualTo(48));
          expect(tester.getSize(removeButton).height, greaterThanOrEqualTo(48));
          expect(
            find.bySemanticsLabel(
              locale.languageCode == 'fr'
                  ? 'Supprimer la photo'
                  : 'Remove photo',
            ),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(
              locale.languageCode == 'fr'
                  ? 'Modifier : Photo de profil'
                  : 'Edit: Photo de profil',
            ),
            findsOneWidget,
          );

          await tester.tap(removeButton);
          expect(changedPhoto, isNull);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          semantics.dispose();
        },
      );
    }
  }
}
