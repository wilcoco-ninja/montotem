import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/totem_assets.dart';
import 'package:montotem/core/widgets/totem_asset_image.dart';
import 'package:montotem/core/widgets/totem_icon_plate.dart';
import 'package:montotem/core/widgets/metier_icon.dart';

void main() {
  test('le code garage distingue le métier de ses spécialités', () {
    expect(
      TotemAssets.metierPathForCode('garage'),
      TotemMetierAsset.garage.path,
    );
    expect(
      TotemAssets.metierPathFor(
        code: 'garage',
        label: 'Mécatronicien (diagnostic auto)',
      ),
      TotemMetierAsset.mecatronicien.path,
    );
    expect(
      TotemAssets.metierPathFor(
        code: 'garage',
        specialiteCode: 'DIAG_ELECTRONIQUE',
      ),
      TotemMetierAsset.mecatronicien.path,
    );
    expect(
      TotemAssets.metierPathFor(
        code: 'garage',
        label: 'Diéséliste (injection)',
        specialiteCode: 'DIAG_ELECTRONIQUE',
      ),
      isNull,
    );
    expect(
      TotemAssets.metierPathFor(code: 'garage', label: 'Métier inconnu'),
      isNull,
    );
    expect(TotemAssets.metierPathForCode('mecatronicien'), isNull);
  });

  test('chaque spécialité garage utilise son code et son PNG dédié', () {
    const specialites = <String, (String, String)>{
      'Soudeur / Châssis': (
        'SOUDURE_CHASSIS',
        'assets/images/metiers/soudeur.png',
      ),
      'Mécatronicien (diagnostic auto)': (
        'DIAG_ELECTRONIQUE',
        'assets/images/metiers/mecatronicien.png',
      ),
      'Diéséliste (injection)': (
        'INJECTION_DIESEL',
        'assets/images/metiers/dieseliste.png',
      ),
      'Tôlier-Peintre': (
        'CARROSSERIE_TOLE',
        'assets/images/metiers/tolier_peintre.png',
      ),
      'Hydraulicien PL': (
        'HYDRAULIQUE_PL',
        'assets/images/metiers/hydraulicien_pl.png',
      ),
    };

    for (final entry in specialites.entries) {
      expect(
        TotemAssets.metierPathFor(
          code: 'garage',
          label: entry.key,
          specialiteCode: entry.value.$1,
        ),
        entry.value.$2,
        reason: entry.key,
      );
    }
  });

  test('Station d’essence est un alias de Vendeur de carburant', () {
    final pathVendeur = TotemAssets.metierPathForLabel('Vendeur de carburant');
    expect(pathVendeur, TotemMetierAsset.station.path);
    expect(TotemAssets.metierPathForLabel("Station d'essence"), pathVendeur);
    expect(TotemAssets.metierPathForLabel('STATION D’ESSENCE'), pathVendeur);
    expect(
      TotemAssets.metierPathFor(code: 'station', label: "Station d'essence"),
      pathVendeur,
    );
    expect(TotemAssets.metierCodesByLabel['Station d\'essence'], 'station');
  });

  test('MetierIcon ne résout pas un libellé transport en PNG métier', () {
    for (final label in ['Zémidjan', 'Tricycle Passagers', 'Tricycle Fret']) {
      expect(TotemAssets.metierPathForLabel(label), isNull, reason: label);
    }
  });

  testWidgets('MetierIcon utilise le PNG et expose le libellé', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MetierIcon(
              'Mécatronicien (diagnostic auto)',
              code: 'garage',
              size: 24,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TotemIconPlate), findsOneWidget);
      final image = tester.widget<TotemAssetImage>(
        find.byType(TotemAssetImage),
      );
      expect(image.assetPath, TotemMetierAsset.mecatronicien.path);
      expect(
        find.bySemanticsLabel('Mécatronicien (diagnostic auto)'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('un métier inconnu garde le repli neutre et sa sémantique', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: MetierIcon('Métier inconnu'))),
      );

      expect(find.byType(TotemAssetImage), findsNothing);
      expect(find.byType(TotemIconPlate), findsOneWidget);
      expect(tester.getSize(find.byType(TotemIconPlate)), const Size(40, 40));
      expect(find.byIcon(Icons.build_outlined), findsOneWidget);
      expect(find.bySemanticsLabel('Métier inconnu'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('le fallback image respecte la couleur fournie', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TotemAssetImage(
            assetPath: 'assets/images/not_present.png',
            width: 24,
            height: 24,
            semanticLabel: 'Mécanicien',
            fallbackIcon: Icons.build_outlined,
            fallbackColor: Colors.deepOrange,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.widget<Icon>(find.byIcon(Icons.build_outlined)).color,
      Colors.deepOrange,
    );
    expect(tester.widget<Icon>(find.byIcon(Icons.build_outlined)).size, 24);
    expect(find.bySemanticsLabel('Mécanicien'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
