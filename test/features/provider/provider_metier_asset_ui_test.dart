import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/totem_assets.dart';
import 'package:montotem/core/theme/totem_icons.dart';
import 'package:montotem/core/widgets/totem_asset_image.dart';
import 'package:montotem/features/provider/data/pro_documents_service.dart';
import 'package:montotem/features/provider/presentation/provider_metiers_screen.dart';

class _FakeProDocumentsService extends ProDocumentsService {
  _FakeProDocumentsService(this.etat) : super(uidProvider: () => 'uid-test');

  final ProEtatComplet etat;

  @override
  Future<ProEtatComplet> chargerEtat() async => etat;
}

ProEtatComplet _etatAvecMetiers(List<MetierDisponible> disponibles) =>
    ProEtatComplet(
      active: true,
      metiers: const [],
      competences: const [],
      documents: const [],
      typesJustificatifs: const [],
      metiersDisponibles: disponibles,
      competencesDisponibles: const [],
    );

Widget _ecran(List<MetierDisponible> disponibles, {Key? key}) => MaterialApp(
  key: key,
  home: ProviderMetiersScreen(
    service: _FakeProDocumentsService(_etatAvecMetiers(disponibles)),
  ),
);

void main() {
  testWidgets('la carte VE dépend uniquement du référentiel chargé', (
    tester,
  ) async {
    const libelle = 'Spécialiste batteries VE';
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1400, 1600);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_ecran(const [], key: const ValueKey('absent')));
    await tester.pumpAndSettle();
    expect(find.text(libelle), findsNothing);

    await tester.pumpWidget(
      _ecran(const [
        MetierDisponible(code: 'specialiste_batteries_ve', libelle: libelle),
      ], key: const ValueKey('present')),
    );
    await tester.pumpAndSettle();

    expect(find.text(libelle), findsOneWidget);
    final avatar = tester.widget<TotemAssetImage>(
      find.byKey(const Key('metier_asset_specialiste_batteries_ve')),
    );
    expect(avatar.assetPath, TotemMetierAsset.specialisteBatteriesVe.path);
  });

  testWidgets(
    'le libellé précis choisit l’image et un inconnu garde le repli',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1400, 1600);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _ecran(const [
          MetierDisponible(
            code: 'garage',
            libelle: 'Mécatronicien (diagnostic auto)',
          ),
          MetierDisponible(code: 'mecanicien', libelle: 'Métier non reconnu'),
        ]),
      );
      await tester.pumpAndSettle();

      final avatar = tester.widget<TotemAssetImage>(
        find.byKey(const Key('metier_asset_garage')),
      );
      expect(avatar.assetPath, TotemMetierAsset.mecatronicien.path);
      expect(find.byIcon(Icons.build_outlined), findsOneWidget);
      expect(find.byIcon(Icons.add), findsNothing);
    },
  );

  testWidgets('Mes métiers conserve le glyphe transport historique', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(720, 1000);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _ecran(const [MetierDisponible(code: 'zemidjan', libelle: 'Zémidjan')]),
    );
    await tester.pumpAndSettle();

    final icon = tester.widget<TotemIcon>(find.byType(TotemIcon));
    expect(icon.glyph, TotemGlyph.zemidjan);
    expect(icon.semanticLabel, 'Zémidjan');
    expect(find.byType(TotemAssetImage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('métier référentiel accessible sans débordement à 360 dp / 1.3', (
    tester,
  ) async {
    const libelle = 'Spécialiste batteries VE';
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 800);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final semantics = tester.ensureSemantics();

    try {
      await tester.pumpWidget(
        _ecran(const [
          MetierDisponible(code: 'specialiste_batteries_ve', libelle: libelle),
        ]),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(libelle),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      final asset = find.byKey(
        const Key('metier_asset_specialiste_batteries_ve'),
      );
      final semanticsWidget = tester.widget<Semantics>(
        find.descendant(of: asset, matching: find.byType(Semantics)).first,
      );
      expect(semanticsWidget.properties.label, libelle);
      expect(semanticsWidget.properties.image, isTrue);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });
}
