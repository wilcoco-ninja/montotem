import 'package:flutter_test/flutter_test.dart';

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
    test("les portes d'authentification sont publiques, même en release", () {
      for (final path in [
        '/login',
        '/pro/login',
        '/driver/login',
        '/admin/login',
      ]) {
        expect(
          RouteGuard.estPublic(path, releaseMode: true),
          isTrue,
          reason: path,
        );
      }
    });

    test("aucune route debug n'est publique, même en développement", () {
      expect(RouteGuard.publics().contains('/debug'), isFalse);
      expect(
        RouteGuard.publics(releaseMode: false).contains('/debug'),
        isFalse,
      );
      expect(RouteGuard.estPublic('/debug', releaseMode: false), isFalse);
    });

    test("un espace protégé n'est jamais public en release", () {
      expect(RouteGuard.estPublic('/home', releaseMode: true), isFalse);
      expect(
        RouteGuard.estPublic('/admin/dashboard', releaseMode: true),
        isFalse,
      );
    });
  });
}
