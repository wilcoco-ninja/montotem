import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/router/route_guard.dart';
import 'package:montotem/core/router/routes/provider_account_routes.dart';

void main() {
  const provider = AuthSnapshot.utilisateur(
    role: 'provider',
    inscriptionComplete: true,
  );
  const visiteur = AuthSnapshot.visiteur();

  test('les routes identité et wallet sont partagées entre Driver et Pro', () {
    final paths = providerAccountRoutes
        .whereType<GoRoute>()
        .map((route) => route.path)
        .toSet();

    expect(paths, {'/provider/identity', '/provider/wallet'});
  });

  test('le garde autorise uniquement les prestataires complets', () {
    for (final flavor in [AppFlavor.driver, AppFlavor.pro]) {
      for (final path in ['/provider/identity', '/provider/wallet']) {
        expect(
          RouteGuard.decide(location: path, flavor: flavor, auth: provider),
          isNull,
          reason: '${flavor.name}: $path',
        );
      }
    }

    expect(
      RouteGuard.decide(
        location: '/provider/wallet',
        flavor: AppFlavor.driver,
        auth: visiteur,
      ),
      '/driver/login',
    );
    expect(
      RouteGuard.decide(
        location: '/provider/identity',
        flavor: AppFlavor.driver,
        auth: const AuthSnapshot.utilisateur(
          role: 'provider',
          inscriptionComplete: false,
        ),
      ),
      '/register/driver',
    );
    expect(
      RouteGuard.decide(
        location: '/provider/wallet',
        flavor: AppFlavor.driver,
        auth: const AuthSnapshot.utilisateur(
          role: 'client',
          inscriptionComplete: true,
        ),
      ),
      '/driver/login',
    );
  });

  testWidgets(
    'le retour depuis une route partagée retrouve la route Driver précédente',
    (tester) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/driver/profile',
            builder: (_, _) => const Scaffold(body: Text('driver-profile')),
          ),
          for (final route in providerAccountRoutes.whereType<GoRoute>())
            GoRoute(
              path: route.path,
              builder: (_, _) => const Scaffold(body: Text('shared-account')),
            ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      router.go('/driver/profile');
      await tester.pumpAndSettle();
      unawaited(router.push<void>('/provider/wallet'));
      await tester.pumpAndSettle();
      expect(find.text('shared-account'), findsOneWidget);

      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('driver-profile'), findsOneWidget);
    },
  );
}
