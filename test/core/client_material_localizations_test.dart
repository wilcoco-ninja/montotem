import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/accessibility/accessibility_controller.dart';
import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/power/power_mode_controller.dart';
import 'package:montotem/core/router/app_router.dart';
import 'package:montotem/core/router/routes/client_routes.dart';
import 'package:montotem/core/router/routes/shared_routes.dart';
import 'package:montotem/core/router/routes/urgence_routes.dart';
import 'package:montotem/features/emergency/presentation/sos_screen.dart';
import 'package:montotem/features/home/presentation/client_home_screen.dart';
import 'package:montotem/features/weather/application/weather_provider.dart';
import 'package:montotem/main.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../support/fake_geolocator.dart';

class _NoNetworkWeatherProvider extends WeatherProvider {
  @override
  void surveiller(double latitude, double longitude) {}
}

Widget _clientApp({required Key key}) => MultiProvider(
  providers: [
    ChangeNotifierProvider(create: (_) => AccessibilityController()),
    ChangeNotifierProvider(create: (_) => PowerModeController()),
    ChangeNotifierProvider<WeatherProvider>(
      create: (_) => _NoNetworkWeatherProvider(),
    ),
  ],
  child: MonTotemApp(key: key),
);

void _expectMaterialLocalizations(
  WidgetTester tester,
  Finder screen,
  Locale expectedLocale,
) {
  final context = tester.element(screen);
  expect(context.appLocale.languageCode, expectedLocale.languageCode);
  expect(
    MaterialLocalizations.of(context).backButtonTooltip,
    expectedLocale.languageCode == 'fr' ? 'Retour' : 'Back',
  );
}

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

  for (final location in const ['/', '/sos']) {
    for (final locale in const [Locale('fr'), Locale('en')]) {
      testWidgets(
        'l’écran $location utilise MaterialLocalizations ${locale.languageCode} à 360 dp',
        (tester) async {
          await HttpOverrides.runZoned(
            () async {
              tester.view
                ..devicePixelRatio = 1
                ..physicalSize = const Size(360, 800);
              tester.platformDispatcher
                ..localeTestValue = locale
                ..localesTestValue = [locale]
                ..textScaleFactorTestValue = 1.3;
              addTearDown(tester.view.resetPhysicalSize);
              addTearDown(tester.view.resetDevicePixelRatio);
              addTearDown(
                tester.platformDispatcher.clearTextScaleFactorTestValue,
              );
              addTearDown(tester.platformDispatcher.clearLocaleTestValue);
              addTearDown(tester.platformDispatcher.clearLocalesTestValue);

              AppRouter.router.go(location);
              await tester.pumpWidget(
                _clientApp(key: ValueKey('${locale.languageCode}:$location')),
              );
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 400));
              for (var frame = 0; frame < 10; frame++) {
                await tester.pump(const Duration(milliseconds: 16));
              }
              if (location == '/') {
                await tester.runAsync(
                  () => Future<void>.delayed(const Duration(milliseconds: 100)),
                );
                for (var frame = 0; frame < 20; frame++) {
                  await tester.pump(const Duration(milliseconds: 16));
                }
              }

              final screen = location == '/'
                  ? find.byType(ClientHomeScreen)
                  : find.byType(SosScreen);
              expect(screen, findsOneWidget);
              _expectMaterialLocalizations(tester, screen, locale);
              expect(tester.takeException(), isNull);
              await tester.pumpWidget(const SizedBox.shrink());
              await tester.pump();
              expect(tester.takeException(), isNull);
            },
            createHttpClient: (context) =>
                HttpClient(context: context)
                  ..findProxy = (_) => 'PROXY 127.0.0.1:1',
          );
        },
      );
    }
  }
}
