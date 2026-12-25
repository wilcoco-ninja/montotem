import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/core/widgets/totem_asset_image.dart';
import 'package:montotem/features/provider/domain/provider_trades.dart';
import 'package:montotem/core/widgets/metier_icon.dart';

void main() {
  group('libellés métier — compatibilité serveur', () {
    test('le spécialiste VE ne figure pas dans les listes codées en dur', () {
      expect(kMetiersDepannage, isNot(contains('Spécialiste batteries VE')));
      expect(kMetiersTransport, isNot(contains('Spécialiste batteries VE')));
      expect(kTousMetiers, isNot(contains('Spécialiste batteries VE')));
    });

    test(
      'les trois libellés transport serveur sont couverts, à l’identique',
      () {
        // Libellés EXACTS utilisés côté serveur (provider_kind) : intouchés.
        expect(kMetiersTransport, contains('Zémidjan'));
        expect(kMetiersTransport, contains('Tricycle Passagers'));
        expect(kMetiersTransport, contains('Tricycle Fret'));
      },
    );
  });

  group('MetierIcon', () {
    testWidgets('sélectionne chaque PNG métier et spécialité attendu', (
      tester,
    ) async {
      const expectedAssets = <String, String>{
        'Mécanicien': 'assets/images/metiers/mecanicien.png',
        'Vulcanisateur pneu': 'assets/images/metiers/vulcanisateur.png',
        'Électricien auto & moto': 'assets/images/metiers/electricien.png',
        'Service garage': 'assets/images/metiers/garage.png',
        'Vendeur de carburant': 'assets/images/metiers/station.png',
        'Dépanneuse / Remorquage': 'assets/images/metiers/remorqueur.png',
        'Lavage auto & moto': 'assets/images/metiers/lavage.png',
        'Soudeur / Châssis': 'assets/images/metiers/soudeur.png',
        'Mécatronicien (diagnostic auto)':
            'assets/images/metiers/mecatronicien.png',
        'Diéséliste (injection)': 'assets/images/metiers/dieseliste.png',
        'Tôlier-Peintre': 'assets/images/metiers/tolier_peintre.png',
        'Hydraulicien PL': 'assets/images/metiers/hydraulicien_pl.png',
        'Spécialiste batteries VE':
            'assets/images/metiers/specialiste_batteries_ve.png',
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Wrap(
              children: [
                for (final metier in expectedAssets.keys)
                  MetierIcon(metier, size: 24),
              ],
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
        expectedAssets.values.toList(),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('un libellé inconnu utilise le fallback métier', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: MetierIcon('Métier inconnu'))),
      );

      expect(find.byType(TotemAssetImage), findsNothing);
      expect(find.byIcon(Icons.build_outlined), findsOneWidget);
    });
  });
}
