import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/widgets/sos_button.dart';
import 'package:montotem/features/map/presentation/map_home_screen.dart';
import 'package:montotem/features/weather/application/weather_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../support/fake_geolocator.dart';

class _NoNetworkWeatherProvider extends WeatherProvider {
  @override
  void surveiller(double latitude, double longitude) {}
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
  });

  testWidgets('l’assistant affiche un accès direct au parcours SOS', (
    tester,
  ) async {
    AppFlavor.current = AppFlavor.client;
    final router = GoRouter(
      initialLocation: '/assistant',
      routes: [
        GoRoute(
          path: '/assistant',
          builder: (_, _) => ChangeNotifierProvider<WeatherProvider>(
            create: (_) => _NoNetworkWeatherProvider(),
            child: const MapHomeScreen(),
          ),
        ),
        GoRoute(
          path: '/sos',
          builder: (_, _) => const Scaffold(
            body: Center(child: Text('emergency_route_marker')),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      AppLocalizationsScope(
        locale: const Locale('fr'),
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => wrapWithSosOverlayForFlavor(
            flavor: AppFlavor.client,
            routerListenable: router.routerDelegate,
            currentPath: () =>
                router.routerDelegate.currentConfiguration.uri.path,
            onSos: () => router.push('/sos'),
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const Key('assistant_emergency_entry')), findsOneWidget);
    expect(find.text('Urgence'), findsOneWidget);

    await tester.tap(find.byKey(const Key('assistant_emergency_entry')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('emergency_route_marker'), findsOneWidget);
  });
}
