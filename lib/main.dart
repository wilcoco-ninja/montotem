import 'dart:async';
import 'dart:developer' as developer;
import 'dart:ui' show PointerDeviceKind;

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter/foundation.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart'; // ✅ corrigé

import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/accessibility/accessibility_controller.dart';
import 'core/bootstrap/bootstrap_contracts.dart';
import 'core/constants/app_constants.dart';
import 'core/flavor/app_flavor.dart'; // ✅ ajouté
import 'core/map/tuiles_osm.dart';
import 'core/notifications/push_service.dart';
import 'core/offline/outbox_handler_registration.dart';
import 'core/offline/outbox_service.dart';
import 'core/power/power_mode_controller.dart';
import 'core/router/app_router.dart';
import 'core/state/machine_etats.dart';
import 'core/storage/local_cache.dart';
import 'core/storage/session_securisee.dart';
import 'core/tracking/suivi_premier_plan.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/space_scope.dart';
import 'core/localization/app_localizations.dart';
import 'core/utils/app_request_timeout.dart';
import 'core/utils/app_logger.dart';
import 'core/widgets/sos_button.dart';
import 'core/widgets/bandeau_etat_reseau.dart';
import 'core/widgets/outbox_notification_host.dart';
import 'core/widgets/survival_shell.dart';

/// Bootstrap partagé : les apps lui injectent leurs routes et services.
Future<void> bootstrap(
  AppFlavor flavor, {
  required List<RouteBase> routes,
  List<OutboxHandlerRegistration> outboxHandlers = const [],
  List<BootstrapTask> afterSupabase = const [],
  List<BootstrapTask> afterDeviceServices = const [],
  List<SingleChildWidget> appProviders = const [],
  StartupShellBuilder? startupShell,
  Future<bool> Function()? initialOfflineStatus,
  AdminAccessVerifier? adminAccessVerifier,
  bool initializeDeviceServices = true,
  ThemeData? lightTheme,
  ThemeData? darkTheme,
  ThemeMode? themeMode,
}) async {
  AppFlavor.current = flavor;
  AppRouter.configure(routes, adminAccessVerifier: adminAccessVerifier);
  await _runMonTotemApp(
    outboxHandlers: outboxHandlers,
    afterSupabase: afterSupabase,
    afterDeviceServices: afterDeviceServices,
    appProviders: appProviders,
    startupShell: startupShell,
    initialOfflineStatus: initialOfflineStatus,
    initializeDeviceServices: initializeDeviceServices,
    lightTheme: lightTheme,
    darkTheme: darkTheme,
    themeMode: themeMode,
  );
}

typedef AdminAccessVerifier = Future<bool> Function();

StreamSubscription<AuthState>? _reglesNuitSouscription;

@visibleForTesting
String supabaseDebugHostMessage(String url) =>
    '[Supabase] hôte = ${Uri.parse(url).host}';

/// Règles du protocole nuit définies dans le backoffice (app_config :
/// `nuit_debut_heure` / `nuit_fin_heure`). Jamais bloquante : hors ligne ou
/// en cas d'erreur, la fenêtre par défaut 21 h – 5 h reste active.
Future<void> _chargerReglesNuit() async {
  if (Supabase.instance.client.auth.currentSession == null) return;
  try {
    final lignes = await Supabase.instance.client
        .from('app_config')
        .select('key, value_int')
        .inFilter('key', ['nuit_debut_heure', 'nuit_fin_heure'])
        .timeout(appRequestTimeout);
    int? debut;
    int? fin;
    for (final l in lignes) {
      final v = (l['value_int'] as num?)?.toInt();
      if (v == null) continue;
      if (l['key'] == 'nuit_debut_heure') debut = v;
      if (l['key'] == 'nuit_fin_heure') fin = v;
    }
    if (debut != null && fin != null) ModeNuit.regler(debut, fin);
  } catch (e, stackTrace) {
    developer.log(
      'Chargement des règles de nuit impossible; valeurs par défaut conservées',
      error: e,
      stackTrace: stackTrace,
      name: 'Main',
    );
  }
}

void _surveillerReglesNuit() {
  final auth = Supabase.instance.client.auth;
  if (auth.currentSession != null) unawaited(_chargerReglesNuit());
  _reglesNuitSouscription ??= auth.onAuthStateChange.listen((state) {
    if (state.event == AuthChangeEvent.signedIn) {
      unawaited(_chargerReglesNuit());
    }
  });
}

Future<void> _executerTachesBootstrap(
  List<BootstrapTask> tasks, {
  required String phase,
}) async {
  for (final task in tasks) {
    try {
      await task.run();
    } catch (error, stackTrace) {
      developer.log(
        'Initialisation ${task.name} impossible ($phase)',
        error: error,
        stackTrace: stackTrace,
        name: 'Main',
      );
    }
  }
}

/// Ancien `main()` renommé pour éviter le conflit avec les fichiers
/// `main_client.dart` / `main_driver.dart` / `main_pro.dart`.
Future<void> _runMonTotemApp({
  required List<OutboxHandlerRegistration> outboxHandlers,
  required List<BootstrapTask> afterSupabase,
  required List<BootstrapTask> afterDeviceServices,
  required List<SingleChildWidget> appProviders,
  required StartupShellBuilder? startupShell,
  required Future<bool> Function()? initialOfflineStatus,
  required bool initializeDeviceServices,
  required ThemeData? lightTheme,
  required ThemeData? darkTheme,
  required ThemeMode? themeMode,
}) async {
  await runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      final demarrage = Stopwatch()..start();
      final progression = startupShell != null
          ? ValueNotifier(
              const StartupProgress(
                progress: 0.02,
                message: 'Vérification de la session sécurisée...',
              ),
            )
          : null;
      final Future<bool>? horsLigneAuDemarrage =
          progression == null || initialOfflineStatus == null
          ? null
          : initialOfflineStatus().timeout(
              const Duration(seconds: 1),
              onTimeout: () => false,
            );
      if (progression != null) {
        runApp(startupShell!(progression, null, false));
      }

      void actualiserDemarrage(double progress, String message) {
        if (progression != null) {
          progression.value = StartupProgress(
            progress: progress,
            message: message,
          );
        }
      }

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

      actualiserDemarrage(0.12, 'Vérification de la session sécurisée...');
      const url = String.fromEnvironment('SUPABASE_URL');
      const key = String.fromEnvironment(
        'SUPABASE_PUBLISHABLE_KEY',
        defaultValue: '',
      );
      const legacyKey = String.fromEnvironment(
        'SUPABASE_ANON_KEY',
        defaultValue: '',
      );
      final resolvedKey = key.isEmpty ? legacyKey : key;

      if (url.isEmpty || resolvedKey.isEmpty) {
        startupError =
            'Configuration Supabase absente. Définissez SUPABASE_URL et '
            'SUPABASE_PUBLISHABLE_KEY.';
      }

      // ✅ Initialisation Supabase requise pour tous les flavors (y compris admin)
      // car AppRouter accède à Supabase.instance.
      if (startupError == null) {
        actualiserDemarrage(0.28, 'Vérification de la session sécurisée...');
        try {
          await Supabase.initialize(
            url: url,
            publishableKey: resolvedKey,
            authOptions: const FlutterAuthClientOptions(
              localStorage: SessionSecuriseeLecture(),
              authFlowType: AuthFlowType.pkce,
            ),
          ).timeout(const Duration(seconds: 8));
          if (kDebugMode) {
            AppLog.info('Main', supabaseDebugHostMessage(url));
          }
          actualiserDemarrage(0.44, 'Chargement de la carte locale...');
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
        await _executerTachesBootstrap(afterSupabase, phase: 'Supabase');
      }

      if (startupError == null && initializeDeviceServices) {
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

      if (startupError == null && initializeDeviceServices) {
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

      if (startupError == null && initializeDeviceServices) {
        actualiserDemarrage(0.52, 'Chargement de la carte locale...');
        try {
          await LocalCache.instance.init().timeout(const Duration(seconds: 3));
          await OutboxService.instance.init().timeout(
            const Duration(seconds: 3),
          );
          for (final registration in outboxHandlers) {
            OutboxService.instance.enregistrerHandler(
              registration.kind,
              registration.handler,
            );
          }
          OutboxService.instance.demarrer();
        } catch (e, stackTrace) {
          developer.log(
            'Erreur initialisation stockage local / outbox',
            error: e,
            stackTrace: stackTrace,
            name: 'Main',
          );
        }
      }

      if (startupError == null && initializeDeviceServices) {
        actualiserDemarrage(0.74, 'Chargement de la carte locale...');
        try {
          await TileDiskCache.instance.preparerCache().timeout(
            const Duration(seconds: 3),
          );
        } catch (e, stackTrace) {
          developer.log(
            'Préparation du cache OSM impossible',
            error: e,
            stackTrace: stackTrace,
            name: 'Main',
          );
        }

        await _executerTachesBootstrap(
          afterDeviceServices,
          phase: 'stockage et carte',
        );

        actualiserDemarrage(1, 'Chargement de la carte locale...');
        _surveillerReglesNuit();
      }

      final Widget app = startupError != null
          ? _StartupErrorApp(message: startupError)
          : MultiProvider(
              providers: [
                ChangeNotifierProvider(
                  create: (_) => AccessibilityController()..load(),
                ),
                ChangeNotifierProvider(
                  create: (_) => PowerModeController()..demarrer(),
                ),
                ...appProviders,
              ],
              child: MonTotemApp(
                theme: lightTheme,
                darkTheme: darkTheme,
                themeMode: themeMode,
              ),
            );

      if (progression != null && startupError == null) {
        final horsLigne =
            await (horsLigneAuDemarrage ?? Future<bool>.value(false));
        runApp(
          startupShell!(
            progression,
            app,
            horsLigne || demarrage.elapsed > const Duration(seconds: 2),
          ),
        );
        Timer(const Duration(milliseconds: 350), progression.dispose);
      } else {
        runApp(app);
        if (progression != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            progression.dispose();
          });
        }
      }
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
  const MonTotemApp({super.key, this.theme, this.darkTheme, this.themeMode});

  static const double _maxContentWidth = 1280;

  final ThemeData? theme;
  final ThemeData? darkTheme;
  final ThemeMode? themeMode;

  @override
  Widget build(BuildContext context) {
    final isAdmin = AppFlavor.current.isAdmin;
    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      localeResolutionCallback: appLocaleResolution,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('fr'), Locale('en')],
      theme: theme ?? AppTheme.lightTheme,
      darkTheme: darkTheme ?? AppTheme.darkTheme,
      themeMode: themeMode ?? (isAdmin ? ThemeMode.dark : ThemeMode.system),
      routerConfig: AppRouter.router,
      scrollBehavior: const _AppScrollBehavior(),
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final power = context.watch<PowerModeController>();
        final a11y = context.watch<AccessibilityController>();
        final router = AppRouter.router;

        // Le thème suit l'espace de la route affichée : client (lagune),
        // driver (cockpit jaune), pro (atelier orange), admin (console).
        final resolvedLocale =
            media.platformBrightness == Brightness.dark &&
                WidgetsBinding
                        .instance
                        .platformDispatcher
                        .locale
                        .languageCode ==
                    'en'
            ? const Locale('en')
            : Locale(
                WidgetsBinding
                            .instance
                            .platformDispatcher
                            .locale
                            .languageCode ==
                        'en'
                    ? 'en'
                    : 'fr',
              );
        final Widget routed = AppLocalizationsScope(
          locale: resolvedLocale,
          child: SpaceThemed(
            router: router,
            child: child ?? const SizedBox.shrink(),
          ),
        );

        // Le bouton SOS flottant concerne ceux qui circulent : client et
        // conducteur. Les univers atelier (pro) et console (admin) en sont
        // dépourvus, comme un back-office professionnel.
        final Widget appBody = isAdmin
            ? SizedBox.expand(child: routed)
            : SurvivalShell(
                onOpenKit: () => router.push('/survie'),
                child: routed,
              );
        final Widget appContent;
        if (kIsWeb &&
            (AppFlavor.current.isClient ||
                AppFlavor.current.isDriver ||
                AppFlavor.current.isPro)) {
          appContent = ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: wrapWithSosOverlayForFlavor(
                  flavor: AppFlavor.current,
                  routerListenable: router.routerDelegate,
                  currentPath: () =>
                      router.routerDelegate.currentConfiguration.uri.path,
                  onSos: () => router.push('/sos'),
                  child: appBody,
                ),
              ),
            ),
          );
        } else {
          final content = isAdmin
              ? appBody
              : Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: _maxContentWidth,
                    ),
                    child: appBody,
                  ),
                );
          appContent = wrapWithSosOverlayForFlavor(
            flavor: AppFlavor.current,
            routerListenable: router.routerDelegate,
            currentPath: () =>
                router.routerDelegate.currentConfiguration.uri.path,
            onSos: () => router.push('/sos'),
            child: content,
          );
        }

        final Widget networkAwareContent = isAdmin
            ? Column(
                children: [
                  const BandeauEtatReseau(),
                  Expanded(child: appContent),
                ],
              )
            : appContent;

        return MediaQuery(
          data: media.copyWith(
            disableAnimations: media.disableAnimations || power.ecoActive,
            textScaler: scalerContraint(media.textScaler, a11y.factor),
          ),
          child: OutboxNotificationHost(child: networkAwareContent),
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
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('fr'), Locale('en')],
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
