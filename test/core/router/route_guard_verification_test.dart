import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/router/route_guard.dart';

AuthSnapshot _connecte({required bool verifie, String role = 'client'}) =>
    AuthSnapshot.utilisateur(
      role: role,
      inscriptionComplete: true,
      compteVerifie: verifie,
    );

void main() {
  group('RouteGuard — compte non vérifié (OTP non confirmé)', () {
    test('écran client protégé → porte /login', () {
      expect(
        RouteGuard.decide(
          location: '/home',
          flavor: AppFlavor.client,
          auth: _connecte(verifie: false),
        ),
        '/login',
      );
    });

    test(
      'création de profil /register/* bloquée malgré le caractère public',
      () {
        expect(
          RouteGuard.decide(
            location: '/register/client',
            flavor: AppFlavor.client,
            auth: _connecte(verifie: false),
          ),
          '/login',
        );
      },
    );

    test(
      'la porte elle-même ne redirige pas vers elle-même (pas de boucle)',
      () {
        expect(
          RouteGuard.decide(
            location: '/login',
            flavor: AppFlavor.client,
            auth: _connecte(verifie: false),
          ),
          isNull,
        );
      },
    );

    test('espace prestataire → porte de cette app', () {
      expect(
        RouteGuard.decide(
          location: '/provider/home',
          flavor: AppFlavor.pro,
          auth: _connecte(verifie: false, role: 'provider'),
        ),
        '/pro/login',
      );
    });

    test('carte publique / : la racine conserve sa logique propre', () {
      expect(
        RouteGuard.decide(
          location: '/',
          flavor: AppFlavor.client,
          auth: _connecte(verifie: false),
        ),
        isNull,
      );
    });
  });

  group('RouteGuard — compte vérifié : comportement inchangé', () {
    test('écran client protégé autorisé', () {
      expect(
        RouteGuard.decide(
          location: '/home',
          flavor: AppFlavor.client,
          auth: _connecte(verifie: true),
        ),
        isNull,
      );
    });

    test('création de profil /register/* autorisée', () {
      expect(
        RouteGuard.decide(
          location: '/register/client',
          flavor: AppFlavor.client,
          auth: _connecte(verifie: true),
        ),
        isNull,
      );
    });

    test(
      'compteVerifie est vrai par défaut (snapshots existants non brisés)',
      () {
        const snapshot = AuthSnapshot.utilisateur(
          role: 'client',
          inscriptionComplete: true,
        );
        expect(snapshot.compteVerifie, isTrue);
        expect(
          RouteGuard.decide(
            location: '/mes-demandes',
            flavor: AppFlavor.client,
            auth: snapshot,
          ),
          isNull,
        );
      },
    );
  });
}
