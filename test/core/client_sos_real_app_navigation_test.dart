import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/accessibility/accessibility_controller.dart';
import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/power/power_mode_controller.dart';
import 'package:montotem/core/router/app_router.dart';
import 'package:montotem/core/router/routes/client_routes.dart';
import 'package:montotem/core/router/routes/shared_routes.dart';
import 'package:montotem/core/router/routes/urgence_routes.dart';
import 'package:montotem/features/emergency/presentation/sos_screen.dart';
import 'package:montotem/features/home/presentation/client_home_screen.dart';
import 'package:montotem/features/map/presentation/map_home_screen.dart';
import 'package:montotem/features/weather/application/weather_provider.dart';
import 'package:montotem/main.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../support/fake_geolocator.dart';

// Used only to install a test double for the transitive wakelock plugin.
// ignore: depend_on_referenced_packages
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';

class _NoNetworkWeatherProvider extends WeatherProvider {
  @override
  void surveiller(double latitude, double longitude) {}
}

class _TestWakelockPlatform extends WakelockPlusPlatformInterface {
  @override
  Future<void> toggle({required bool enable}) async {}

  @override
  Future<bool> get enabled async => false;
}

Widget _clientApp() => MultiProvider(
  providers: [
    ChangeNotifierProvider(create: (_) => AccessibilityController()),
    ChangeNotifierProvider(create: (_) => PowerModeController()),
    ChangeNotifierProvider<WeatherProvider>(
      create: (_) => _NoNetworkWeatherProvider(),
    ),
  ],
  child: const MonTotemApp(),
);

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  setUp(() => FakeGeolocator.install(messenger));
  tearDown(() => FakeGeolocator.uninstall(messenger));

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-publishable-key',
    );
    AppFlavor.current = AppFlavor.client;
    AppRouter.configure([...sharedRoutes, ...urgenceRoutes, ...clientRoutes]);
  });

  for (final locale in const [Locale('fr'), Locale('en')]) {
    testWidgets(
      'accès urgence du vrai MonTotemApp fonctionne depuis / et /assistant en ${locale.languageCode}',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final messenger = tester.binding.defaultBinaryMessenger;
        const connectivityMethod = MethodChannel(
          'dev.fluttercommunity.plus/connectivity',
        );
        const connectivityEvents = EventChannel(
          'dev.fluttercommunity.plus/connectivity_status',
        );
        final previousWakelock = WakelockPlusPlatformInterface.instance;
        WakelockPlusPlatformInterface.instance = _TestWakelockPlatform();
        messenger.setMockMethodCallHandler(
          connectivityMethod,
          (call) async => ['wifi'],
        );
        messenger.setMockStreamHandler(
          connectivityEvents,
          MockStreamHandler.inline(
            onListen: (_, events) => events.success(['wifi']),
          ),
        );
        addTearDown(() {
          messenger.setMockMethodCallHandler(connectivityMethod, null);
          messenger.setMockStreamHandler(connectivityEvents, null);
          WakelockPlusPlatformInterface.instance = previousWakelock;
        });
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(360, 800);
        tester.platformDispatcher
          ..localeTestValue = locale
          ..localesTestValue = [locale]
          ..textScaleFactorTestValue = 1.3;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        addTearDown(tester.platformDispatcher.clearLocaleTestValue);
        addTearDown(tester.platformDispatcher.clearLocalesTestValue);

        await HttpOverrides.runZoned(
          () async {
            var appMounted = false;
            for (final location in const ['/', '/assistant']) {
              AppRouter.router.go(location);
              if (!appMounted) {
                await tester.pumpWidget(_clientApp());
                appMounted = true;
              }
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 400));
              for (var frame = 0; frame < 10; frame++) {
                await tester.pump(const Duration(milliseconds: 16));
              }
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 100)),
              );
              for (var frame = 0; frame < 20; frame++) {
                await tester.pump(const Duration(milliseconds: 16));
              }

              final emergencyEntry = location == '/'
                  ? find.byKey(const Key('sos_floating_button'))
                  : find.byKey(const Key('assistant_emergency_entry'));
              if (location == '/') {
                expect(find.byType(ClientHomeScreen), findsOneWidget);
                expect(find.byType(MapHomeScreen), findsNothing);
                expect(emergencyEntry, findsOneWidget);
                expect(tester.getSize(emergencyEntry).width, 64);
                expect(
                  tester.getSemantics(emergencyEntry).label,
                  'Urgence SOS. Ouvrir les secours',
                );
              } else {
                expect(find.byType(MapHomeScreen), findsOneWidget);
                expect(find.byType(ClientHomeScreen), findsNothing);
                expect(
                  find.byKey(const Key('sos_floating_button')),
                  findsNothing,
                );
                expect(emergencyEntry, findsOneWidget);
                expect(
                  find.text(
                    locale.languageCode == 'fr' ? 'Urgence' : 'Emergency',
                  ),
                  findsOneWidget,
                );
                expect(
                  tester.getSize(emergencyEntry).height,
                  greaterThanOrEqualTo(48),
                );
              }

              await tester.tap(emergencyEntry);
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 400));

              expect(find.byType(SosScreen), findsOneWidget);
              expect(tester.takeException(), isNull);
            }
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump();
            expect(tester.takeException(), isNull);
          },
          createHttpClient: (context) =>
              HttpClient(context: context)
                ..findProxy = (_) => 'PROXY 127.0.0.1:1',
        );
        semantics.dispose();
      },
    );
  }
}
