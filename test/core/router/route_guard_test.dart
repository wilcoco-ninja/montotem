import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/router/route_guard.dart';

AuthSnapshot _visiteur() => const AuthSnapshot.visiteur();

AuthSnapshot _role(String role, {bool complete = true, bool admin = false}) =>
    AuthSnapshot.utilisateur(
      role: role,
      inscriptionComplete: complete,
      isAdmin: admin,
    );

void main() {
  setUp(() {
    RouteGuard.decouverteValidee = false;
  });

  group('RouteGuard — visiteur non connecté', () {
    test('le visiteur de l’app client ouvre sur l’écran de découverte', () {
      expect(
        RouteGuard.decide(
          location: '/',
          flavor: AppFlavor.client,
          auth: _visiteur(),
        ),
        '/decouverte',
      );
    });

    test('une fois la découverte validée, la carte redevient publique', () {
      RouteGuard.decouverteValidee = true;
      expect(
        RouteGuard.decide(
          location: '/',
          flavor: AppFlavor.client,
          auth: _visiteur(),
        ),
        isNull,
      );
    });

    test('écrans client protégés → /login', () {
      for (final loc in ['/ride/new', '/mes-demandes', '/payment']) {
        expect(
          RouteGuard.decide(
            location: loc,
            flavor: AppFlavor.client,
            auth: _visiteur(),
          ),
          '/login',
          reason: loc,
        );
      }
    });

    test('espace driver forcé → /driver/login', () {
      expect(
        RouteGuard.decide(
          location: '/driver/home',
          flavor: AppFlavor.client,
          auth: _visiteur(),
        ),
        '/driver/login',
      );
    });

    test('espace prestataire forcé → /pro/login', () {
      expect(
        RouteGuard.decide(
          location: '/provider/home',
          flavor: AppFlavor.client,
          auth: _visiteur(),
        ),
        '/pro/login',
      );
    });

    test('console admin forcée → /admin/login', () {
      expect(
        RouteGuard.decide(
          location: '/admin/dashboard',
          flavor: AppFlavor.client,
          auth: _visiteur(),
        ),
        '/admin/login',
      );
    });

    test('chaque flavor visite la racine → sa propre porte', () {
      expect(
        RouteGuard.decide(
          location: '/',
          flavor: AppFlavor.driver,
          auth: _visiteur(),
        ),
        '/driver/login',
      );
      expect(
        RouteGuard.decide(
          location: '/',
          flavor: AppFlavor.pro,
          auth: _visiteur(),
        ),
        '/pro/login',
      );
      expect(
        RouteGuard.decide(
          location: '/',
          flavor: AppFlavor.admin,
          auth: _visiteur(),
        ),
        '/admin/login',
      );
    });

    test('route protégée dans une app non client → porte de cette app', () {
      expect(
        RouteGuard.decide(
          location: '/mes-demandes',
          flavor: AppFlavor.pro,
          auth: _visiteur(),
        ),
        '/pro/login',
      );
    });

    test('routes publiques ouvertes à tous', () {
      for (final loc in ['/sos', '/emergency', '/assistant/panne', '/join']) {
        expect(
          RouteGuard.decide(
            location: loc,
            flavor: AppFlavor.client,
            auth: _visiteur(),
          ),
          isNull,
          reason: loc,
        );
      }
    });

    test('/explore renvoie à la carte', () {
      expect(
        RouteGuard.decide(
          location: '/explore',
          flavor: AppFlavor.client,
          auth: _visiteur(),
        ),
        '/',
      );
    });
  });

  group('RouteGuard — client connecté', () {
    final client = _role('client');

    test('carte et écrans client autorisés', () {
      for (final loc in ['/', '/ride/new', '/mes-demandes/abc', '/payment']) {
        expect(
          RouteGuard.decide(
            location: loc,
            flavor: AppFlavor.client,
            auth: client,
          ),
          isNull,
          reason: loc,
        );
      }
    });

    test('profil incomplet → formulaire client', () {
      expect(
        RouteGuard.decide(
          location: '/',
          flavor: AppFlavor.client,
          auth: _role('client', complete: false),
        ),
        '/register/client',
      );
    });

    test('espace driver interdit → /home', () {
      expect(
        RouteGuard.decide(
          location: '/driver/home',
          flavor: AppFlavor.client,
          auth: client,
        ),
        '/home',
      );
    });

    test('espace prestataire interdit → /home', () {
      expect(
        RouteGuard.decide(
          location: '/provider/wallet',
          flavor: AppFlavor.client,
          auth: client,
        ),
        '/home',
      );
    });

    test('console admin interdite → /home', () {
      expect(
        RouteGuard.decide(
          location: '/admin/users',
          flavor: AppFlavor.client,
          auth: client,
        ),
        '/home',
      );
    });
  });

  group('RouteGuard — prestataire connecté', () {
    final provider = _role('provider');

    test('espaces driver et prestataire autorisés', () {
      for (final loc in [
        '/driver/home',
        '/provider/home',
        '/provider/wallet',
      ]) {
        expect(
          RouteGuard.decide(
            location: loc,
            flavor: AppFlavor.pro,
            auth: provider,
          ),
          isNull,
          reason: loc,
        );
      }
    });

    test('écrans client interdits → /pro/login', () {
      for (final loc in [
        '/ride/new',
        '/mes-demandes',
        '/account',
        '/payment',
      ]) {
        expect(
          RouteGuard.decide(
            location: loc,
            flavor: AppFlavor.client,
            auth: provider,
          ),
          '/pro/login',
          reason: loc,
        );
      }
    });

    test('racine de l’app client → porte Pro', () {
      expect(
        RouteGuard.decide(
          location: '/',
          flavor: AppFlavor.client,
          auth: provider,
        ),
        '/pro/login',
      );
    });
  });

  group('RouteGuard — admin connecté', () {
    test('web : racine et console admin autorisées', () {
      final admin = _role('admin', admin: true);
      expect(
        RouteGuard.decide(
          location: '/',
          flavor: AppFlavor.admin,
          auth: admin,
          isWeb: true,
        ),
        '/admin/dashboard',
      );
      expect(
        RouteGuard.decide(
          location: '/admin/users',
          flavor: AppFlavor.admin,
          auth: admin,
          isWeb: true,
        ),
        isNull,
      );
    });

    test('web : écrans client interdits → console', () {
      expect(
        RouteGuard.decide(
          location: '/ride/new',
          flavor: AppFlavor.client,
          auth: _role('admin', admin: true),
          isWeb: true,
        ),
        '/admin/dashboard',
      );
    });

    test('mobile : admin sans espace dédié retombe sur la carte publique', () {
      expect(
        RouteGuard.decide(
          location: '/',
          flavor: AppFlavor.client,
          auth: _role('admin', admin: true),
          isWeb: false,
        ),
        isNull,
      );
      expect(
        RouteGuard.decide(
          location: '/ride/new',
          flavor: AppFlavor.client,
          auth: _role('admin', admin: true),
          isWeb: false,
        ),
        '/',
      );
    });
  });

  group('RouteGuard — profil incomplet dans les autres apps', () {
    test('app Pro : prestataire incomplet → /register/provider', () {
      expect(
        RouteGuard.decide(
          location: '/',
          flavor: AppFlavor.pro,
          auth: _role('provider', complete: false),
        ),
        '/register/provider',
      );
    });

    test('app Driver : prestataire incomplet → /register/driver', () {
      expect(
        RouteGuard.decide(
          location: '/',
          flavor: AppFlavor.driver,
          auth: _role('provider', complete: false),
        ),
        '/register/driver',
      );
    });

    test('app Driver : un compte client est renvoyé à la porte driver', () {
      expect(
        RouteGuard.decide(
          location: '/',
          flavor: AppFlavor.driver,
          auth: _role('client'),
        ),
        '/driver/login',
      );
    });

    test('app Pro : un compte client est renvoyé à la porte Pro', () {
      expect(
        RouteGuard.decide(
          location: '/',
          flavor: AppFlavor.pro,
          auth: _role('client'),
        ),
        '/pro/login',
      );
    });

    test('app Pro : un admin est renvoyé à la porte Pro', () {
      expect(
        RouteGuard.decide(
          location: '/',
          flavor: AppFlavor.pro,
          auth: _role('admin', admin: true),
          isWeb: true,
        ),
        '/pro/login',
      );
    });
  });

  group('RouteGuard — routes d’inscription et roles inconnus', () {
    test('routes /register/* publiques même connecté', () {
      expect(
        RouteGuard.decide(
          location: '/register/quick/name',
          flavor: AppFlavor.client,
          auth: _role('client', complete: false),
        ),
        isNull,
      );
    });

    test(
      'role illisible : accès client non bloqué, espaces étrangers fermés',
      () {
        final snapshot = _role('');
        expect(
          RouteGuard.decide(
            location: '/ride/new',
            flavor: AppFlavor.client,
            auth: snapshot,
          ),
          isNull,
        );
        expect(
          RouteGuard.decide(
            location: '/',
            flavor: AppFlavor.driver,
            auth: snapshot,
          ),
          '/driver/login',
        );
      },
    );
  });
}
