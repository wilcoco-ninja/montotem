import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:montotem/core/storage/hive_securisee.dart';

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

  /// Au-dela de 6 tentatives reseau echouees, la tache devient consultable
  /// mais n'est plus rejouee seule : elle evitera de peser sans fin sur la
  /// batterie et les donnees mobiles.
  static const int _essaisMax = 6;

  static int _aleatoire = 0;

  Box<String>? _boite;
  StreamSubscription<dynamic>? _reseauSouscription;
  final Map<String, Future<bool> Function(Map<String, dynamic>)> _handlers =
      <String, Future<bool> Function(Map<String, dynamic>)>{};
  final StreamController<int> _compteur = StreamController<int>.broadcast();
  Future<int>? _traitementEnCours;
  Future<void>? _vidageEnCours;
  bool _effacementEnCours = false;

  bool get pret => _boite != null && _boite!.isOpen;

  bool get ecouteActive => _reseauSouscription != null;

  Future<void> init() async {
    if (pret) return;
    try {
      await Hive.initFlutter();
      final chiffrement = await HiveSecurisee.instance.obtenirChiffrement();
      if (chiffrement == null) {
        throw StateError('Chiffrement Hive outbox indisponible');
      }
      try {
        _boite = await Hive.openBox<String>(
          _nomBoite,
          encryptionCipher: chiffrement,
        );
      } catch (e, stackTrace) {
        developer.log(
          'Ouverture de l\'outbox chiffrée impossible; réinitialisation de la boîte',
          error: e,
          stackTrace: stackTrace,
          name: 'OutboxService',
        );
        await Hive.deleteBoxFromDisk(_nomBoite);
        _boite = await Hive.openBox<String>(
          _nomBoite,
          encryptionCipher: chiffrement,
        );
      }
    } catch (e) {
      developer.log('Ouverture boite outbox', error: e, name: 'OutboxService');
    }
    _publier();
  }

  /// Ouvre la boite dans [chemin] au lieu de path_provider : utilisé par les
  /// tests unitaires uniquement (dans l'app, passer par [init]).
  @visibleForTesting
  Future<void> initPourTests(String chemin) async {
    Hive.init(chemin);
    _boite = await Hive.openBox<String>(
      _nomBoite,
      encryptionCipher: HiveSecurisee.chiffrementPourTests(),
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
    try {
      if (!pret) return;
      final payloadSecurise = Map<String, dynamic>.from(payload);
      if (_estOperationFinanciere(kind)) {
        final expiration = expiresAt?.toUtc();
        if (clientRequestId.trim().isEmpty || expiration == null) {
          developer.log(
            'Opération financière hors ligne refusée : clé ou échéance manquante',
            name: 'OutboxService',
          );
          return;
        }
        payloadSecurise['client_request_id'] = clientRequestId;
        payloadSecurise['_outbox_financial_key'] = clientRequestId;
        payloadSecurise['_outbox_expires_at'] = expiration.toIso8601String();
      }
      final entree = <String, dynamic>{
        'kind': kind,
        'req': clientRequestId,
        'p': payloadSecurise,
        'cree': DateTime.now().millisecondsSinceEpoch,
        'essais': 0,
        'dernier': 0,
      };
      await _boite!.put(clientRequestId, jsonEncode(entree));
    } catch (e) {
      developer.log('Ajout outbox $kind', error: e, name: 'OutboxService');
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
    try {
      return pret ? _boite!.length : 0;
    } catch (_) {
      return 0;
    }
  }

  /// Flux du nombre de demandes en attente (pour les rubans UI).
  Stream<int> get nombreAttenteStream => _compteur.stream;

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
    if (await reseauIndisponible()) return 0;
    final maintenant = DateTime.now().millisecondsSinceEpoch;
    final dues = <String, Map<String, dynamic>>{};
    try {
      for (final cle in _boite!.keys.cast<String>()) {
        final brut = _boite!.get(cle);
        if (brut == null) continue;
        final e = Map<String, dynamic>.from(jsonDecode(brut) as Map);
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
          continue;
        }
      }
      bool ok;
      try {
        ok = await handler(payload);
      } catch (e) {
        // Echec transitoire (reseau) : conserve, reessaie plus tard.
        developer.log('Rejeu differe $kind', error: e, name: 'OutboxService');
        await _incrementer(cle, e);
        continue;
      }
      if (ok) {
        try {
          await _boite!.delete(cle);
        } catch (_) {}
        consommees++;
      } else {
        // Echec metier definitif : on retire la tache.
        try {
          await _boite!.delete(cle);
        } catch (_) {}
        developer.log(
          'Tache $kind rejettee par le serveur (retiree)',
          name: 'OutboxService',
        );
      }
    }
    _publier();
    return consommees;
  }

  /// Demarre l'ecoute du reseau : chaque retour de connexion declenche le
  /// rejeu (avec un petit delai pour laisser Android finir son basculement).
  /// Un premier rejeu est aussi lance a l'ouverture : les demandes mises en
  /// file pendant une session precedente partent sans attendre un evenement
  /// de connectivite.
  void demarrer() {
    if (ecouteActive) return;
    try {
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

  Future<void> _incrementer(String cle, Object erreur) async {
    try {
      final brut = _boite!.get(cle);
      if (brut == null) return;
      final e = Map<String, dynamic>.from(jsonDecode(brut) as Map);
      e['essais'] = ((e['essais'] as num?)?.toInt() ?? 0) + 1;
      e['dernier'] = DateTime.now().millisecondsSinceEpoch;
      e['err'] = '$erreur'.length > 200
          ? '$erreur'.substring(0, 200)
          : '$erreur';
      await _boite!.put(cle, jsonEncode(e));
    } catch (e) {
      developer.log('Mise a jour outbox', error: e, name: 'OutboxService');
    }
    _publier();
  }

  void _publier() {
    if (_compteur.isClosed) return;
    _compteur.add(nombreEnAttente());
  }

  /// A appeler a la deconnexion : aucune demande d'un compte ne doit etre
  /// rejouee depuis le compte suivant sur le meme telephone.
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
