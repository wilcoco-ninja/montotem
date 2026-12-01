import 'dart:developer' as developer;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Données du poste « Responsable Partenaires » (phase R5, flavor admin).
///
/// Toute action passe par des RPC security definer auditées
/// (admin_audit_log) : la migration 20261108000008_admin_partenaires.sql.
/// L'ouverture d'une pièce passe TOUJOURS par `admin_ouvrir_document` (R2),
/// qui audite et renvoie le chemin court ; l'URL signée est créée ici pour
/// 5 à 15 minutes MAXIMUM (convention F-29 — jamais plus).
/// Aucune donnée de pièce (chemin, contenu) n'est stockée ni journalisée
/// côté client.
class AdminPartenairesException implements Exception {
  const AdminPartenairesException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Échec réseau / session : distinct d'un refus métier.
class AdminPartenairesReseauException extends AdminPartenairesException {
  const AdminPartenairesReseauException()
      : super('Connexion impossible. Vérifiez votre réseau et réessayez.');
}

/// Une pièce du referencement pro en attente de vérification.
@immutable
class PieceAVerifier {
  const PieceAVerifier({
    required this.id,
    required this.providerId,
    required this.nom,
    required this.telephone,
    required this.metiers,
    required this.typeCode,
    required this.typeLibelle,
    required this.statut,
    required this.mime,
    required this.taille,
    required this.soumisLe,
    required this.joursAttente,
    this.expireLe,
  });

  final String id;
  final String providerId;
  final String nom;
  final String? telephone;
  final List<String> metiers;
  final String typeCode;
  final String typeLibelle;
  final String statut;
  final String mime;
  final int taille;
  final DateTime soumisLe;
  final int joursAttente;
  final DateTime? expireLe;

  factory PieceAVerifier.fromJson(Map<String, dynamic> j) =>
      PieceAVerifier(
        id: '${j['id'] ?? ''}',
        providerId: '${j['provider_id'] ?? ''}',
        nom: '${j['nom'] ?? 'Prestataire'}',
        telephone: j['telephone'] as String?,
        metiers: (j['metiers'] as List?)?.map((m) => '$m').toList() ??
            const [],
        typeCode: '${j['type_code'] ?? ''}',
        typeLibelle: '${j['type_libelle'] ?? j['type_code'] ?? ''}',
        statut: '${j['statut'] ?? ''}',
        mime: '${j['mime'] ?? ''}',
        taille: (j['taille'] as num?)?.toInt() ?? 0,
        soumisLe:
            DateTime.tryParse('${j['soumis_le'] ?? ''}') ?? DateTime.now(),
        joursAttente: (j['jours_attente'] as num?)?.toInt() ?? 0,
        expireLe: j['expire_le'] == null
            ? null
            : DateTime.tryParse('${j['expire_le']}'),
      );

  String get statutLibelle => switch (statut) {
    'soumis' => 'Soumis',
    'en_verification' => 'En vérification',
    'valide' => 'Vérifié',
    'refuse' => 'Refusé',
    'expire' => 'Expiré',
    _ => statut,
  };

  bool get estImage => mime.startsWith('image/');
  bool get estPdf => mime == 'application/pdf';
}

/// Proposition d'ajout au référentiel (un pro propose, l'admin tranche).
@immutable
class PropositionReferentiel {
  const PropositionReferentiel({
    required this.id,
    required this.type,
    required this.libelle,
    required this.description,
    required this.statut,
    required this.creeLe,
    this.fusionDans,
  });

  final String id;
  final String type; // metier | competence | diplome | vehicule
  final String libelle;
  final String description;
  final String statut; // en_attente | acceptee | refusee | fusionnee
  final DateTime creeLe;
  final String? fusionDans;

  factory PropositionReferentiel.fromJson(Map<String, dynamic> j) =>
      PropositionReferentiel(
        id: '${j['id'] ?? ''}',
        type: '${j['type'] ?? ''}',
        libelle: '${j['libelle'] ?? ''}',
        description: '${j['description'] ?? ''}',
        statut: '${j['statut'] ?? ''}',
        creeLe:
            DateTime.tryParse('${j['created_at'] ?? ''}') ?? DateTime.now(),
        fusionDans: j['fusion_dans'] as String?,
      );

  String get typeLibelle => switch (type) {
    'metier' => 'Métier',
    'competence' => 'Compétence',
    'diplome' => 'Diplôme / justificatif',
    'vehicule' => 'Type de véhicule',
    'outil' => 'Outil',
    _ => type,
  };

  String get statutLibelle => switch (statut) {
    'en_attente' => 'En attente',
    'acceptee' => 'Acceptée',
    'refusee' => 'Refusée',
    'fusionnee' => 'Fusionnée',
    _ => statut,
  };
}

/// Compétence déclarée d'un prestataire (vue admin — jamais de document).
@immutable
class CompetenceProAdmin {
  const CompetenceProAdmin({
    required this.competenceCode,
    required this.libelle,
    required this.niveauDeclare,
    this.niveauValide,
    this.source,
  });

  final String competenceCode;
  final String libelle;
  final int niveauDeclare;
  final int? niveauValide;
  final String? source;

  String get sourceLibelle => switch (source) {
    'diplome' => 'Diplôme',
    'attestation' => 'Attestation',
    'test' => 'Test pratique',
    'references' => 'Références',
    'mission' => 'Missions',
    _ => 'Déclaration',
  };

  bool get estVerifiee => (niveauValide ?? 0) >= 1;
}

/// Entrée de référentiel (pour les filtres et le choix de fusion).
@immutable
class EntreeReferentiel {
  const EntreeReferentiel({required this.code, required this.libelle});

  final String code;
  final String libelle;
}

/// Durées autorisées pour une URL signée (convention F-29 : 5 à 15 minutes).
const int dureeUrlMinSecondes = 300;
const int dureeUrlMaxSecondes = 900;

class AdminPartenairesService {
  /// Injection pour les tests — production : client Supabase courant.
  AdminPartenairesService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _sb => _client ?? Supabase.instance.client;

  /// Appel RPC centralisé, surveillable pour les tests.
  @visibleForTesting
  Future<dynamic> appelerRpc(String fonction, Map<String, dynamic> params) =>
      _sb.rpc(fonction, params: params);

  Future<T> _run<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (e) {
      throw AdminPartenairesException(_message(e.message));
    } on AdminPartenairesException {
      rethrow;
    } catch (e) {
      developer.log('Erreur admin partenaires', error: e, name: 'AdminPart');
      throw const AdminPartenairesReseauException();
    }
  }

  String _message(String m) {
    if (m.contains('Réservé aux administrateurs')) {
      return 'Action réservée aux administrateurs.';
    }
    if (m.contains('Non connecté')) {
      return 'Session expirée. Reconnectez-vous.';
    }
    if (m.contains('Un motif est requis')) {
      return 'Un motif est requis pour ce refus.';
    }
    if (m.contains('Proposition inconnue')) {
      return 'Proposition introuvable ou déjà traitée.';
    }
    if (m.contains('existe déjà')) {
      return m; // invite déjà formulée côté serveur (utiliser la fusion).
    }
    if (m.contains('désactivée')) {
      return 'La fonctionnalité documents pro est actuellement désactivée.';
    }
    return 'Opération impossible. Réessayez.';
  }

  // ---------------------------------------------------------------------------
  // 1. File des pièces à vérifier
  // ---------------------------------------------------------------------------
  Future<List<PieceAVerifier>> chargerFile({
    String statut = 'a_verifier',
    String? metier,
    String? type,
    int? ancienneteMinJours,
  }) =>
      _run(() async {
        final data = await appelerRpc('admin_file_documents', {
          'p_statut': statut,
          'p_metier': metier,
          'p_type': type,
          'p_anciennete_min_jours': ancienneteMinJours,
        });
        if (data is! List) return const [];
        return data
            .whereType<Map<String, dynamic>>()
            .map((e) => PieceAVerifier.fromJson(Map<String, dynamic>.from(e)))
            .where((p) => p.id.isNotEmpty)
            .toList();
      });

  // ---------------------------------------------------------------------------
  // 2. Ouverture d'une pièce — CHAQUE ouverture est auditée côté serveur
  //    (admin_ouvrir_document), l'URL signée vit 5 à 15 minutes maximum.
  // ---------------------------------------------------------------------------
  Future<String> urlOuvrirDocument(
    String documentId, {
    int dureeSecondes = dureeUrlMaxSecondes,
  }) =>
      _run(() async {
        final chemin = await appelerRpc('admin_ouvrir_document', {
          'p_document_id': documentId,
        });
        if (chemin is! String || chemin.isEmpty) {
          throw const AdminPartenairesException('Document introuvable.');
        }
        // Verrou F-29 : jamais plus de 15 minutes, jamais moins de 5.
        final duree = dureeSecondes.clamp(
          dureeUrlMinSecondes,
          dureeUrlMaxSecondes,
        );
        return _sb.storage.from('pro-documents').createSignedUrl(
              chemin,
              duree,
            );
      });

  // ---------------------------------------------------------------------------
  // 3. Actions sur les pièces et compétences
  // ---------------------------------------------------------------------------
  Future<void> validerDocument(
    String documentId, {
    DateTime? expireLe,
  }) =>
      _run(
        () => appelerRpc('admin_valider_document', {
          'p_document_id': documentId,
          'p_statut': 'valide',
          'p_motif_refus': null,
          'p_expire_le': expireLe?.toIso8601String(),
        }),
      );

  Future<void> refuserDocument(String documentId, String motif) => _run(
        () => appelerRpc('admin_valider_document', {
          'p_document_id': documentId,
          'p_statut': 'refuse',
          'p_motif_refus': motif,
          'p_expire_le': null,
        }),
      );

  /// Fixe le niveau vérifié d'une compétence (1, 2 ou 3).
  Future<void> validerCompetence(
    String providerId,
    String competenceCode,
    int niveau,
  ) =>
      _run(
        () => appelerRpc('admin_valider_competence', {
          'p_provider_id': providerId,
          'p_competence_code': competenceCode,
          'p_niveau_valide': niveau,
        }),
      );

  /// Compétences déclarées d'un prestataire (lecture admin RLS) — pour
  /// « fixer le niveau » (1, 2, 3) sans jamais voir de document.
  Future<List<CompetenceProAdmin>> chargerCompetencesPro(
    String providerId,
  ) =>
      _run(() async {
        final rows = await _sb
            .from('pro_competence')
            .select(
              'competence_code, niveau_declare, niveau_valide, source, '
              'sos_competences!pro_competence_competence_code_fkey(libelle)',
            )
            .eq('provider_id', providerId)
            .order('competence_code');
        return rows
            .whereType<Map<String, dynamic>>()
            .map((e) {
              final comp = e['sos_competences'];
              final libelle = comp is Map
                  ? '${(comp as Map)['libelle'] ?? ''}'
                  : '';
              return CompetenceProAdmin(
                competenceCode: '${e['competence_code'] ?? ''}',
                libelle: libelle.isNotEmpty
                    ? libelle
                    : '${e['competence_code'] ?? ''}',
                niveauDeclare: (e['niveau_declare'] as num?)?.toInt() ?? 0,
                niveauValide: (e['niveau_valide'] as num?)?.toInt(),
                source: e['source'] as String?,
              );
            })
            .where((c) => c.competenceCode.isNotEmpty)
            .toList();
      });

  /// Valide ou refuse le métier DÉCLARÉ d'un prestataire.
  Future<void> validerMetier(
    String providerId,
    String metierCode, {
    required bool valide,
    String? motif,
  }) =>
      _run(
        () => appelerRpc('admin_valider_metier', {
          'p_provider_id': providerId,
          'p_metier_code': metierCode,
          'p_statut': valide ? 'valide' : 'refuse',
          'p_motif': motif,
        }),
      );

  /// Enregistre un test pratique (grille, note 0-100, durée).
  Future<String> enregistrerTestPratique(
    String providerId,
    String metierCode, {
    Map<String, dynamic>? grille,
    int? note,
    int? dureeSecondes,
  }) =>
      _run(() async {
        final id = await appelerRpc('admin_enregistrer_test_pratique', {
          'p_provider_id': providerId,
          'p_metier_code': metierCode,
          'p_grille': grille,
          'p_note': note,
          'p_duree_secondes': dureeSecondes,
        });
        return '$id';
      });

  // ---------------------------------------------------------------------------
  // 4. Propositions de référentiel
  // ---------------------------------------------------------------------------
  Future<List<PropositionReferentiel>> chargerPropositions({
    bool enAttenteSeulement = true,
  }) =>
      _run(() async {
        var query = _sb
            .from('proposition_referentiel')
            .select('id, type, libelle, description, statut, created_at, '
                'fusion_dans')
            .order('created_at', ascending: true);
        if (enAttenteSeulement) {
          query = query.eq('statut', 'en_attente');
        }
        final rows = await query;
        return rows
            .whereType<Map<String, dynamic>>()
            .map((e) =>
                PropositionReferentiel.fromJson(Map<String, dynamic>.from(e)))
            .where((p) => p.id.isNotEmpty)
            .toList();
      });

  /// Accepte : crée l'entrée dans le référentiel (RPC audité, atomique).
  /// Renvoie `<type>:<code>` de l'entrée créée.
  Future<String> accepterProposition(String propositionId) => _run(() async {
        final cree = await appelerRpc('admin_accepter_proposition', {
          'p_proposition_id': propositionId,
        });
        return '$cree';
      });

  Future<void> refuserProposition(String propositionId, String motif) => _run(
        () => appelerRpc('admin_traiter_proposition', {
          'p_proposition_id': propositionId,
          'p_acceptee': false,
          'p_motif': motif,
        }),
      );

  /// Fusionne la proposition avec une entrée EXISTANTE du référentiel
  /// (le libellé proposé devient un alias, tracé + audité).
  Future<String> fusionnerProposition(
    String propositionId,
    String cibleCode,
  ) =>
      _run(() async {
        final cible = await appelerRpc('admin_fusionner_proposition', {
          'p_proposition_id': propositionId,
          'p_cible_code': cibleCode,
        });
        return '$cible';
      });

  // ---------------------------------------------------------------------------
  // 5. Référentiels pour les filtres et le choix de fusion
  // ---------------------------------------------------------------------------
  Future<List<EntreeReferentiel>> chargerMetiers() => _run(() async {
        final rows = await _sb
            .from('metier')
            .select('code, libelle')
            .order('libelle');
        return rows
            .whereType<Map<String, dynamic>>()
            .map((e) => EntreeReferentiel(
                  code: '${e['code'] ?? ''}',
                  libelle: '${e['libelle'] ?? e['code'] ?? ''}',
                ))
            .where((m) => m.code.isNotEmpty)
            .toList();
      });

  Future<List<EntreeReferentiel>> chargerTypesJustificatifs() =>
      _run(() async {
        final rows = await _sb
            .from('justificatif_type')
            .select('code, libelle')
            .order('libelle');
        return rows
            .whereType<Map<String, dynamic>>()
            .map((e) => EntreeReferentiel(
                  code: '${e['code'] ?? ''}',
                  libelle: '${e['libelle'] ?? e['code'] ?? ''}',
                ))
            .where((t) => t.code.isNotEmpty)
            .toList();
      });

  /// Cibles possibles pour une fusion, selon le type de proposition.
  Future<List<EntreeReferentiel>> chargerCiblesFusion(String type) =>
      switch (type) {
        'metier' => chargerMetiers(),
        'diplome' => chargerTypesJustificatifs(),
        'competence' => _run(() async {
          final rows = await _sb
              .from('sos_competences')
              .select('code, libelle')
              .order('libelle');
          return rows
              .whereType<Map<String, dynamic>>()
              .map((e) => EntreeReferentiel(
                    code: '${e['code'] ?? ''}',
                    libelle: '${e['libelle'] ?? e['code'] ?? ''}',
                  ))
              .toList();
        }),
        'vehicule' => _run(() async {
          final rows = await _sb
              .from('vehicule_type')
              .select('code, libelle')
              .order('libelle');
          return rows
              .whereType<Map<String, dynamic>>()
              .map((e) => EntreeReferentiel(
                    code: '${e['code'] ?? ''}',
                    libelle: '${e['libelle'] ?? e['code'] ?? ''}',
                  ))
              .toList();
        }),
        'outil' => _run(() async {
          final rows = await _sb
              .from('outil_type')
              .select('code, libelle')
              .order('libelle');
          return rows
              .whereType<Map<String, dynamic>>()
              .map((e) => EntreeReferentiel(
                    code: '${e['code'] ?? ''}',
                    libelle: '${e['libelle'] ?? e['code'] ?? ''}',
                  ))
              .toList();
        }),
        _ => Future.value(const []),
      };
}
