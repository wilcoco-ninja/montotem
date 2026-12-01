import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/features/sos/data/sos_service.dart';
import 'package:montotem/features/sos/domain/sos_constants.dart';
import 'package:montotem/features/sos/presentation/sos_badge.dart';

const _vehicule = SosVehicule(
  code: 'ZEM_MOTO',
  libelle: 'Moto classique',
  detail: 'Motos et cyclomoteurs',
  groupe: SosGroupe.deuxRoues,
  thermique: true,
  icone: Icons.two_wheeler_rounded,
);

const _panne = SosPanne(
  code: 'BATTERIE_MORTE',
  libelle: 'Batterie morte',
  description: 'La moto ne démarre plus',
  mainOeuvreFcfa: 2000,
  pieceObligatoire: false,
  icone: Icons.battery_alert_rounded,
);

Map<String, dynamic> _jsonPrestataire({
  String id = 'p-1',
  String? compatibilite,
  int? nbOk,
  List<String>? qualifications,
}) => {
  'id': id,
  'nom': 'Atelier Test',
  'business_name': 'Atelier Test',
  'metier': 'Mécanicien',
  'telephone': '+22990000001',
  'note_moyenne': 4.5,
  'distance_km': 2.0,
  'rayon_max_km': 15,
  'sos_services': ['BATTERIE'],
  'habilitations': <String>[],
  'competences': ['BATTERIE_MOTO'],
  if (compatibilite != null) 'compatibilite': compatibilite,
  if (nbOk != null) 'nb_interventions_reussies': nbOk,
  if (qualifications != null) 'qualifications': qualifications,
  'devis': {
    'main_oeuvre_fcfa': 2000,
    'piece_code': null,
    'piece_libelle': null,
    'piece_prix_fcfa': 0,
    'piece_stock': 0,
    'deplacement_fcfa': 500,
    'total_fcfa': 2500,
    'tarif_km_garanti': 150,
  },
};

/// Faux service : réponses par RPC, aucun appel réseau.
class _FakeSosService extends SosService {
  _FakeSosService({
    this.reponses = const {},
    this.badgesFlag = false,
    this.mode = 'shadow',
  });

  final Map<String, dynamic> reponses;
  bool badgesFlag;
  String mode;
  final appels = <String, Map<String, dynamic>>{};

  @override
  Future<bool> badgesActives() async => badgesFlag;

  @override
  Future<String> modeMatchV2({String pays = 'BJ'}) async => mode;

  @override
  Future<dynamic> appelerRpc(String fonction, Map<String, dynamic> params) {
    appels[fonction] = params;
    if (fonction == 'sos_match_providers_v2' &&
        !reponses.containsKey(fonction)) {
      // La v2 n'est pas encore appliquée sur le projet distant.
      throw PostgrestException(
        message:
            'Could not find the function sos_match_providers_v2 (PGRST202)',
        code: '404',
      );
    }
    return Future.value(reponses[fonction]);
  }
}

void main() {
  group('Libellés de compatibilité (R4 point 1)', () {
    test('vérifié → badge vert avec libellé exact', () {
      expect(
        sosCompatibiliteLibelle('verifie'),
        'Qualifié pour votre panne (vérifié)',
      );
    });

    test('déclaré → badge distinct, jamais présenté comme vérifié', () {
      expect(
        sosCompatibiliteLibelle('declare'),
        'Compétence déclarée, non vérifiée',
      );
    });

    test('non compatible ou absent → badge masqué', () {
      expect(sosCompatibiliteLibelle('non_compatible'), isNull);
      expect(sosCompatibiliteLibelle(null), isNull);
      expect(sosCompatibiliteLibelle('nimporte-quoi'), isNull);
    });
  });

  group('Qualifications dérivées — jamais de pièce ni de document', () {
    test('codes connus → libellés français', () {
      expect(sosQualificationLibelle('diplome_verifie'), 'Diplôme vérifié');
      expect(
        sosQualificationLibelle('maitre_artisan'),
        'Attestation de maître artisan',
      );
      expect(
        sosQualificationLibelle('habilitation_validee'),
        'Habilitation validée',
      );
    });

    test('code inconnu → jamais affiché brut', () {
      expect(sosQualificationLibelle('piece:PLAQUETTE_AV'), isNull);
      expect(
        sosQualificationLibelle('fichier:/pro-documents/uid/doc.pdf'),
        isNull,
      );
      expect(sosQualificationLibelle(''), isNull);
    });

    test('le modèle de badges ne porte aucun champ pièce ni fichier', () {
      final b = SosBadgesPanne.fromJson({
        'provider_id': 'p-1',
        'compatibilite': 'verifie',
        'nb_interventions_reussies': 12,
        'niveau_securite_requis': 2,
        'qualifications': ['diplome_verifie'],
        // Clés parasites (fuite hypothétique) ignorées à la lecture.
        'piece_code': 'PLAQUETTE_AV',
        'fichier_path': 'pro-documents/uid/doc.pdf',
      });
      expect(b.providerId, 'p-1');
      expect(b.compatibilite, 'verifie');
      expect(b.nbInterventionsReussies, 12);
      expect(b.niveauSecuriteRequis, 2);
      expect(b.qualifications, ['diplome_verifie']);
      // Aucune propriété du modèle n'expose pièce ou chemin.
      expect(b.champsExposes, everyElement(isNot(contains('piece'))));
      expect(b.champsExposes, everyElement(isNot(contains('fichier'))));
    });
  });

  group('Flag désactivé = comportement actuel (R4 point 6)', () {
    test('v1 appelée, aucun badge, aucune RPC badges', () async {
      final service = _FakeSosService(
        reponses: {
          'sos_match_providers': [_jsonPrestataire()],
        },
      );
      expect(await service.badgesActives(), isFalse);

      final liste = await service.rechercherPrestataires(
        vehicule: _vehicule,
        panne: _panne,
        latitude: 6.37,
        longitude: 2.39,
      );
      expect(service.appels.keys, ['sos_match_providers']);
      expect(service.appels['sos_match_providers']!['p_vehicule'], 'ZEM_MOTO');
      expect(liste, hasLength(1));
      expect(liste.first.compatibilite, isNull);
      expect(liste.first.estVerifie, isFalse);
      expect(liste.first.estDeclare, isFalse);
      expect(liste.first.qualifications, isEmpty);
      expect(liste.first.nbInterventionsReussies, isNull);
    });
  });

  group('Flag activé — dispatch v1/v2 et badges', () {
    test('mode shadow : v1 affichée + badges fusionnés par id', () async {
      final service = _FakeSosService(
        badgesFlag: true,
        mode: 'shadow',
        reponses: {
          'sos_match_providers': [
            _jsonPrestataire(id: 'p-1'),
            _jsonPrestataire(id: 'p-2'),
          ],
          'sos_badges_panne': [
            {
              'provider_id': 'p-1',
              'compatibilite': 'verifie',
              'nb_interventions_reussies': 12,
              'niveau_securite_requis': 1,
              'qualifications': ['diplome_verifie', 'habilitation_validee'],
            },
            {
              'provider_id': 'p-2',
              'compatibilite': 'declare',
              'nb_interventions_reussies': 3,
              'niveau_securite_requis': 1,
              'qualifications': <String>[],
            },
          ],
        },
      );

      final liste = await service.rechercherPrestataires(
        vehicule: _vehicule,
        panne: _panne,
        latitude: 6.37,
        longitude: 2.39,
        badgesActives: true,
      );
      expect(service.appels.keys, contains('sos_match_providers'));
      expect(service.appels.keys, isNot(contains('sos_match_providers_v2')));
      expect(liste[0].estVerifie, isTrue);
      expect(liste[0].nbInterventionsReussies, 12);
      expect(liste[0].qualifications, [
        'diplome_verifie',
        'habilitation_validee',
      ]);
      expect(liste[1].estDeclare, isTrue);
      expect(liste[1].nbInterventionsReussies, 3);
    });

    test('mode actif : v2 appelée avec p_verifies_seuls et p_pays', () async {
      final service = _FakeSosService(
        badgesFlag: true,
        mode: 'actif',
        reponses: {
          'sos_match_providers_v2': [
            _jsonPrestataire(
              id: 'p-1',
              compatibilite: 'verifie',
              nbOk: 20,
              qualifications: ['maitre_artisan'],
            ),
            _jsonPrestataire(id: 'p-2', compatibilite: 'declare', nbOk: 1),
          ],
        },
      );

      final liste = await service.rechercherPrestataires(
        vehicule: _vehicule,
        panne: _panne,
        latitude: 6.37,
        longitude: 2.39,
        badgesActives: true,
      );
      expect(service.appels.keys, ['sos_match_providers_v2']);
      expect(
        service.appels['sos_match_providers_v2']!['p_verifies_seuls'],
        isFalse,
      );
      expect(service.appels['sos_match_providers_v2']!['p_pays'], 'BJ');
      expect(liste[0].estVerifie, isTrue);
      expect(liste[1].estDeclare, isTrue);
    });

    test('filtre « vérifiés seuls » transmis à la v2', () async {
      final service = _FakeSosService(
        badgesFlag: true,
        mode: 'actif',
        reponses: {
          'sos_match_providers_v2': [
            _jsonPrestataire(id: 'p-1', compatibilite: 'verifie'),
          ],
        },
      );

      final liste = await service.rechercherPrestataires(
        vehicule: _vehicule,
        panne: _panne,
        latitude: 6.37,
        longitude: 2.39,
        badgesActives: true,
        verifiesSeuls: true,
      );
      expect(
        service.appels['sos_match_providers_v2']!['p_verifies_seuls'],
        isTrue,
      );
      expect(liste, hasLength(1));
      expect(liste.first.estVerifie, isTrue);
    });

    test('mode shadow + filtre : les déclarés sont retirés', () async {
      final service = _FakeSosService(
        badgesFlag: true,
        mode: 'shadow',
        reponses: {
          'sos_match_providers': [
            _jsonPrestataire(id: 'p-1'),
            _jsonPrestataire(id: 'p-2'),
          ],
          'sos_badges_panne': [
            {'provider_id': 'p-1', 'compatibilite': 'verifie'},
            {'provider_id': 'p-2', 'compatibilite': 'declare'},
          ],
        },
      );

      final liste = await service.rechercherPrestataires(
        vehicule: _vehicule,
        panne: _panne,
        latitude: 6.37,
        longitude: 2.39,
        badgesActives: true,
        verifiesSeuls: true,
      );
      expect(liste.map((p) => p.id), ['p-1']);
      expect(liste.first.estVerifie, isTrue);
    });

    test('v2 absente (migration non appliquée) → repli v1 + badges', () async {
      final service = _FakeSosService(
        badgesFlag: true,
        mode: 'actif',
        reponses: {
          'sos_match_providers': [_jsonPrestataire(id: 'p-1')],
          'sos_badges_panne': [
            {'provider_id': 'p-1', 'compatibilite': 'verifie'},
          ],
        },
      );

      final liste = await service.rechercherPrestataires(
        vehicule: _vehicule,
        panne: _panne,
        latitude: 6.37,
        longitude: 2.39,
        badgesActives: true,
      );
      expect(service.appels.keys, [
        'sos_match_providers_v2',
        'sos_match_providers',
        'sos_badges_panne',
      ]);
      expect(liste, hasLength(1));
      expect(liste.first.estVerifie, isTrue);
    });
  });

  group('Widgets de badges', () {
    Widget harnais(Widget child) => MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: child),
    );

    testWidgets('badge vérifié affiché', (tester) async {
      await tester.pumpWidget(
        harnais(const SosBadgeCompatibilite(compatibilite: 'verifie')),
      );
      expect(find.text('Qualifié pour votre panne (vérifié)'), findsOneWidget);
    });

    testWidgets('badge déclaré : libellé distinct du vérifié', (tester) async {
      await tester.pumpWidget(
        harnais(const SosBadgeCompatibilite(compatibilite: 'declare')),
      );
      expect(find.text('Compétence déclarée, non vérifiée'), findsOneWidget);
      expect(find.text('Qualifié pour votre panne (vérifié)'), findsNothing);
    });

    testWidgets('non compatible / absent → aucun badge rendu', (tester) async {
      await tester.pumpWidget(
        harnais(
          const Column(
            children: [
              SosBadgeCompatibilite(compatibilite: 'non_compatible'),
              SosBadgeCompatibilite(compatibilite: null),
            ],
          ),
        ),
      );
      expect(find.byType(SosBadge), findsNothing);
      expect(find.textContaining('Qualifié'), findsNothing);
      expect(find.textContaining('déclarée'), findsNothing);
    });

    testWidgets('rangée complète : qualifications + interventions', (
      tester,
    ) async {
      await tester.pumpWidget(
        harnais(
          const SosBadgesPrestataire(
            compatibilite: 'verifie',
            qualifications: ['diplome_verifie', 'maitre_artisan', 'inconnu'],
            nbInterventionsReussies: 12,
          ),
        ),
      );
      expect(find.text('Qualifié pour votre panne (vérifié)'), findsOneWidget);
      expect(find.text('Diplôme vérifié'), findsOneWidget);
      expect(find.text('Attestation de maître artisan'), findsOneWidget);
      expect(find.text('inconnu'), findsNothing);
      expect(find.text('12 intervention(s) réussie(s)'), findsOneWidget);
    });

    testWidgets('0 intervention réussie → ligne masquée', (tester) async {
      await tester.pumpWidget(
        harnais(
          const SosBadgesPrestataire(
            compatibilite: 'declare',
            qualifications: [],
            nbInterventionsReussies: 0,
          ),
        ),
      );
      expect(find.text('Compétence déclarée, non vérifiée'), findsOneWidget);
      expect(find.textContaining('intervention'), findsNothing);
    });
  });
}
