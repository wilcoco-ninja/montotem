import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/offline/outbox_service.dart';
import 'package:montotem/features/provider/data/pro_stock_service.dart';
import 'package:montotem/features/provider/presentation/provider_stock_screen.dart';
import 'package:montotem/features/provider/presentation/widgets/stock_mission_panel.dart';

import '../../helpers/suppression_repertoire.dart';

/// État factice : flag actif, une pièce avec DU stock (neuf 3, occasion 1).
ProStockEtat _etatActif() => const ProStockEtat(
  active: true,
  catalogue: [
    PieceReferentiel(
      code: 'plaquette_frein_tg',
      libelle: 'Plaquette de frein (tricycle)',
      familleCode: 'freinage',
      familleLibelle: 'Freinage',
    ),
  ],
  lignes: [
    LigneStock(pieceCode: 'plaquette_frein_tg', etat: 'neuf', quantite: 3),
    LigneStock(pieceCode: 'plaquette_frein_tg', etat: 'occasion', quantite: 1),
  ],
);

/// Faux service : aucun appel réseau — états en mémoire, appels tracés.
class _FakeProStockService extends ProStockService {
  _FakeProStockService({ProStockEtat? etat, this.facture = const []})
    : etat = etat ?? _etatActif(),
      super(
        uidProvider: () => 'uid-test',
        reseauIndisponibleProvider: () async => false,
      );

  ProStockEtat etat;
  List<LigneFactureMission> facture;
  final List<(String, String, int)> appelsDefinir = [];
  final List<(String, String, String, int)> appelsUtiliser = [];
  final List<(String, String, String)> appelsAnnuler = [];
  ResultatEcriture Function()? resultatUtilisation;

  @override
  Future<ProStockEtat> chargerEtat() async => etat;

  @override
  Future<List<LigneFactureMission>> lignesFactureMission(
    String missionId,
  ) async => facture;

  @override
  Future<ResultatEcriture> definirStock(
    String pieceCode,
    String etat,
    int quantite,
  ) async {
    appelsDefinir.add((pieceCode, etat, quantite));
    return ResultatEcriture.ok;
  }

  @override
  Future<ResultatEcriture> utiliserPiece(
    String missionId,
    String pieceCode,
    String etat,
    int quantite, {
    String? clientRequestId,
  }) async {
    appelsUtiliser.add((missionId, pieceCode, etat, quantite));
    return resultatUtilisation?.call() ??
        ResultatEcriture.succes(
          'Pièce utilisée : elle apparaîtra sur la facture de la mission.',
        );
  }

  @override
  Future<ResultatEcriture> annulerUtilisation(
    String missionId,
    String pieceCode,
    String etat,
  ) async {
    appelsAnnuler.add((missionId, pieceCode, etat));
    return ResultatEcriture.succes(
      'Utilisation annulée : la pièce est retournée dans votre stock.',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Écran Mon stock de pièces', () {
    testWidgets('DEUX compteurs séparés Neuf / Occasion + bandeau privé', (
      tester,
    ) async {
      // Viewport large (poste pro) : la ligne de stock est accessible au tap.
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1400, 1000);
      addTearDown(tester.view.reset);
      // Un seul arbre : le même service instrumenté sert aux assertions
      // d'affichage ET à la vérification des appels (deux pumpWidget successifs
      // laissent un arbre détaché qui pollue les finders et les taps).
      final service = _FakeProStockService();
      await tester.pumpWidget(
        MaterialApp(home: ProviderStockScreen(service: service)),
      );
      await tester.pumpAndSettle();

      // Bandeau de confidentialité (mention « le stock reste privé »).
      expect(find.textContaining('Votre stock reste privé'), findsOneWidget);

      // Les DEUX compteurs distincts.
      expect(find.text('Neuf'), findsOneWidget);
      expect(find.text('Occasion'), findsOneWidget);
      expect(find.text('3'), findsOneWidget); // quantité Neuf
      expect(find.text('1'), findsOneWidget); // quantité Occasion

      // Le bouton « + » du compteur Neuf appelle definirStock(…, 4).
      await tester.tap(find.byTooltip('Ajouter une unité (Neuf)'));
      await tester.pumpAndSettle();
      expect(service.appelsDefinir, hasLength(1));
      expect(service.appelsDefinir.first, ('plaquette_frein_tg', 'neuf', 4));
    });

    testWidgets('flag désactivé : bandeau d\'information, aucun appel refusé', (
      tester,
    ) async {
      final service = _FakeProStockService(
        etat: const ProStockEtat(active: false, catalogue: [], lignes: []),
      );
      await tester.pumpWidget(
        MaterialApp(home: ProviderStockScreen(service: service)),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('actuellement désactivée'), findsOneWidget);
      expect(service.appelsDefinir, isEmpty);
    });
  });

  group('Panneau d\'intervention — utiliser une pièce de son stock', () {
    testWidgets('quantité plafonnée au stock (5 > 2 refusé, 2 accepté)', (
      tester,
    ) async {
      final service = _FakeProStockService(
        etat: const ProStockEtat(
          active: true,
          catalogue: [
            PieceReferentiel(
              code: 'plaquette_frein_tg',
              libelle: 'Plaquette de frein',
              familleCode: 'freinage',
            ),
          ],
          lignes: [
            LigneStock(
              pieceCode: 'plaquette_frein_tg',
              etat: 'neuf',
              quantite: 2,
            ),
          ],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [StockMissionPanel(missionId: 'm-1', service: service)],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Ouvre le dialogue d'utilisation.
      await tester.tap(find.text('Utiliser'));
      await tester.pumpAndSettle();
      expect(find.text('Quantité utilisée'), findsOneWidget);

      // 5 > stock 2 : refus local clair, AUCUN appel.
      await tester.enterText(find.byType(TextField), '5');
      await tester.tap(find.text('Utiliser').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('Stock insuffisant'), findsOneWidget);
      expect(service.appelsUtiliser, isEmpty);

      // 2 ≤ 2 : confirmation, puis appel RPC avec la quantité 2.
      await tester.tap(find.text('Utiliser'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '2');
      await tester.tap(find.text('Utiliser').last);
      await tester.pumpAndSettle();
      expect(find.text('Confirmer l\'utilisation'), findsOneWidget);
      await tester.tap(find.text('Oui, utiliser'));
      await tester.pumpAndSettle();
      expect(service.appelsUtiliser, hasLength(1));
      expect(service.appelsUtiliser.first, (
        'm-1',
        'plaquette_frein_tg',
        'neuf',
        2,
      ));
    });

    testWidgets('refus serveur (stock insuffisant) affiché clairement', (
      tester,
    ) async {
      final service = _FakeProStockService()
        ..resultatUtilisation = () => ResultatEcriture.echec(
          'Stock insuffisant : la quantité demandée dépasse votre étagère.',
        );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [StockMissionPanel(missionId: 'm-1', service: service)],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Deux lignes en stock (neuf + occasion) : on utilise la première.
      await tester.tap(find.text('Utiliser').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '1');
      await tester.tap(find.text('Utiliser').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Oui, utiliser'));
      await tester.pumpAndSettle();

      // Le refus est montré tel quel au pro (jamais « déclaré » comme envoyé).
      expect(find.textContaining('dépasse votre étagère'), findsOneWidget);
      expect(service.appelsUtiliser, hasLength(1));
    });

    testWidgets(
      'lignes de facture : neuf/occasion + annulation (remise stock)',
      (tester) async {
        final service = _FakeProStockService(
          facture: const [
            LigneFactureMission(
              pieceCode: 'plaquette_frein_tg',
              libelle: 'Plaquette de frein',
              etat: 'neuf',
              quantite: 2,
              annule: false,
            ),
            LigneFactureMission(
              pieceCode: 'bougie_morte_tg',
              libelle: 'Bougie',
              etat: 'occasion',
              quantite: 1,
              annule: true,
            ),
          ],
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [
                  StockMissionPanel(missionId: 'm-1', service: service),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Pièces sur la facture'), findsOneWidget);
        expect(
          find.textContaining('2 × Plaquette de frein (Neuf)'),
          findsOneWidget,
        );
        expect(find.text('Annulée — remise en stock'), findsOneWidget);

        // Une seule ligne annulable → un seul bouton d'annulation.
        expect(find.byIcon(Icons.undo_rounded), findsOneWidget);
        await tester.tap(find.byIcon(Icons.undo_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Oui, annuler'));
        await tester.pumpAndSettle();
        expect(service.appelsAnnuler, hasLength(1));
        expect(service.appelsAnnuler.first, (
          'm-1',
          'plaquette_frein_tg',
          'neuf',
        ));
      },
    );

    testWidgets('flag désactivé : le panneau s\'efface', (tester) async {
      final service = _FakeProStockService(
        etat: const ProStockEtat(active: false, catalogue: [], lignes: []),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [StockMissionPanel(missionId: 'm-1', service: service)],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Utiliser'), findsNothing);
    });
  });

  group(
    'Hors-ligne : outbox idempotente (kind pro_stock / pro_stock_utilisation)',
    () {
      late Directory repertoire;

      setUpAll(() async {
        repertoire = await Directory.systemTemp.createTemp('montotem_r6_test');
        OutboxService.instance.definirFournisseurComptePourTests(
          () => 'provider-test',
        );
        await OutboxService.instance.initPourTests(repertoire.path);
        OutboxService.instance
          ..enregistrerHandler(
            ProStockService.kindOutboxStock,
            ProStockService.rejouerStock,
          )
          ..enregistrerHandler(
            ProStockService.kindOutboxUtilisation,
            ProStockService.rejouerUtilisation,
          );
      });

      tearDownAll(() async {
        await OutboxService.instance.effacerDonneesUtilisateur();
        await OutboxService.instance.fermer();
        await supprimerRepertoireTolerant(repertoire);
      });

      test(
        'définition d\'étagère hors-ligne : mise en file (pro_stock)',
        () async {
          await OutboxService.instance.effacerDonneesUtilisateur();
          // Pas de Supabase initialisé + réseau « absent » : le service bascule
          // sur l'outbox (contrat établi par ProDocumentsService).
          final service = ProStockService(
            uidProvider: () => 'uid-test',
            reseauIndisponibleProvider: () async => true,
          );
          final r = await service.definirStock('plaquette_frein_tg', 'neuf', 3);
          expect(r.horsLigne, isTrue);
          expect(OutboxService.instance.nombreEnAttente(), 1);
        },
      );

      test(
        'utilisation hors-ligne : mise en file (pro_stock_utilisation)',
        () async {
          await OutboxService.instance.effacerDonneesUtilisateur();
          final service = ProStockService(
            uidProvider: () => 'uid-test',
            reseauIndisponibleProvider: () async => true,
          );
          final r = await service.utiliserPiece(
            'm-1',
            'plaquette_frein_tg',
            'neuf',
            1,
          );
          expect(r.horsLigne, isTrue);
          expect(OutboxService.instance.nombreEnAttente(), 1);
        },
      );
    },
  );
}
