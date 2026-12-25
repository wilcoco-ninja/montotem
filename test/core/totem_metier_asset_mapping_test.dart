import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/totem_assets.dart';
import 'package:montotem/core/widgets/totem_asset_image.dart';
import 'package:montotem/core/widgets/metier_icon.dart';

const _seedAssets = <String, String>{
  'Mécanicien': 'assets/images/metiers/mecanicien.png',
  'Vulcanisateur pneu': 'assets/images/metiers/vulcanisateur.png',
  'Électricien auto & moto': 'assets/images/metiers/electricien.png',
  'Service garage': 'assets/images/metiers/garage.png',
  'Vendeur de carburant': 'assets/images/metiers/station.png',
  'Dépanneuse / Remorquage': 'assets/images/metiers/remorqueur.png',
  'Lavage auto & moto': 'assets/images/metiers/lavage.png',
  'Soudeur / Châssis': 'assets/images/metiers/soudeur.png',
  'Mécatronicien (diagnostic auto)': 'assets/images/metiers/mecatronicien.png',
  'Diéséliste (injection)': 'assets/images/metiers/dieseliste.png',
  'Tôlier-Peintre': 'assets/images/metiers/tolier_peintre.png',
  'Hydraulicien PL': 'assets/images/metiers/hydraulicien_pl.png',
};

const _metierAssets = <String, String>{
  'Mécanicien': 'assets/images/metiers/mecanicien.png',
  'Vulcanisateur pneu': 'assets/images/metiers/vulcanisateur.png',
  'Électricien auto & moto': 'assets/images/metiers/electricien.png',
  'Service garage': 'assets/images/metiers/garage.png',
  'Vendeur de carburant': 'assets/images/metiers/station.png',
  'Dépanneuse / Remorquage': 'assets/images/metiers/remorqueur.png',
  'Lavage auto & moto': 'assets/images/metiers/lavage.png',
  'Soudeur / Châssis': 'assets/images/metiers/soudeur.png',
  'Mécatronicien (diagnostic auto)': 'assets/images/metiers/mecatronicien.png',
  'Diéséliste (injection)': 'assets/images/metiers/dieseliste.png',
  'Tôlier-Peintre': 'assets/images/metiers/tolier_peintre.png',
  'Hydraulicien PL': 'assets/images/metiers/hydraulicien_pl.png',
  'Spécialiste batteries VE':
      'assets/images/metiers/specialiste_batteries_ve.png',
};

void main() {
  test('les 13 métiers sélectionnent leur chemin PNG exact', () {
    expect(_metierAssets, hasLength(13));
    for (final entry in _metierAssets.entries) {
      expect(
        TotemAssets.metierPathForLabel(entry.key),
        entry.value,
        reason: entry.key,
      );
    }
    expect(
      TotemAssets.metierPathFor(
        code: 'specialiste_batteries_ve',
        label: 'Spécialiste batteries VE',
      ),
      _metierAssets['Spécialiste batteries VE'],
    );
  });

  test('chaque libellé métier du seed pointe vers son asset exact', () {
    for (final entry in _seedAssets.entries) {
      expect(
        TotemAssets.metierPathForLabel(entry.key),
        entry.value,
        reason: entry.key,
      );
    }
  });

  test('les transports sont résolus uniquement par le registre transport', () {
    const transportAssets = <String, String>{
      'Zémidjan': 'assets/images/transport/zemidjan.png',
      'Tricycle Passagers': 'assets/images/transport/cloboto.png',
      'Tricycle Fret': 'assets/images/transport/kloboto.png',
    };

    for (final entry in transportAssets.entries) {
      expect(
        TotemAssets.transportPathForLabel(entry.key),
        entry.value,
        reason: entry.key,
      );
      expect(TotemAssets.metierPathForLabel(entry.key), isNull);
    }

    for (final label in _metierAssets.keys) {
      expect(TotemAssets.transportPathForLabel(label), isNull, reason: label);
    }
    expect(TotemAssets.metierPathForCode('ZEM_MOTO'), isNull);
    expect(TotemAssets.transportPathForCode('garage'), isNull);
  });

  test('normalise casse, accents et espaces périphériques du libellé', () {
    expect(
      TotemAssets.metierPathForLabel('MÉCANICIEN'),
      _seedAssets['Mécanicien'],
    );
    expect(
      TotemAssets.metierPathForLabel('Me\u0301canicien'),
      _seedAssets['Mécanicien'],
    );
    expect(
      TotemAssets.metierPathForLabel('  Mécanicien  '),
      _seedAssets['Mécanicien'],
    );
    expect(TotemAssets.metierPathForLabel('Mécanicien!'), isNull);
    expect(TotemAssets.metierPathForLabel('Métier inconnu'), isNull);
  });

  test('normalise les variantes typographiques connues', () {
    final station = TotemAssets.metierPathForLabel('Vendeur de carburant');
    final tolier = TotemAssets.metierPathForLabel('Tôlier-Peintre');

    expect(TotemAssets.metierPathForLabel('STATION D’ESSENCE'), station);
    expect(TotemAssets.metierPathForLabel('Tôlier–Peintre'), tolier);
  });

  test(
    'l’asset VE est résolu par code sans imposer de libellé au référentiel',
    () {
      expect(
        TotemAssets.metierPathForCode('specialiste_batteries_ve'),
        TotemMetierAsset.specialisteBatteriesVe.path,
      );
    },
  );

  testWidgets('un libellé inconnu conserve le repli Material existant', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: MetierIcon('Métier inconnu'))),
    );

    expect(find.byIcon(Icons.build_outlined), findsOneWidget);
    expect(find.byType(TotemAssetImage), findsNothing);
  });

  testWidgets('l’image garde sa sémantique et adapte son cacheWidth', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();

    try {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: MetierIcon('Mécanicien', size: 32)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Mécanicien'), findsOneWidget);
      final image = tester.widget<Image>(find.byType(Image));
      expect(
        image.image,
        isA<ResizeImage>().having(
          (provider) => provider.width,
          'cache width',
          64,
        ),
      );
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('MetierIcon résout un libellé avec espaces périphériques', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: MetierIcon('  Mécanicien  ', size: 28)),
      ),
    );
    await tester.pumpAndSettle();

    final image = tester.widget<TotemAssetImage>(find.byType(TotemAssetImage));
    expect(image.assetPath, _seedAssets['Mécanicien']);
    expect(find.bySemanticsLabel('Mécanicien'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'les 13 PNG se chargent avec le bon chemin sur thèmes et tailles adaptatifs',
    (tester) async {
      final semantics = tester.ensureSemantics();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      try {
        for (final width in [360.0, 720.0, 1440.0]) {
          tester.view.physicalSize = Size(width, 900);
          for (final textScale in [1.0, 1.3]) {
            for (final brightness in Brightness.values) {
              await tester.pumpWidget(
                MaterialApp(
                  theme: ThemeData(
                    brightness: brightness,
                    colorScheme: ColorScheme.fromSeed(
                      seedColor: Colors.teal,
                      brightness: brightness,
                    ),
                  ),
                  home: MediaQuery(
                    data: MediaQueryData(
                      textScaler: TextScaler.linear(textScale),
                    ),
                    child: Scaffold(
                      body: SingleChildScrollView(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final metier in _metierAssets.keys)
                              MetierIcon(metier, size: 24),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pumpAndSettle();

              expect(
                tester
                    .widgetList<TotemAssetImage>(find.byType(TotemAssetImage))
                    .map((image) => image.assetPath)
                    .toList(),
                _metierAssets.values.toList(),
                reason:
                    'largeur=$width, texte=$textScale, thème=${brightness.name}',
              );
              for (final metier in _metierAssets.keys) {
                expect(find.bySemanticsLabel(metier), findsOneWidget);
              }
              expect(
                tester.takeException(),
                isNull,
                reason:
                    'largeur=$width, texte=$textScale, thème=${brightness.name}',
              );
            }
          }
        }
      } finally {
        semantics.dispose();
      }
    },
  );
}
