import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/router/route_continuation.dart';
import 'package:montotem/core/widgets/sos_button.dart';
import 'package:montotem/core/theme/totem_assets.dart';
import 'package:montotem/core/widgets/totem_asset_image.dart';
import 'package:montotem/core/widgets/transport_asset_image.dart';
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

  setUp(() {
    RouteContinuation.clearPending();
  });

  for (final width in [360.0, 1440.0]) {
    testWidgets('recherche visiteur à ${width.toInt()} dp', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = Size(width, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = _createRouter();
      addTearDown(router.dispose);
      await tester.pumpWidget(_testApp(router));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('sos_floating_button')), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('ride_destination_field')),
      );
      await tester.tap(find.byKey(const Key('ride_destination_field')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Confirmer cette position'), findsOneWidget);
      await tester.tap(find.text('Confirmer cette position'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      await tester.ensureVisible(find.byKey(const Key('ride_search_button')));
      await tester.tap(find.byKey(const Key('ride_search_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      expect(find.text('Pour commander votre course'), findsOneWidget);
      await tester.tap(find.text('Continuer avec mon numéro'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byKey(const Key('signup_route')), findsOneWidget);
      final signup = Uri.parse(
        tester.widget<Text>(find.byKey(const Key('signup_route'))).data!,
      );
      expect(signup.path, '/register/client/email');
      final next = signup.queryParameters['next'];
      expect(next, isNotNull);
      expect(RouteContinuation.validate(next), next);
    });
  }

  testWidgets('visiteur, connexion, puis reprise de la course avec next', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final router = _createRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(_testApp(router));
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await _selectRideDestination(tester);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(find.byKey(const Key('ride_search_button')));
    await tester.tap(find.byKey(const Key('ride_search_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Pour commander votre course'), findsOneWidget);
    await tester.tap(find.text('Connexion avec mot de passe'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final loginRoute = Uri.parse(
      tester.widget<Text>(find.byKey(const Key('login_route'))).data!,
    );
    expect(loginRoute.path, '/login');
    final next = loginRoute.queryParameters['next'];
    expect(next, isNotNull);
    expect(RouteContinuation.validate(next), next);

    await tester.tap(find.byKey(const Key('fake_login_success')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final rideRoute = Uri.parse(
      tester.widget<Text>(find.byKey(const Key('ride_route'))).data!,
    );
    expect(rideRoute.path, '/ride/new');
    expect(rideRoute.queryParameters['kind'], 'zemidjan');
    expect(
      RouteContinuation.validate(rideRoute.toString()),
      rideRoute.toString(),
    );
  });

  testWidgets('double-tap sur rechercher ouvre une seule gate visiteur', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final router = _createRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(_testApp(router));
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.ensureVisible(find.byKey(const Key('ride_destination_field')));
    await tester.tap(find.byKey(const Key('ride_destination_field')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Confirmer cette position'), findsOneWidget);
    await tester.tap(find.text('Confirmer cette position'));
    await tester.pump(const Duration(milliseconds: 350));

    await tester.ensureVisible(find.byKey(const Key('ride_search_button')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const Key('ride_search_button')));
    await tester.tap(
      find.byKey(const Key('ride_search_button')),
      warnIfMissed: false,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Pour commander votre course'), findsOneWidget);
    await tester.tap(find.text('Continuer à explorer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  });

  for (final width in [360.0, 1440.0]) {
    testWidgets('recherche connectée à ${width.toInt()} dp', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = Size(width, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _signInTestUser();
      final router = _createRouter();
      addTearDown(router.dispose);
      await tester.pumpWidget(_testApp(router));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('sos_floating_button')), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('ride_destination_field')),
      );
      await tester.tap(find.byKey(const Key('ride_destination_field')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Confirmer cette position'), findsOneWidget);
      await tester.tap(find.text('Confirmer cette position'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      await tester.ensureVisible(find.byKey(const Key('ride_search_button')));
      await tester.tap(find.byKey(const Key('ride_search_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      if (find.text('Continuer sans partager').evaluate().isNotEmpty) {
        await tester.tap(find.text('Continuer sans partager'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      }

      expect(find.byKey(const Key('ride_route')), findsOneWidget);
      final uri = Uri.parse(
        tester.widget<Text>(find.byKey(const Key('ride_route'))).data!,
      );
      expect(uri.path, '/ride/new');
      expect(uri.queryParameters['kind'], 'zemidjan');
      expect(uri.queryParameters['departLat'], isNotNull);
      expect(uri.queryParameters['departLon'], isNotNull);
      expect(uri.queryParameters['arriveeLat'], isNotNull);
      expect(uri.queryParameters['arriveeLon'], isNotNull);
      expect(RouteContinuation.validate(uri.toString()), uri.toString());
    });
  }

  testWidgets(
    'le QCM transport de l’accueil utilise les trois PNG à 360 dp / 1.3',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(360, 844);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final semantics = tester.ensureSemantics();

      final router = _createRouter();
      addTearDown(router.dispose);
      try {
        await tester.pumpWidget(_testApp(router));
        await tester.pump();
        await tester.pump();
        await tester.tap(find.byKey(const Key('intent_repair')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        await tester.ensureVisible(find.text('Démarrer une course'));
        await tester.tap(find.text('Démarrer une course'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        final qcm = find.byKey(const Key('transport_qcm'));
        expect(qcm, findsOneWidget);
        final transportImages = find.descendant(
          of: qcm,
          matching: find.byType(TransportAssetImage),
        );
        expect(transportImages, findsNWidgets(3));
        expect(
          tester
              .widgetList<TotemAssetImage>(
                find.descendant(
                  of: qcm,
                  matching: find.byType(TotemAssetImage),
                ),
              )
              .map((image) => image.assetPath)
              .where((path) => path.startsWith(TotemAssets.transportDirectory))
              .toList(),
          [
            'assets/images/transport/zemidjan.png',
            'assets/images/transport/cloboto.png',
            'assets/images/transport/kloboto.png',
          ],
        );
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );
}

GoRouter _createRouter() {
  AppFlavor.current = AppFlavor.client;
  late final GoRouter router;
  router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(path: '/home', builder: (_, _) => const MapHomeScreen()),
      GoRoute(
        path: '/login',
        builder: (context, state) => Scaffold(
          body: Column(
            children: [
              Text(state.uri.toString(), key: const Key('login_route')),
              TextButton(
                key: const Key('fake_login_success'),
                onPressed: () => context.go(
                  RouteContinuation.resume(state.uri.queryParameters['next']),
                ),
                child: const Text('Complete sign in'),
              ),
            ],
          ),
        ),
      ),
      GoRoute(
        path: '/ride/new',
        builder: (_, state) => Scaffold(
          body: Text(state.uri.toString(), key: const Key('ride_route')),
        ),
      ),
      GoRoute(
        path: '/register/client/email',
        builder: (_, state) => Scaffold(
          body: Text(state.uri.toString(), key: const Key('signup_route')),
        ),
      ),
      GoRoute(path: '/account', builder: (_, _) => const SizedBox()),
      GoRoute(path: '/mes-demandes', builder: (_, _) => const SizedBox()),
    ],
  );
  return router;
}

Future<void> _selectRideDestination(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('ride_destination_field')));
  await tester.tap(find.byKey(const Key('ride_destination_field')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  expect(find.text('Confirmer cette position'), findsOneWidget);
  await tester.tap(find.text('Confirmer cette position'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 400));
}

Widget _testApp(GoRouter router) {
  return MaterialApp.router(
    routerConfig: router,
    builder: (context, child) {
      final wrapped = wrapWithSosOverlayForFlavor(
        flavor: AppFlavor.client,
        routerListenable: router.routerDelegate,
        currentPath: () => router.routeInformationProvider.value.uri.path,
        onSos: () {},
        child: ChangeNotifierProvider<WeatherProvider>(
          create: (_) => _NoNetworkWeatherProvider(),
          child: child ?? const SizedBox.shrink(),
        ),
      );
      return MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: const EdgeInsets.only(top: 44, bottom: 24),
          viewPadding: const EdgeInsets.only(top: 44, bottom: 24),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: wrapped,
          ),
        ),
      );
    },
  );
}

Future<void> _signInTestUser() async {
  final expiresAt =
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
      1000;
  final payload = base64Url
      .encode(utf8.encode(jsonEncode({'exp': expiresAt})))
      .replaceAll('=', '');
  await Supabase.instance.client.auth.recoverSession(
    jsonEncode({
      'access_token': 'e30.$payload.test-signature',
      'expires_in': 3600,
      'refresh_token': 'test-refresh-token',
      'token_type': 'bearer',
      'user': {
        'id': 'test-user',
        'aud': 'authenticated',
        'role': 'authenticated',
        'email': 'test@example.com',
        'created_at': DateTime.now().toIso8601String(),
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
      },
    }),
  );
}
