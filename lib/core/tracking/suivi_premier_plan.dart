import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/map/gps_adaptatif.dart';
import 'package:montotem/core/storage/session_securisee.dart';

/// Suivi de position « écran éteint » pour le prestataire en mission.
///
/// Un service Android au premier plan (notification persistante, type
/// `location`) garde un isolat Flutter en vie pendant la mission : la position
/// GPS continue d'être envoyée au serveur même écran éteint ou application en
/// arrière-plan, là où un simple `watchPosition` meurt dès que le système
/// gèle l'application.
///
/// L'isolat de tâche restaure la session Supabase depuis le stockage chiffré
/// ([SessionSecuriseeLecture]) : les RPC de position s'exécutent avec les
/// droits du compte connecté, la RLS reste la seule source de vérité.
/// iOS ne dispose pas de service au premier plan : la plateforme est ignorée,
/// le suivi y reste actif au premier plan uniquement.
class SuiviPremierPlan {
  SuiviPremierPlan._();

  static bool _initialise = false;

  static const int _serviceId = 20260415;

  static bool get _supporte =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Configuration de la notification et des options de service.
  /// À appeler une fois au démarrage (composition racine).
  static void init() {
    if (_initialise || !_supporte) return;
    _initialise = true;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'montotem_suivi',
        channelName: 'Suivi de mission',
        channelDescription:
            'Active pendant une mission : partage de la position au serveur, '
            'écran éteint.',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
        showBadge: false,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        allowWakeLock: true,
        allowAutoRestart: true,
        stopWithTask: false,
      ),
    );
  }

  /// Démarre (ou met à jour) le suivi pour la mission ou la course donnée.
  /// [type] : 'mission' ou 'ride' ; [id] : l'identifiant de la cible.
  static Future<void> demarrer({
    required String type,
    required String id,
  }) async {
    if (!_supporte) return;
    init();
    try {
      if (!(await FlutterForegroundTask.isRunningService)) {
        final resultat = await FlutterForegroundTask.startService(
          serviceId: _serviceId,
          serviceTypes: const [ForegroundServiceTypes.location],
          notificationTitle: 'MONTOTEM en mission',
          notificationText: 'Votre position reste partagée, même écran éteint.',
          callback: demarrerSuiviCallback,
        );
        if (resultat is ServiceRequestFailure) {
          throw resultat.error;
        }
      }
      final session = Supabase.instance.client.auth.currentSession;
      if (session == null) return;
      FlutterForegroundTask.sendDataToTask(
        jsonEncode({
          'type': type,
          'id': id,
          'url': const String.fromEnvironment('SUPABASE_URL'),
          'key':
              const String.fromEnvironment(
                'SUPABASE_PUBLISHABLE_KEY',
                defaultValue: '',
              ).isEmpty
              ? const String.fromEnvironment('SUPABASE_ANON_KEY')
              : const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
          'session': jsonEncode({
            'currentSession': session.toJson(),
            'expiresAt': session.expiresAt,
          }),
        }),
      );
    } catch (e) {
      developer.log(
        'Démarrage suivi premier plan',
        error: e,
        name: 'SuiviPremierPlan',
      );
    }
  }

  /// Arrête le service si aucun suivi n'est nécessaire (fin de mission).
  static Future<void> arreter() async {
    if (!_supporte || !_initialise) return;
    try {
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.stopService();
      }
    } catch (e) {
      developer.log(
        'Arrêt suivi premier plan',
        error: e,
        name: 'SuiviPremierPlan',
      );
    }
  }
}

/// Point d'entrée de l'isolat de tâche (nom de plus haut niveau exigé par le
/// package).
@pragma('vm:entry-point')
void demarrerSuiviCallback() {
  FlutterForegroundTask.setTaskHandler(SuiviTaskHandler());
}

/// Envoi fiable de la position depuis l'isolat de service.
class SuiviTaskHandler extends TaskHandler {
  /// Intervalle minimal entre deux envois de position au serveur.
  static const Duration _intervalleEnvoi = Duration(seconds: 5);

  SupabaseClient? _client;
  StreamSubscription<Position>? _gps;
  GpsAdaptatif? _adaptatif;
  String? _type;
  String? _id;
  DateTime _dernierEnvoi = DateTime.fromMillisecondsSinceEpoch(0);
  double? _dernierLat;
  double? _dernierLng;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onReceiveData(Object data) {
    try {
      final consigne = jsonDecode('$data') as Map<String, dynamic>;
      final type = '${consigne['type']}';
      final id = '${consigne['id']}';
      if (type == _type && id == _id && _gps != null) return;
      _type = type;
      _id = id;
      unawaited(_suivre(consigne));
    } catch (e) {
      developer.log('Consigne suivi illisible', error: e, name: 'Suivi');
    }
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    await _gps?.cancel();
    _gps = null;
    await _adaptatif?.arreter();
    _adaptatif = null;
    _client = null;
  }

  Future<void> _suivre(Map<String, dynamic> consigne) async {
    try {
      final url = '${consigne['url']}';
      final cle = '${consigne['key']}';
      final session = '${consigne['session']}';
      if (url.isEmpty || cle.isEmpty) return;

      _client ??= await _clientAuthentifie(url, cle, session);

      await _gps?.cancel();
      await _adaptatif?.arreter();
      // GPS adaptatif : haute précision en roulant (≈ 1 s), économie à
      // l'arrêt (battement 8 s) — la batterie du conducteur est précieuse
      // pendant une mission longue.
      final gps = GpsAdaptatif();
      _adaptatif = gps;
      _gps = gps.demarrer().listen(
        _envoyer,
        onError: (Object e) {
          developer.log('GPS suivi premier plan', error: e, name: 'Suivi');
        },
      );
    } catch (e) {
      developer.log(
        'Initialisation suivi premier plan',
        error: e,
        name: 'Suivi',
      );
    }
  }

  /// Restaure la session depuis le stockage chiffré puis renvoie un client
  /// authentifié : les RPC s'exécutent avec les droits du compte connecté.
  Future<SupabaseClient> _clientAuthentifie(
    String url,
    String cle,
    String session,
  ) async {
    await Supabase.initialize(
      url: url,
      publishableKey: cle,
      authOptions: const FlutterAuthClientOptions(
        localStorage: SessionSecuriseeLecture(),
        authFlowType: AuthFlowType.pkce,
      ),
    );
    final client = Supabase.instance.client;
    try {
      await client.auth.recoverSession(session);
    } catch (e) {
      developer.log(
        'Restauration session dans l\'isolat de suivi',
        error: e,
        name: 'Suivi',
      );
    }
    return client;
  }

  Future<void> _envoyer(Position p) async {
    final client = _client;
    final type = _type;
    final id = _id;
    if (client == null || type == null || type.isEmpty) return;
    if (id == null || id.isEmpty) return;

    final maintenant = DateTime.now();
    final memePosition =
        _dernierLat == p.latitude && _dernierLng == p.longitude;
    if (memePosition ||
        maintenant.difference(_dernierEnvoi) < _intervalleEnvoi) {
      return;
    }
    _dernierEnvoi = maintenant;
    _dernierLat = p.latitude;
    _dernierLng = p.longitude;
    try {
      if (type == 'ride') {
        await client.rpc(
          'update_ride_provider_position',
          params: {'p_ride': id, 'p_lat': p.latitude, 'p_lng': p.longitude},
        );
      } else {
        await client.rpc(
          'update_provider_position',
          params: {'p_mission': id, 'p_lat': p.latitude, 'p_lng': p.longitude},
        );
      }
    } catch (e) {
      // Réseau instable : la position suivante retentera ; rien ne bloque
      // le service, pas de file d'attente pour des points de trajet.
      developer.log('Envoi position suivi', error: e, name: 'Suivi');
    }
  }
}
