import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:montotem/core/offline/outbox_rpc_policy.dart';
import 'package:montotem/core/storage/hive_securisee.dart';
import 'package:montotem/core/utils/app_request_timeout.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class OutboxException implements Exception {
  const OutboxException(this.message);

  final String message;

  @override
  String toString() => message;
}

class OutboxNotification {
  const OutboxNotification({
    required this.id,
    required this.accountId,
    required this.requestId,
    required this.message,
    required this.retryable,
    this.messageKey,
  });

  final String id;
  final String accountId;
  final String requestId;
  final String message;
  final bool retryable;
  final String? messageKey;
}

/// File d'attente hors ligne (outbox) pour le reseau mobile instable (3G).
///
/// Principe : quand le client soumet une demande (course, SOS depannage) sans
/// reseau, la demande est rangee localement dans une boite Hive et rejouee
/// automatiquement des que la connexion revient. Chaque demande porte une
/// reference unique [clientRequestId] posee a l'enregistrement, reutilisable
/// pour l'anti-redoublon cote serveur.
///
/// Antiredoublon cote client : le rejeu n'est declenche QUE si la premiere
/// tentative n'a jamais quitte le telephone (reseau absent avant l'appel).
/// Un echec en pleine conversation serveur reste une erreur visible, jamais
/// mise en file : aucune demande ne peut ainsi etre jouee deux fois.
///
/// Contrat des handlers enregistres via [enregistrerHandler] :
/// - le handler execute la soumission reelle puis retourne `true` (tache
///   consommee) ;
/// - en cas d'echec metier definitif (refus serveur explicite, ex.
///   COURSE_EN_COURS), le handler retourne `false` : la tache est retiree,
///   jamais rejouee ;
/// - en cas de coupure en pleine conversation, le handler leve une exception
///   : la tache est conservee et reessaiee avec delai exponentiel.
class OutboxService {
  OutboxService._();

  static final OutboxService instance = OutboxService._();

  static const String _nomBoite = 'montotem_outbox';

  /// Après six échecs réseau, une action attend un nouvel essai manuel.
  static const int _essaisMax = 6;

  static int _aleatoire = 0;

  Box<String>? _boite;
  StreamSubscription<dynamic>? _reseauSouscription;
  StreamSubscription<AuthState>? _authSouscription;
  final Map<String, Future<bool> Function(Map<String, dynamic>)> _handlers =
      <String, Future<bool> Function(Map<String, dynamic>)>{};
  final StreamController<int> _compteur = StreamController<int>.broadcast();
  final StreamController<OutboxNotification> _notifications =
      StreamController<OutboxNotification>.broadcast();
  final List<OutboxNotification> _notificationsEnAttente =
      <OutboxNotification>[];
  final Set<String> _notificationsEtatDejaDiffusees = <String>{};
  Future<int>? _traitementEnCours;
  Future<void>? _vidageEnCours;
  bool _effacementEnCours = false;
  String? Function() _fournisseurCompte = _compteSupabase;
  int _prochainIdNotification = 0;
  Duration _timeoutHandler = appRequestTimeout;
  String? _cheminTests;

  bool get pret => _boite != null && _boite!.isOpen;

  bool get ecouteActive =>
      _reseauSouscription != null || _authSouscription != null;

  Future<void> init() async {
    if (pret) return;
    try {
      await Hive.initFlutter();
      final chiffrement = await HiveSecurisee.instance.obtenirChiffrement();
      if (chiffrement == null) {
        throw StateError('Chiffrement Hive outbox indisponible');
      }
      await _ouvrirBoite(chiffrement);
    } catch (e, stackTrace) {
      _boite = null;
      developer.log(
        'Ouverture boite outbox',
        error: e,
        stackTrace: stackTrace,
        name: 'OutboxService',
      );
      rethrow;
    }
    _publier();
  }

  static String? _compteSupabase() {
    try {
      return Supabase.instance.client.auth.currentUser?.id;
    } on AssertionError {
      return null;
    }
  }

  String? get _compteCourant => _fournisseurCompte();

  @visibleForTesting
  void definirFournisseurComptePourTests(String? Function() fournisseur) {
    _fournisseurCompte = fournisseur;
  }

  Future<void> _ouvrirBoite(
    HiveAesCipher chiffrement, {
    Future<Box<String>> Function()? ouvrir,
  }) async {
    final ouverture =
        ouvrir?.call() ??
        Hive.openBox<String>(
          _nomBoite,
          encryptionCipher: chiffrement,
          crashRecovery: false,
        );
    _boite = await ouverture;
  }

  /// Ouvre la boite dans [chemin] au lieu de path_provider : utilisé par les
  /// tests unitaires uniquement (dans l'app, passer par [init]).
  @visibleForTesting
  Future<void> initPourTests(
    String chemin, {
    HiveAesCipher? chiffrement,
    Future<Box<String>> Function()? ouvrir,
  }) async {
    final cheminInitialise = _cheminTests;
    if (cheminInitialise == null) {
      Hive.init(chemin);
      _cheminTests = chemin;
    } else if (cheminInitialise != chemin) {
      throw StateError('Hive est déjà initialisé dans un autre répertoire');
    }
    await _ouvrirBoite(
      chiffrement ?? HiveSecurisee.chiffrementPourTests(),
      ouvrir: ouvrir,
    );
    _publier();
  }

  /// Enregistre le handler qui sait rejouer [kind].
  /// A appeler apres [init] (composition racine, main.dart).
  void enregistrerHandler(
    String kind,
    Future<bool> Function(Map<String, dynamic> payload) handler,
  ) {
    _handlers[kind] = handler;
  }

  /// Clé unique et déterministe pour une action de mise à jour en file
  /// (idempotence) : rejouer la même action logique réutilise la même entrée
  /// au lieu d'en créer une seconde.
  static String cleAction(String table, String id, String action) =>
      'act-$table-$id-$action';

  /// Reference unique pour une demande en file (anti-redoublon).
  static String nouvelleReference(String prefixe) {
    _aleatoire++;
    final suffixe = _aleatoire % 10000;
    return '$prefixe-${DateTime.now().millisecondsSinceEpoch}-$suffixe';
  }

  /// Met une demande en file. Ecrase sans douleur une entree de meme
  /// reference (nouvelle tentative de la meme demande).
  Future<void> enregistrer({
    required String kind,
    required String clientRequestId,
    required Map<String, dynamic> payload,
    DateTime? expiresAt,
  }) async {
    final compte = _compteCourant;
    if (compte == null || compte.trim().isEmpty) {
      throw const OutboxException(
        'Impossible d’enregistrer cette action : reconnectez-vous à votre compte.',
      );
    }
    if (!pret) {
      throw const OutboxException(
        'La file hors ligne est indisponible. Votre action n’a pas été enregistrée.',
      );
    }

    try {
      final payloadSecurise = Map<String, dynamic>.from(payload);
      if (_estOperationFinanciere(kind)) {
        final expiration = expiresAt?.toUtc();
        if (clientRequestId.trim().isEmpty || expiration == null) {
          throw const OutboxException(
            'Cette opération financière ne peut pas être mise en attente.',
          );
        }
        payloadSecurise['client_request_id'] = clientRequestId;
        payloadSecurise['_outbox_financial_key'] = clientRequestId;
        payloadSecurise['_outbox_expires_at'] = expiration.toIso8601String();
      }
      final entree = <String, dynamic>{
        'kind': kind,
        'req': clientRequestId,
        'compte': compte,
        'p': payloadSecurise,
        'cree': DateTime.now().millisecondsSinceEpoch,
        'essais': 0,
        'dernier': 0,
      };
      await _boite!.put('$compte::$clientRequestId', jsonEncode(entree));
    } catch (e) {
      developer.log('Ajout outbox $kind', error: e, name: 'OutboxService');
      if (e is OutboxException) rethrow;
      throw const OutboxException(
        'L’action n’a pas pu être enregistrée sur ce téléphone. Réessayez.',
      );
    }
    _publier();
  }

  static bool _estOperationFinanciere(String kind) {
    final normalized = kind.toLowerCase();
    return normalized.contains('refund') ||
        normalized.contains('payout') ||
        normalized.contains('retrait') ||
        normalized.contains('withdraw');
  }

  /// Nombre de demandes en attente d'envoi.
  int nombreEnAttente() {
    final compte = _compteCourant;
    if (compte == null || !pret) return 0;
    try {
      return _boite!.values
          .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
          .where((entry) => entry['compte'] == compte)
          .length;
    } catch (_) {
      return 0;
    }
  }

  int nombreEchecsManuels() {
    final compte = _compteCourant;
    if (compte == null || !pret) return 0;
    try {
      return _boite!.values
          .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
          .where(
            (entry) =>
                entry['compte'] == compte && entry['etat'] == 'echec_reseau',
          )
          .length;
    } catch (_) {
      return 0;
    }
  }

  int nombreAverifier() => _nombrePourEtats(const <String>{'a_verifier'});

  int nombreEnAttenteSession() =>
      _nombrePourEtats(const <String>{'attente_session'});

  int nombreErreursSignature() =>
      _nombrePourEtats(const <String>{'attente_signature'});

  int _nombrePourEtats(Set<String> etats) {
    final compte = _compteCourant;
    if (compte == null || !pret) return 0;
    try {
      return _boite!.values
          .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
          .where(
            (entry) =>
                entry['compte'] == compte && etats.contains(entry['etat']),
          )
          .length;
    } catch (e) {
      developer.log(
        'Comptage des états outbox',
        error: e,
        name: 'OutboxService',
      );
      return 0;
    }
  }

  /// Flux du nombre de demandes en attente (pour les rubans UI).
  Stream<int> get nombreAttenteStream => _compteur.stream;

  Stream<OutboxNotification> get notificationStream => _notifications.stream;

  List<OutboxNotification> notificationsNonLues() {
    final compte = _compteCourant;
    if (compte == null) return const <OutboxNotification>[];
    return List<OutboxNotification>.unmodifiable(
      _notificationsEnAttente.where((n) => n.accountId == compte),
    );
  }

  void acquitterNotification(String id) {
    _notificationsEnAttente.removeWhere((n) => n.id == id);
  }

  void _notifier({
    required String compte,
    required String requestId,
    String message = '',
    String? messageKey,
    required bool retryable,
  }) {
    final notification = OutboxNotification(
      id: 'outbox-${++_prochainIdNotification}',
      accountId: compte,
      requestId: requestId,
      message: message,
      retryable: retryable,
      messageKey: messageKey,
    );
    _notificationsEnAttente.add(notification);
    _notifications.add(notification);
  }

  void _notifierEtat({
    required String compte,
    required String requestId,
    required String messageKey,
    required bool retryable,
  }) {
    final key = '$compte::$requestId::$messageKey';
    if (!_notificationsEtatDejaDiffusees.add(key)) return;
    _notifier(
      compte: compte,
      requestId: requestId,
      messageKey: messageKey,
      retryable: retryable,
    );
  }

  /// Rejoue les taches dues. Retourne le nombre de taches consommees.
  /// Deux protections :
  /// - reseau absent : aucun appel (on conserve tout) ;
  /// - delai exponentiel (30 s x 2^essais, plafonne a 10 min).
  Future<int> traiter() {
    if (_effacementEnCours) return Future.value(0);
    final enCours = _traitementEnCours;
    if (enCours != null) return enCours;
    late final Future<int> traitement;
    traitement = _traiter().whenComplete(() {
      if (identical(_traitementEnCours, traitement)) {
        _traitementEnCours = null;
      }
    });
    _traitementEnCours = traitement;
    return traitement;
  }

  Future<int> _traiter() async {
    if (!pret || _handlers.isEmpty) return 0;
    final compte = _compteCourant;
    if (compte == null || compte.trim().isEmpty) return 0;
    if (await reseauIndisponible()) return 0;
    final maintenant = DateTime.now().millisecondsSinceEpoch;
    final dues = <String, Map<String, dynamic>>{};
    try {
      for (final cle in _boite!.keys.cast<String>()) {
        final brut = _boite!.get(cle);
        if (brut == null) continue;
        final e = Map<String, dynamic>.from(jsonDecode(brut) as Map);
        if (e['compte'] != compte) continue;
        final etat = e['etat'];
        final requestId = '${e['req'] ?? cle}';
        if (etat == 'tentative_en_cours') {
          await _enregistrerEtat(cle, e, 'a_verifier');
          _notifierEtat(
            compte: compte,
            requestId: requestId,
            messageKey: 'outboxNeedsVerification',
            retryable: false,
          );
          continue;
        }
        if (etat == 'a_verifier') {
          _notifierEtat(
            compte: compte,
            requestId: requestId,
            messageKey: 'outboxNeedsVerification',
            retryable: false,
          );
          continue;
        }
        if (etat == 'attente_session') {
          _notifierEtat(
            compte: compte,
            requestId: requestId,
            messageKey: 'outboxSessionRequired',
            retryable: true,
          );
          continue;
        }
        if (etat == 'attente_signature') {
          _notifierEtat(
            compte: compte,
            requestId: requestId,
            messageKey: 'outboxSignatureUnavailable',
            retryable: true,
          );
          continue;
        }
        if (etat == 'echec_reseau') continue;
        final essais = (e['essais'] as num?)?.toInt() ?? 0;
        if (essais >= _essaisMax) continue;
        final dernier = (e['dernier'] as num?)?.toInt() ?? 0;
        const delaiBase = 30000;
        final facteur = 1 << (essais >= 5 ? 5 : essais);
        final echeance = dernier + delaiBase * facteur;
        if (essais > 0 && maintenant < echeance) continue;
        dues[cle] = e;
      }
    } catch (e) {
      developer.log('Lecture outbox', error: e, name: 'OutboxService');
      return 0;
    }
    var consommees = 0;
    for (final f in dues.entries) {
      if (_effacementEnCours) break;
      if (_compteCourant != compte) break;
      final cle = f.key;
      final e = f.value;
      final kind = '${e['kind']}';
      final handler = _handlers[kind];
      if (handler == null) continue;
      final payload = e['p'] is Map
          ? Map<String, dynamic>.from(e['p'] as Map)
          : <String, dynamic>{};
      if (_estOperationFinanciere(kind)) {
        final reecheance = DateTime.tryParse(
          '${payload['_outbox_expires_at'] ?? ''}',
        );
        final keyPayload = '${payload['_outbox_financial_key'] ?? ''}';
        final keyEntry = '${e['req'] ?? ''}';
        if (reecheance == null ||
            !reecheance.isAfter(DateTime.now().toUtc()) ||
            keyPayload.isEmpty ||
            keyPayload != keyEntry) {
          developer.log(
            'Opération financière expirée ou clé non persistante : rejetée',
            name: 'OutboxService',
          );
          await _boite!.delete(cle);
          _notifier(
            compte: compte,
            requestId: '${e['req'] ?? cle}',
            message: 'Une opération financière en attente a expiré.',
            retryable: false,
          );
          continue;
        }
      }
      final doitVerifier = _doitVerifier(kind, payload);
      if (doitVerifier) {
        e['etat'] = 'tentative_en_cours';
        try {
          await _boite!.put(cle, jsonEncode(e));
        } catch (erreur, stackTrace) {
          developer.log(
            'Persistance du marqueur outbox avant envoi',
            error: erreur,
            stackTrace: stackTrace,
            name: 'OutboxService',
          );
          _notifierEtat(
            compte: compte,
            requestId: '${e['req'] ?? cle}',
            messageKey: 'outboxPersistenceFailed',
            retryable: false,
          );
          continue;
        }
      }

      bool ok;
      try {
        ok = await handler(payload).timeout(_timeoutHandler);
      } catch (erreur) {
        developer.log(
          'Rejeu differe $kind',
          error: erreur,
          name: 'OutboxService',
        );
        if (erreur is OutboxRpcFailure) {
          final disposition = classifyOutboxRpcError(
            rpc: erreur.rpc,
            code: erreur.code,
            message: erreur.message,
          );
          if (disposition == OutboxRpcErrorDisposition.alreadyApplied) {
            await _consommer(cle, kind, e);
            consommees++;
            continue;
          }
          if (disposition == OutboxRpcErrorDisposition.businessRefusal) {
            await _supprimerAvecRefus(
              cle,
              compte: compte,
              requestId: '${e['req'] ?? cle}',
              kind: kind,
            );
            continue;
          }
          if (disposition == OutboxRpcErrorDisposition.session) {
            await _enregistrerEtat(cle, e, 'attente_session', erreur);
            _notifierEtat(
              compte: compte,
              requestId: '${e['req'] ?? cle}',
              messageKey: 'outboxSessionRequired',
              retryable: true,
            );
            continue;
          }
          if (disposition == OutboxRpcErrorDisposition.signature) {
            await _enregistrerEtat(cle, e, 'attente_signature', erreur);
            _notifierEtat(
              compte: compte,
              requestId: '${e['req'] ?? cle}',
              messageKey: 'outboxSignatureUnavailable',
              retryable: true,
            );
            continue;
          }
          if (doitVerifier && outboxRpcErrorMayHaveCommitted(erreur)) {
            await _enregistrerEtat(cle, e, 'a_verifier', erreur);
            _notifierEtat(
              compte: compte,
              requestId: '${e['req'] ?? cle}',
              messageKey: 'outboxNeedsVerification',
              retryable: false,
            );
            continue;
          }
        } else if (doitVerifier) {
          await _enregistrerEtat(cle, e, 'a_verifier', erreur);
          _notifierEtat(
            compte: compte,
            requestId: '${e['req'] ?? cle}',
            messageKey: 'outboxNeedsVerification',
            retryable: false,
          );
          continue;
        }
        if (e['etat'] == 'tentative_en_cours') {
          e.remove('etat');
          await _boite!.put(cle, jsonEncode(e));
        }
        final essais = await _incrementer(cle, erreur);
        if (essais != null && essais >= _essaisMax) {
          _notifierEtat(
            compte: compte,
            requestId: '${e['req'] ?? cle}',
            messageKey: 'outboxManualRetry',
            retryable: true,
          );
        }
        continue;
      }
      if (ok) {
        await _consommer(cle, kind, e);
        consommees++;
      } else {
        await _supprimerAvecRefus(
          cle,
          compte: compte,
          requestId: '${e['req'] ?? cle}',
          kind: kind,
        );
      }
    }
    _publier();
    return consommees;
  }

  bool _doitVerifier(String kind, Map<String, dynamic> payload) {
    if (kind == 'create_mission' ||
        kind == 'create_ride' ||
        kind == 'mission_message' ||
        kind == 'pro_stock') {
      return true;
    }
    return kind == 'ride_action' &&
        (payload['action'] == 'arrived' || payload['action'] == 'complete');
  }

  Future<void> _enregistrerEtat(
    String cle,
    Map<String, dynamic> entree,
    String etat, [
    Object? erreur,
  ]) async {
    entree['etat'] = etat;
    if (erreur != null) {
      entree['err'] = _erreurCourte(erreur);
    }
    await _boite!.put(cle, jsonEncode(entree));
    _publier();
  }

  String _erreurCourte(Object erreur) {
    final detail = '$erreur';
    return detail.length > 200 ? detail.substring(0, 200) : detail;
  }

  Future<void> _consommer(
    String cle,
    String kind,
    Map<String, dynamic> entree,
  ) async {
    try {
      await _boite!.delete(cle);
    } catch (erreur, stackTrace) {
      developer.log(
        'Suppression de l’entrée consommée $kind',
        error: erreur,
        stackTrace: stackTrace,
        name: 'OutboxService',
      );
      if (_doitVerifier(
        kind,
        entree['p'] is Map
            ? Map<String, dynamic>.from(entree['p'] as Map)
            : const <String, dynamic>{},
      )) {
        await _enregistrerEtat(cle, entree, 'a_verifier', erreur);
      } else {
        await _incrementer(cle, erreur);
      }
    }
    _publier();
  }

  Future<void> _supprimerAvecRefus(
    String cle, {
    required String compte,
    required String requestId,
    required String kind,
  }) async {
    await _boite!.delete(cle);
    developer.log(
      'Tache $kind rejetee par le serveur (retiree)',
      name: 'OutboxService',
    );
    _notifier(
      compte: compte,
      requestId: requestId,
      message: 'Le serveur a refusé une action mise en attente.',
      retryable: false,
    );
    _publier();
  }

  @visibleForTesting
  void definirTimeoutHandlerPourTests(Duration timeout) {
    _timeoutHandler = timeout;
  }

  /// Demarre l'ecoute du reseau : chaque retour de connexion declenche le
  /// rejeu (avec un petit delai pour laisser Android finir son basculement).
  /// Un premier rejeu est aussi lance a l'ouverture : les demandes mises en
  /// file pendant une session precedente partent sans attendre un evenement
  /// de connectivite.
  void demarrer() {
    if (ecouteActive) return;
    try {
      _authSouscription = Supabase.instance.client.auth.onAuthStateChange
          .listen((state) {
            if (state.session != null) {
              Future<void>.delayed(const Duration(seconds: 2), () async {
                await traiter();
              });
            }
          });
      _reseauSouscription = Connectivity().onConnectivityChanged
          .map<bool>(_sansReseau)
          .distinct()
          .listen((bool horsLigne) {
            if (!horsLigne) {
              Future<void>.delayed(const Duration(seconds: 2), () {
                traiter();
              });
            }
          });
    } catch (e) {
      developer.log(
        'Ecoute connectivite impossible',
        error: e,
        name: 'OutboxService',
      );
    }
    traiter();
  }

  /// Arrête l'écoute réseau (le service vit avec l'app ; utile aux tests
  /// et aux redémarrages à chaud pour ne pas laisser de souscription).
  void arreter() {
    _reseauSouscription?.cancel();
    _reseauSouscription = null;
    _authSouscription?.cancel();
    _authSouscription = null;
  }

  Future<void> attendreTraitementEnCours() async {
    await _traitementEnCours;
  }

  static bool _sansReseau(dynamic r) {
    if (r is List) return r.every((e) => e == ConnectivityResult.none);
    return r == ConnectivityResult.none;
  }

  /// true quand le telephone n'a aucun reseau de donnees.
  static Future<bool> reseauIndisponible() async {
    try {
      final dynamic r = await Connectivity().checkConnectivity();
      return _sansReseau(r);
    } catch (_) {
      return false;
    }
  }

  Future<int?> _incrementer(String cle, Object erreur) async {
    try {
      final brut = _boite!.get(cle);
      if (brut == null) return null;
      final e = Map<String, dynamic>.from(jsonDecode(brut) as Map);
      final essais = ((e['essais'] as num?)?.toInt() ?? 0) + 1;
      e['essais'] = essais;
      e['dernier'] = DateTime.now().millisecondsSinceEpoch;
      if (essais >= _essaisMax) e['etat'] = 'echec_reseau';
      e['err'] = '$erreur'.length > 200
          ? '$erreur'.substring(0, 200)
          : '$erreur';
      await _boite!.put(cle, jsonEncode(e));
      _publier();
      return essais;
    } catch (e) {
      developer.log('Mise a jour outbox', error: e, name: 'OutboxService');
      return null;
    }
  }

  void _publier() {
    if (_compteur.isClosed) return;
    _compteur.add(nombreEnAttente());
  }

  Future<void> reessayerManuellement(String requestId) async {
    final compte = _compteCourant;
    if (compte == null || compte.trim().isEmpty || !pret) {
      throw const OutboxException(
        'Reconnectez-vous au compte concerné pour réessayer cette action.',
      );
    }
    for (final cle in _boite!.keys.cast<String>()) {
      final brut = _boite!.get(cle);
      if (brut == null) continue;
      final entree = Map<String, dynamic>.from(jsonDecode(brut) as Map);
      if (entree['req'] != requestId ||
          entree['compte'] != compte ||
          !const <String>{
            'echec_reseau',
            'attente_session',
            'attente_signature',
          }.contains(entree['etat'])) {
        continue;
      }
      entree
        ..['etat'] = 'en_attente'
        ..['essais'] = 0
        ..['dernier'] = 0
        ..remove('err');
      await _boite!.put(cle, jsonEncode(entree));
      _notificationsEtatDejaDiffusees.removeWhere(
        (key) => key.startsWith('$compte::$requestId::'),
      );
      _publier();
      await traiter();
      return;
    }
    throw const OutboxException(
      'Cette action ne peut plus être réessayée depuis ce compte.',
    );
  }

  Future<void> reessayerTousManuellement() async {
    final compte = _compteCourant;
    if (compte == null || compte.trim().isEmpty || !pret) {
      throw const OutboxException(
        'Reconnectez-vous au compte concerné pour réessayer les actions.',
      );
    }
    for (final cle in _boite!.keys.cast<String>()) {
      final brut = _boite!.get(cle);
      if (brut == null) continue;
      final entree = Map<String, dynamic>.from(jsonDecode(brut) as Map);
      if (entree['compte'] != compte ||
          !const <String>{
            'echec_reseau',
            'attente_session',
            'attente_signature',
          }.contains(entree['etat'])) {
        continue;
      }
      entree
        ..['etat'] = 'en_attente'
        ..['essais'] = 0
        ..['dernier'] = 0
        ..remove('err');
      await _boite!.put(cle, jsonEncode(entree));
    }
    _publier();
    await traiter();
  }

  /// Effacement total explicite de la file, principalement pour les tests.
  @visibleForTesting
  Future<void> clear() {
    final enCours = _vidageEnCours;
    if (enCours != null) return enCours;
    late final Future<void> vidage;
    vidage = _effacerDonneesUtilisateur().whenComplete(() {
      if (identical(_vidageEnCours, vidage)) _vidageEnCours = null;
    });
    _vidageEnCours = vidage;
    return vidage;
  }

  Future<void> _effacerDonneesUtilisateur() async {
    _effacementEnCours = true;
    try {
      final traitement = _traitementEnCours;
      if (traitement != null) await traitement;
      if (!pret) await init();
      final boite = _boite;
      if (boite == null || !boite.isOpen) {
        throw StateError('La boîte outbox n’est pas ouverte');
      }
      await boite.clear();
      _notificationsEnAttente.clear();
      _notificationsEtatDejaDiffusees.clear();
    } catch (e, stackTrace) {
      developer.log(
        'Vidage outbox échoué',
        error: e,
        stackTrace: stackTrace,
        name: 'OutboxService',
      );
      rethrow;
    } finally {
      _effacementEnCours = false;
    }
    _publier();
  }

  @visibleForTesting
  Future<void> effacerDonneesUtilisateur() => clear();

  @visibleForTesting
  Future<void> fermer() async {
    final souscription = _reseauSouscription;
    _reseauSouscription = null;
    await souscription?.cancel();

    final boite = _boite;
    if (boite != null && boite.isOpen) await boite.close();
    _boite = null;
  }
}
