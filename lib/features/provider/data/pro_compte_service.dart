import 'dart:developer' as developer;

import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/offline/outbox_service.dart';
import 'package:montotem/core/offline/outbox_rpc_policy.dart';

/// Données « Mon dossier d'inscription » (phase R7, points A + B) —
/// inscription ≠ vérification ≠ visibilité.
///
/// Écritures UNIQUEMENT via les RPC sécurisées des migrations
/// 20261108000018/19 (flag serveur `pro.onboarding_v2.enabled`, machine à
/// états côté serveur — trigger —, historique auditée). Le client ne pose
/// JAMAIS d'état au-delà de « dossier soumis » : aucune décision de
/// sécurité n'est prise côté client.
///
/// Confirmation du contact : OTP NATIF Supabase Auth (QuickAuthService).
/// Le contact confirmé prouve l'accès au numéro ou à l'email, PAS
/// l'identité : il ne donne aucun badge.
///
/// Hors-ligne : la soumission du dossier passe par l'outbox idempotente
/// existante ([OutboxService]) ; un refus serveur définitif (dossier
/// refusé, compte suspendu…) retire la tâche et le pro est informé
/// clairement.
class ProCompteException implements Exception {
  const ProCompteException(this.message, {this.rpcCode, this.serverMessage});

  final String message;
  final String? rpcCode;
  final String? serverMessage;

  @override
  String toString() => message;
}

/// Échec réseau (hors-ligne, coupure) : DISTINCT d'un refus métier —
/// dans l'outbox, une erreur réseau conserve la tâche, un refus définitif
/// la retire (contrat OutboxService).
class ProCompteReseauException extends ProCompteException {
  const ProCompteReseauException(super.message);
}

/// Les 7 états du compte prestataire (migration 20261108000018).
/// Les libellés sont affichés à l'écran ; les codes sont EXACTEMENT ceux
/// du serveur (table `pro_compte_etat`, contrainte CHECK).
enum ProCompteEtat {
  inscrit('inscrit', 'Inscription créée'),
  contactConfirme('contact_confirme', 'Contact confirmé'),
  dossierSoumis('dossier_soumis', 'Dossier soumis'),
  enVerification('en_verification', 'En vérification'),
  verifie('verifie', 'Vérifié'),
  suspendu('suspendu', 'Suspendu'),
  refuse('refuse', 'Dossier refusé');

  const ProCompteEtat(this.code, this.libelle);

  /// Code serveur exact (jamais traduit, jamais renommé).
  final String code;

  /// Libellé français valorisant affiché à l'écran.
  final String libelle;

  /// Parse tolérant : un code serveur inconnu retombe sur « inscrit »
  /// (l'écran affichera alors l'état minimal, sans jamais inventer un état
  /// plus avancé).
  static ProCompteEtat fromCode(String? code) {
    for (final e in ProCompteEtat.values) {
      if (e.code == code) return e;
    }
    return ProCompteEtat.inscrit;
  }
}

/// État courant du dossier, lu dans `pro_compte_etat` (RLS : le prestataire
/// ne voit QUE sa propre ligne).
class ProCompteEtatCourant {
  const ProCompteEtatCourant({
    required this.active,
    required this.etat,
    this.majLe,
  });

  /// Flag `pro.onboarding_v2.enabled` (affichage uniquement : le serveur
  /// reste l'autorité, les RPC refusent quand le flag vaut 0).
  final bool active;
  final ProCompteEtat etat;

  /// Dernière mise à jour de l'état (horodatage serveur).
  final DateTime? majLe;

  static const ProCompteEtatCourant vide = ProCompteEtatCourant(
    active: false,
    etat: ProCompteEtat.inscrit,
  );

  /// Le dossier attend une décision : l'écran affiche le délai de traitement
  /// annoncé (72 h par défaut, lu dans app_config).
  bool get enAttente =>
      etat == ProCompteEtat.dossierSoumis ||
      etat == ProCompteEtat.enVerification;

  /// Le prestataire peut encore agir (confirmer son contact, soumettre).
  bool get peutAgir =>
      active &&
      (etat == ProCompteEtat.inscrit || etat == ProCompteEtat.contactConfirme);
}

/// Résultat d'une écriture (confirmation contact, soumission de dossier).
class ResultatDossier {
  const ResultatDossier._(this.envoye, this.horsLigne, this.message);

  final bool envoye;
  final bool horsLigne;
  final String message;

  static const ResultatDossier ok = ResultatDossier._(
    true,
    false,
    'Dossier mis à jour.',
  );

  /// Hors-ligne : la demande est dans l'outbox, elle partira au retour du
  /// réseau.
  static const ResultatDossier file = ResultatDossier._(
    true,
    true,
    'Réseau absent : demande enregistrée sur le téléphone, elle partira '
    'automatiquement dès le retour du réseau.',
  );

  factory ResultatDossier.echec(String message) =>
      ResultatDossier._(false, false, message);

  /// Succès avec un message personnalisé (service + tests injectés).
  static ResultatDossier succes(String message) =>
      ResultatDossier._(true, false, message);
}

/// État de visibilité SOS du prestataire (R7-E, RPC `pro_visibilite_etat`).
/// Le message serveur nomme la PREMIÈRE étape manquante, en français,
/// SANS jamais révéler de motif interne de l'équipe.
class ProVisibiliteEtat {
  const ProVisibiliteEtat({
    required this.niveau,
    required this.visible,
    required this.contactOk,
    required this.rechargeOk,
    required this.soldeFcfa,
    required this.seuilFcfa,
    required this.competenceOk,
    required this.verifieOk,
    required this.etat,
    required this.message,
  });

  factory ProVisibiliteEtat.fromJson(Map<String, dynamic> j) =>
      ProVisibiliteEtat(
        niveau: (j['niveau'] as num?)?.toInt() ?? 1,
        visible: j['visible'] == true,
        contactOk: j['contact_ok'] == true,
        rechargeOk: j['recharge_ok'] == true,
        soldeFcfa: (j['solde_fcfa'] as num?)?.toInt() ?? 0,
        seuilFcfa: (j['seuil_fcfa'] as num?)?.toInt() ?? 0,
        competenceOk: j['competence_ok'] == true,
        verifieOk: j['verifie_ok'] == true,
        etat: '${j['etat'] ?? 'inscrit'}',
        message: '${j['message'] ?? ''}',
      );

  final int niveau;
  final bool visible;
  final bool contactOk;
  final bool rechargeOk;
  final int soldeFcfa;
  final int seuilFcfa;
  final bool competenceOk;
  final bool verifieOk;

  /// Code d'état R7 (affichage brut interne — utiliser ProCompteEtat).
  final String etat;
  final String message;
}

class ProCompteService {
  ProCompteService({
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
      throw ProCompteException(
        _message(e.message),
        rpcCode: e.code,
        serverMessage: e.message,
      );
    } on ProCompteException {
      rethrow;
    } catch (e) {
      developer.log('Erreur pro compte', error: e, name: 'ProCompte');
      throw const ProCompteReseauException(
        'Connexion impossible. Vérifiez votre réseau et réessayez.',
      );
    }
  }

  /// Traduit les erreurs SQL en messages français clairs (messages serveur
  /// des migrations 20261108000018/19 — jamais réinventés côté client).
  String _message(String m) {
    if (m.contains('actuellement désactivée') ||
        m.contains('onboarding est actuellement')) {
      return 'L\'inscription est momentanément indisponible.';
    }
    if (m.contains('Compte suspendu')) {
      return 'Votre compte est suspendu : contactez notre équipe.';
    }
    if (m.contains('Non connecté')) {
      return 'Session expirée. Reconnectez-vous.';
    }
    if (m.contains('Réservé aux prestataires')) {
      return 'Réservé aux prestataires.';
    }
    if (m.contains('Contact non confirmé')) {
      return 'Contact non confirmé. Demandez un nouveau code.';
    }
    if (m.contains('Confirmez d\'abord votre contact')) {
      return 'Confirmez d\'abord votre contact (email ou téléphone) avant de '
          'soumettre votre dossier.';
    }
    if (m.contains('dossier a été refusé')) {
      return 'Votre dossier a été refusé : attendez la décision du service '
          'partenaires.';
    }
    if (m.contains('Aucun dossier d\'inscription')) {
      return 'Aucun dossier d\'inscription trouvé : inscrivez-vous d\'abord.';
    }
    if (m.contains('trop long')) {
      return 'Identifiant de requête trop long (120 caractères maximum).';
    }
    return m;
  }

  // ---------------------------------------------------------------------------
  // Lectures
  // ---------------------------------------------------------------------------

  /// État courant du dossier (flag + état + date). RLS : seule MA ligne.
  Future<ProCompteEtatCourant> chargerEtat() => _run(() async {
    final res = await Future.wait([
      // 0 : flag (affichage uniquement — le serveur reste l'autorité).
      _sb
          .from('app_config')
          .select('value_int')
          .eq('key', 'pro.onboarding_v2.enabled')
          .limit(1),
      // 1 : MA ligne d'état (RLS : provider_id = auth.uid()).
      _sb.from('pro_compte_etat').select('etat, maj_le').limit(1),
    ]);

    final active =
        ((res[0] as List)
                    .whereType<Map<String, dynamic>>()
                    .firstOrNull?['value_int']
                as num?)
            ?.toInt() ==
        1;

    final ligne = (res[1] as List)
        .whereType<Map<String, dynamic>>()
        .firstOrNull;
    if (ligne == null) {
      return ProCompteEtatCourant(active: active, etat: ProCompteEtat.inscrit);
    }
    final majLe = ligne['maj_le'] as String?;
    return ProCompteEtatCourant(
      active: active,
      etat: ProCompteEtat.fromCode(ligne['etat'] as String?),
      majLe: majLe == null ? null : DateTime.tryParse(majLe),
    );
  });

  /// État de visibilité SOS pour un niveau de panne (1, 2 ou 3) — R7-E.
  /// Lecture seule : aucune écriture, aucun changement d'état de
  /// vérification (la recharge ne donne JAMAIS le badge « vérifié »).
  Future<ProVisibiliteEtat> visibiliteEtat({int niveauPanne = 1}) => _run(
    () async {
      final res = await _sb.rpc(
        'pro_visibilite_etat',
        params: {'p_niveau_panne': niveauPanne},
      );
      return ProVisibiliteEtat.fromJson(Map<String, dynamic>.from(res as Map));
    },
  );

  /// Délai de traitement annoncé (heures) lu dans app_config — valeur
  /// serveur, jamais codée en dur (défaut 72 h si absente).
  Future<int> delaiTraitementHeures() => _run(() async {
    final rows = await _sb
        .from('app_config')
        .select('value_int')
        .eq('key', 'pro.onboarding.delai_traitement_h')
        .limit(1);
    return ((rows as List)
                    .whereType<Map<String, dynamic>>()
                    .firstOrNull?['value_int']
                as num?)
            ?.toInt() ??
        72;
  });

  // ---------------------------------------------------------------------------
  // Écritures (RPC des migrations 18/19 — le serveur vérifie tout, y compris
  // le flag et la machine à états)
  // ---------------------------------------------------------------------------

  /// Déclare côté serveur que le contact est confirmé (APRÈS un OTP natif
  /// Supabase réussi). Le serveur relit le contact dans auth.users : le
  /// client ne fournit JAMAIS le numéro ni l'email.
  /// [canal] : 'sms' | 'whatsapp' | 'email' — code serveur exact.
  Future<ResultatDossier> confirmerContact(
    String canal, {
    String? clientRequestId,
  }) async {
    final reference =
        clientRequestId ?? OutboxService.nouvelleReference('procontact');
    try {
      final etat = await _run(
        () => _sb.rpc(
          'pro_confirmer_contact',
          params: {'p_canal': canal, 'p_client_request_id': reference},
        ),
      );
      return ResultatDossier.succes(
        'Contact confirmé — état du dossier : '
        '${ProCompteEtat.fromCode('$etat').libelle}.',
      );
    } on ProCompteException catch (e) {
      return ResultatDossier.echec(e.message);
    }
  }

  /// Soumet le dossier (contact_confirme → dossier_soumis) — le SEUL état
  /// que le prestataire pose lui-même. Idempotent par [clientRequestId] :
  /// un rejeu ne re-soumet pas deux fois.
  /// Hors-ligne : passage par l'outbox (kind [kindOutboxDossier]).
  Future<ResultatDossier> soumettreDossier({String? clientRequestId}) async {
    final uid = currentUserId;
    if (uid == null) {
      return ResultatDossier.echec('Session expirée. Reconnectez-vous.');
    }
    final reference =
        clientRequestId ?? OutboxService.nouvelleReference('prodossier');
    try {
      final etat = await _run(
        () => _sb.rpc(
          'pro_soumettre_dossier',
          params: {'p_client_request_id': reference},
        ),
      );
      return ResultatDossier.succes(
        'Dossier soumis — état : ${ProCompteEtat.fromCode('$etat').libelle}.',
      );
    } on ProCompteReseauException {
      final reseauAbsent = await _reseauIndisponible();
      if (!reseauAbsent) {
        return ResultatDossier.echec(
          'Envoi impossible pour le moment. Réessayez dans un instant.',
        );
      }
      try {
        await OutboxService.instance.enregistrer(
          kind: kindOutboxDossier,
          clientRequestId: reference,
          payload: {'action': 'soumettre', 'req': reference},
        );
      } on OutboxException catch (e) {
        return ResultatDossier.echec(e.message);
      }
      return ResultatDossier.file;
    } on ProCompteException catch (e) {
      // Refus serveur définitif (dossier refusé, suspendu…) : informé
      // clairement, JAMAIS mis en file.
      return ResultatDossier.echec(e.message);
    }
  }

  // ---------------------------------------------------------------------------
  // Outbox (handler enregistré au démarrage, cf. main.dart)
  // ---------------------------------------------------------------------------

  /// Kind outbox « soumission du dossier ».
  static const String kindOutboxDossier = 'pro_dossier';

  /// Handler outbox : rejoue une SOUMISSION de dossier (idempotent par
  /// référence — le serveur ne re-soumet jamais deux fois).
  /// Contrat OutboxService : true = consommée, false = refus définitif
  /// (retirée), exception = échec transitoire (conserver, réessayer).
  static Future<bool> rejouerDossier(Map<String, dynamic> payload) async {
    final action = payload['action'] as String?;
    final reference = payload['req'] as String?;
    if (action != 'soumettre' || reference == null) {
      throw const FormatException('Payload outbox dossier invalide.');
    }

    final service = ProCompteService();
    try {
      await service._run(
        () => service._sb.rpc(
          'pro_soumettre_dossier',
          params: {'p_client_request_id': reference},
        ),
      );
      return true;
    } on ProCompteReseauException {
      rethrow; // coupure : conservée, réessai avec délai.
    } on ProCompteException catch (e) {
      developer.log(
        'Échec RPC dossier au rejeu : ${e.message}',
        error: e,
        name: 'ProCompte',
      );
      if (e.rpcCode == null) rethrow;
      throw OutboxRpcFailure(
        rpc: 'pro_soumettre_dossier',
        code: e.rpcCode,
        message: e.serverMessage ?? e.message,
      );
    }
  }
}
