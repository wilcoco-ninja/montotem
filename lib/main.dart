import 'dart:async';
import 'dart:developer' as developer;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart'; // ✅ corrigé
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/accessibility/accessibility_controller.dart';
import 'core/constants/app_constants.dart';
import 'core/flavor/app_flavor.dart'; // ✅ ajouté
import 'core/notifications/push_service.dart';
import 'core/offline/outbox_service.dart';
import 'core/payments/kkiapay_gateway.dart';
import 'core/payments/moneroo_gateway.dart';
import 'core/payments/payment_gateway.dart';
import 'core/power/power_mode_controller.dart';
import 'core/router/app_router.dart';
import 'core/state/machine_etats.dart';
import 'core/storage/local_cache.dart';
import 'core/storage/session_securisee.dart';
import 'core/tracking/suivi_premier_plan.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/app_logger.dart';
import 'core/widgets/sos_button.dart';
import 'core/theme/space_scope.dart';
import 'core/widgets/survival_shell.dart';
import 'features/emergency/data/emergency_numbers_repository.dart';
import 'features/emergency/data/emergency_places_repository.dart';
import 'features/provider/data/pro_documents_service.dart';
import 'features/provider/data/pro_stock_service.dart';
import 'features/provider/data/pro_compte_service.dart';
import 'features/requests/data/mission_service.dart';
import 'features/weather/application/weather_provider.dart';
import 'features/rides/data/ride_service.dart';

/// ✅ Nouveau : point d'entrée commun aux 3 apps (client / driver / pro).
/// Fixe le flavor AVANT tout accès à AppRouter.router.
Future<void> bootstrap(AppFlavor flavor) async {
  AppFlavor.current = flavor;
  await runMonTotemApp();
}

/// Règles du protocole nuit définies dans le backoffice (app_config :
/// `nuit_debut_heure` / `nuit_fin_heure`). Jamais bloquante : hors ligne ou
/// en cas d'erreur, la fenêtre par défaut 21 h – 5 h reste active.
Future<void> _chargerReglesNuit() async {
  try {
    final lignes = await Supabase.instance.client
        .from('app_config')
        .select('key, value_int')
        .inFilter('key', ['nuit_debut_heure', 'nuit_fin_heure']);
    int? debut;
    int? fin;
    for (final l in lignes) {
      final v = (l['value_int'] as num?)?.toInt();
      if (v == null) continue;
      if (l['key'] == 'nuit_debut_heure') debut = v;
      if (l['key'] == 'nuit_fin_heure') fin = v;
    }
    if (debut != null && fin != null) ModeNuit.regler(debut, fin);
  } catch (_) {
    // Silencieux : le protocole par défaut reste actif.
  }
}

/// Ancien `main()` renommé pour éviter le conflit avec les fichiers
/// `main_client.dart` / `main_driver.dart` / `main_pro.dart`.
Future<void> runMonTotemApp() async {
  await runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();

      // Portrait verrouillé sur toute l'application : les écrans MonTotem
      // sont conçus en vertical (aucun besoin explicite de paysage). Evite
      // les mises en page cassées en rotation sur téléphones et pliables.
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
      // Edge-to-edge Android : l'app dessine sous la barre d'état et la
      // barre de gestes (encoches gérées par SafeArea dans les écrans).
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

      ErrorWidget.builder = (FlutterErrorDetails details) {
        if (kReleaseMode) return const SizedBox.shrink();
        return _InlineErrorBox(details: details);
      };

      FlutterError.onError = (FlutterErrorDetails details) {
        FlutterError.presentError(details);
        developer.log(
          'FlutterError: ${details.exceptionAsString()}',
          error: details.exception,
          stackTrace: details.stack,
          name: 'Main',
        );
      };

      String? startupError;
      bool envLoaded = false;

      try {
        await dotenv.load(fileName: 'assets/.env');
        AppLog.info('Main', '.env chargé depuis assets/');
        envLoaded = true;
      } catch (e) {
        AppLog.erreur('Main', 'Échec assets/.env', e);
      }

      if (!envLoaded && kIsWeb) {
        try {
          await dotenv.load(fileName: '.env');
          AppLog.info('Main', '.env chargé depuis web/');
          envLoaded = true;
        } catch (e) {
          AppLog.erreur('Main', 'Échec web/.env', e);
        }
      }

      if (!envLoaded) {
        startupError =
            'Impossible de charger le fichier .env.\n\n'
            'Assurez-vous que :\n'
            '1. Le fichier existe à assets/.env\n'
            '2. Il est déclaré dans pubspec.yaml sous "assets:"\n'
            '3. Il contient SUPABASE_URL et SUPABASE_ANON_KEY';
      }

      if (startupError == null) {
        try {
          final url = dotenv.env['SUPABASE_URL'];
          final key =
              dotenv.env['SUPABASE_ANON_KEY'] ??
              dotenv.env['SUPABASE_PUBLISHABLE_KEY'];

          if (url == null || url.isEmpty || key == null || key.isEmpty) {
            startupError =
                'SUPABASE_URL ou SUPABASE_ANON_KEY manquant dans assets/.env.';
          } else {
            await Supabase.initialize(
              url: url,
              publishableKey: key,
              authOptions: const FlutterAuthClientOptions(
                localStorage: SessionSecuriseeLecture(),
                authFlowType: AuthFlowType.pkce,
              ),
            );
            AppLog.info('Main', 'Supabase initialisé : $url');
          }
        } catch (e, stackTrace) {
          developer.log(
            'Erreur initialisation Supabase',
            error: e,
            stackTrace: stackTrace,
            name: 'Main',
          );
          startupError = 'Impossible d\'initialiser Supabase : $e';
        }
      }

      if (startupError == null) {
        try {
          await EmergencyNumbersRepository.instance.init();
          unawaited(EmergencyPlacesRepository.instance.charger());
        } catch (e, stackTrace) {
          developer.log(
            'Erreur chargement données urgence',
            error: e,
            stackTrace: stackTrace,
            name: 'Main',
          );
        }
      }

      if (startupError == null) {
        try {
          SuiviPremierPlan.init();
        } catch (e, stackTrace) {
          developer.log(
            'Erreur initialisation suivi premier plan',
            error: e,
            stackTrace: stackTrace,
            name: 'Main',
          );
        }
      }

      if (startupError == null) {
        // Le push ne doit pas retarder le premier rendu (< 500 ms) :
        // initialisation en tâche de fond, erreurs journalisées.
        unawaited(
          PushService.instance.init().then(
            (_) {},
            onError: (Object e, StackTrace s) {
              developer.log(
                'Erreur initialisation PushService',
                error: e,
                stackTrace: s,
                name: 'Main',
              );
            },
          ),
        );
      }

      if (startupError == null) {
        try {
          await LocalCache.instance.init();
          await OutboxService.instance.init();
          final rides = RideService();
          final missions = MissionService();
          OutboxService.instance
            ..enregistrerHandler('create_ride', rides.rejouerCreation)
            ..enregistrerHandler('create_mission', missions.rejouerCreation)
            ..enregistrerHandler('ride_action', rides.rejouerAction)
            ..enregistrerHandler(
              'ride_confirm_otp',
              rides.rejouerConfirmationFin,
            )
            ..enregistrerHandler('ride_avis', rides.rejouerAvis)
            ..enregistrerHandler('mission_action', missions.rejouerAgir)
            ..enregistrerHandler('mission_cancel', missions.rejouerAnnulation)
            ..enregistrerHandler('mission_avis', missions.rejouerAvis)
            // Messages de mission écrits hors ligne : partent au retour
            // du réseau (signal minimal, file d'attente locale).
            ..enregistrerHandler('mission_message', missions.rejouerMessage)
            // Justificatifs du profil pro (phase R3) : idempotents côté
            // serveur par client_request_id.
            ..enregistrerHandler(
              ProDocumentsService.kindOutbox,
              ProDocumentsService.rejouerDocument,
            )
            // Stock de pièces du profil étendu (phase R6) : définition
            // d'étagère et utilisation sur mission, idempotents côté serveur
            // par client_request_id. Un refus définitif (stock insuffisant…)
            // retire la tâche et le pro est informé au prochain écran.
            ..enregistrerHandler(
              ProStockService.kindOutboxStock,
              ProStockService.rejouerStock,
            )
            ..enregistrerHandler(
              ProStockService.kindOutboxUtilisation,
              ProStockService.rejouerUtilisation,
            )
            // Dossier d'inscription (phase R7 A+B) : soumission idempotente
            // côté serveur par client_request_id. Un refus définitif (dossier
            // refusé, compte suspendu…) retire la tâche.
            ..enregistrerHandler(
              ProCompteService.kindOutboxDossier,
              ProCompteService.rejouerDossier,
            );
          OutboxService.instance.demarrer();
          // Règles du protocole nuit pilotables depuis le backoffice
          // (app_config : nuit_debut_heure / nuit_fin_heure). Silencieux :
          // le défaut 21 h – 5 h reste actif si la lecture échoue.
          await _chargerReglesNuit();
        } catch (e, stackTrace) {
          developer.log(
            'Erreur initialisation stockage local / outbox',
            error: e,
            stackTrace: stackTrace,
            name: 'Main',
          );
        }
      }

      runApp(
        startupError != null
            ? _StartupErrorApp(message: startupError)
            : MultiProvider(
                providers: [
                  ChangeNotifierProvider(
                    create: (_) => AccessibilityController()..load(),
                  ),
                  ChangeNotifierProvider(
                    create: (_) => PowerModeController()..demarrer(),
                  ),
                  ChangeNotifierProvider(create: (_) => WeatherProvider()),
                  Provider<PaymentGatewayRegistry>(
                    create: (_) => PaymentGatewayRegistry(
                      gateways: {
                        PaymentProvider.kkiapay: KkiapayGateway(),
                        PaymentProvider.moneroo: MonerooGateway.creerDefaut(),
                      },
                      providerByCountry: {'BJ': PaymentProvider.moneroo},
                      fallback: PaymentProvider.moneroo,
                    ),
                  ),
                ],
                child: const MonTotemApp(),
              ),
      );
    },
    (error, stackTrace) {
      developer.log(
        'Unhandled async error in runZonedGuarded',
        error: error,
        stackTrace: stackTrace,
        name: 'Main',
      );
    },
  );
}

class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.trackpad,
  };
}

class MonTotemApp extends StatelessWidget {
  const MonTotemApp({super.key});

  static const double _maxContentWidth = 1280;

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.system,
      routerConfig: AppRouter.router,
      scrollBehavior: const _AppScrollBehavior(),
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final power = context.watch<PowerModeController>();
        final a11y = context.watch<AccessibilityController>();
        final router = AppRouter.router;

        // Le thème suit l'espace de la route affichée : client (lagune),
        // driver (cockpit jaune), pro (atelier orange), admin (console).
        final Widget routed = SpaceThemed(
          router: router,
          child: child ?? const SizedBox.shrink(),
        );

        // Le bouton SOS flottant concerne ceux qui circulent : client et
        // conducteur. Les univers atelier (pro) et console (admin) en sont
        // dépourvus, comme un back-office professionnel.
        final sosVisible =
            AppFlavor.current == AppFlavor.client ||
            AppFlavor.current == AppFlavor.driver;

        return MediaQuery(
          data: media.copyWith(
            disableAnimations: media.disableAnimations || power.ecoActive,
            textScaler: scalerContraint(media.textScaler, a11y.factor),
          ),
          child: sosVisible
              ? SosOverlay(
                  routerListenable: router.routerDelegate,
                  currentPath: () =>
                      router.routerDelegate.currentConfiguration.uri.path,
                  onSos: () => router.push('/sos'),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: _maxContentWidth,
                      ),
                      child: SurvivalShell(
                        onOpenKit: () => router.push('/survie'),
                        child: routed,
                      ),
                    ),
                  ),
                )
              : Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: _maxContentWidth,
                    ),
                    child: SurvivalShell(
                      onOpenKit: () => router.push('/survie'),
                      child: routed,
                    ),
                  ),
                ),
        );
      },
    );
  }
}

class _StartupErrorApp extends StatelessWidget {
  const _StartupErrorApp({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: AppColors.erreurFond,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.error_outline,
                    size: 64,
                    color: AppColors.emergency,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Erreur au démarrage',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 14, height: 1.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InlineErrorBox extends StatelessWidget {
  const _InlineErrorBox({required this.details});
  final FlutterErrorDetails details;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      color: AppColors.erreurFond,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.error_outline, color: AppColors.emergency, size: 18),
              SizedBox(width: 6),
              Text(
                'Erreur d\'affichage',
                style: TextStyle(
                  color: AppColors.emergency,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            details.exceptionAsString(),
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.textSecondaryLight,
            ),
          ),
        ],
      ),
    );
  }
}
