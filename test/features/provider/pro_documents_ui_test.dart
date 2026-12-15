import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/offline/outbox_service.dart';
import 'package:montotem/features/provider/data/pro_documents_service.dart';
import 'package:montotem/features/provider/presentation/provider_justificatif_ajout_screen.dart';
import 'package:montotem/features/provider/presentation/provider_metiers_screen.dart';
import 'package:montotem/features/provider/presentation/provider_proposition_form.dart';

import '../../helpers/suppression_repertoire.dart';

/// Faux service : aucun appel réseau — états en mémoire.
class _FakeProDocumentsService extends ProDocumentsService {
  _FakeProDocumentsService() : super(uidProvider: () => 'uid-test');

  @override
  Future<ProEtatComplet> chargerEtat() async {
    return const ProEtatComplet(
      active: true,
      metiers: [
        ProMetierEtat(
          code: 'mecanicien',
          libelle: 'Mécanicien',
          statut: 'valide',
        ),
        ProMetierEtat(
          code: 'vulcanisateur',
          libelle: 'Vulcanisateur',
          statut: 'refuse',
        ),
      ],
      competences: [
        ProCompetenceEtat(
          code: 'PNEU_MOTO',
          libelle: 'Vulcanisateur moto',
          niveauDeclare: 2,
          niveauValide: 2,
        ),
        ProCompetenceEtat(
          code: 'ELEC_AUTO',
          libelle: 'Électricien auto',
          niveauDeclare: 2,
        ),
      ],
      documents: [
        ProDocumentEtat(
          id: 'doc-1',
          typeLibelle: 'CQP mécanique',
          statut: 'refuse',
          motifRefus: 'Photo illisible : renvoyez une photo nette.',
        ),
        ProDocumentEtat(
          id: 'doc-2',
          typeLibelle: 'Attestation du maître artisan',
          statut: 'valide',
        ),
      ],
      typesJustificatifs: [TypeJustificatif(code: 'cqp', libelle: 'CQP')],
      metiersDisponibles: [
        MetierDisponible(code: 'zemidjan', libelle: 'Zémidjan'),
      ],
      competencesDisponibles: [],
    );
  }

  @override
  Future<void> declarerMetier(String metierCode) async {}

  @override
  Future<void> declarerCompetence(
    String competenceCode,
    int niveau,
    String? source,
  ) async {}

  @override
  Future<String> demanderTestPratique(String metierCode) async => 'test-1';

  @override
  Future<String> proposerReferentiel(
    String type,
    String libelle,
    String description,
  ) async => 'prop-1';
}

/// Service de test : coupure réseau pendant l'upload, reseau « absent ».
class _FakeReseauCoupeService extends ProDocumentsService {
  _FakeReseauCoupeService()
    : super(
        uidProvider: () => 'uid-test',
        reseauIndisponibleProvider: () async => true,
      );

  @override
  Future<void> envoyerFichierStockage(
    Uint8List bytes,
    String path,
    String mime,
  ) async {
    throw const ProDocumentsReseauException('réseau coupé');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Écran Mes métiers et compétences', () {
    testWidgets(
      'affiche les états : vérifié, en vérification, refusé + motif',
      (tester) async {
        // Viewport large : toutes les cartes (métiers + justificatifs) sont
        // construites par la vue défilante — au viewport 800×600, les cartes
        // au-delà du premier écran n'existent pas encore (liste paresseuse).
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1400, 1600);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            home: ProviderMetiersScreen(service: _FakeProDocumentsService()),
          ),
        );
        await tester.pumpAndSettle();

        // Texte d'accueil (maître artisan / CQM / CQP / DTM / CAP) — on
        // cible le début de l'intro, la carte « Attestation du maître
        // artisan » contient aussi ce mot.
        expect(
          find.textContaining('Formé chez un maître artisan'),
          findsOneWidget,
        );
        expect(find.textContaining('CQM'), findsOneWidget);
        expect(find.textContaining('Aucun diplôme'), findsOneWidget);

        // États des métiers.
        expect(find.text('Mécanicien'), findsOneWidget);
        expect(find.text('Vérifié'), findsNWidgets(2)); // métier + document
        expect(find.text('Déclaré — en vérification'), findsNothing);
        // Métier refusé (chip) + justificatif refusé (carte).
        expect(find.text('Refusé'), findsNWidgets(2));

        // Motif du refus du justificatif.
        expect(find.textContaining('Photo illisible'), findsOneWidget);

        // Bouton « Demander un test pratique » par métier.
        expect(find.text('Demander un test pratique'), findsNWidgets(2));

        // Boutons d'ouverture des autres écrans.
        expect(find.text('Ajouter un justificatif'), findsOneWidget);
        expect(
          find.textContaining(
            'Proposer un métier, une compétence ou un '
            'diplôme absent de la liste',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('ouvre le formulaire de proposition', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => montrerFormulaireProposition(
                    context,
                    service: _FakeProDocumentsService(),
                  ),
                  child: const Text('ouvrir'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('ouvrir'));
      await tester.pumpAndSettle();

      expect(find.text('Que voulez-vous proposer ?'), findsOneWidget);
      expect(
        find.text('Nom exact (ex. : Réparation de radiateur)'),
        findsOneWidget,
      );
      expect(find.text('Envoyer ma proposition'), findsOneWidget);
    });
  });

  group('Types de fichiers — refus client des types interdits', () {
    test('extensions autorisées reconnues avec leur MIME', () {
      expect(TypeFichierPro.depuisNom('photo.jpg')?.mime, 'image/jpeg');
      expect(TypeFichierPro.depuisNom('PHOTO.JPEG')?.mime, 'image/jpeg');
      expect(TypeFichierPro.depuisNom('scan.png')?.mime, 'image/png');
      expect(TypeFichierPro.depuisNom('photo.webp')?.mime, 'image/webp');
      expect(TypeFichierPro.depuisNom('diplome.pdf')?.mime, 'application/pdf');
      expect(
        TypeFichierPro.depuisNom('attestation.docx')?.mime,
        'application/vnd.openxmlformats-officedocument.wordprocessingml'
        '.document',
      );
      expect(TypeFichierPro.depuisNom('notes.txt')?.mime, 'text/plain');
    });

    test('types interdits refusés CÔTÉ CLIENT (avant tout envoi)', () {
      expect(TypeFichierPro.depuisNom('logo.svg'), isNull);
      expect(TypeFichierPro.depuisNom('page.html'), isNull);
      expect(TypeFichierPro.depuisNom('macro.docm'), isNull);
      expect(TypeFichierPro.depuisNom('virus.exe'), isNull);
      expect(TypeFichierPro.depuisNom('archive.zip'), isNull);
      expect(TypeFichierPro.depuisNom('sans_extension'), isNull);
    });

    test('chemin de stockage déterministe, dans le dossier du pro', () {
      final p1 = ProDocumentsService.cheminJustificatif(
        'uid-1',
        'prodoc-123-1',
        'mon diplôme.pdf',
      );
      final p2 = ProDocumentsService.cheminJustificatif(
        'uid-1',
        'prodoc-123-1',
        'mon diplôme.pdf',
      );
      expect(p1, 'uid-1/prodoc-123-1_mon diplôme.pdf');
      expect(
        p1,
        p2,
        reason: 'même référence = même chemin (rejeu sans doublon)',
      );
      expect(
        p1.startsWith('uid-1/'),
        isTrue,
        reason: 'premier dossier = auth.uid()',
      );
      expect(p1.contains('..'), isFalse);
    });
  });

  group('Envoi hors-ligne (outbox idempotente)', () {
    late Directory repertoire;

    setUpAll(() async {
      repertoire = await Directory.systemTemp.createTemp('montotem_r3_test');
      OutboxService.instance.definirFournisseurComptePourTests(
        () => 'provider-test',
      );
      await OutboxService.instance.initPourTests(repertoire.path);
      OutboxService.instance.enregistrerHandler(
        ProDocumentsService.kindOutbox,
        ProDocumentsService.rejouerDocument,
      );
    });

    tearDownAll(() async {
      await OutboxService.instance.effacerDonneesUtilisateur();
      await OutboxService.instance.fermer();
      await supprimerRepertoireTolerant(repertoire);
    });

    test(
      'type interdit refusé AVANT la mise en file (rien dans l\'outbox)',
      () async {
        await OutboxService.instance.effacerDonneesUtilisateur();
        final service = _FakeReseauCoupeService();
        final r = await service.envoyerDocument(
          bytes: Uint8List.fromList([1, 2, 3]),
          nomFichier: 'pièce_jointe.svg',
          typeCode: 'cqm',
        );
        expect(r.envoye, isFalse);
        expect(r.message, contains('non autorisé'));
        expect(
          OutboxService.instance.nombreEnAttente(),
          0,
          reason: 'un fichier interdit ne doit jamais partir, même hors ligne',
        );
      },
    );

    test(
      'coupure réseau : le justificatif part par l\'outbox (même référence)',
      () async {
        await OutboxService.instance.effacerDonneesUtilisateur();
        final service = _FakeReseauCoupeService();
        final r = await service.envoyerDocument(
          bytes: Uint8List.fromList([4, 5, 6]),
          nomFichier: 'cqm.pdf',
          typeCode: 'cqm',
        );
        expect(r.horsLigne, isTrue);
        expect(OutboxService.instance.nombreEnAttente(), 1);
      },
    );

    testWidgets('l\'écran d\'ajout montre les DEUX choix distincts photo / '
        'galerie et la progression', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ProviderJustificatifAjoutScreen(
            service: _FakeProDocumentsService(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Prendre une photo'), findsOneWidget);
      expect(find.text('Choisir dans la galerie'), findsOneWidget);
      expect(
        find.text('Choisir un document (PDF, Word, texte)'),
        findsOneWidget,
      );
      expect(find.text('Envoyer le justificatif'), findsOneWidget);
      // Choix du type présent.
      expect(find.text('Type de justificatif'), findsOneWidget);
      // L'envoi ne tourne pas encore : aucune progression.
      expect(find.text('Envoi en cours…'), findsNothing);
    });
  });
}
