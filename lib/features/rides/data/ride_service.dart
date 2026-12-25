import 'dart:convert';

import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/offline/outbox_service.dart';
import 'package:montotem/core/offline/outbox_rpc_policy.dart';
import 'package:montotem/core/storage/local_cache.dart';
import 'package:montotem/features/rides/domain/ride_model.dart';

class RideException implements Exception {
  const RideException(this.message, {this.code});

  /// Message lisible, déjà en français.
  final String message;

  /// Code métier renvoyé par la base (ex. COURSE_EN_COURS), null si inconnu.
  final String? code;

  @override
  String toString() => message;
}

/// Courses (Zémidjan, Tricycle Fret) : tout passe par des fonctions SQL
/// sécurisées ; l'application ne modifie jamais la table directement.
class RideService {
  SupabaseClient get _sb => Supabase.instance.client;

  String? get currentUserId => _sb.auth.currentUser?.id;

  Future<T> _run<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (e) {
      throw RideException(_message(e), code: _code(e));
    } on RideException {
      rethrow;
    } catch (_) {
      throw const RideException(
        'Connexion impossible. Vérifiez votre réseau et réessayez.',
      );
    }
  }

  Future<void> _enregistrerOutbox({
    required String kind,
    required String clientRequestId,
    required Map<String, dynamic> payload,
  }) async {
    try {
      await OutboxService.instance.enregistrer(
        kind: kind,
        clientRequestId: clientRequestId,
        payload: payload,
      );
    } on OutboxException catch (e) {
      throw RideException(e.message);
    }
  }

  /// Cree une demande de course et retourne son identifiant. Hors ligne :
  /// la demande est rangee dans l'outbox et envoyee au retour du reseau.
  Future<String> creer({
    required RideKind kind,
    required LatLng depart,
    required LatLng arrivee,
    required RidePaymentMethod paiement,
    String? adresseDepart,
    String? adresseArrivee,
  }) async {
    if (await OutboxService.reseauIndisponible()) {
      final reference = OutboxService.nouvelleReference('ride');
      await _enregistrerOutbox(
        kind: 'create_ride',
        clientRequestId: reference,
        payload: {
          'serviceKind': kind.code,
          'latDepart': depart.latitude,
          'lngDepart': depart.longitude,
          'latArrivee': arrivee.latitude,
          'lngArrivee': arrivee.longitude,
          'paiement': paiement.code,
          'adresseDepart': adresseDepart,
          'adresseArrivee': adresseArrivee,
          'clientRequestId': reference,
        },
      );
      throw const RideException(
        'Hors ligne : votre demande est enregistrée. Elle sera envoyée '
        'automatiquement dès que le réseau revient.',
      );
    }
    return _creerDirecte(
      kind: kind,
      depart: depart,
      arrivee: arrivee,
      paiement: paiement,
      adresseDepart: adresseDepart,
      adresseArrivee: adresseArrivee,
    );
  }

  Future<String> _creerDirecte({
    required RideKind kind,
    required LatLng depart,
    required LatLng arrivee,
    required RidePaymentMethod paiement,
    String? adresseDepart,
    String? adresseArrivee,
  }) => _run(() async {
    final id = await _sb.rpc(
      'create_ride',
      params: {
        'p_service_kind': kind.code,
        'p_pickup_lat': depart.latitude,
        'p_pickup_lng': depart.longitude,
        'p_dropoff_lat': arrivee.latitude,
        'p_dropoff_lng': arrivee.longitude,
        'p_payment_method': paiement.code,
        'p_pickup_address': adresseDepart,
        'p_dropoff_address': adresseArrivee,
      },
    );
    return '$id';
  });

  /// Rejoue une creation de course mise en file hors ligne.
  /// true : course creee. false : refus metier definitif du serveur (la
  /// tache est retiree). Exception : echec reseau transitoire (reessai).
  Future<bool> rejouerCreation(Map<String, dynamic> p) async {
    try {
      await _sb.rpc(
        'create_ride',
        params: {
          'p_service_kind': p['serviceKind'],
          'p_pickup_lat': (p['latDepart'] as num).toDouble(),
          'p_pickup_lng': (p['lngDepart'] as num).toDouble(),
          'p_dropoff_lat': (p['latArrivee'] as num).toDouble(),
          'p_dropoff_lng': (p['lngArrivee'] as num).toDouble(),
          'p_payment_method': p['paiement'],
          'p_pickup_address': p['adresseDepart'],
          'p_dropoff_address': p['adresseArrivee'],
        },
      );
      return true;
    } on PostgrestException catch (e) {
      throw OutboxRpcFailure(
        rpc: 'create_ride',
        code: e.code,
        message: e.message,
      );
    }
  }

  /// Démarrage instantané : le détail de la course est mis en cache local
  /// à chaque succès réseau et relu dès l'écran suivant, avant toute
  /// connexion. Clé partagée avec les écrans de suivi.
  static String cleCacheCourse(String id) => 'course_$id';

  /// Dernière course connue en cache local, ou null. Lecture synchrone
  /// (boîte Hive déjà ouverte au bootstrap) : l'écran de suivi du travailleur
  /// s'affiche en moins de 500 ms, même réseau coupé.
  Ride? detailsDepuisCache(String id) {
    final brut = LocalCache.instance.lire(cleCacheCourse(id));
    if (brut == null) return null;
    try {
      return Ride.fromJson(Map<String, dynamic>.from(jsonDecode(brut) as Map));
    } catch (_) {
      return null;
    }
  }

  Future<Ride> details(String id) => _run(() async {
    final cle = cleCacheCourse(id);
    try {
      final data = await _sb.rpc('ride_details', params: {'p_id': id});
      if (data is! Map) throw const RideException('Course introuvable.');
      final map = Map<String, dynamic>.from(data);
      // Écriture au fil de l'eau : le prochain affichage part du cache.
      await LocalCache.instance.ecrire(cle, jsonEncode(map));
      return Ride.fromJson(map);
    } on RideException {
      rethrow;
    } catch (_) {
      // Hors ligne ou réseau instable : rendu depuis le dernier état connu.
      final brut = LocalCache.instance.lire(cle);
      if (brut == null) rethrow;
      return Ride.fromJson(Map<String, dynamic>.from(jsonDecode(brut) as Map));
    }
  });

  /// Course non terminée du client connecté, ou null s'il n'en a aucune.
  Future<Ride?> courseActiveClient() async {
    final uid = currentUserId;
    final liste = await mesCourses();
    for (final r in liste) {
      if (r.clientId == uid && !r.status.termine) return r;
    }
    return null;
  }

  /// Historique du client ou du conducteur connecté (100 dernières courses).
  Future<List<Ride>> mesCourses() => _run(() async {
    final data = await _sb.rpc('my_rides');
    return (data as List)
        .whereType<Map<String, dynamic>>()
        .map((e) => Ride.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  });

  /// action : accept | arrived | start | complete | cancel.
  /// Retourne le nouveau statut. Hors ligne : l'action est rangée dans
  /// l'outbox (clé unique par action : idempotence au rejeu) et partira au
  /// retour du réseau ; le statut retourné est alors inconnu.
  Future<String> action(
    String id,
    String action, {
    int? tarifFcfa,
    String? motif,
  }) async {
    if (await OutboxService.reseauIndisponible()) {
      await _enregistrerOutbox(
        kind: 'ride_action',
        clientRequestId: OutboxService.cleAction('ride', id, action),
        payload: {
          'id': id,
          'action': action,
          'tarifFcfa': tarifFcfa,
          'motif': motif,
        },
      );
      throw const RideException(
        'Hors ligne : votre action est enregistrée. Elle sera envoyée '
        'automatiquement dès que le réseau revient.',
      );
    }
    return _run(() async {
      final statut = await _sb.rpc(
        'ride_action',
        params: {
          'p_ride': id,
          'p_action': action,
          'p_fare': tarifFcfa,
          'p_reason': motif,
        },
      );
      return '$statut';
    });
  }

  /// Rejoue une action de course mise en file hors ligne.
  /// true : consommée. false : refus métier définitif du serveur (la tâche
  /// est retirée). Exception : échec réseau transitoire (réessai).
  Future<bool> rejouerAction(Map<String, dynamic> p) async {
    try {
      await _sb.rpc(
        'ride_action',
        params: {
          'p_ride': p['id'],
          'p_action': p['action'],
          'p_fare': (p['tarifFcfa'] as num?)?.toInt(),
          'p_reason': p['motif'],
        },
      );
      return true;
    } on PostgrestException catch (e) {
      throw OutboxRpcFailure(
        rpc: 'ride_action',
        code: e.code,
        message: e.message,
      );
    }
  }

  /// Envoie la position du conducteur ; retourne le statut courant.
  Future<String> envoyerPosition(String id, double lat, double lng) =>
      _run(() async {
        final statut = await _sb.rpc(
          'update_ride_provider_position',
          params: {'p_ride': id, 'p_lat': lat, 'p_lng': lng},
        );
        return '$statut';
      });

  /// Confirme la fin de course avec le code a 6 chiffres transmis par le
  /// client. Retourne le nouveau statut ('completed'). Hors ligne : mise en
  /// file (clé unique par course) et envoi au retour du réseau.
  Future<String> confirmerFin(String id, String code) async {
    if (await OutboxService.reseauIndisponible()) {
      await _enregistrerOutbox(
        kind: 'ride_confirm_otp',
        clientRequestId: OutboxService.cleAction('ride', id, 'confirm-otp'),
        payload: {'id': id, 'code': code},
      );
      throw const RideException(
        'Hors ligne : la confirmation est enregistrée. Elle sera envoyée '
        'automatiquement dès que le réseau revient.',
      );
    }
    return _run(() async {
      final statut = await _sb.rpc(
        'ride_confirm_otp',
        params: {'p_ride': id, 'p_code': code},
      );
      return '$statut';
    });
  }

  /// Rejoue une confirmation de fin de course mise en file hors ligne.
  /// Même contrat que [rejouerAction].
  Future<bool> rejouerConfirmationFin(Map<String, dynamic> p) async {
    try {
      await _sb.rpc(
        'ride_confirm_otp',
        params: {'p_ride': p['id'], 'p_code': p['code']},
      );
      return true;
    } on PostgrestException catch (e) {
      throw OutboxRpcFailure(
        rpc: 'ride_confirm_otp',
        code: e.code,
        message: e.message,
      );
    }
  }

  /// Avis de fin de course (étoiles 1-5, commentaire de 500 caractères
  /// maximum). Le serveur valide course terminée, client et unicité, crédite
  /// les points d'étoiles et recalcule la note du conducteur. Retourne les
  /// points gagnés. Hors ligne : mise en file (clé unique par avis) et envoi
  /// au retour du réseau ; les points ne sont alors pas connus (0).
  Future<int> laisserAvis(String id, int etoiles, String? commentaire) async {
    if (await OutboxService.reseauIndisponible()) {
      await _enregistrerOutbox(
        kind: 'ride_avis',
        clientRequestId: OutboxService.cleAction('ride', id, 'avis'),
        payload: {'id': id, 'etoiles': etoiles, 'commentaire': commentaire},
      );
      throw const RideException(
        'Hors ligne : votre avis est enregistré. Il sera envoyé '
        'automatiquement dès que le réseau revient.',
      );
    }
    return _run(() async {
      final r = await _sb.rpc(
        'submit_ride_review',
        params: {'p_ride': id, 'p_stars': etoiles, 'p_comment': commentaire},
      );
      return (r is Map ? (r['points'] as num?)?.toInt() : null) ?? 0;
    });
  }

  /// Rejoue un avis de course mis en file hors ligne. Même contrat que
  /// [rejouerCreation] : true consommée, false refus définitif, exception
  /// échec réseau transitoire.
  Future<bool> rejouerAvis(Map<String, dynamic> p) async {
    try {
      await _sb.rpc(
        'submit_ride_review',
        params: {
          'p_ride': p['id'],
          'p_stars': (p['etoiles'] as num?)?.toInt(),
          'p_comment': p['commentaire'],
        },
      );
      return true;
    } on PostgrestException catch (e) {
      throw OutboxRpcFailure(
        rpc: 'submit_ride_review',
        code: e.code,
        message: e.message,
      );
    }
  }

  /// Courses ouvertes autour du conducteur (vide s'il est bloqué).
  Future<List<NearbyRide>> proches({
    required double lat,
    required double lng,
    double rayonKm = 5,
  }) => _run(() async {
    final data = await _sb.rpc(
      'rides_nearby',
      params: {'p_lat': lat, 'p_lng': lng, 'p_radius_km': rayonKm},
    );
    return (data as List)
        .whereType<Map<String, dynamic>>()
        .map((e) => NearbyRide.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  });

  /// Écoute une course précise (filtre serveur eq id) et signale
  /// [onAbonne] à chaque (re)souscription : le rafraîchissement lancé là
  /// remplace le polling périodique, y compris après une coupure réseau que
  /// Realtime vient de combler.
  RealtimeChannel ecouterCourse(
    String id,
    void Function() onChange, {
    void Function()? onAbonne,
  }) {
    final canal = _sb.channel('ride-$id');
    canal
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'rides',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: id,
          ),
          callback: (_) => onChange(),
        )
        .subscribe((status, _) {
          if (status == RealtimeSubscribeStatus.subscribed) onAbonne?.call();
        });
    return canal;
  }

  /// Toutes mes courses (la RLS filtre côté serveur). [colonneUtilisateur]
  /// ('client_id' ou 'provider_id') pose en plus un filtre serveur sur
  /// l'identifiant : Realtime ne livre plus que les changements des lignes de
  /// l'utilisateur, au lieu d'évaluer toute la table pour ce client.
  RealtimeChannel ecouterMesCourses(
    void Function() onChange, {
    String? colonneUtilisateur,
  }) {
    final uid = currentUserId;
    final canal = _sb.channel('my-rides-${uid ?? 'anon'}');
    canal.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'rides',
      filter: colonneUtilisateur == null || uid == null
          ? null
          : PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: colonneUtilisateur,
              value: uid,
            ),
      callback: (_) => onChange(),
    );
    return canal.subscribe();
  }

  Future<void> arreter(RealtimeChannel canal) async {
    try {
      await _sb.removeChannel(canal);
    } catch (_) {}
  }

  static const List<String> _codes = [
    'NON_CONNECTE',
    'COURSE_EN_COURS',
    'WALLET_BLOQUE',
    'COMPTE_SUSPENDU',
    'PRESTATAIRE_NON_ACTIF',
    'SERVICE_INCOMPATIBLE',
    'MOMO_NON_CONFIGURE',
    'TROP_LOIN',
    'POSITION_INCONNUE',
    'POSITION_INVALIDE',
    'TARIF_INVALIDE',
    'PAIEMENT_INVALIDE',
    'SERVICE_INVALIDE',
    'STATUT_INVALIDE',
    'INTERDIT',
    'INTROUVABLE',
    'OTP_INVALIDE',
    'OTP_EXPIRE',
    'OTP_EPUISE',
    'OTP_INTROUVABLE',
  ];

  String? _code(PostgrestException e) {
    for (final c in _codes) {
      if (e.message.contains(c)) return c;
    }
    return null;
  }

  String _message(PostgrestException e) {
    final m = e.message;
    if (m.contains('NON_CONNECTE')) return 'Session expirée. Reconnectez-vous.';
    if (m.contains('COURSE_EN_COURS')) {
      return 'Vous avez déjà une course en cours. Terminez-la ou annulez-la.';
    }
    if (m.contains('WALLET_BLOQUE')) {
      return 'Votre wallet est bloqué : rechargez-le pour accepter des courses.';
    }
    if (m.contains('COMPTE_SUSPENDU')) {
      return 'Votre compte est suspendu. Contactez le support MONTOTEM.';
    }
    if (m.contains('PRESTATAIRE_NON_ACTIF')) {
      return 'Votre compte doit être validé pour recevoir des courses.';
    }
    if (m.contains('SERVICE_INCOMPATIBLE')) {
      return 'Cette course ne correspond pas à votre type de service.';
    }
    if (m.contains('MOMO_NON_CONFIGURE')) {
      return 'Cette course est payée en Mobile Money : enregistrez d\'abord '
          'votre numéro de réception correspondant.';
    }
    if (m.contains('TROP_LOIN')) {
      return 'Rapprochez-vous du point de départ (moins de 500 m).';
    }
    if (m.contains('POSITION_INCONNUE')) {
      return 'Position GPS introuvable. Activez la localisation.';
    }
    if (m.contains('POSITION_INVALIDE')) return 'Position invalide.';
    if (m.contains('TARIF_INVALIDE')) {
      return 'Prix invalide (au maximum 50 % de plus que le prix convenu).';
    }
    if (m.contains('PAIEMENT_INVALIDE')) return 'Mode de paiement invalide.';
    if (m.contains('SERVICE_INVALIDE')) return 'Type de service invalide.';
    if (m.contains('OTP_INTROUVABLE')) {
      return 'Aucun code actif : générez un nouveau code.';
    }
    if (m.contains('OTP_INVALIDE')) {
      return 'Code incorrect. Demandez-le à nouveau au client.';
    }
    if (m.contains('OTP_EXPIRE')) {
      return 'Code expiré : terminez à nouveau la course pour un nouveau code.';
    }
    if (m.contains('OTP_EPUISE')) {
      return 'Trop d\'essais : terminez à nouveau la course pour un nouveau code.';
    }
    if (m.contains('STATUT_INVALIDE')) {
      return 'Cette action n\'est plus possible : la course a changé.';
    }
    if (m.contains('INTERDIT')) return 'Action non autorisée.';
    if (m.contains('INTROUVABLE')) return 'Course introuvable.';
    return 'Opération impossible. Réessayez.';
  }
}
