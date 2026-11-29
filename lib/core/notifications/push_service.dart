import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/router/app_router.dart';

/// Gestionnaire des messages FCM reçus application fermée ou en arrière-plan
/// (fonction de plus haut niveau exigée par firebase_messaging).
///
/// Les alertes envoyées par les Edge Functions portent toujours un bloc
/// `notification` (titre + corps) : c'est le système qui l'affiche dans la
/// barre d'état, même quand l'application est tuée. Ce handler ne fait que
/// journaliser ; au toucher, [FirebaseMessaging.getInitialMessage] rouvre
/// l'écran concerné au premier plan.
@pragma('vm:entry-point')
Future<void> surMessageArrierePlan(RemoteMessage message) async {
  developer.log(
    'FCM arriere-plan : ${message.data['type'] ?? 'sans type'}',
    name: 'PushService',
  );
}

/// Alertes MONTOTEM, double canal :
///
/// 1. FCM (`firebase_messaging`) : livraison fiable y compris application en
///    arrière-plan ou fermée. Le jeton d'appareil est enregistré dans
///    `public.device_tokens` via la RPC `register_device_token` (côté serveur,
///    les Edge Functions `send-push` / `push-notify` livrent via FCM HTTP v1).
/// 2. Supabase Realtime : filet de sécurité au premier plan, chaque ligne
///    insérée dans `public.notifications` (la RLS ne livre que celles du
///    compte connecté) s'affiche en notification locale.
///
/// Au toucher d'une notification, l'écran concerné s'ouvre selon le rôle.
class PushService {
  PushService._();
  static final PushService instance = PushService._();

  static const AndroidNotificationChannel _canal = AndroidNotificationChannel(
    'montotem_default',
    'Alertes MONTOTEM',
    description: 'Demandes, arrivée du dépanneur, paiements et messages.',
    importance: Importance.high,
  );

  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  SupabaseClient get _sb => Supabase.instance.client;

  bool _initialise = false;
  bool _firebasePrete = false;
  String? _role;
  RealtimeChannel? _flux;

  Future<void> init() async {
    if (_initialise || kIsWeb) return;
    _initialise = true;

    await _preparerLocal();
    unawaited(_preparerFirebase());

    _sb.auth.onAuthStateChange.listen((s) {
      if (s.event == AuthChangeEvent.signedOut) {
        _role = null;
        unawaited(_arreter());
      } else if (s.session != null &&
          (s.event == AuthChangeEvent.signedIn ||
              s.event == AuthChangeEvent.initialSession)) {
        unawaited(_activer());
      }
    });
    if (_sb.auth.currentSession != null) unawaited(_activer());
  }

  Future<void> _preparerLocal() async {
    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      ),
      onDidReceiveNotificationResponse: (reponse) {
        final p = reponse.payload;
        if (p == null || p.isEmpty) return;
        try {
          unawaited(_ouvrir(Map<String, dynamic>.from(jsonDecode(p) as Map)));
        } catch (_) {}
      },
    );
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_canal);
  }

  /// Prépare FCM : l'application Android embarque `google-services.json` et le
  /// plugin Gradle associé, `Firebase.initializeApp()` lit donc sa
  /// configuration sans fichier Dart généré. iOS ou toute plateforme sans
  /// configuration bascule proprement sur le canal Realtime seul.
  Future<void> _preparerFirebase() async {
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(surMessageArrierePlan);
      FirebaseMessaging.onMessage.listen(_afficherFcm);
      FirebaseMessaging.onMessageOpenedApp.listen(
        (m) => unawaited(_ouvrir(m.data)),
      );
      final initiale = await FirebaseMessaging.instance.getInitialMessage();
      if (initiale != null) unawaited(_ouvrir(initiale.data));
      _firebasePrete = true;
    } catch (e) {
      developer.log(
        'FCM indisponible, alertes Realtime seules',
        error: e,
        name: 'PushService',
      );
    }
  }

  /// Demande la permission, écoute les notifications du compte et publie le
  /// jeton FCM de l'appareil pour le compte connecté.
  Future<void> _activer() async {
    try {
      await _local
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
      await _local
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, badge: true, sound: true);

      await _arreter();
      _flux = _sb
          .channel('notifications_live')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'notifications',
            callback: (payload) => _afficher(payload.newRecord),
          )
          .subscribe();

      if (_firebasePrete) {
        try {
          await FirebaseMessaging.instance.requestPermission(
            alert: true,
            badge: true,
            sound: true,
          );
        } catch (_) {}
        await _publierJeton();
      }
    } catch (e) {
      developer.log('activation alertes', error: e, name: 'PushService');
    }
  }

  /// Enregistre le jeton FCM courant dans `device_tokens` pour le compte
  /// connecté. Rejoué à chaque connexion : l'appareil suit le dernier compte.
  /// L'écoute du renouvellement du jeton est posée une seule fois.
  Future<void> _publierJeton() async {
    if (!_firebasePrete || _sb.auth.currentUser == null) return;
    try {
      final jeton = await FirebaseMessaging.instance.getToken();
      if (jeton != null) await _republierJeton(jeton);
      FirebaseMessaging.instance.onTokenRefresh.listen(
        (nouveau) => unawaited(_republierJeton(nouveau)),
      );
    } catch (e) {
      developer.log('enregistrement jeton FCM', error: e, name: 'PushService');
    }
  }

  Future<void> _republierJeton(String jeton) async {
    if (!_firebasePrete || _sb.auth.currentUser == null) return;
    try {
      await _sb.rpc(
        'register_device_token',
        params: {
          'p_token': jeton,
          'p_platform': defaultTargetPlatform == TargetPlatform.iOS
              ? 'ios'
              : 'android',
        },
      );
    } catch (e) {
      developer.log('republication jeton FCM', error: e, name: 'PushService');
    }
  }

  Future<void> _arreter() async {
    final f = _flux;
    _flux = null;
    if (f != null) {
      try {
        await _sb.removeChannel(f);
      } catch (_) {}
    }
  }

  Future<void> desinscrire() async {
    if (!_initialise) return;
    await _arreter();
  }

  void _afficherFcm(RemoteMessage m) {
    final n = m.notification;
    final titre = (n?.title ?? '${m.data['title'] ?? ''}').trim();
    if (titre.isEmpty) return;
    _afficherLocale(
      titre: titre,
      corps: n?.body ?? '${m.data['body'] ?? ''}',
      data: m.data,
    );
  }

  void _afficher(Map<String, dynamic> n) {
    final titre = '${n['title'] ?? ''}'.trim();
    if (titre.isEmpty) return;
    final payload = n['payload'];
    final data = <String, dynamic>{
      'type': n['type'],
      if (payload is Map) ...Map<String, dynamic>.from(payload),
    };
    _afficherLocale(titre: titre, corps: n['body'] as String?, data: data);
  }

  void _afficherLocale({
    required String titre,
    String? corps,
    required Map<String, dynamic> data,
  }) {
    unawaited(
      _local.show(
        id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        title: titre,
        body: corps,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _canal.id,
            _canal.name,
            channelDescription: _canal.description,
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentSound: true,
            presentBadge: true,
          ),
        ),
        payload: jsonEncode(data),
      ),
    );
  }

  Future<void> _ouvrir(Map<String, dynamic> data) async {
    final route = await _routePour(data);
    if (route == null) return;
    AppRouter.router.push(route);
  }

  Future<String?> _routePour(Map<String, dynamic> d) async {
    final type = '${d['type'] ?? ''}';
    final missionId = d['mission_id'] == null ? '' : '${d['mission_id']}';
    final rideId = d['ride_id'] == null ? '' : '${d['ride_id']}';

    if (rideId.isNotEmpty) {
      return switch (await _roleActuel()) {
        'provider' => '/provider/rides/$rideId',
        'admin' => '/admin/control',
        _ => '/rides/$rideId',
      };
    }
    if (missionId.isNotEmpty) {
      return switch (await _roleActuel()) {
        'provider' => '/provider/mission/$missionId',
        'admin' => '/admin/control',
        _ => '/mes-demandes/$missionId',
      };
    }
    return switch (type) {
      'provider_approved' ||
      'provider_rejected' ||
      'provider_pending' => '/provider/profile',
      'subscription_approved' ||
      'subscription_rejected' => '/provider/subscription',
      'provider_registration' || 'identity_submitted' => '/admin/providers',
      'payment_declared' => '/admin/control?tab=2',
      'provider_reported' => '/admin/control?tab=3',
      _ => null,
    };
  }

  Future<String?> _roleActuel() async {
    if (_role != null) return _role;
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return null;
    try {
      final row = await _sb
          .from('profiles')
          .select('role')
          .eq('id', uid)
          .maybeSingle();
      _role = row?['role'] as String?;
    } catch (_) {}
    return _role;
  }
}
