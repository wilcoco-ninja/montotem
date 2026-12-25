import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart' show Uint8List, visibleForTesting;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/offline/outbox_service.dart';
import 'package:montotem/core/offline/outbox_rpc_policy.dart';

/// Données « Mon dossier pro » (phase R3) : métiers déclarés, compétences,
/// justificatifs et propositions de référentiel.
///
/// Écritures UNIQUEMENT via les RPC sécurisés de la migration
/// 20261108000006_pro_documents_rpc.sql (flag serveur
/// `pro.documents.enabled` + audit). Le serveur reste la seule autorité :
/// les vérifications ci-dessous (types interdits, taille) ne sont qu'un
/// confort immédiat côté client.
///
/// Hors-ligne : l'envoi d'un justificatif passe par l'outbox idempotente
/// existante ([OutboxService]) avec une référence [clientRequestId] reprise
/// telle quelle par le RPC (`unique (provider_id, client_request_id)`).
/// Le contenu du fichier est conservé localement (base64) et rejoué dès le
/// retour du réseau — jamais dupliqué grâce à la même référence.
class ProDocumentsException implements Exception {
  const ProDocumentsException(
    this.message, {
    this.rpcCode,
    this.serverMessage,
    this.storageStatusCode,
    this.storageError,
  });

  final String message;
  final String? rpcCode;
  final String? serverMessage;
  final String? storageStatusCode;
  final String? storageError;

  @override
  String toString() => message;
}

/// Échec réseau (hors-ligne, coupure) : DISTINCT d'un refus métier —
/// dans l'outbox, une erreur réseau conserve la tâche, un refus définitif
/// la retire (contrat OutboxService).
class ProDocumentsReseauException extends ProDocumentsException {
  const ProDocumentsReseauException(super.message);
}

/// Types de fichiers autorisés (liste blanche identique au serveur :
/// JPEG, PNG, WebP, PDF, DOC, DOCX, TXT — SVG, HTML, macros et exécutables
/// exclus).
enum TypeFichierPro {
  jpg('image/jpeg', <String>['jpg', 'jpeg']),
  png('image/png', <String>['png']),
  webp('image/webp', <String>['webp']),
  pdf('application/pdf', <String>['pdf']),
  doc('application/msword', <String>['doc']),
  docx(
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    <String>['docx'],
  ),
  txt('text/plain', <String>['txt']);

  const TypeFichierPro(this.mime, this.extensions);

  final String mime;
  final List<String> extensions;

  /// Reconnaît le type d'après l'extension du nom de fichier.
  /// Retourne null si l'extension est inconnue (donc non autorisée).
  static TypeFichierPro? depuisNom(String nomFichier) {
    final n = nomFichier.trim().toLowerCase();
    final point = n.lastIndexOf('.');
    if (point < 0 || point == n.length - 1) return null;
    final ext = n.substring(point + 1);
    for (final t in TypeFichierPro.values) {
      if (t.extensions.contains(ext)) return t;
    }
    return null;
  }
}

/// Type de justificatif du référentiel (alimenté par l'admin).
class TypeJustificatif {
  const TypeJustificatif({required this.code, required this.libelle});

  factory TypeJustificatif.fromJson(Map<String, dynamic> j) => TypeJustificatif(
    code: j['code'] as String,
    libelle: (j['libelle'] as String?) ?? (j['code'] as String),
  );

  final String code;
  final String libelle;
}

/// Métier déclaré par le prestataire avec son état.
class ProMetierEtat {
  const ProMetierEtat({
    required this.code,
    required this.libelle,
    required this.statut,
  });

  factory ProMetierEtat.fromJson(Map<String, dynamic> j) => ProMetierEtat(
    code: j['metier_code'] as String,
    libelle: (j['libelle'] as String?) ?? (j['metier_code'] as String),
    statut: (j['statut'] as String?) ?? 'declare',
  );

  final String code;
  final String libelle;

  /// 'declare' | 'valide' | 'refuse'
  final String statut;

  /// Libellé français de l'état (point 1 : déclaré, vérifié, refusé...).
  String get libelleEtat => switch (statut) {
    'valide' => 'Vérifié',
    'refuse' => 'Refusé',
    _ => 'Déclaré — en vérification',
  };
}

/// Compétence déclarée avec son niveau (1, 2, 3) et sa validation.
class ProCompetenceEtat {
  const ProCompetenceEtat({
    required this.code,
    required this.libelle,
    required this.niveauDeclare,
    this.niveauValide,
    this.source,
  });

  factory ProCompetenceEtat.fromJson(Map<String, dynamic> j) =>
      ProCompetenceEtat(
        code: j['competence_code'] as String,
        libelle: (j['libelle'] as String?) ?? (j['competence_code'] as String),
        niveauDeclare: (j['niveau_declare'] as num?)?.toInt() ?? 1,
        niveauValide: (j['niveau_valide'] as num?)?.toInt(),
        source: j['source'] as String?,
      );

  final String code;
  final String libelle;
  final int niveauDeclare;
  final int? niveauValide;
  final String? source;

  bool get verifiee => (niveauValide ?? 0) >= niveauDeclare;

  String get libelleEtat => verifiee
      ? 'Vérifiée — niveau $niveauDeclare'
      : 'Déclarée — niveau $niveauDeclare (en vérification)';
}

/// Justificatif envoyé avec son état et le motif du refus éventuel.
class ProDocumentEtat {
  const ProDocumentEtat({
    required this.id,
    required this.typeLibelle,
    required this.statut,
    this.motifRefus,
    this.expireLe,
  });

  factory ProDocumentEtat.fromJson(Map<String, dynamic> j) => ProDocumentEtat(
    id: j['id'] as String,
    typeLibelle:
        (j['libelle'] as String?) ?? (j['type_code'] as String? ?? 'Document'),
    statut: (j['statut'] as String?) ?? 'soumis',
    motifRefus: j['motif_refus'] as String?,
    expireLe: j['expire_le'] == null
        ? null
        : DateTime.tryParse(j['expire_le'] as String),
  );

  final String id;
  final String typeLibelle;

  /// 'soumis' | 'en_verification' | 'valide' | 'refuse' | 'expire'
  final String statut;
  final String? motifRefus;
  final DateTime? expireLe;

  String get libelleEtat => switch (statut) {
    'soumis' => 'Soumis',
    'en_verification' => 'En vérification',
    'valide' => 'Vérifié',
    'refuse' => 'Refusé',
    'expire' => 'Expiré',
    _ => statut,
  };
}

/// Métier encore à déclarer (issu du référentiel `metier`).
class MetierDisponible {
  const MetierDisponible({required this.code, required this.libelle});

  factory MetierDisponible.fromJson(Map<String, dynamic> j) => MetierDisponible(
    code: j['code'] as String,
    libelle: (j['libelle'] as String?) ?? (j['code'] as String),
  );

  final String code;
  final String libelle;
}

/// Compétence du référentiel encore à déclarer.
class CompetenceDisponible {
  const CompetenceDisponible({required this.code, required this.libelle});

  factory CompetenceDisponible.fromJson(Map<String, dynamic> j) =>
      CompetenceDisponible(
        code: j['code'] as String,
        libelle: (j['libelle'] as String?) ?? (j['code'] as String),
      );

  final String code;
  final String libelle;
}

/// État complet de l'écran « Mes métiers et compétences ».
class ProEtatComplet {
  const ProEtatComplet({
    required this.active,
    required this.metiers,
    required this.competences,
    required this.documents,
    required this.typesJustificatifs,
    required this.metiersDisponibles,
    required this.competencesDisponibles,
    this.erreurMetiers,
    this.erreurReferentielMetiers,
    this.erreurCompetences,
    this.erreurReferentielCompetences,
    this.erreurDocuments,
    this.erreurTypesJustificatifs,
    this.erreurFonction,
  });

  final bool active;
  final List<ProMetierEtat> metiers;
  final List<ProCompetenceEtat> competences;
  final List<ProDocumentEtat> documents;
  final List<TypeJustificatif> typesJustificatifs;
  final List<MetierDisponible> metiersDisponibles;
  final List<CompetenceDisponible> competencesDisponibles;
  final String? erreurMetiers;
  final String? erreurReferentielMetiers;
  final String? erreurCompetences;
  final String? erreurReferentielCompetences;
  final String? erreurDocuments;
  final String? erreurTypesJustificatifs;
  final String? erreurFonction;

  static const ProEtatComplet vide = ProEtatComplet(
    active: false,
    metiers: [],
    competences: [],
    documents: [],
    typesJustificatifs: [],
    metiersDisponibles: [],
    competencesDisponibles: [],
  );
}

/// Résultat d'un envoi de justificatif.
class ResultatEnvoi {
  const ResultatEnvoi._(this.envoye, this.horsLigne, this.message);

  final bool envoye;
  final bool horsLigne;
  final String message;

  static const ResultatEnvoi ok = ResultatEnvoi._(
    true,
    false,
    'Justificatif envoyé : il sera vérifié par notre équipe.',
  );
  static const ResultatEnvoi file = ResultatEnvoi._(
    true,
    true,
    'Réseau absent : justificatif enregistré sur le téléphone, il partira '
    'automatiquement dès le retour du réseau.',
  );
  factory ResultatEnvoi.echec(String message) =>
      ResultatEnvoi._(false, false, message);
}

class ProDocumentsService {
  /// Injection pour les tests : uid courant et test « réseau absent ».
  ProDocumentsService({
    String? Function()? uidProvider,
    Future<bool> Function()? reseauIndisponibleProvider,
  }) : _uidProvider = uidProvider ?? _supabaseUid,
       _reseauIndisponible =
           reseauIndisponibleProvider ?? OutboxService.reseauIndisponible;

  static String? _supabaseUid() =>
      Supabase.instance.client.auth.currentUser?.id;

  final String? Function() _uidProvider;
  final Future<bool> Function() _reseauIndisponible;

  SupabaseClient get _sb => Supabase.instance.client;

  String? get currentUserId => _uidProvider();

  Future<T> _run<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (e) {
      throw ProDocumentsException(
        _message(e.message),
        rpcCode: e.code,
        serverMessage: e.message,
      );
    } on StorageException catch (e) {
      throw ProDocumentsException(
        _message(e.message),
        serverMessage: e.message,
        storageStatusCode: e.statusCode,
        storageError: e.error,
      );
    } on ProDocumentsException {
      rethrow;
    } catch (e) {
      developer.log('Erreur pro documents', error: e, name: 'ProDocuments');
      throw const ProDocumentsReseauException(
        'Connexion impossible. Vérifiez votre réseau et réessayez.',
      );
    }
  }

  /// Traduit les erreurs SQL en messages français clairs.
  String _message(String m) {
    if (m.contains('désactivée')) {
      return 'La fonctionnalité documents pro est actuellement désactivée.';
    }
    if (m.contains('Réservé aux prestataires')) {
      return 'Réservé aux prestataires.';
    }
    if (m.contains('Non connecté')) {
      return 'Session expirée. Reconnectez-vous.';
    }
    if (m.contains('Chemin invalide')) {
      return 'Le fichier doit être dans votre dossier personnel.';
    }
    if (m.contains('non autorisé')) {
      return 'Type de fichier non autorisé '
          '(JPEG, PNG, WebP, PDF, DOC, DOCX, TXT uniquement).';
    }
    if (m.contains('trop grand')) return 'Fichier trop grand.';
    if (m.contains('Nombre maximal')) {
      return 'Nombre maximal de documents atteint.';
    }
    if (m.contains('Métier inconnu')) return 'Métier inconnu ou désactivé.';
    if (m.contains('Compétence inconnue')) {
      return 'Compétence inconnue ou désactivée.';
    }
    if (m.contains('Type de justificatif inconnu')) {
      return 'Type de justificatif inconnu.';
    }
    if (m.contains('Niveau invalide')) return 'Niveau invalide (1, 2 ou 3).';
    if (m.contains('Source invalide')) return 'Source invalide.';
    if (m.contains('Déclarez d\'abord')) {
      return 'Déclarez d\'abord ce métier avant de demander un test.';
    }
    if (m.contains('Libellé invalide')) {
      return 'Libellé invalide (2 à 120 caractères).';
    }
    if (m.contains('Type de proposition invalide')) {
      return 'Type de proposition invalide.';
    }
    if (m.contains('Réservé aux administrateurs')) {
      return 'Action réservée aux administrateurs.';
    }
    return 'Opération refusée : $m';
  }

  static bool estDoublonStockage({
    required String? statusCode,
    required String? error,
    required String message,
  }) {
    if (statusCode != '409') return false;
    final normalizedError = (error ?? '').toLowerCase();
    final normalizedMessage = message.toLowerCase();
    return normalizedError == 'duplicate' ||
        normalizedError.contains('already exists') ||
        normalizedMessage.contains('already exists');
  }

  // ---------------------------------------------------------------------------
  // Lecture
  // ---------------------------------------------------------------------------

  Future<bool> chargerFonctionActive() => _run(() async {
    final res = await _sb
        .from('app_config')
        .select('value_int')
        .eq('key', 'pro.documents.enabled')
        .limit(1);
    return ((res as List)
                    .whereType<Map<String, dynamic>>()
                    .firstOrNull?['value_int']
                as num?)
            ?.toInt() ==
        1;
  });

  Future<List<ProMetierEtat>> chargerMesMetiers() => _run(() async {
    final uid = currentUserId;
    if (uid == null) {
      throw const ProDocumentsException('Session expirée. Reconnectez-vous.');
    }
    final declares = await _sb
        .from('pro_metier')
        .select('metier_code, statut')
        .eq('provider_id', uid);
    final referentiel = await _sb.from('metier').select('code, libelle, actif');
    final libelles = <String, String>{
      for (final row in (referentiel as List).whereType<Map<String, dynamic>>())
        row['code'] as String:
            (row['libelle'] as String?) ?? row['code'] as String,
    };
    return (declares as List)
        .whereType<Map<String, dynamic>>()
        .map(
          (row) => ProMetierEtat.fromJson({
            ...row,
            'libelle': libelles[row['metier_code']] ?? row['metier_code'],
          }),
        )
        .toList(growable: false);
  });

  Future<List<MetierDisponible>> chargerMetiersDisponibles() => _run(() async {
    final uid = currentUserId;
    if (uid == null) {
      throw const ProDocumentsException('Session expirée. Reconnectez-vous.');
    }
    final res = await Future.wait([
      _sb.from('metier').select('code, libelle, actif'),
      _sb.from('pro_metier').select('metier_code').eq('provider_id', uid),
    ]);
    final referentiel = (res[0] as List)
        .whereType<Map<String, dynamic>>()
        .where((row) => (row['actif'] as bool?) ?? true)
        .map(MetierDisponible.fromJson)
        .toList(growable: false);
    final codesDeclares = (res[1] as List)
        .whereType<Map<String, dynamic>>()
        .map((row) => row['metier_code'] as String)
        .toSet();
    return referentiel
        .where((metier) => !codesDeclares.contains(metier.code))
        .toList(growable: false);
  });

  Future<List<ProCompetenceEtat>> chargerMesCompetences() => _run(() async {
    final uid = currentUserId;
    if (uid == null) {
      throw const ProDocumentsException('Session expirée. Reconnectez-vous.');
    }
    final res = await Future.wait([
      _sb
          .from('pro_competence')
          .select('competence_code, niveau_declare, niveau_valide, source')
          .eq('provider_id', uid),
      _sb.from('sos_competences').select('code, libelle'),
    ]);
    final libelles = <String, String>{
      for (final row in (res[1] as List).whereType<Map<String, dynamic>>())
        row['code'] as String:
            (row['libelle'] as String?) ?? row['code'] as String,
    };
    return (res[0] as List)
        .whereType<Map<String, dynamic>>()
        .map(
          (row) => ProCompetenceEtat.fromJson({
            ...row,
            'libelle':
                libelles[row['competence_code']] ?? row['competence_code'],
          }),
        )
        .toList(growable: false);
  });

  Future<List<CompetenceDisponible>> chargerCompetencesDisponibles() => _run(
    () async {
      final uid = currentUserId;
      if (uid == null) {
        throw const ProDocumentsException('Session expirée. Reconnectez-vous.');
      }
      final res = await Future.wait([
        _sb.from('sos_competences').select('code, libelle'),
        _sb
            .from('pro_competence')
            .select('competence_code')
            .eq('provider_id', uid),
      ]);
      final referentiel = (res[0] as List)
          .whereType<Map<String, dynamic>>()
          .map(CompetenceDisponible.fromJson)
          .toList(growable: false);
      final codesDeclares = (res[1] as List)
          .whereType<Map<String, dynamic>>()
          .map((row) => row['competence_code'] as String)
          .toSet();
      return referentiel
          .where((competence) => !codesDeclares.contains(competence.code))
          .toList(growable: false);
    },
  );

  Future<List<ProDocumentEtat>> chargerDocuments() => _run(() async {
    final uid = currentUserId;
    if (uid == null) {
      throw const ProDocumentsException('Session expirée. Reconnectez-vous.');
    }
    final res = await Future.wait([
      _sb
          .from('pro_document')
          .select('id, type_code, statut, motif_refus, expire_le, created_at')
          .eq('provider_id', uid)
          .order('created_at', ascending: false),
      _sb.from('justificatif_type').select('code, libelle').eq('actif', true),
    ]);
    final libellesTypes = <String, String>{
      for (final row in (res[1] as List).whereType<Map<String, dynamic>>())
        row['code'] as String:
            (row['libelle'] as String?) ?? row['code'] as String,
    };
    return (res[0] as List)
        .whereType<Map<String, dynamic>>()
        .map(
          (row) => ProDocumentEtat.fromJson({
            ...row,
            'libelle': libellesTypes[row['type_code']] ?? row['type_code'],
          }),
        )
        .toList(growable: false);
  });

  Future<List<TypeJustificatif>> chargerTypesJustificatifs() => _run(() async {
    final res = await _sb
        .from('justificatif_type')
        .select('code, libelle')
        .eq('actif', true);
    return (res as List)
        .whereType<Map<String, dynamic>>()
        .map(TypeJustificatif.fromJson)
        .toList(growable: false);
  });

  /// Charge tout l'état de l'écran en un appel.
  Future<ProEtatComplet> chargerEtat() async {
    var active = false;
    var metiers = const <ProMetierEtat>[];
    var metiersDisponibles = const <MetierDisponible>[];
    var competences = const <ProCompetenceEtat>[];
    var competencesDisponibles = const <CompetenceDisponible>[];
    var documents = const <ProDocumentEtat>[];
    var typesJustificatifs = const <TypeJustificatif>[];
    String? erreurMetiers;
    String? erreurReferentielMetiers;
    String? erreurCompetences;
    String? erreurReferentielCompetences;
    String? erreurDocuments;
    String? erreurTypesJustificatifs;
    String? erreurFonction;

    try {
      active = await chargerFonctionActive();
    } on ProDocumentsException catch (error) {
      erreurFonction = error.message;
    }
    try {
      metiers = await chargerMesMetiers();
    } on ProDocumentsException catch (error) {
      erreurMetiers = error.message;
    }
    try {
      metiersDisponibles = await chargerMetiersDisponibles();
    } on ProDocumentsException catch (error) {
      erreurReferentielMetiers = error.message;
    }
    try {
      competences = await chargerMesCompetences();
    } on ProDocumentsException catch (error) {
      erreurCompetences = error.message;
    }
    try {
      competencesDisponibles = await chargerCompetencesDisponibles();
    } on ProDocumentsException catch (error) {
      erreurReferentielCompetences = error.message;
    }
    try {
      documents = await chargerDocuments();
    } on ProDocumentsException catch (error) {
      erreurDocuments = error.message;
    }
    try {
      typesJustificatifs = await chargerTypesJustificatifs();
    } on ProDocumentsException catch (error) {
      erreurTypesJustificatifs = error.message;
    }

    return ProEtatComplet(
      active: active,
      metiers: metiers,
      competences: competences,
      documents: documents,
      typesJustificatifs: typesJustificatifs,
      metiersDisponibles: metiersDisponibles,
      competencesDisponibles: competencesDisponibles,
      erreurMetiers: erreurMetiers,
      erreurReferentielMetiers: erreurReferentielMetiers,
      erreurCompetences: erreurCompetences,
      erreurReferentielCompetences: erreurReferentielCompetences,
      erreurDocuments: erreurDocuments,
      erreurTypesJustificatifs: erreurTypesJustificatifs,
      erreurFonction: erreurFonction,
    );
  }

  // ---------------------------------------------------------------------------
  // Écritures (RPC _v1 — le serveur vérifie tout, y compris le flag)
  // ---------------------------------------------------------------------------

  Future<void> declarerMetier(String metierCode) => _run(
    () => _sb.rpc('pro_declarer_metier', params: {'p_metier_code': metierCode}),
  );

  Future<void> declarerCompetence(
    String competenceCode,
    int niveau,
    String? source,
  ) => _run(
    () => _sb.rpc(
      'pro_declarer_competence',
      params: {
        'p_competence_code': competenceCode,
        'p_niveau': niveau,
        'p_source': source,
      },
    ),
  );

  Future<String> demanderTestPratique(String metierCode) => _run(() async {
    final id = await _sb.rpc(
      'pro_demander_test_pratique',
      params: {'p_metier_code': metierCode},
    );
    return id as String;
  });

  Future<String> proposerReferentiel(
    String type,
    String libelle,
    String description,
  ) => _run(() async {
    final id = await _sb.rpc(
      'pro_proposer_referentiel',
      params: {
        'p_type': type,
        'p_libelle': libelle,
        'p_description': description,
      },
    );
    return id as String;
  });

  // ---------------------------------------------------------------------------
  // Envoi d'un justificatif (upload storage + RPC idempotent)
  // ---------------------------------------------------------------------------

  /// Chemin court dans SON dossier (premier segment = auth.uid(), F-29).
  /// Déterministe à partir de la référence : un rejeu réutilise le même
  /// chemin, jamais de doublon.
  @visibleForTesting
  static String cheminJustificatif(String uid, String reference, String nom) {
    final propre = nom
        .trim()
        .replaceAll(RegExp(r'[/\\]'), '_')
        .replaceAll('..', '_');
    return '$uid/${reference}_$propre';
  }

  /// Envoyer un justificatif : en ligne → upload + RPC ; hors-ligne →
  /// passage par l'outbox idempotente (même [clientRequestId] au rejeu).
  Future<ResultatEnvoi> envoyerDocument({
    required Uint8List bytes,
    required String nomFichier,
    required String typeCode,
  }) async {
    // Confort client : refus immédiat des types interdits (le serveur
    // revérifie tout : liste blanche, cohérence extension/MIME, taille).
    final type = TypeFichierPro.depuisNom(nomFichier);
    if (type == null) {
      return ResultatEnvoi.echec(
        'Type de fichier non autorisé : joignez une image (JPEG, PNG, WebP), '
        'un PDF, un document Word ou un fichier texte.',
      );
    }

    final uid = currentUserId;
    if (uid == null) {
      return ResultatEnvoi.echec('Session expirée. Reconnectez-vous.');
    }

    final reference = OutboxService.nouvelleReference('prodoc');
    final path = cheminJustificatif(uid, reference, nomFichier);
    final payload = <String, dynamic>{
      'bytes_b64': base64Encode(bytes),
      'path': path,
      'mime': type.mime,
      'taille': bytes.length,
      'type_code': typeCode,
      'req': reference,
    };

    try {
      await envoyerFichierStockage(bytes, path, type.mime);
      final docId = await _run(
        () => _sb.rpc(
          'pro_enregistrer_document',
          params: {
            'p_type_code': typeCode,
            'p_fichier_path': path,
            'p_mime': type.mime,
            'p_taille': bytes.length,
            'p_client_request_id': reference,
          },
        ),
      );
      // R7-C : pré-contrôle automatique (magic bytes + empreinte SHA-256 via
      // l'Edge Function `pro-document-precheck`). Meilleur effort NON
      // bloquant : un échec (fonction non déployée, réseau) laisse le
      // document en 'soumis' — la file admin reste la source de vérité.
      if (docId is String && docId.isNotEmpty) {
        // Fire-and-forget assumé (pré-contrôle non bloquant, R7-C).
        unawaited(preControle(docId));
      }
      return ResultatEnvoi.ok;
    } on ProDocumentsReseauException {
      // Réseau absent avant ou pendant l'appel : la demande est rangée dans
      // l'outbox avec sa référence — jamais jouée deux fois.
      final reseauAbsent = await _reseauIndisponible();
      if (!reseauAbsent) {
        return ResultatEnvoi.echec(
          'Envoi impossible pour le moment. Réessayez dans un instant.',
        );
      }
      try {
        await OutboxService.instance.enregistrer(
          kind: kindOutbox,
          clientRequestId: reference,
          payload: payload,
        );
      } on OutboxException catch (e) {
        return ResultatEnvoi.echec(e.message);
      }
      return ResultatEnvoi.file;
    } on ProDocumentsException catch (e) {
      // Refus explicite du serveur : visible, jamais mis en file.
      return ResultatEnvoi.echec(e.message);
    }
  }

  /// Upload binaire vers le bucket privé 'pro-documents'.
  ///
  /// Surchargé dans les tests pour simuler une coupure réseau pendant
  /// l'envoi ([ProDocumentsReseauException]).
  @visibleForTesting
  Future<void> envoyerFichierStockage(
    Uint8List bytes,
    String path,
    String mime,
  ) => _run(
    () => _sb.storage
        .from('pro-documents')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: mime, upsert: false),
        ),
  );

  /// R7-C : pré-contrôle automatique du document (Edge Function
  /// `pro-document-precheck`) — extension ↔ MIME ↔ premiers octets, taille,
  /// empreinte SHA-256. Statut 'en_verification' UNIQUEMENT après passage ;
  /// un écart refuse automatiquement (message générique côté pro). Ne lève
  /// JAMAIS : le résultat est tracé côté serveur, l'écran n'attend pas.
  Future<String?> preControle(String documentId) async {
    try {
      final res = await _sb.functions.invoke(
        'pro-document-precheck',
        body: {'document_id': documentId},
      );
      final data = res.data;
      if (data is Map) {
        return "${data['statut'] ?? ''}";
      }
      return null;
    } catch (e) {
      developer.log('preControle indisponible', error: e, name: 'ProDocuments');
      return null;
    }
  }

  /// Kind outbox de cette fonctionnalité (enregistré au démarrage, cf.
  /// [rejouerDocument] branché dans main.dart comme les autres handlers).
  static const String kindOutbox = 'pro_document';

  /// Handler outbox : rejoue un envoi de justificatif.
  /// Contrat OutboxService : true = consommée, false = refus définitif
  /// (retirée), exception = échec transitoire (conserver, réessayer).
  /// (Enregistré dans main.dart comme les autres handlers.)
  static Future<bool> rejouerDocument(Map<String, dynamic> payload) async {
    final bytesB64 = payload['bytes_b64'] as String?;
    final path = payload['path'] as String?;
    final mime = payload['mime'] as String?;
    final taille = (payload['taille'] as num?)?.toInt();
    final typeCode = payload['type_code'] as String?;
    final reference = payload['req'] as String?;
    if (bytesB64 == null ||
        path == null ||
        mime == null ||
        taille == null ||
        typeCode == null ||
        reference == null) {
      throw const FormatException('Payload outbox documents invalide.');
    }

    final service = ProDocumentsService();
    try {
      await service.envoyerFichierStockage(base64Decode(bytesB64), path, mime);
    } on ProDocumentsReseauException {
      // Coupure pendant l'upload : échec transitoire — conservée par
      // l'outbox, réessai avec délai.
      rethrow;
    } on ProDocumentsException catch (e) {
      if (!estDoublonStockage(
        statusCode: e.storageStatusCode,
        error: e.storageError,
        message: e.serverMessage ?? e.message,
      )) {
        rethrow;
      }
    }

    try {
      await service._run(
        () => service._sb.rpc(
          'pro_enregistrer_document',
          params: {
            'p_type_code': typeCode,
            'p_fichier_path': path,
            'p_mime': mime,
            'p_taille': taille,
            'p_client_request_id': reference,
          },
        ),
      );
      return true;
    } on ProDocumentsReseauException {
      // Coupure en pleine conversation serveur : conservée, réessai.
      rethrow;
    } on ProDocumentsException catch (e) {
      developer.log(
        'Échec RPC justificatif au rejeu',
        error: e,
        name: 'ProDocuments',
      );
      if (e.rpcCode == null) rethrow;
      throw OutboxRpcFailure(
        rpc: 'pro_enregistrer_document',
        code: e.rpcCode,
        message: e.serverMessage ?? e.message,
      );
    }
  }
}
