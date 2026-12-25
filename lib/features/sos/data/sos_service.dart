import 'dart:async';
import 'dart:developer' as developer;

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/features/sos/domain/sos_constants.dart';
import 'package:montotem/features/sos/domain/sos_cycle.dart';

/// Exception métier du module SOS. [code] reprend les codes renvoyés par
/// la base (PANNE_INCOMPATIBLE, NON_CONNECTE, PRESTATAIRE_INCOMPATIBLE...).
class SosException implements Exception {
  const SosException(this.message, {this.code});
  final String message;
  final String? code;

  @override
  String toString() => message;
}

@immutable
class SosDevis {
  const SosDevis({
    required this.mainOeuvreFcfa,
    required this.pieceCode,
    required this.pieceLibelle,
    required this.piecePrixFcfa,
    required this.pieceStock,
    required this.deplacementFcfa,
    required this.totalFcfa,
    required this.tarifKmGaranti,
  });

  final int mainOeuvreFcfa;
  final String? pieceCode;
  final String? pieceLibelle;
  final int piecePrixFcfa;
  final int pieceStock;
  final int deplacementFcfa;
  final int totalFcfa;

  /// Tarif au km garanti du prestataire (FCFA/km).
  final int tarifKmGaranti;

  factory SosDevis.fromJson(Map<String, dynamic> j) => SosDevis(
    mainOeuvreFcfa: (j['main_oeuvre_fcfa'] as num?)?.toInt() ?? 0,
    pieceCode: j['piece_code'] as String?,
    pieceLibelle: j['piece_libelle'] as String?,
    piecePrixFcfa: (j['piece_prix_fcfa'] as num?)?.toInt() ?? 0,
    pieceStock: (j['piece_stock'] as num?)?.toInt() ?? 0,
    deplacementFcfa: (j['deplacement_fcfa'] as num?)?.toInt() ?? 0,
    totalFcfa: (j['total_fcfa'] as num?)?.toInt() ?? 0,
    tarifKmGaranti: (j['tarif_km_garanti'] as num?)?.toInt() ?? 0,
  );
}

@immutable
class SosPrestataire {
  const SosPrestataire({
    required this.id,
    required this.nom,
    required this.metier,
    required this.distanceKm,
    required this.devis,
    required this.services,
    required this.competences,
    required this.habilitations,
    this.businessName,
    this.noteMoyenne = 0,
    this.rayonMaxKm = 15,
    // R4 — badges de compatibilité (null = flag désactivé / mode v1 :
    // comportement actuel inchangé, aucun badge affiché).
    this.compatibilite,
    this.nbInterventionsReussies,
    this.niveauSecuriteRequis,
    this.qualifications = const [],
  });

  final String id;
  final String nom;
  final String? businessName;
  final String metier;
  final double noteMoyenne;
  final double distanceKm;
  final int rayonMaxKm;
  final SosDevis devis;
  final List<String> services;
  final List<String> competences;
  final List<String> habilitations;

  /// 'verifie' | 'declare' | 'non_compatible' | null (pas de badges).
  final String? compatibilite;

  /// Nombre d'interventions réussies (missions terminées) — null si absent.
  final int? nbInterventionsReussies;

  /// Niveau de sécurité requis par la panne (1, 2, 3) — null si absent.
  final int? niveauSecuriteRequis;

  /// Qualifications DÉRIVÉES uniquement (codes, jamais de document ni de
  /// chemin) : 'diplome_verifie', 'maitre_artisan', 'habilitation_validee'.
  final List<String> qualifications;

  String get nomAffiche =>
      (businessName != null && businessName!.trim().isNotEmpty)
      ? businessName!
      : nom;

  bool get estVerifie => compatibilite == 'verifie';
  bool get estDeclare => compatibilite == 'declare';

  /// Copie enrichie avec les badges renvoyés par `sos_badges_panne`
  /// (mode shadow : la liste vient de la v1, les badges sont fusionnés).
  SosPrestataire avecBadges(SosBadgesPanne b) => SosPrestataire(
    id: id,
    nom: nom,
    businessName: businessName,
    metier: metier,
    noteMoyenne: noteMoyenne,
    distanceKm: distanceKm,
    rayonMaxKm: rayonMaxKm,
    devis: devis,
    services: services,
    competences: competences,
    habilitations: habilitations,
    compatibilite: b.compatibilite,
    nbInterventionsReussies: b.nbInterventionsReussies,
    niveauSecuriteRequis: b.niveauSecuriteRequis,
    qualifications: b.qualifications,
  );
}

/// Badges de compatibilité d'un prestataire pour UNE panne donnée (R4).
///
/// Renvoyé par la RPC `sos_badges_panne` : jamais de document, de numéro
/// d'identité, de chemin de fichier ni de pièce — uniquement des dérivés
/// publics (compatibilité, niveau, qualifications, interventions réussies).
@immutable
class SosBadgesPanne {
  const SosBadgesPanne({
    required this.providerId,
    this.compatibilite,
    this.nbInterventionsReussies,
    this.niveauSecuriteRequis,
    this.qualifications = const [],
  });

  final String providerId;
  final String? compatibilite;
  final int? nbInterventionsReussies;
  final int? niveauSecuriteRequis;
  final List<String> qualifications;

  /// Champs exposés au client — JAMAIS de pièce, de document ni de fichier.
  List<String> get champsExposes => const [
    'provider_id',
    'compatibilite',
    'nb_interventions_reussies',
    'niveau_securite_requis',
    'qualifications',
  ];

  factory SosBadgesPanne.fromJson(Map<String, dynamic> j) => SosBadgesPanne(
    providerId: '${j['provider_id'] ?? ''}',
    compatibilite: j['compatibilite'] as String?,
    nbInterventionsReussies: (j['nb_interventions_reussies'] as num?)?.toInt(),
    niveauSecuriteRequis: (j['niveau_securite_requis'] as num?)?.toInt(),
    qualifications:
        (j['qualifications'] as List?)?.map((s) => '$s').toList() ?? const [],
  );
}

/// Intervention SOS telle que renvoyée par la RPC `sos_details`.
@immutable
class SosIntervention {
  const SosIntervention({
    required this.id,
    required this.prestataireId,
    required this.vehiculeCode,
    required this.panneCode,
    required this.niveauSecurite,
    required this.latitude,
    required this.longitude,
    required this.statut,
    required this.creeLe,
    this.repereLocal,
    this.description,
    this.devisTotalFcfa = 0,
    this.events = const [],
    this.avis,
    this.contactName,
  });

  factory SosIntervention.fromJson(Map<String, dynamic> j) {
    final events = (j['events'] as List?)
        ?.whereType<Map<String, dynamic>>()
        .map((e) => SosEventJournal.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final avisJson = j['avis'];
    return SosIntervention(
      id: '${j['id'] ?? ''}',
      prestataireId: j['prestataire_id'] as String?,
      vehiculeCode: '${j['vehicule_code'] ?? ''}',
      panneCode: '${j['panne_code'] ?? ''}',
      niveauSecurite: SosNiveauSecurite.fromCode(
        j['niveau_securite'] as String?,
      ),
      latitude: (j['gps_lat'] as num?)?.toDouble() ?? 0,
      longitude: (j['gps_lng'] as num?)?.toDouble() ?? 0,
      statut: SosStatut.fromCode(j['statut'] as String?),
      creeLe: DateTime.tryParse('${j['created_at'] ?? ''}') ?? DateTime.now(),
      repereLocal: j['repere_local'] as String?,
      description: j['description'] as String?,
      devisTotalFcfa: (j['devis'] as Map?)?['total_fcfa'] is num
          ? ((j['devis'] as Map)['total_fcfa'] as num).toInt()
          : 0,
      events: events ?? const [],
      avis: avisJson is Map
          ? SosAvis.fromJson(Map<String, dynamic>.from(avisJson))
          : null,
      contactName: j['contact_name'] as String?,
    );
  }

  final String id;
  final String? prestataireId;
  final String vehiculeCode;
  final String panneCode;
  final SosNiveauSecurite niveauSecurite;
  final double latitude;
  final double longitude;
  final String? repereLocal;
  final String? description;
  final SosStatut statut;
  final DateTime creeLe;
  final int devisTotalFcfa;
  final List<SosEventJournal> events;
  final SosAvis? avis;
  final String? contactName;
}

/// Ligne du journal (mission_events) d'une intervention.
@immutable
class SosEventJournal {
  const SosEventJournal({
    required this.kind,
    required this.creeLe,
    this.payload = const {},
  });

  factory SosEventJournal.fromJson(Map<String, dynamic> j) => SosEventJournal(
    kind: '${j['kind'] ?? ''}',
    creeLe: DateTime.tryParse('${j['created_at'] ?? ''}') ?? DateTime.now(),
    payload: j['payload'] is Map
        ? Map<String, dynamic>.from(j['payload'] as Map)
        : const {},
  );

  final String kind;
  final DateTime creeLe;
  final Map<String, dynamic> payload;
}

/// Avis laissé par le client (sos_reviews).
@immutable
class SosAvis {
  const SosAvis({required this.stars, this.comment});

  factory SosAvis.fromJson(Map<String, dynamic> j) => SosAvis(
    stars: (j['stars'] as num?)?.toInt() ?? 0,
    comment: j['comment'] as String?,
  );

  final int stars;
  final String? comment;
}

SosException _exception(Exception e) {
  if (e is PostgrestException) {
    final m = e.message;
    if (m.contains('PANNE_INCOMPATIBLE')) {
      return const SosException(
        'Cette panne n\'est pas compatible avec ce type de véhicule.',
        code: 'PANNE_INCOMPATIBLE',
      );
    }
    if (m.contains('PRESTATAIRE_INCOMPATIBLE')) {
      return const SosException(
        'Ce dépanneur ne couvre pas votre panne. Rouvrez la recherche.',
        code: 'PRESTATAIRE_INCOMPATIBLE',
      );
    }
    if (m.contains('NON_CONNECTE')) {
      return const SosException(
        'Session expirée. Reconnectez-vous.',
        code: 'NON_CONNECTE',
      );
    }
    if (m.contains('INTROUVABLE')) {
      return const SosException('Demande introuvable.', code: 'INTROUVABLE');
    }
    return SosException('Opération impossible. Réessayez.', code: e.code);
  }
  if (e is SosException) {
    return e;
  }
  return const SosException(
    'Connexion impossible. Vérifiez votre réseau et réessayez.',
    code: 'RESEAU',
  );
}

/// Service du module « SOS Je Suis En Panne ».
///
/// Toute la logique métier (compatibilité panne ↔ véhicule, habilitations,
/// stock des pièces, devis) est validée côté PostgreSQL :
///   - `sos_pannes_pour_vehicule(vehicule)` : pannes autorisées ;
///   - `sos_match_providers(vehicule, panne, lat, lng, ...)` : prestataires
///     + devis pré-calculé côté serveur ;
///   - `sos_demander_intervention(...)` : commande, devis figé.
class SosService {
  /// Injection pour les tests (client Supabase factice). Production : null.
  SosService({this._client});

  final SupabaseClient? _client;

  SupabaseClient get _sb => _client ?? Supabase.instance.client;

  static final SosService instance = SosService();

  /// Flag serveur global (app_config) — DÉSACTIVÉ par défaut : tant qu'il
  /// vaut 0, l'app appelle la v1 et n'affiche AUCUN badge (comportement
  /// actuel, spec R4 point 6).
  static const String flagBadges = 'pro.competence_badges.enabled';

  /// Préfixe des clés de mode par pays (F-26 : codes pays à 2 lettres,
  /// ex. `sos_match_v2_mode_bj`). Valeur 'shadow' ou 'actif' (value_json).
  static const String prefixeModeV2 = 'sos_match_v2_mode_';

  /// Délai d'attente par appel réseau (un serveur lent ne doit pas laisser
  /// un client en panne devant un spinner infini).
  static const Duration _delaiAppel = Duration(seconds: 12);

  /// Exécute [action] avec un timeout, puis UNE relance automatique si le
  /// délai est dépassé. Au 2èe échec : message clair au client.
  static Future<T> _avecRelance<T>(Future<T> Function() action) async {
    try {
      return await action().timeout(_delaiAppel);
    } on TimeoutException {
      // Relance automatique unique : le réseau mobile retrouve parfois
      // le signal en quelques secondes.
      try {
        return await action().timeout(_delaiAppel);
      } on TimeoutException {
        throw const SosException(
          'Le serveur met trop de temps \u00e0 r\u00e9pondre. '
          'V\u00e9rifiez votre r\u00e9seau puis r\u00e9essayez.',
          code: 'DELAI_DEPASSE',
        );
      }
    }
  }

  /// Pannes autorisées pour un véhicule. Source locale (constantes) avec
  /// synchronisation depuis la base pour rester aligné si la matrice évolue.
  Future<List<SosPanne>> pannesPour(SosVehicule vehicule) async {
    final codesLocaux = sosPanneCodesPour(vehicule.code);
    final locales = const ParCode().pannes
        .where((p) => codesLocaux.contains(p.code))
        .toList();
    try {
      final data = await _avecRelance(
        () => _sb.rpc(
          'sos_pannes_pour_vehicule',
          params: {'p_vehicule': vehicule.code},
        ),
      );
      if (data is List) {
        final serveur = data
            .whereType<Map<String, dynamic>>()
            .map((e) => SosPanne.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        if (serveur.isNotEmpty) return serveur;
      }
    } catch (_) {
      // le filtre local reste valide si la base est injoignable.
    }
    return locales;
  }

  /// Appel RPC centralisé — injectable/surveillable pour les tests (R4).
  @visibleForTesting
  Future<dynamic> appelerRpc(String fonction, Map<String, dynamic> params) =>
      _sb.rpc(fonction, params: params);

  /// Lecture d'une clé de app_config (hook injectable pour les tests R4).
  @visibleForTesting
  Future<Map<String, dynamic>?> lireConfig(String key) async =>
      await _avecRelance(
        () => _sb
            .from('app_config')
            .select('value_int, value_json')
            .eq('key', key)
            .maybeSingle(),
      );

  /// Flag serveur `pro.competence_badges.enabled` (app_config) : badges
  /// affichés et v2 autorisée ? Tout échec ou anon (lecture app_config
  /// réservée aux authentifiés) = désactivé → comportement actuel.
  Future<bool> badgesActives() async {
    try {
      final data = await lireConfig(flagBadges);
      return data != null && ((data['value_int'] as num?)?.toInt() ?? 0) == 1;
    } catch (_) {
      return false;
    }
  }

  /// Mode v2 du pays (app_config `sos_match_v2_mode_<pays>`) : 'actif' quand
  /// la bascule a été validée humainement, sinon 'shadow' (v1 affichée, v2
  /// calculée pour comparaison). Défaut sûr : 'shadow'.
  Future<String> modeMatchV2({String pays = 'BJ'}) async {
    try {
      final data = await lireConfig('$prefixeModeV2${pays.toLowerCase()}');
      final v = data?['value_json'];
      return '$v' == 'actif' ? 'actif' : 'shadow';
    } catch (_) {
      return 'shadow';
    }
  }

  /// Badges par lot pour une liste de prestataires (RPC `sos_badges_panne`).
  /// Jamais de document ni de pièce dans la réponse ; tout échec → map vide
  /// (le parcours SOS ne doit JAMAIS être bloqué par les badges).
  Future<Map<String, SosBadgesPanne>> chargerBadges({
    required String panneCode,
    required List<String> providerIds,
  }) async {
    if (providerIds.isEmpty) return const {};
    try {
      final data = await _avecRelance(
        () => appelerRpc('sos_badges_panne', {
          'p_panne_code': panneCode,
          'p_provider_ids': providerIds,
        }),
      );
      if (data is! List) return const {};
      final map = <String, SosBadgesPanne>{};
      for (final e in data.whereType<Map<String, dynamic>>()) {
        final b = SosBadgesPanne.fromJson(Map<String, dynamic>.from(e));
        if (b.providerId.isNotEmpty) map[b.providerId] = b;
      }
      return map;
    } catch (_) {
      return const {};
    }
  }

  /// Parse la réponse (v1 ou v2 — la v2 ajoute seulement des clés).
  List<SosPrestataire> _lirePrestataires(dynamic data) {
    if (data is! List) {
      return const [];
    }
    final prestataires = data.whereType<Map<String, dynamic>>().map((e) {
      final j = Map<String, dynamic>.from(e);
      final devis = SosDevis.fromJson(
        Map<String, dynamic>.from(j['devis'] as Map? ?? const {}),
      );
      return SosPrestataire(
        id: '${j['id'] ?? ''}',
        nom: '${j['nom'] ?? 'Prestataire'}',
        businessName: j['business_name'] as String?,
        metier: '${j['metier'] ?? ''}',
        noteMoyenne: (j['note_moyenne'] as num?)?.toDouble() ?? 0,
        distanceKm: (j['distance_km'] as num?)?.toDouble() ?? 0,
        rayonMaxKm: (j['rayon_max_km'] as num?)?.toInt() ?? 15,
        devis: devis,
        services:
            (j['sos_services'] as List?)?.map((s) => '$s').toList() ?? const [],
        competences:
            (j['competences'] as List?)?.map((s) => '$s').toList() ?? const [],
        habilitations:
            (j['habilitations'] as List?)?.map((s) => '$s').toList() ??
            const [],
        compatibilite: j['compatibilite'] as String?,
        nbInterventionsReussies: (j['nb_interventions_reussies'] as num?)
            ?.toInt(),
        niveauSecuriteRequis: (j['niveau_securite_requis'] as num?)?.toInt(),
        qualifications:
            (j['qualifications'] as List?)?.map((s) => '$s').toList() ??
            const [],
      );
    }).toList();
    // garde-fou : jamais de ligne avec un id vide.
    prestataires.removeWhere((p) => p.id.isEmpty);
    return prestataires;
  }

  /// Mode shadow : la liste affichée reste celle de la v1 (classement
  /// inchangé), les badges sont fusionnés par id depuis `sos_badges_panne`.
  Future<List<SosPrestataire>> _fusionnerBadges(
    List<SosPrestataire> liste,
    String panneCode,
  ) async {
    if (liste.isEmpty) return liste;
    final badges = await chargerBadges(
      panneCode: panneCode,
      providerIds: liste.map((p) => p.id).toList(),
    );
    if (badges.isEmpty) return liste;
    return [
      for (final p in liste)
        badges.containsKey(p.id) ? p.avecBadges(badges[p.id]!) : p,
    ];
  }

  /// Prestataires compatibles autour de la position, avec devis pré-calculé
  /// et garanti par le serveur.
  ///
  /// R4 : [badgesActives] (flag serveur) bascule vers `sos_match_providers_v2`
  /// (compatibilité + badges) ; [verifiesSeuls] limite aux compétences
  /// vérifiées. Le repli v1 reste IDENTIQUE au comportement historique.
  Future<List<SosPrestataire>> rechercherPrestataires({
    required SosVehicule vehicule,
    required SosPanne panne,
    required double latitude,
    required double longitude,
    double rayonKm = 15,
    int limite = 8,
    bool badgesActives = false,
    bool verifiesSeuls = false,
    String pays = 'BJ',
  }) async {
    final params = {
      'p_vehicule': vehicule.code,
      'p_panne': panne.code,
      'p_lat': latitude,
      'p_lng': longitude,
      'p_rayon_km': rayonKm,
      'p_limit': limite,
    };
    if (!badgesActives) {
      try {
        return _lirePrestataires(
          await _avecRelance(() => appelerRpc('sos_match_providers', params)),
        );
      } on Exception catch (e, stackTrace) {
        _journaliserErreurRecherche(e, stackTrace, vehicule.code, panne.code);
        throw _exception(e);
      }
    }

    // Badges activés : mode 'actif' → la v2 renvoie vérifiés puis déclarés
    // (classement serveur). Sinon 'shadow' → v1 affichée + badges fusionnés.
    try {
      final mode = await modeMatchV2(pays: pays);
      if (mode == 'actif') {
        return _lirePrestataires(
          await _avecRelance(
            () => appelerRpc('sos_match_providers_v2', {
              ...params,
              'p_verifies_seuls': verifiesSeuls,
              'p_pays': pays,
            }),
          ),
        );
      }
      final fusion = await _fusionnerBadges(
        _lirePrestataires(
          await _avecRelance(() => appelerRpc('sos_match_providers', params)),
        ),
        panne.code,
      );
      if (verifiesSeuls && fusion.any((p) => p.compatibilite != null)) {
        return fusion.where((p) => p.estVerifie).toList();
      }
      return fusion;
    } on SosException catch (e, stackTrace) {
      _journaliserErreurRecherche(e, stackTrace, vehicule.code, panne.code);
      rethrow;
    } on PostgrestException catch (e, stackTrace) {
      // La v2 n'est pas encore appliquée sur ce projet (PGRST202) : repli
      // v1 + badges par lot, jamais de blocage du parcours SOS.
      final m = e.message;
      if (m.contains('PGRST202') ||
          m.contains('Could not find the function') ||
          e.code == '404') {
        developer.log(
          'RPC SOS v2 indisponible; repli sur la recherche v1.',
          name: 'SosService',
          error: e,
        );
        final liste = _lirePrestataires(
          await _avecRelance(() => appelerRpc('sos_match_providers', params)),
        );
        return _fusionnerBadges(liste, panne.code);
      }
      _journaliserErreurRecherche(e, stackTrace, vehicule.code, panne.code);
      throw _exception(e);
    } on Exception catch (e, stackTrace) {
      _journaliserErreurRecherche(e, stackTrace, vehicule.code, panne.code);
      throw _exception(e);
    }
  }

  void _journaliserErreurRecherche(
    Object error,
    StackTrace stackTrace,
    String vehiculeCode,
    String panneCode,
  ) {
    developer.log(
      'Échec du matching SOS (véhicule=$vehiculeCode, panne=$panneCode).',
      name: 'SosService',
      error: error,
      stackTrace: stackTrace,
    );
  }

  /// Commande l'intervention : le serveur revérifie tout et fige le devis.
  Future<String> demanderIntervention({
    required SosVehicule vehicule,
    required SosPanne panne,
    required double latitude,
    required double longitude,
    required String prestataireId,
    SosNiveauSecurite? niveau,
    String? repereLocal,
    String? description,
  }) async {
    try {
      final id = await _sb
          .rpc(
            'sos_demander_intervention',
            params: {
              'p_vehicule': vehicule.code,
              'p_panne': panne.code,
              'p_lat': latitude,
              'p_lng': longitude,
              'p_prestataire': prestataireId,
              'p_niveau_securite': niveau?.code,
              'p_repere_local': repereLocal,
              'p_description': (description ?? '').trim().isEmpty
                  ? null
                  : (description ?? '').trim(),
            },
          )
          .timeout(_delaiAppel);
      return '$id';
    } catch (e) {
      if (e is Exception) {
        throw _exception(e);
      }
      rethrow;
    }
  }

  /// Détails d'une intervention (participants uniquement).
  Future<SosIntervention> intervention(String id) async {
    try {
      final data = await _avecRelance(
        () => _sb.rpc('sos_details', params: {'p_id': id}),
      );
      if (data is! Map) {
        throw const SosException(
          'Intervention introuvable.',
          code: 'INTROUVABLE',
        );
      }
      return SosIntervention.fromJson(Map<String, dynamic>.from(data));
    } on Exception catch (e) {
      throw _exception(e);
    }
  }

  /// Prestataire : accepte (true) ou refuse (false) la demande.
  Future<void> repondre(String id, {required bool accepter}) async {
    try {
      await _avecRelance(
        () => _sb.rpc(
          'sos_repondre_intervention',
          params: {'p_id': id, 'p_accepter': accepter},
        ),
      );
    } on Exception catch (e) {
      throw _exception(e);
    }
  }

  /// Prestataire : démarre le dépannage.
  Future<void> demarrer(String id) =>
      _transition('sos_demarrer_intervention', id);

  /// Prestataire : clôture le dépannage.
  Future<void> terminer(String id) =>
      _transition('sos_terminer_intervention', id);

  Future<void> _transition(String rpc, String id) async {
    try {
      await _avecRelance(() => _sb.rpc(rpc, params: {'p_id': id}));
    } on Exception catch (e) {
      throw _exception(e);
    }
  }

  /// Client : déclare le paiement (à la fin du dépannage).
  Future<void> payer(String id, SosMethodePaiement methode) async {
    try {
      await _avecRelance(
        () => _sb.rpc(
          'sos_payer_intervention',
          params: {'p_id': id, 'p_methode': methode.code},
        ),
      );
    } on Exception catch (e) {
      throw _exception(e);
    }
  }

  /// Client : laisse l'avis (1 seule fois, le serveur garantit l'unicité).
  Future<void> noter(String id, int stars, String? commentaire) async {
    try {
      await _avecRelance(
        () => _sb.rpc(
          'sos_noter_intervention',
          params: {
            'p_id': id,
            'p_note': stars,
            'p_commentaire': (commentaire ?? '').trim().isEmpty
                ? null
                : (commentaire ?? '').trim(),
          },
        ),
      );
    } on Exception catch (e) {
      throw _exception(e);
    }
  }

  /// Prestataire : interventions qui lui sont adressées (les plus récentes).
  Future<List<SosIntervention>> interventionsDuPrestataire() async {
    try {
      final lignes = await _avecRelance(
        () => _sb
            .from('sos_interventions')
            .select(
              'id, prestataire_id, vehicule_code, panne_code, '
              'niveau_securite, gps_lat, gps_lng, repere_local, statut, '
              'created_at, devis',
            )
            .eq('prestataire_id', _sb.auth.currentUser!.id)
            .order('created_at', ascending: false)
            .limit(30),
      );
      return lignes
          .map((e) => SosIntervention.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Journalise chaque panne décrite par un usager (toutes les pannes
  /// rencontrées sur les routes sont enregistrées pour affiner le
  /// diagnostic rapide et les pièces à emporter). Ne lève jamais : la
  /// journalisation ne doit jamais bloquer le dépannage.
  Future<void> journaliserPanne({
    required SosVehicule vehicule,
    required SosPanne panne,
    String? description,
    double? latitude,
    double? longitude,
  }) async {
    try {
      await _sb.rpc(
        'sos_journaliser_panne',
        params: {
          'p_vehicule': vehicule.code,
          'p_panne': panne.code,
          'p_description': (description ?? '').trim().isEmpty
              ? null
              : (description ?? '').trim(),
          'p_lat': latitude,
          'p_lng': longitude,
        },
      );
    } catch (_) {
      // Silencieux : la statistique est utile, pas bloquante.
    }
  }
}

/// Référentiel local des pannes (miroir des constantes) pour filtrer sans
/// réseau au premier rendu de l'étape 3.
class ParCode {
  const ParCode();

  List<SosPanne> get pannes => const [
    SosPanne(
      code: 'CREVAISON_PNEU',
      libelle: 'Crevaison / Pneu / Chambre à air',
      description: 'Tubeless ou chambre à air d\'origine.',
      mainOeuvreFcfa: 2000,
      pieceObligatoire: true,
      pieceCode: 'CHAMBRE_AIR_MOTO',
      pieceLibelle: 'Chambre à air / pneu moto',
      icone: Icons.tire_repair_rounded,
    ),
    SosPanne(
      code: 'DEMARRAGE_BATTERIE',
      libelle: 'Panne de démarrage / Batterie / Bougie / Allumage',
      description: 'Diagnostic allumage et charge.',
      mainOeuvreFcfa: 3000,
      pieceObligatoire: false,
      pieceCode: 'BOUGIE_MOTO',
      pieceLibelle: 'Bougie / batterie 12V moto',
      icone: Icons.battery_alert_rounded,
    ),
    SosPanne(
      code: 'TRANSMISSION_CABLE',
      libelle: 'Câble d\'embrayage, frein, chaîne ou courroie cassée',
      description: 'Remplacement à l\'arrêt.',
      mainOeuvreFcfa: 3000,
      pieceObligatoire: false,
      pieceCode: 'CABLE_FREIN_MOTO',
      pieceLibelle: 'Câble / chaîne / courroie',
      icone: Icons.link_off_rounded,
    ),
    SosPanne(
      code: 'SURCHAUFFE_CALAGE',
      libelle: 'Surchauffe ou calage moteur',
      description: 'Diagnostic thermique et redémarrage.',
      mainOeuvreFcfa: 3000,
      pieceObligatoire: false,
      icone: Icons.thermostat_rounded,
    ),
    SosPanne(
      code: 'COURROIE_CASSEE',
      libelle: 'Courroie de scooter cassée (scooter : juste accélérer)',
      description: 'Transmission variateur-courroie : remplacement sur place.',
      mainOeuvreFcfa: 3500,
      pieceObligatoire: true,
      pieceCode: 'COURROIE_SCOOTER',
      pieceLibelle: 'Courroie de transmission scooter',
      icone: Icons.settings_rounded,
    ),
    SosPanne(
      code: 'CHAINE_CASSEE',
      libelle: 'Chaîne cassée (moto à vitesses)',
      description: 'Kit chaîne : dérivation ou remplacement sur place.',
      mainOeuvreFcfa: 4000,
      pieceObligatoire: true,
      pieceCode: 'KIT_CHAINE_MOTO',
      pieceLibelle: 'Kit chaîne moto (chaîne + pignons)',
      icone: Icons.link_off_rounded,
    ),
    SosPanne(
      code: 'CARBURANT_EPUISE',
      libelle: "Panne sèche : plus d'essence / carburant épuisé",
      description: "Le dépanneur arrive avec un bidon d'essence homologué.",
      mainOeuvreFcfa: 2000,
      pieceObligatoire: false,
      icone: Icons.local_gas_station_rounded,
    ),
    SosPanne(
      code: 'FREIN_MOTO',
      libelle: 'Freins défaillants (moto, scooter, tricycle)',
      description: 'Garnitures, câble ou circuit de frein.',
      mainOeuvreFcfa: 3500,
      pieceObligatoire: false,
      pieceCode: 'GARNITURE_FREIN_MOTO',
      pieceLibelle: 'Garnitures / plaquettes de frein',
      icone: Icons.stop_circle_rounded,
    ),
    SosPanne(
      code: 'ECLAIRAGE_CLAXON',
      libelle: 'Éclairage, klaxon ou clignotants en panne',
      description: 'Ampoules, fusibles, faisceau, klaxon.',
      mainOeuvreFcfa: 2500,
      pieceObligatoire: false,
      pieceCode: 'AMPOULE_FUSIBLE',
      pieceLibelle: 'Ampoule / fusible / faisceau',
      icone: Icons.highlight_rounded,
    ),
    SosPanne(
      code: 'FUITE_HUILE',
      libelle: "Fuite d'huile ou de carburant",
      description: 'Recherche de fuite, joints et resserrage.',
      mainOeuvreFcfa: 4000,
      pieceObligatoire: false,
      pieceCode: 'JOINT_MOTO',
      pieceLibelle: 'Joints / visserie moteur',
      icone: Icons.opacity_rounded,
    ),
    SosPanne(
      code: 'ROUE_DEJANTEE',
      libelle: 'Roue déjantée / jante voilée',
      description: 'Déjantage, redressage ou remplacement de jante.',
      mainOeuvreFcfa: 3000,
      pieceObligatoire: false,
      icone: Icons.album_rounded,
    ),
    SosPanne(
      code: 'SUSPENSION_AMORTISSEUR',
      libelle: 'Suspension / amortisseur cassé',
      description: 'Amortisseur, silentbloc ou fourche.',
      mainOeuvreFcfa: 5000,
      pieceObligatoire: false,
      pieceCode: 'AMORTISSEUR_PIECE',
      pieceLibelle: 'Amortisseur / silentbloc',
      icone: Icons.compress_rounded,
    ),
    SosPanne(
      code: 'BATTERIE_VIDE',
      libelle: 'Batterie déchargée / Perte d\'autonomie sur la route',
      description: 'Swap ou recharge d\'appoint.',
      mainOeuvreFcfa: 2500,
      pieceObligatoire: false,
      pieceCode: 'BATTERIE_ELEC',
      pieceLibelle: 'Batterie / faisceau swap',
      icone: Icons.battery_alert_rounded,
    ),
    SosPanne(
      code: 'BMS_CONTROLEUR',
      libelle: 'Alerte BMS / Contrôleur / Coupure de puissance',
      description: 'Diagnostic électronique habilité.',
      mainOeuvreFcfa: 4000,
      pieceObligatoire: false,
      icone: Icons.developer_board_rounded,
    ),
    SosPanne(
      code: 'CREVAISON_ROUE_BLOQUEE',
      libelle: 'Crevaison / Roue bloquée',
      description: 'Pneu tubeless ou roue greffée.',
      mainOeuvreFcfa: 3000,
      pieceObligatoire: true,
      pieceCode: 'CHAMBRE_AIR_MOTO',
      pieceLibelle: 'Chambre à air / pneu',
      icone: Icons.tire_repair_rounded,
    ),
    SosPanne(
      code: 'REMORQUAGE_PLATEAU',
      libelle: 'Remorquage plateau (immobilisation complète)',
      description: 'Plateau VL vers l\'atelier le plus proche.',
      mainOeuvreFcfa: 5000,
      pieceObligatoire: false,
      icone: Icons.local_shipping_rounded,
    ),
    SosPanne(
      code: 'BATTERIE_ALTERNATEUR',
      libelle: 'Batterie à plat / Alternateur / Démarreur',
      description: 'Boost ou remplacement.',
      mainOeuvreFcfa: 4000,
      pieceObligatoire: false,
      pieceCode: 'BATTERIE_VL',
      pieceLibelle: 'Batterie 12V véhicule léger',
      icone: Icons.battery_alert_rounded,
    ),
    SosPanne(
      code: 'CREVAISON_VL',
      libelle: 'Crevaison / Éclatement de pneu / Roue de secours absente',
      description: 'Roue de secours ou réparation tubeless.',
      mainOeuvreFcfa: 3000,
      pieceObligatoire: false,
      pieceCode: 'PNEU_VL',
      pieceLibelle: 'Pneu véhicule léger',
      icone: Icons.tire_repair_rounded,
    ),
    SosPanne(
      code: 'SURCHAUFFE_FUITE',
      libelle: 'Surchauffe moteur / Fuite liquide de refroidissement ou huile',
      description: 'Diagnostic et colmatage / durite.',
      mainOeuvreFcfa: 4500,
      pieceObligatoire: false,
      icone: Icons.water_drop_rounded,
    ),
    SosPanne(
      code: 'FREIN_EMBRAYAGE_COURROIE',
      libelle: 'Problème freinage, embrayage ou courroie',
      description: 'Remplacement/pièce selon usure.',
      mainOeuvreFcfa: 4500,
      pieceObligatoire: false,
      pieceCode: 'COURROIE_VL',
      pieceLibelle: 'Courroie / plaquettes',
      icone: Icons.disc_full_rounded,
    ),
    SosPanne(
      code: 'REMORQUAGE_VL',
      libelle: 'Véhicule immobilisé → Dépanneuse / Remorquage',
      description: 'Dépanneuse VL, tarif au km garanti.',
      mainOeuvreFcfa: 5000,
      pieceObligatoire: false,
      icone: Icons.local_shipping_rounded,
    ),
    SosPanne(
      code: 'PNEU_PL',
      libelle: 'Pneumatique Poids Lourd : Crevaison / Éclatement pneu jumelé ou essieu',
      description: 'Nécessite cric hydraulique lourd / clé à chocs PL.',
      mainOeuvreFcfa: 12000,
      pieceObligatoire: false,
      pieceCode: 'VALVE_PL',
      pieceLibelle: 'Valve / chambre à air / pneu PL',
      icone: Icons.tire_repair_rounded,
    ),
    SosPanne(
      code: 'FREIN_AIR_PL',
      libelle: 'Circuit d\'air & Freinage pneumatique : Chute de pression d\'air, fuite flexible, frein de parc bloqué',
      description: 'Intervention sur circuit d\'air.',
      mainOeuvreFcfa: 15000,
      pieceObligatoire: false,
      pieceCode: 'FLEXIBLE_AIR_PL',
      pieceLibelle: 'Flexible / valve circuit d\'air PL',
      icone: Icons.air_rounded,
    ),
    SosPanne(
      code: 'ENERGIE_24V',
      libelle: 'Énergie & Démarrage 24V : Batteries 24V à plat (couplage double batterie), alternateur ou démarreur lourd',
      description: 'Couplage double batterie / alternateur.',
      mainOeuvreFcfa: 12000,
      pieceObligatoire: false,
      pieceCode: 'BATTERIE_24V',
      pieceLibelle: 'Batterie 24V PL',
      icone: Icons.battery_charging_full_rounded,
    ),
    SosPanne(
      code: 'MECA_LOURDE_PL',
      libelle: 'Mécanique lourde & Transmission : Surchauffe moteur / durite éclatée, casse arbre de transmission, embrayage ou boîte de vitesses',
      description: 'Diagnostic PL + intervention.',
      mainOeuvreFcfa: 20000,
      pieceObligatoire: false,
      icone: Icons.precision_manufacturing_rounded,
    ),
    SosPanne(
      code: 'REMORQUAGE_PL',
      libelle: 'Immobilisation totale : Remorquage Poids Lourd (dépanneuse lourd tonnage / bras de levage)',
      description: 'Prise en charge lourd tonnage, tarif au km garanti.',
      mainOeuvreFcfa: 25000,
      pieceObligatoire: false,
      icone: Icons.local_shipping_rounded,
    ),
    SosPanne(
      code: 'EMBRAYAGE_PATINE',
      libelle: 'Embrayage qui patine (tricycle surchargé)',
      description:
          'Le moteur monte dans les tours mais le tricycle n\'avance plus.',
      mainOeuvreFcfa: 4000,
      pieceObligatoire: false,
      pieceCode: 'DISQUE_EMBRAYAGE',
      pieceLibelle: 'Disque d\'embrayage / garnitures',
      icone: Icons.sync_problem_rounded,
    ),
    SosPanne(
      code: 'PONT_DIFFERENTIEL',
      libelle: 'Pont / différentiel arrière bruyant ou bloqué (tricycle)',
      description: 'Claquements à l\'accélération, roue arrière qui se bloque.',
      mainOeuvreFcfa: 5000,
      pieceObligatoire: false,
      pieceCode: 'HUILE_PONT',
      pieceLibelle: 'Huile de pont / joint spi',
      icone: Icons.settings_suggest_rounded,
    ),
    SosPanne(
      code: 'CARBURATEUR_BOUGIE',
      libelle: 'Carburateur encrassé / bougie noyée / filtre à air bouché',
      description: 'Démarrages difficiles, moteur qui cale, ralenti instable.',
      mainOeuvreFcfa: 3000,
      pieceObligatoire: false,
      pieceCode: 'KIT_CARBURATION',
      pieceLibelle: 'Kit carburation (bougie, filtre, joints)',
      icone: Icons.blur_circular_rounded,
    ),
    SosPanne(
      code: 'REGULATEUR_CHARGE',
      libelle: 'Batterie qui ne charge plus / régulateur grillé',
      description: 'Phares faibles, batterie morte en répétition malgré un remplacement.',
      mainOeuvreFcfa: 3500,
      pieceObligatoire: false,
      pieceCode: 'REGULATEUR_TENSION',
      pieceLibelle: 'Régulateur de tension / redresseur',
      icone: Icons.bolt_rounded,
    ),
    SosPanne(
      code: 'SERRAGE_MOTEUR',
      libelle: 'Serrage moteur / fumée bleue ou blanche (haut moteur)',
      description:
          'Manque d\'huile ou surchauffe : segments usés, perte de puissance.',
      mainOeuvreFcfa: 10000,
      pieceObligatoire: false,
      pieceCode: 'REVISION_HAUT_MOTEUR',
      pieceLibelle: 'Segments, joints, huile moteur',
      icone: Icons.report_rounded,
    ),
    SosPanne(
      code: 'VOYANT_MOTEUR_CAPTEUR',
      libelle:
          'Voyant moteur allumé / capteur défaillant (diagnostic électronique)',
      description:
          'Diagnostic valise OBD2 : capteurs PMH, débitmètre, sonde lambda.',
      mainOeuvreFcfa: 3500,
      pieceObligatoire: false,
      icone: Icons.memory_rounded,
    ),
    SosPanne(
      code: 'INJECTION_DIESEL',
      libelle: 'Pompe ou injecteurs diesel grippés (Common Rail)',
      description:
          'Pertes de puissance, fumée noire, démarrage diesel difficile.',
      mainOeuvreFcfa: 7000,
      pieceObligatoire: false,
      pieceCode: 'FILTRE_GASOIL',
      pieceLibelle: 'Filtre à gasoil / injecteur',
      icone: Icons.oil_barrel_outlined,
    ),
    SosPanne(
      code: 'TRAIN_ROULANT_VL',
      libelle: 'Rotules, silentblocs, cardans ou roulements (claquements)',
      description: 'Jeux dans la direction, claquements sur routes dégradées.',
      mainOeuvreFcfa: 6000,
      pieceObligatoire: false,
      pieceCode: 'ROTULE_SILENTBLOC',
      pieceLibelle: 'Rotule / silentbloc / roulement',
      icone: Icons.shuffle_rounded,
    ),
    SosPanne(
      code: 'SUSPENSION_PL',
      libelle: 'Lames de ressort, coussins d\'air, balanciers (Poids Lourd)',
      description:
          'Caisse qui penche, lames cassées par surcharge, chocs répétés.',
      mainOeuvreFcfa: 8000,
      pieceObligatoire: false,
      pieceCode: 'LAME_RESSORT',
      pieceLibelle: 'Lame de ressort / boudin d\'air',
      icone: Icons.airline_seat_recline_extra_rounded,
    ),
    SosPanne(
      code: 'HYDRAULIQUE_PL',
      libelle: 'Vérin de benne, hayon ou flexible hydraulique HS',
      description: 'Benne qui ne se lève plus, fuite d\'huile hydraulique.',
      mainOeuvreFcfa: 9000,
      pieceObligatoire: false,
      pieceCode: 'FLEXIBLE_HYDRAULIQUE',
      pieceLibelle: 'Flexible / pompe hydraulique',
      icone: Icons.plumbing_rounded,
    ),
  ];
}
