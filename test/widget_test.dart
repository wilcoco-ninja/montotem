import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/router/route_guard.dart';
import 'package:montotem/features/auth/data/auth_service.dart';

void main() {
  group('AuthService.isValidPhone', () {
    test('accepte un numéro béninois +229 à 10 chiffres', () {
      expect(AuthService.isValidPhone('+2290197000001'), isTrue);
    });

    test('rejette un numéro béninois au format historique 8 chiffres', () {
      expect(AuthService.isValidPhone('+22997000001'), isFalse);
    });

    test('rejette un numéro béninois trop court ou non numérique', () {
      expect(AuthService.isValidPhone('+22901970000'), isFalse);
      expect(AuthService.isValidPhone('+22901970000ab'), isFalse);
    });

    test('accepte un numéro international E.164 hors Bénin', () {
      expect(AuthService.isValidPhone('+33612345678'), isTrue);
    });

    test('rejette une chaîne sans indicatif international', () {
      expect(AuthService.isValidPhone('0197000001'), isFalse);
    });
  });

  group('RouteGuard.estPublic', () {
    test("chaque flavor n'expose que sa porte d'authentification", () {
      const portes = {
        AppFlavor.client: '/login',
        AppFlavor.driver: '/driver/login',
        AppFlavor.pro: '/pro/login',
        AppFlavor.admin: '/admin/login',
      };
      for (final entry in portes.entries) {
        expect(
          RouteGuard.estPublic(entry.value, flavor: entry.key),
          isTrue,
          reason: entry.key.name,
        );
        expect(
          RouteGuard.publics(flavor: entry.key).contains(entry.value),
          isTrue,
        );
      }
      expect(
        RouteGuard.estPublic('/admin/login', flavor: AppFlavor.client),
        isFalse,
      );
      expect(RouteGuard.estPublic('/home', flavor: AppFlavor.admin), isFalse);
    });

    test("aucune route debug n'est publique", () {
      for (final flavor in AppFlavor.values) {
        expect(
          RouteGuard.publics(flavor: flavor).contains('/debug'),
          isFalse,
          reason: flavor.name,
        );
      }
      expect(RouteGuard.estPublic('/debug', flavor: AppFlavor.client), isFalse);
    });

    test("un espace protégé n'est jamais public", () {
      expect(RouteGuard.estPublic('/rides', flavor: AppFlavor.client), isFalse);
      expect(
        RouteGuard.estPublic('/admin/dashboard', flavor: AppFlavor.admin),
        isFalse,
      );
    });
  });
}
