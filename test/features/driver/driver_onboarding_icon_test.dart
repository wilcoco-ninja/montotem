import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/widgets/transport_asset_image.dart';
import 'package:montotem/features/driver/presentation/driver_onboarding_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-publishable-key',
    );
  });

  testWidgets(
    'onboarding tolère un code initial inconnu et montre les PNG transport',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(360, 844);
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: '/driver',
        routes: [
          GoRoute(
            path: '/driver',
            builder: (_, _) =>
                const DriverOnboardingScreen(kindInitial: 'unknown'),
          ),
          GoRoute(
            path: '/register/quick',
            builder: (_, _) => const Scaffold(body: Text('Inscription')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
        ),
      );

      expect(find.byType(TransportAssetImage), findsNWidgets(3));
      expect(tester.takeException(), isNull);

      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
