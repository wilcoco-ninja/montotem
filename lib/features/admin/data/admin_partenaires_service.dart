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
    this.niveauMax,
    this.complet = false,
    this.prisePar,
    this.priseParNom,
    this.priseExpireLe,
    this.alerte,
    this.doublon = false,
    this.scanStatut,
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

  // R7-D/E : priorisation, prise exclusive, alertes, doublon, antivirus.
  final int? niveauMax;
  final bool complet;
  final String? prisePar;
  final String? priseParNom;
  final DateTime? priseExpireLe;

  /// 'j3' | 'j7' | null (alertes de délai, clés app_config).
  final String? alerte;
  final bool doublon;

  /// 'scan_non_requis' | 'scan_en_attente' | 'scan_ok' | 'scan_refuse'.
  final String? scanStatut;

  static String? _s(dynamic v) => v == null ? null : '$v';

  static DateTime? _d(dynamic v) =>
      v == null ? null : DateTime.tryParse('$v');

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
        niveauMax: (j['niveau_max'] as num?)?.toInt(),
        complet: j['complet'] == true,
        prisePar: _s(j['prise_par']),
        priseParNom: _s(j['prise_par_nom']),
        priseExpireLe: _d(j['prise_expire_le']),
        alerte: _s(j['alerte']),
        doublon: j['doublon'] == true,
        scanStatut: _s(j['scan_statut']),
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

/// Un lieu de travail de la file admin (R6 G) — mêmes filtres et même
/// audit que la file des pièces.
class LieuAVerifier {
  const LieuAVerifier({
    required this.id,
    required this.providerId,
    required this.nom,
    required this.type,
    required this.libelle,
    required this.statut,
    this.adresseTexte,
    this.repereLocal,
    this.latitude,
    this.longitude,
    this.rayonKm,
    this.verifieLe,
    this.joursAttente,
  });

  factory LieuAVerifier.fromJson(Map<String, dynamic> j) => LieuAVerifier(
    id: '${j['id'] ?? ''}',
    providerId: '${j['provider_id'] ?? ''}',
    nom: (j['nom'] as String?) ?? '?',
    type: (j['type'] as String?) ?? 'fixe',
    libelle: (j['libelle'] as String?) ?? '',
    statut: (j['statut'] as String?) ?? 'declare',
    adresseTexte: j['adresse_texte'] as String?,
    repereLocal: j['repere_local'] as String?,
    latitude: (j['latitude'] as num?)?.toDouble(),
    longitude: (j['longitude'] as num?)?.toDouble(),
    rayonKm: (j['rayon_deplacement_km'] as num?)?.toInt(),
    verifieLe: j['verifie_le'] == null
        ? null
        : DateTime.tryParse('${j['verifie_le']}'),
    joursAttente: (j['jours_attente'] as num?)?.toInt(),
  );

  final String id;
  final String providerId;
  final String nom;

  /// 'fixe' | 'mobile'
  final String type;
  final String libelle;
  final String statut;
  final String? adresseTexte;
  final String? repereLocal;
  final double? latitude;
  final double? longitude;
  final int? rayonKm;
  final DateTime? verifieLe;
  final int? joursAttente;

  bool get estMobile => type == 'mobile';

  String get libelleType => estMobile ? 'Mobile' : 'Lieu fixe';

  String get libelleStatut => switch (statut) {
    'verifie' => 'Vérifié',
    'refuse' => 'Refusé',
    _ => 'Déclaré',
  };
}

/// Consultation LECTURE SEULE du stock d'un pro (R6 G —
/// admin_lire_stock_pro, chaque ouverture auditée côté serveur).
class StockProAdmin {
  const StockProAdmin({
    required this.providerId,
    required this.existe,
    required this.etagere,
    required this.mouvements,
    required this.factureLignes,
  });

  factory StockProAdmin.fromJson(Map<String, dynamic> j) {
    final etagere = (j['etagere'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const <Map<String, dynamic>>[];
    final mouvements = (j['mouvements'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const <Map<String, dynamic>>[];
    final lignes = (j['facture_lignes'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const <Map<String, dynamic>>[];
    return StockProAdmin(
      providerId: (j['provider_id'] as String?) ?? '',
      existe: j['existe'] == true,
      etagere: etagere,
      mouvements: mouvements,
      factureLignes: lignes,
    );
  }

  final String providerId;
  final bool existe;
  final List<Map<String, dynamic>> etagere;
  final List<Map<String, dynamic>> mouvements;
  final List<Map<String, dynamic>> factureLignes;
}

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
  // 1bis. Prise EXCLUSIVE (R7-D) : bail lu côté serveur (app_config,
  // défaut 15 min, renouvelable, libéré à l'expiration). Deux
  // administrateurs ne peuvent pas traiter le même document.
  // ---------------------------------------------------------------------------
  String? get currentUserId => _sb.auth.currentUser?.id;

  /// Prend (ou renouvelle) le bail sur un document. Lève
  /// [AdminPartenairesException] si un autre vérificateur le détient.
  Future<DateTime> prendreVerif(String documentId) => _run(() async {
        final exp = await appelerRpc('admin_prendre_verif', {
          'p_document_id': documentId,
        });
        final parsed = DateTime.tryParse('$exp');
        if (parsed == null) {
          throw const AdminPartenairesException('Prise impossible.');
        }
        return parsed;
      });

  /// Prolonge le bail (uniquement à son nom).
  Future<DateTime> prolongerVerif(String documentId) => _run(() async {
        final exp = await appelerRpc('admin_prolonger_verif', {
          'p_document_id': documentId,
        });
        final parsed = DateTime.tryParse('$exp');
        if (parsed == null) {
          throw const AdminPartenairesException('Prolongement impossible.');
        }
        return parsed;
      });

  /// Libère SA prise (une prise d'autrui reste — elle expire seule).
  Future<void> libererVerif(String documentId) => _run(
        () => appelerRpc('admin_liberer_verif', {
          'p_document_id': documentId,
        }),
      );

  /// Interface antivirus (R7-C) : option activée dans app_config ?
  /// Aucun fournisseur n'est branché sans accord du propriétaire.
  Future<bool> antivirusActif() => _run(() async {
        final rows = await _sb
            .from('app_config')
            .select('value_int')
            .eq('key', 'pro.documents.antivirus.active')
            .limit(1);
        return ((rows as List)
                    .whereType<Map<String, dynamic>>()
                    .firstOrNull?['value_int'] as num?)
                ?.toInt() ==
            1;
      });

  /// R7-F : kill switch MFA du poste admin (app_config 'admin.mfa.exige').
  /// À 0 : aucun blocage côté client (comportement actuel) — la vraie porte
  /// reste côté serveur. À 1 : l'écran des pièces exige une session aal2.
  Future<bool> mfaExige() => _run(() async {
        final rows = await _sb
            .from('app_config')
            .select('value_int')
            .eq('key', 'admin.mfa.exige')
            .limit(1);
        return ((rows as List)
                    .whereType<Map<String, dynamic>>()
                    .firstOrNull?['value_int'] as num?)
                ?.toInt() ==
            1;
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
        // R6 : le type 'outil' a été retiré (migration 20261108000013) —
        // plus aucune cible à proposer ; les propositions résiduelles
        // 'outil' ne peuvent plus exister.
        'piece' => _run(() async {
          final rows = await _sb
              .from('piece')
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
        }),
        _ => Future.value(const []),
      };

  // ---------------------------------------------------------------------------
  // 6. R6 (G) — File des lieux de travail à vérifier (lecture seule, chaque
  //    ouverture auditée côté serveur par admin_file_lieux).
  // ---------------------------------------------------------------------------
  Future<List<LieuAVerifier>> chargerLieux({
    String statut = 'a_verifier',
    String? type,
    int? ancienneteMinJours,
  }) =>
      _run(() async {
        final data = await appelerRpc('admin_file_lieux', {
          'p_statut': statut,
          'p_type': type,
          'p_anciennete_min_jours': ancienneteMinJours,
        });
        if (data is! List) return const [];
        return data
            .whereType<Map<String, dynamic>>()
            .map((e) => LieuAVerifier.fromJson(Map<String, dynamic>.from(e)))
            .where((l) => l.id.isNotEmpty)
            .toList();
      });

  /// Lieu visité ou confirmé par le personnel (« verifie »).
  Future<void> validerLieu(String providerId, String lieuId) => _run(
        () => appelerRpc('admin_valider_lieu', {
          'p_provider_id': providerId,
          'p_lieu_id': lieuId,
          'p_statut': 'verifie',
          'p_motif': null,
        }),
      );

  /// Refus d'un lieu — motif obligatoire (vérifié aussi côté serveur).
  Future<void> refuserLieu(
    String providerId,
    String lieuId,
    String motif,
  ) =>
      _run(
        () => appelerRpc('admin_valider_lieu', {
          'p_provider_id': providerId,
          'p_lieu_id': lieuId,
          'p_statut': 'refuse',
          'p_motif': motif,
        }),
      );

  // ---------------------------------------------------------------------------
  // 7. R6 (G) — Consultation du stock d'un pro, LECTURE SEULE, chaque
  //    ouverture auditée côté serveur (admin_lire_stock_pro).
  // ---------------------------------------------------------------------------
  Future<StockProAdmin> lireStockPro(String providerId) => _run(() async {
        final data = await appelerRpc('admin_lire_stock_pro', {
          'p_provider_id': providerId,
        });
        if (data is! Map) {
          throw const AdminPartenairesException('Stock introuvable.');
        }
        return StockProAdmin.fromJson(
          Map<String, dynamic>.from(data as Map),
        );
      });
}
