import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/router/route_guard.dart';

void main() {
  const visiteur = AuthSnapshot.visiteur();

  test('un visiteur client est isolé des portes étrangères', () {
    for (final location in [
      '/admin/login',
      '/pro/login',
      '/driver/login',
      '/provider/home',
    ]) {
      expect(
        RouteGuard.decide(
          location: location,
          flavor: AppFlavor.client,
          auth: visiteur,
        ),
        '/',
        reason: location,
      );
    }
  });

  test('cheminAutorise sépare les listes blanches par flavor', () {
    expect(RouteGuard.cheminAutorise('/ride/new', AppFlavor.client), isTrue);
    expect(RouteGuard.cheminAutorise('/ride/new', AppFlavor.pro), isFalse);
    expect(RouteGuard.cheminAutorise('/assistant', AppFlavor.client), isTrue);
    for (final flavor in [AppFlavor.driver, AppFlavor.pro, AppFlavor.admin]) {
      expect(
        RouteGuard.cheminAutorise('/assistant', flavor),
        isFalse,
        reason: flavor.name,
      );
      expect(
        RouteGuard.decide(
          location: '/assistant',
          flavor: flavor,
          auth: visiteur,
        ),
        flavor.doorRoute,
        reason: flavor.name,
      );
    }
    expect(
      RouteGuard.cheminAutorise('/assistant/course', AppFlavor.client),
      isTrue,
    );
    expect(
      RouteGuard.cheminAutorise('/assistant/panne', AppFlavor.client),
      isTrue,
    );
    expect(RouteGuard.cheminAutorise('/provider/home', AppFlavor.pro), isTrue);
    expect(
      RouteGuard.cheminAutorise('/provider/home', AppFlavor.driver),
      isFalse,
    );
    expect(
      RouteGuard.cheminAutorise('/admin/dashboard', AppFlavor.admin),
      isTrue,
    );
    expect(
      RouteGuard.cheminAutorise('/admin/dashboard', AppFlavor.client),
      isFalse,
    );
  });

  test('les routes publiques d’urgence sont accessibles dans l’espace pro', () {
    for (final location in ['/sos', '/emergency', '/survie']) {
      expect(
        RouteGuard.cheminAutorise(location, AppFlavor.pro),
        isTrue,
        reason: location,
      );
      expect(
        RouteGuard.decide(
          location: location,
          flavor: AppFlavor.pro,
          auth: visiteur,
        ),
        isNull,
        reason: location,
      );
    }
  });
}
