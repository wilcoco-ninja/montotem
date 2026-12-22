import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/theme/totem_assets.dart';
import 'package:montotem/core/widgets/totem_asset_image.dart';
import 'package:montotem/core/widgets/transport_asset_image.dart';
import 'package:montotem/features/onboarding/presentation/provider_onboarding_screen.dart';
import 'package:montotem/features/provider/presentation/provider_registration_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _expectedTransportPaths = [
  'assets/images/transport/zemidjan.png',
  'assets/images/transport/cloboto.png',
  'assets/images/transport/kloboto.png',
];

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-publishable-key',
    );
  });

  for (final screen in [
    (
      name: 'onboarding prestataire',
      path: '/provider-onboarding',
      builder: (GoRouterState _) => const ProviderOnboardingScreen(),
    ),
    (
      name: 'inscription prestataire',
      path: '/provider-registration',
      builder: (GoRouterState _) => const ProviderRegistrationScreen(),
    ),
  ]) {
    testWidgets(
      '${screen.name} affiche les trois PNG transport sur écran large',
      (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(1440, 1100);
        addTearDown(tester.view.reset);
        final semantics = tester.ensureSemantics();
        final router = GoRouter(
          initialLocation: screen.path,
          routes: [
            GoRoute(
              path: screen.path,
              builder: (_, state) => screen.builder(state),
            ),
            GoRoute(
              path: '/register/quick',
              builder: (_, _) => const Scaffold(body: Text('Inscription')),
            ),
            GoRoute(
              path: '/login',
              builder: (_, _) => const Scaffold(body: Text('Connexion')),
            ),
          ],
        );
        addTearDown(router.dispose);

        try {
          await tester.pumpWidget(
            MaterialApp.router(
              routerConfig: router,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1)),
                child: child!,
              ),
            ),
          );

          expect(find.byType(TransportAssetImage), findsNWidgets(3));
          expect(
            tester
                .widgetList<TotemAssetImage>(find.byType(TotemAssetImage))
                .map((image) => image.assetPath)
                .where(
                  (path) => path.startsWith(TotemAssets.transportDirectory),
                )
                .toList(),
            _expectedTransportPaths,
          );
          expect(tester.takeException(), isNull);

          await tester.pump();
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      },
    );
  }
}
