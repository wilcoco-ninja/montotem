import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/widgets/app_button.dart';
import 'package:montotem/features/admin/data/admin_partenaires_service.dart';
import 'package:montotem/features/admin/presentation/admin_pieces_screen.dart';
import 'package:montotem/features/admin/presentation/admin_propositions_screen.dart';

// =============================================================================
// Tests widget — poste « Responsable Partenaires » (phase R5).
//
// Couverture (spec R5 point 5) :
//   - file des pièces : rendu, badge d'ancienneté, filtre statut ;
//   - refus sans motif IMPOSSIBLE (bouton désactivé) ;
//   - propositions : accepter (création référentielle tracée), refuser
//     (motif obligatoire), fusionner avec un alias (choix de la cible) ;
//   - un NON-ADMIN est refusé : le message serveur « Réservé aux
//     administrateurs » est traduit en « Action réservée aux administrateurs. »
//
// Aucun réseau : le faux service surcharge appelerRpc et les lectures directes.
// =============================================================================

PieceAVerifier _piece({
  String id = 'doc-1',
  int jours = 2,
  String statut = 'soumis',
}) => PieceAVerifier(
  id: id,
  providerId: '11111111-1111-1111-1111-111111111111',
  nom: 'Atelier Zinsou',
  telephone: '+22990000001',
  metiers: const ['mecanicien_moto'],
  typeCode: 'cqm',
  typeLibelle: 'CQM',
  statut: statut,
  mime: 'image/jpeg',
  taille: 240000,
  soumisLe: DateTime(2026, 11, 1),
  joursAttente: jours,
);

PropositionReferentiel _prop({
  String id = 'prop-1',
  String type = 'metier',
  String statut = 'en_attente',
  String? fusionDans,
}) => PropositionReferentiel(
  id: id,
  type: type,
  libelle: 'Soudeur aluminium',
  description: 'Réparation de carrosserie aluminium',
  statut: statut,
  creeLe: DateTime(2026, 11, 5),
  fusionDans: fusionDans,
);

/// Faux service : aucune lecture directe Supabase (toutes surchargées),
/// appels RPC enregistrés dans [appels]. Les erreurs serveur peuvent être
/// simulées par [erreursRpc] (PostgrestException → mapping du service réel).
class _FakePartenairesService extends AdminPartenairesService {
  _FakePartenairesService({
    List<PieceAVerifier> pieces = const [],
    List<PropositionReferentiel> propositions = const [],
    List<EntreeReferentiel> metiers = const [],
    Map<String, List<EntreeReferentiel>> ciblesFusion = const {},
    Map<String, Object> erreursRpc = const {},
    List<String> permissions = const ['documents.read', 'documents.review'],
    Object? erreurContexte,
    bool contexteVide = false,
  }) : super() {
    _pieces = pieces;
    _propositions = propositions;
    _metiers = metiers;
    _ciblesFusion = ciblesFusion;
    _erreursRpc = erreursRpc;
    _permissions = permissions;
    _erreurContexte = erreurContexte;
    _contexteVide = contexteVide;
  }

  late final List<PieceAVerifier> _pieces;
  late final List<PropositionReferentiel> _propositions;
  late final List<EntreeReferentiel> _metiers;
  late final Map<String, List<EntreeReferentiel>> _ciblesFusion;
  late final Map<String, Object> _erreursRpc;
  late final List<String> _permissions;
  late final Object? _erreurContexte;
  late final bool _contexteVide;

  // R7-D/E/F : l'écran des pièces appelle désormais ces trois méthodes
  // (identifiant courant, kill switch MFA, option antivirus) — sans ces
  // surcharges, les getters réels touchent Supabase.instance (non initialisé
  // en test) et font échouer initState.
  @override
  String? get currentUserId => '11111111-1111-1111-1111-111111111111';

  @override
  Future<bool> mfaExige() async => false;

  @override
  Future<bool> antivirusActif() async => false;

  @override
  Future<Map<String, dynamic>> chargerContexteCourant() async {
    final erreur = _erreurContexte;
    if (erreur != null) throw erreur;
    if (_contexteVide) return const {};
    return {'permissions': _permissions};
  }

  final appels = <String, Map<String, dynamic>>{};
  final propositionsAcceptees = <String>[];
  final propositionsRefusees = <(String, String)>[];
  final propositionsFusionnees = <(String, String)>[];
  final documentsValides = <(String, DateTime?)>[];
  final documentsRefuses = <(String, String)>[];
  final competencesValidees = <(String, String, int)>[];
  final testsEnregistres = <(String, String, int?)>[];

  @override
  Future<dynamic> appelerRpc(String fonction, Map<String, dynamic> params) {
    appels[fonction] = params;
    final erreur = _erreursRpc[fonction];
    if (erreur != null) {
      if (erreur is Exception) throw erreur;
      return Future.error(erreur);
    }
    switch (fonction) {
      case 'admin_file_documents':
        // Passe par la méthode RÉELLE chargerFile → _run → mapping :
        // une erreur simulée ci-dessus est bien traduite côté UI.
        return Future.value([
          for (final p in _pieces)
            {
              'id': p.id,
              'provider_id': p.providerId,
              'nom': p.nom,
              'telephone': p.telephone,
              'metiers': p.metiers,
              'type_code': p.typeCode,
              'type_libelle': p.typeLibelle,
              'statut': p.statut,
              'mime': p.mime,
              'taille': p.taille,
              'soumis_le': p.soumisLe.toIso8601String(),
              'jours_attente': p.joursAttente,
              'expire_le': p.expireLe?.toIso8601String(),
            },
        ]);
      case 'admin_valider_document':
        final statut = '${params['p_statut']}';
        if (statut == 'valide') {
          documentsValides.add((
            '${params['p_document_id']}',
            params['p_expire_le'] == null
                ? null
                : DateTime.parse('${params['p_expire_le']}'),
          ));
        } else {
          documentsRefuses.add((
            '${params['p_document_id']}',
            '${params['p_motif_refus']}',
          ));
        }
        return Future.value(null);
      case 'admin_valider_competence':
        competencesValidees.add((
          '${params['p_provider_id']}',
          '${params['p_competence_code']}',
          (params['p_niveau_valide'] as num).toInt(),
        ));
        return Future.value(null);
      case 'admin_enregistrer_test_pratique':
        testsEnregistres.add((
          '${params['p_provider_id']}',
          '${params['p_metier_code']}',
          (params['p_note'] as num?)?.toInt(),
        ));
        return Future.value('test-1');
      case 'admin_accepter_proposition':
        propositionsAcceptees.add('${params['p_proposition_id']}');
        return Future.value('metier:soudeur_aluminium');
      case 'admin_traiter_proposition':
        if (params['p_acceptee'] == false) {
          propositionsRefusees.add((
            '${params['p_proposition_id']}',
            '${params['p_motif']}',
          ));
        }
        return Future.value(null);
      case 'admin_fusionner_proposition':
        propositionsFusionnees.add((
          '${params['p_proposition_id']}',
          '${params['p_cible_code']}',
        ));
        return Future.value('metier:soudeur');
      default:
        return Future.value(null);
    }
  }

  // Les méthodes RPC-based (chargerFile, validerDocument, refuserDocument,
  // accepter/refuser/fusionnerProposition, validerCompetence,
  // enregistrerTestPratique) ne sont PAS surchargées : elles passent par
  // appelerRpc ci-dessus et donc par le mapping réel des erreurs.
  // Seules les lectures directes (_sb.from) sont surchargées.

  @override
  Future<List<PropositionReferentiel>> chargerPropositions({
    bool enAttenteSeulement = true,
  }) async => _propositions
      .where((p) => !enAttenteSeulement || p.statut == 'en_attente')
      .toList();

  @override
  Future<List<EntreeReferentiel>> chargerMetiers() async => _metiers;

  @override
  Future<List<EntreeReferentiel>> chargerTypesJustificatifs() async => const [
    EntreeReferentiel(code: 'cqm', libelle: 'CQM'),
    EntreeReferentiel(code: 'permis_c', libelle: 'Permis C'),
  ];

  @override
  Future<List<EntreeReferentiel>> chargerCiblesFusion(String type) async =>
      _ciblesFusion[type] ?? const [];

  @override
  Future<String> urlOuvrirDocument(
    String documentId, {
    int dureeSecondes = dureeUrlMaxSecondes,
  }) async => 'https://signe.test/fichier?token=court';

  @override
  Future<List<CompetenceProAdmin>> chargerCompetencesPro(
    String providerId,
  ) async => const [
    CompetenceProAdmin(
      competenceCode: 'SYSTEME_ELECTRIQUE',
      libelle: 'Système électrique',
      niveauDeclare: 2,
    ),
  ];
}

Future<void> _pomper(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// Console admin de type bureau : viewport large, comme l'écran réel.
/// Au viewport par défaut 800×600, la ListView paresseuse ne construit pas
/// les cartes au-delà du premier écran (débordements et finds incertains
/// qui n'existent pas sur le poste réel).
Future<void> _pomperPieces(
  WidgetTester tester,
  AdminPartenairesService service,
) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1400, 1000);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(home: AdminPiecesScreen(service: service)),
  );
  await _pomper(tester);
}

void main() {
  group('RBAC négatif — file des pièces', () {
    testWidgets('sans documents.review, aucune action de revue n’est visible', (
      tester,
    ) async {
      final service = _FakePartenairesService(
        pieces: [_piece()],
        permissions: const ['documents.read'],
      );

      await _pomperPieces(tester, service);

      expect(find.text('Atelier Zinsou'), findsOneWidget);
      expect(find.widgetWithText(AppButton, 'Valider'), findsNothing);
      expect(find.widgetWithText(AppButton, 'Refuser'), findsNothing);
    });

    testWidgets('sans documents.read, la file reste inaccessible', (
      tester,
    ) async {
      final service = _FakePartenairesService(
        pieces: [_piece()],
        permissions: const ['documents.review'],
      );

      await _pomperPieces(tester, service);

      expect(
        find.text('Votre poste ne permet pas de lire les documents KYC.'),
        findsOneWidget,
      );
      expect(find.text('Atelier Zinsou'), findsNothing);
      expect(find.widgetWithText(AppButton, 'Valider'), findsNothing);
      expect(find.widgetWithText(AppButton, 'Refuser'), findsNothing);
      expect(service.appels, isNot(contains('admin_file_documents')));
    });

    testWidgets('contexte RBAC en erreur → refus par défaut', (tester) async {
      final service = _FakePartenairesService(
        pieces: [_piece()],
        erreurContexte: Exception('contexte indisponible'),
      );

      await _pomperPieces(tester, service);

      expect(
        find.textContaining('Impossible de vérifier les permissions KYC'),
        findsOneWidget,
      );
      expect(find.text('Atelier Zinsou'), findsNothing);
      expect(find.widgetWithText(AppButton, 'Valider'), findsNothing);
      expect(find.widgetWithText(AppButton, 'Refuser'), findsNothing);
      expect(service.appels, isNot(contains('admin_file_documents')));
    });

    testWidgets('contexte RBAC vide → refus par défaut', (tester) async {
      final service = _FakePartenairesService(
        pieces: [_piece()],
        contexteVide: true,
      );

      await _pomperPieces(tester, service);

      expect(
        find.text('Votre poste ne permet pas de lire les documents KYC.'),
        findsOneWidget,
      );
      expect(find.text('Atelier Zinsou'), findsNothing);
      expect(find.widgetWithText(AppButton, 'Valider'), findsNothing);
      expect(find.widgetWithText(AppButton, 'Refuser'), findsNothing);
      expect(service.appels, isNot(contains('admin_file_documents')));
    });
  });

  group('File des pièces (R5.1)', () {
    testWidgets(
      'affiche les pièces, le badge d\u2019ancienneté et jamais de chemin',
      (tester) async {
        final service = _FakePartenairesService(
          pieces: [
            _piece(id: 'doc-frais', jours: 2),
            _piece(id: 'doc-vieux', jours: 12),
          ],
          metiers: const [
            EntreeReferentiel(
              code: 'mecanicien_moto',
              libelle: 'Mécanicien moto',
            ),
          ],
        );

        await _pomperPieces(tester, service);

        expect(find.text('Atelier Zinsou'), findsNWidgets(2));
        // Badge d'ancienneté : ≥ 3 jours, avec suffixe « urgent » à ≥ 7 jours
        // (priorisation R7-D : niveau 3 et dossiers les plus anciens).
        expect(find.text("12 j d'attente — urgent"), findsOneWidget);
        expect(find.text("2 j d'attente"), findsNothing);
        // Aucune exception de rendu (aucun chemin exposé).
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'le filtre de statut relance la charge avec la valeur choisie',
      (tester) async {
        final service = _FakePartenairesService(
          pieces: [_piece()],
          metiers: const [
            EntreeReferentiel(
              code: 'mecanicien_moto',
              libelle: 'Mécanicien moto',
            ),
          ],
        );

        await _pomperPieces(tester, service);

        await tester.tap(find.text('Refusées'));
        await _pomper(tester);

        expect(service.appels['admin_file_documents']?['p_statut'], 'refuse');
      },
    );

    testWidgets(
      'refus sans motif IMPOSSIBLE : bouton désactivé tant que vide',
      (tester) async {
        final service = _FakePartenairesService(pieces: [_piece()]);

        await _pomperPieces(tester, service);

        // Ouvre le dialogue de refus (bouton « Refuser » de la carte).
        final boutonsRefuser = find.widgetWithText(AppButton, 'Refuser');
        await tester.tap(boutonsRefuser.last);
        await tester.pumpAndSettle();

        expect(
          find.text('Motif du refus (obligatoire, visible par le pro)'),
          findsOneWidget,
        );

        // Bouton « Refuser » du dialogue désactivé tant que le motif est vide.
        final boutonDialogue = find
            .widgetWithText(FilledButton, 'Refuser')
            .last;
        expect(tester.widget<FilledButton>(boutonDialogue).onPressed, isNull);

        // La saisie d'un motif active le bouton.
        await tester.enterText(find.byType(TextField).last, 'Photo illisible.');
        await tester.pumpAndSettle();
        expect(
          tester.widget<FilledButton>(boutonDialogue).onPressed,
          isNotNull,
        );

        await tester.tap(boutonDialogue);
        await tester.pumpAndSettle();
        expect(service.documentsRefuses, hasLength(1));
        expect(service.documentsRefuses.first.$2, 'Photo illisible.');
      },
    );
  });

  group('Propositions de référentiel (R5.3)', () {
    testWidgets(
      'accepter crée l\u2019entrée dans le référentiel (code affiché)',
      (tester) async {
        final service = _FakePartenairesService(propositions: [_prop()]);

        await tester.pumpWidget(
          MaterialApp(home: AdminPropositionsScreen(service: service)),
        );
        await _pomper(tester);

        expect(find.text('Soudeur aluminium'), findsOneWidget);
        expect(find.text('Métier'), findsOneWidget);

        await tester.tap(find.text('Accepter (créer)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Accepter et créer'));
        await tester.pumpAndSettle();

        expect(service.propositionsAcceptees, ['prop-1']);
        // Le code créé est annoncé à l'administrateur.
        expect(find.byType(SnackBar), findsOneWidget);
        expect(find.textContaining('metier:soudeur_aluminium'), findsOneWidget);
      },
    );

    testWidgets('refuser exige un motif obligatoire', (tester) async {
      final service = _FakePartenairesService(propositions: [_prop()]);

      await tester.pumpWidget(
        MaterialApp(home: AdminPropositionsScreen(service: service)),
      );
      await _pomper(tester);

      await tester.tap(find.text('Refuser'));
      await tester.pumpAndSettle();

      final boutonRefuser = find.widgetWithText(FilledButton, 'Refuser').last;
      expect(
        tester.widget<FilledButton>(boutonRefuser).onPressed,
        isNull,
        reason: 'Sans motif, le refus doit être impossible.',
      );

      await tester.enterText(find.byType(TextField).last, 'Doublon existant.');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(boutonRefuser).onPressed, isNotNull);

      await tester.tap(boutonRefuser);
      await tester.pumpAndSettle();
      expect(service.propositionsRefusees, hasLength(1));
      expect(service.propositionsRefusees.first.$2, 'Doublon existant.');
    });

    testWidgets('fusionner avec un alias : choix de la cible existante', (
      tester,
    ) async {
      final service = _FakePartenairesService(
        propositions: [_prop()],
        ciblesFusion: {
          'metier': const [
            EntreeReferentiel(code: 'soudeur', libelle: 'Soudeur'),
            EntreeReferentiel(code: 'carrossier', libelle: 'Carrossier'),
          ],
        },
      );

      await tester.pumpWidget(
        MaterialApp(home: AdminPropositionsScreen(service: service)),
      );
      await _pomper(tester);

      await tester.tap(find.text('Fusionner avec un alias'));
      await tester.pumpAndSettle();

      expect(find.text('Entrée existante'), findsOneWidget);

      // Choisir « Soudeur (soudeur) » dans le dropdown.
      await tester.tap(find.byType(DropdownButtonFormField<EntreeReferentiel>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Soudeur (soudeur)').last);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Fusionner'));
      await tester.pumpAndSettle();

      expect(service.propositionsFusionnees, hasLength(1));
      expect(service.propositionsFusionnees.first.$2, 'soudeur');
      expect(find.textContaining('metier:soudeur'), findsOneWidget);
    });
  });

  group('Non-admin refusé (R5.5)', () {
    testWidgets(
      'le message serveur est traduit clairement pour l\u2019admin UI',
      (tester) async {
        final service = _FakePartenairesService(
          pieces: [_piece()],
          erreursRpc: {
            'admin_file_documents': const PostgrestException(
              message: 'Réservé aux administrateurs',
              code: '42501',
            ),
          },
        );

        await _pomperPieces(tester, service);

        expect(
          find.text('Action réservée aux administrateurs.'),
          findsOneWidget,
        );
      },
    );

    test('le mapping ne révèle jamais le message SQL brut', () async {
      final service = _FakePartenairesService(
        erreursRpc: {
          'admin_file_documents': const PostgrestException(
            message: 'Réservé aux administrateurs',
            code: '42501',
          ),
        },
      );
      // Le mapping réel (base AdminPartenairesService._run) transforme
      // l'exception Postgres en message UI français.
      await expectLater(
        service.chargerFile(),
        throwsA(
          isA<AdminPartenairesException>().having(
            (e) => e.message,
            'message',
            'Action réservée aux administrateurs.',
          ),
        ),
      );
    });
  });
}
