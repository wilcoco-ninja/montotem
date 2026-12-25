import 'dart:io';

import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/accessibility/accessibility_controller.dart';
import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/power/power_mode_controller.dart';
import 'package:montotem/core/router/app_router.dart';
import 'package:montotem/core/router/routes/client_routes.dart';
import 'package:montotem/core/router/routes/shared_routes.dart';
import 'package:montotem/core/router/routes/urgence_routes.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/totem_palette.dart';
import 'package:montotem/features/map/presentation/map_home_screen.dart';
import 'package:montotem/features/weather/application/weather_provider.dart';
import 'package:montotem/main.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../support/fake_geolocator.dart';

class _NoNetworkWeatherProvider extends WeatherProvider {
  @override
  void surveiller(double latitude, double longitude) {}
}

Widget _clientApp(Brightness brightness) => MultiProvider(
  providers: [
    ChangeNotifierProvider(create: (_) => AccessibilityController()),
    ChangeNotifierProvider(create: (_) => PowerModeController()),
    ChangeNotifierProvider<WeatherProvider>(
      create: (_) => _NoNetworkWeatherProvider(),
    ),
  ],
  child: MonTotemApp(
    themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
  ),
);

double _contrast(Color foreground, Color background) {
  final first = foreground.computeLuminance();
  final second = background.computeLuminance();
  return (first > second ? first + 0.05 : second + 0.05) /
      (first < second ? first + 0.05 : second + 0.05);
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

  for (final brightness in Brightness.values) {
    for (final locale in const [Locale('fr'), Locale('en')]) {
      testWidgets(
        'assistant ${brightness.name}/${locale.languageCode}: champs lisibles et accessibles à 360 dp, texte 1.3',
        (tester) async {
          final semantics = tester.ensureSemantics();
          tester.view
            ..devicePixelRatio = 1
            ..physicalSize = const Size(360, 800);
          tester.platformDispatcher
            ..localeTestValue = locale
            ..localesTestValue = [locale]
            ..platformBrightnessTestValue = brightness
            ..textScaleFactorTestValue = 1.3;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.platformDispatcher.clearLocaleTestValue);
          addTearDown(tester.platformDispatcher.clearLocalesTestValue);
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          await HttpOverrides.runZoned(
            () async {
              AppRouter.router.go('/assistant');
              await tester.pumpWidget(_clientApp(brightness));
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 400));
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 100)),
              );
              for (var frame = 0; frame < 20; frame++) {
                await tester.pump(const Duration(milliseconds: 16));
              }

              final field = find.byKey(const Key('ride_location_fields'));
              expect(field, findsOneWidget);
              expect(find.byType(MapHomeScreen), findsOneWidget);

              final context = tester.element(field);
              final scheme = Theme.of(context).colorScheme;
              final isDark = brightness == Brightness.dark;
              final fieldColor = isDark
                  ? scheme.surfaceContainerHighest
                  : AppColors.surfaceLight;
              final fieldMaterial = tester.widget<Material>(field);
              final shape = fieldMaterial.shape! as RoundedRectangleBorder;
              expect(
                _contrast(scheme.primary, fieldColor),
                greaterThanOrEqualTo(3),
              );
              expect(shape.side.color, scheme.primary);
              expect(
                tester
                    .widget<Divider>(
                      find.byKey(const Key('ride_location_divider')),
                    )
                    .color,
                scheme.primary,
              );

              final departure = find.byKey(const Key('ride_departure_field'));
              final label = tester.widget<Text>(
                find.descendant(of: departure, matching: find.text('Départ')),
              );
              final departureValue = locale.languageCode == 'fr'
                  ? 'Position GPS actuelle détectée'
                  : 'Current GPS location detected';
              final value = tester.widget<Text>(
                find.descendant(
                  of: departure,
                  matching: find.text(departureValue),
                ),
              );
              expect(label.style?.color, scheme.onSurfaceVariant);
              expect(value.style?.color, scheme.onSurface);
              expect(
                tester
                    .widget<Icon>(
                      find.descendant(
                        of: departure,
                        matching: find.byIcon(Icons.my_location_rounded),
                      ),
                    )
                    .color,
                scheme.onSurface,
              );
              expect(
                tester
                    .getSemantics(departure)
                    .getSemanticsData()
                    .hasAction(SemanticsAction.tap),
                isTrue,
              );

              final repairCard = find.byKey(const Key('intent_repair'));
              final repairMaterial = tester.widget<Material>(
                find
                    .descendant(of: repairCard, matching: find.byType(Material))
                    .first,
              );
              expect(repairMaterial.color, Totem.lateriteSombre);
              expect(
                _contrast(Totem.onLateriteSombre, Totem.lateriteSombre),
                greaterThanOrEqualTo(4.5),
              );
              expect(
                tester
                    .widget<Text>(find.text('Diagnostic, assistance ou SOS'))
                    .style
                    ?.color,
                Totem.onLateriteSombre,
              );
              expect(tester.takeException(), isNull);
              await tester.pumpWidget(const SizedBox.shrink());
              await tester.pump();
              expect(tester.takeException(), isNull);
              semantics.dispose();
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
