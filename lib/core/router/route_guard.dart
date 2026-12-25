import 'package:flutter/foundation.dart' show debugPrint, kDebugMode, kIsWeb;

import 'package:montotem/core/flavor/app_flavor.dart';

/// Photographie immuable de l'état d'authentification au moment du routage.
///
/// Objet de données pur : [RouteGuard] le consomme sans dépendance à
/// Supabase, ce qui rend toute la matrice de redirection testable.
class AuthSnapshot {
  const AuthSnapshot({
    required this.connected,
    this.role,
    this.inscriptionComplete = false,
    this.isAdmin = false,
    this.compteVerifie = true,
    this.verificationIndisponible = false,
  });

  /// Visiteur non connecté.
  const AuthSnapshot.visiteur() : this(connected: false);

  /// Utilisateur connecté. [role] peut être null si son profil n'existe pas;
  /// une erreur de lecture est signalée par [verificationIndisponible].
  const AuthSnapshot.utilisateur({
    required this.role,
    required this.inscriptionComplete,
    this.isAdmin = false,
    this.compteVerifie = true,
    this.verificationIndisponible = false,
  }) : connected = true;

  final bool connected;

  /// Valeur de `profiles.role` : client | provider | admin, ou null.
  final String? role;

  /// `profiles.inscription_complete`.
  final bool inscriptionComplete;

  /// Résultat de la RPC `is_admin` (seulement calculé pour les routes /admin).
  final bool isAdmin;

  /// E-mail ou téléphone confirmé côté Supabase. Un compte dont la session
  /// est ouverte mais non vérifiée n'accède à aucun écran, pas même à la
  /// création de profil (/register/*).
  final bool compteVerifie;

  /// La lecture du profil ou la vérification admin a échoué. Ce n'est pas une
  /// preuve que le profil est incomplet : les routes protégées restent fermées
  /// et proposent une nouvelle tentative.
  final bool verificationIndisponible;
}

/// Garde de routage pure : décide, sans effet de bord, si un emplacement est
/// accessible ou vers où rediriger.
///
/// Règles :
///  1. Chaque application accepte uniquement ses routes propres et les routes
///     communes.
///  2. Non connecté → la porte d'authentification du rôle visé.
///  3. Chaque rôle est enfermé dans SON espace.
///  4. Profil incomplet → le formulaire d'inscription de son application.
///  5. Session ouverte mais compte non vérifié (OTP non confirmé) → la porte.
class RouteGuard {
  RouteGuard._();

  static const String routeVerificationIndisponible = '/session-indisponible';

  /// Routes accessibles sans compte dans le flavor lancé.
  static List<String> publics({required AppFlavor flavor}) {
    const shared = [
      '/confidentialite',
      '/forgot-password',
      routeVerificationIndisponible,
    ];
    const inscriptionsPartagees = [
      '/register/phone',
      '/register/verify-phone',
      '/register/signup',
      '/register/password',
      '/register/verify/email',
    ];

    return [
      ...shared,
      ...switch (flavor) {
        AppFlavor.client => [
          '/',
          '/explore',
          '/welcome',
          '/login',
          '/home',
          '/register/quick',
          '/register/client',
          '/register/client/email',
          ...inscriptionsPartagees,
          '/assistant',
          '/sos',
          '/emergency',
          '/survie',
        ],
        AppFlavor.driver => [
          '/driver/login',
          '/register/driver',
          '/register/transport',
          ...inscriptionsPartagees,
          '/sos',
          '/emergency',
          '/survie',
        ],
        AppFlavor.pro => [
          '/pro',
          '/pro/login',
          '/register/provider',
          ...inscriptionsPartagees,
          '/sos',
          '/emergency',
          '/survie',
        ],
        AppFlavor.admin => ['/admin/login'],
      },
    ];
  }

  static bool estPublic(String path, {required AppFlavor flavor}) {
    if (publics(flavor: flavor).contains(path)) return true;
    final prefixes = switch (flavor) {
      AppFlavor.client => ['/register/quick', '/register/client', '/emergency'],
      AppFlavor.driver => [
        '/register/driver',
        '/register/transport',
        '/emergency',
      ],
      AppFlavor.pro => ['/register/provider', '/emergency'],
      AppFlavor.admin => const <String>[],
    };
    return prefixes.any((prefix) => path.startsWith('$prefix/'));
  }

  /// Vérifie que [path] appartient à l'application [flavor].
  ///
  /// Les routes communes restent accessibles à tous les flavors. Toute route
  /// étrangère revient à la racine du client ou à la porte de l'autre app.
  static bool cheminAutorise(String path, AppFlavor flavor) {
    const communes = <String>[
      '/confidentialite',
      '/forgot-password',
      '/session-indisponible',
    ];
    if (communes.contains(path)) {
      return true;
    }

    // La carte est publique, mais ses sous-parcours gardent leurs règles.
    if (flavor == AppFlavor.client && path == '/assistant') {
      return true;
    }

    return switch (flavor) {
      AppFlavor.client => [
        '/',
        '/explore',
        '/welcome',
        '/login',
        '/register/client',
        '/register/quick',
        '/register/phone',
        '/register/verify-phone',
        '/register/signup',
        '/register/password',
        '/register/client/email',
        '/register/verify/email',
        '/home',
        '/rides',
        '/account',
        '/coffres',
        '/matching',
        '/ride',
        '/nouvelle-demande',
        '/mes-demandes',
        '/payment',
        '/assistant/course',
        '/assistant/panne',
        '/sos',
        '/emergency',
        '/survie',
      ].any((p) => path == p || path.startsWith('$p/')),
      AppFlavor.driver => [
        '/',
        '/driver',
        '/provider/identity',
        '/provider/wallet',
        '/register/driver',
        '/register/transport',
        '/register/phone',
        '/register/verify-phone',
        '/register/signup',
        '/register/password',
        '/register/verify/email',
        '/driver/login',
        '/sos',
        '/emergency',
        '/survie',
      ].any((p) => path == p || path.startsWith('$p/')),
      AppFlavor.pro => [
        '/',
        '/provider',
        '/register/provider',
        '/pro/login',
        '/pro',
        '/register/phone',
        '/register/verify-phone',
        '/register/signup',
        '/register/password',
        '/register/verify/email',
        '/sos',
        '/emergency',
        '/survie',
      ].any((p) => path == p || path.startsWith('$p/')),
      AppFlavor.admin => [
        '/',
        '/admin',
      ].any((p) => path == p || path.startsWith('$p/')),
    };
  }

  /// Écrans réservés au rôle client (prefixes).
  static const List<String> _ecransClient = [
    '/home',
    '/matching',
    '/nouvelle-demande',
    '/mes-demandes',
    '/account',
    '/ride/new',
    '/coffres',
    '/rides',
    '/payment',
    '/assistant/course',
    '/assistant/panne',
  ];

  static bool _estEcranClient(String path) =>
      _ecransClient.any((p) => path == p || path.startsWith('$p/'));

  /// Rôle attendu dans chaque application.
  static String _roleAttendu(AppFlavor flavor) => switch (flavor) {
    AppFlavor.client => 'client',
    AppFlavor.driver => 'provider',
    AppFlavor.pro => 'provider',
    AppFlavor.admin => 'admin',
  };

  /// Décision de redirection. Retourne null si l'accès est autorisé.
  static String? decide({
    required String location,
    required AppFlavor flavor,
    required AuthSnapshot auth,
    bool isWeb = kIsWeb,
  }) {
    if (kDebugMode) {
      debugPrint(
        '[RouteGuard] flavor=${flavor.name} location=$location '
        'connected=${auth.connected} role=${auth.role ?? "-"} '
        'complete=${auth.inscriptionComplete} isAdmin=${auth.isAdmin}',
      );
    }
    if (location == routeVerificationIndisponible) {
      return auth.connected && auth.verificationIndisponible ? null : '/';
    }
    if (flavor == AppFlavor.client &&
        (location == '/pro/login' || location == '/driver/login') &&
        (!auth.connected || auth.role != 'provider')) {
      return '/';
    }
    if (flavor == AppFlavor.client &&
        (location == '/pro/login' || location == '/driver/login') &&
        auth.role == 'provider') {
      if (auth.compteVerifie) return null;
    }
    if (!cheminAutorise(location, flavor)) {
      return flavor == AppFlavor.client ? '/' : flavor.doorRoute;
    }
    if (auth.connected && auth.verificationIndisponible) {
      if (location != '/' &&
          !location.startsWith('/register') &&
          estPublic(location, flavor: flavor)) {
        return null;
      }
      return routeVerificationIndisponible;
    }

    if (location == '/explore') return '/';
    if (location == '/') return _racine(flavor, auth, isWeb);
    if (location == '/assistant/panne' &&
        flavor == AppFlavor.client &&
        !auth.connected) {
      return null;
    }

    // 2.3 Compte non vérifié : tout renvoyer à la porte (y compris /register/*,
    // normalement public). Si l'emplacement est déjà la porte, ne pas
    // rediriger (éviter une boucle de redirection).
    if (!auth.compteVerifie) {
      final porte = _porte(location, flavor);
      if (porte != location) return porte;
    }

    if (estPublic(location, flavor: flavor)) return null;

    if (!auth.connected) return _porte(location, flavor);

    if (_estDansEspace(location, 'admin')) {
      if (flavor != AppFlavor.admin) {
        return _destinationEspace(flavor, auth);
      }
      if (auth.role == 'admin' && auth.isAdmin && auth.inscriptionComplete) {
        return null;
      }
      return '/admin/login';
    }

    if (_estDansEspace(location, 'driver')) {
      if (flavor != AppFlavor.driver) {
        return _destinationEspace(flavor, auth);
      }
      return _accesProvider(auth, flavor);
    }

    if (_estDansEspace(location, 'provider')) {
      if (flavor == AppFlavor.driver &&
          _estRouteComptePrestatairePartagee(location)) {
        return _accesProvider(auth, flavor);
      }
      if (flavor != AppFlavor.pro) {
        return _destinationEspace(flavor, auth);
      }
      return _accesProvider(auth, flavor);
    }

    if (_estEcranClient(location)) {
      if (flavor != AppFlavor.client) {
        return _destinationEspace(flavor, auth);
      }
      if (auth.role != 'client') return _destinationEspace(flavor, auth);
      if (!auth.inscriptionComplete) return '/register/client';
      return null;
    }

    return null;
  }

  static bool _estDansEspace(String path, String espace) =>
      path == '/$espace' || path.startsWith('/$espace/');

  static bool _estRouteComptePrestatairePartagee(String path) =>
      path == '/provider/identity' || path == '/provider/wallet';

  static String? _accesProvider(AuthSnapshot auth, AppFlavor flavor) {
    if (auth.role != 'provider') return flavor.doorRoute;
    if (!auth.inscriptionComplete) return flavor.registerRoute;
    return null;
  }

  /// Renvoie un utilisateur authentifié vers l'espace associé au flavor lancé.
  static String _destinationEspace(AppFlavor flavor, AuthSnapshot auth) {
    if (flavor == AppFlavor.client) {
      if (auth.role == 'client') {
        return auth.inscriptionComplete ? '/home' : '/register/client';
      }
      if (auth.role == 'provider') return '/pro/login';
      return auth.role == 'admin' ? '/' : '/login';
    }

    if (flavor == AppFlavor.admin) {
      return auth.role == 'admin' && auth.isAdmin
          ? '/admin/dashboard'
          : '/admin/login';
    }

    if (auth.role != 'provider') return flavor.doorRoute;
    if (!auth.inscriptionComplete) return flavor.registerRoute;
    return flavor.homeRoute;
  }

  /// Sortie sur '/'. La carte est publique pour l'app client ; les autres
  /// applications y voient leur espace ou leur porte.
  static String? _racine(AppFlavor flavor, AuthSnapshot auth, bool isWeb) {
    if (flavor != AppFlavor.client) return _espaceOuPorte(flavor, auth, isWeb);

    if (!auth.connected) return null;
    if (auth.role == 'provider') return '/pro/login';
    if (auth.role == 'admin') return null;
    if (auth.role != 'client') return '/login';
    if (!auth.inscriptionComplete) return '/register/client';
    return null;
  }

  /// Où mener un visiteur de '/' dans une application non client.
  static String _espaceOuPorte(
    AppFlavor flavor,
    AuthSnapshot auth,
    bool isWeb,
  ) {
    final roleAttendu = _roleAttendu(flavor);
    if (!auth.connected || auth.role == null || auth.role != roleAttendu) {
      return flavor.doorRoute;
    }
    if (!auth.inscriptionComplete) {
      return switch (flavor) {
        AppFlavor.client => '/register/client',
        AppFlavor.driver => '/register/driver',
        AppFlavor.pro => '/register/provider/depannage',
        AppFlavor.admin => '/admin/login',
      };
    }
    return switch (flavor) {
      AppFlavor.client => '/home',
      AppFlavor.driver => '/driver/home',
      AppFlavor.pro => '/provider/home',
      AppFlavor.admin => isWeb ? '/admin/dashboard' : '/admin/login',
    };
  }

  /// Porte d'authentification pour un emplacement protégé, hors racine.
  static String _porte(String location, AppFlavor flavor) {
    if (location.startsWith('/admin')) return '/admin/login';
    if (location.startsWith('/driver')) return '/driver/login';
    if (location.startsWith('/provider')) {
      return flavor == AppFlavor.driver ? '/driver/login' : '/pro/login';
    }
    return flavor == AppFlavor.client ? '/login' : flavor.doorRoute;
  }
}
