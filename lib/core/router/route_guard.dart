import 'package:flutter/foundation.dart' show kIsWeb;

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
  });

  /// Visiteur non connecté.
  const AuthSnapshot.visiteur() : this(connected: false);

  /// Utilisateur connecté. [role] peut être null si la lecture du profil a
  /// échoué (la garde adopte alors le comportement le moins bloquant).
  const AuthSnapshot.utilisateur({
    required this.role,
    required this.inscriptionComplete,
    this.isAdmin = false,
    this.compteVerifie = true,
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
}

/// Garde de routage pure : décide, sans effet de bord, si un emplacement est
/// accessible ou vers où rediriger.
///
/// Règles (phase 3) :
///  1. Non connecté → la porte d'authentification du rôle visé (jamais un
///     espace protégé).
///  2. Chaque rôle est enfermé dans SON espace : forcer une URL d'un autre
///     rôle renvoie chez soi, jamais dans l'espace étranger.
///  3. Profil incomplet → le formulaire d'inscription de son application.
///  4. L'app client ouvre sur l'écran de découverte '/decouverte' pour un
///     visiteur (avant la carte et sa position) ; une fois la découverte
///     validée, la carte '/' redevient directement accessible. Les autres
///     applications sont renvoyées à leur porte ou leur espace.
///  5. Session ouverte mais compte non vérifié (OTP non confirmé) → la porte :
///     aucun écran protégé ni création de profil tant que le code n'est pas
///     confirmé.
class RouteGuard {
  RouteGuard._();

  /// Session courante : le visiteur a vu et validé l'écran de découverte
  /// ('Entrer comme visiteur' ou carte Client). Tant qu'il ne l'a pas fait,
  /// la racine de l'app client le renvoie vers '/decouverte'. Réinitialisé
  /// à chaque lancement de l'application.
  static bool decouverteValidee = false;

  /// Routes accessibles sans compte.
  static List<String> publics({bool releaseMode = false}) => [
    '/',
    '/decouverte',
    '/explore',
    '/welcome',
    '/join',
    '/login',
    '/confidentialite',
    '/pro',
    '/pro/login',
    '/pro/register',
    '/driver/login',
    '/forgot-password',
    '/admin/login',
    '/sos',
    '/emergency',
    '/survie',
    // Diagnostic panne : visible même aux visiteurs (la commande exige un
    // compte côté serveur).
    '/assistant/panne',
  ];

  static bool estPublic(String path, {bool releaseMode = false}) {
    if (publics(releaseMode: releaseMode).contains(path)) return true;
    if (path.startsWith('/register')) return true;
    if (path.startsWith('/emergency/')) return true;
    return false;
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
    bool releaseMode = false,
  }) {
    if (location == '/explore') return '/';
    if (location == '/') return _racine(flavor, auth, isWeb);

    // 2.3 Compte non vérifié : tout renvoyer à la porte (y compris /register/*,
    // normalement public). Si l'emplacement est déjà la porte, ne pas
    // rediriger (éviter une boucle de redirection).
    if (!auth.compteVerifie) {
      final porte = _porte(location, flavor);
      if (porte != location) return porte;
    }

    if (estPublic(location, releaseMode: releaseMode)) return null;

    if (!auth.connected) return _porte(location, flavor);

    if (location.startsWith('/admin')) {
      if (auth.isAdmin) return null;
      // Non-admin : dans la console admin, retour à sa porte ; ailleurs,
      // à l'accueil de son espace.
      return flavor == AppFlavor.admin ? '/admin/login' : '/home';
    }

    if (location.startsWith('/provider') || location.startsWith('/driver')) {
      final role = auth.role;
      if (role != null && role != 'provider') return '/home';
      return null;
    }

    if (_estEcranClient(location)) {
      switch (auth.role) {
        case 'provider':
          return '/pro/login';
        case 'admin':
          // La console admin n'existe que sur le web ; sur mobile, l'admin
          // retombe sur la carte publique.
          return isWeb ? '/admin/dashboard' : '/';
        case 'client':
        case null:
          return null;
      }
    }

    return null;
  }

  /// Sortie sur '/'. La carte est publique pour l'app client ; les autres
  /// applications y voient leur espace ou leur porte.
  static String? _racine(AppFlavor flavor, AuthSnapshot auth, bool isWeb) {
    if (flavor != AppFlavor.client) return _espaceOuPorte(flavor, auth, isWeb);

    if (!auth.connected) return decouverteValidee ? null : '/decouverte';
    if (auth.role == 'provider') return '/pro/login';
    if (auth.role == 'admin') return isWeb ? '/admin/dashboard' : null;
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
        AppFlavor.pro => '/register/provider',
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
    if (location.startsWith('/provider')) return '/pro/login';
    return flavor == AppFlavor.client ? '/login' : flavor.doorRoute;
  }
}
