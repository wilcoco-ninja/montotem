import 'dart:async';
import 'dart:developer' as developer;

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/router/route_continuation.dart';
import 'package:montotem/core/router/route_guard.dart';
import 'package:montotem/core/router/route_table.dart';

class AppRouter {
  AppRouter._();

  static bool? _adminCache;
  static String? _roleCache;
  static bool? _completeCache;
  static bool _profileCacheLoaded = false;
  static bool _verificationIndisponible = false;
  static Future<bool> Function()? _adminAccessVerifier;
  static final _AuthRefresh _refresh = _AuthRefresh();
  static List<RouteBase>? _configuredRoutes;
  static GoRouter? _router;

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static void configure(
    List<RouteBase> routes, {
    Future<bool> Function()? adminAccessVerifier,
  }) {
    if (_configuredRoutes != null) {
      throw StateError(
        'AppRouter.configure(routes) ne peut être appelé qu’une seule fois.',
      );
    }
    _configuredRoutes = List<RouteBase>.unmodifiable(routes);
    _adminAccessVerifier = adminAccessVerifier;
  }

  static GoRouter get router {
    final routes = _configuredRoutes;
    if (routes == null) {
      throw StateError(
        'AppRouter.configure(routes) doit être appelé avant bootstrap.',
      );
    }
    return _router ??= GoRouter(
      navigatorKey: navigatorKey,
      initialLocation: AppFlavor.current == AppFlavor.client
          ? '/'
          : AppFlavor.current.doorRoute,
      refreshListenable: _refresh,
      redirect: _redirectGuard,
      errorBuilder: (context, state) =>
          _PageIntrouvable(chemin: state.uri.toString()),
      routes: routes,
    );
  }

  static void invalidateProfileCache() {
    _roleCache = null;
    _completeCache = null;
    _profileCacheLoaded = false;
  }

  static Future<String?> _redirectGuard(
    BuildContext context,
    GoRouterState state,
  ) async {
    final loc = state.uri.path;
    final routes = _configuredRoutes;
    if (loc != '/' && routes != null && !RouteTable.containsPath(routes, loc)) {
      return null;
    }
    if (loc == RouteContinuation.sosAssistant) {
      RouteContinuation.remember(loc);
    }
    if (loc == RouteGuard.routeVerificationIndisponible &&
        _verificationIndisponible) {
      return null;
    }
    final session = Supabase.instance.client.auth.currentSession;
    final auth = session == null ? _sessionAbsente() : await _instantane(loc);
    _verificationIndisponible = auth.verificationIndisponible;

    final redirect = RouteGuard.decide(
      location: loc,
      flavor: AppFlavor.current,
      auth: auth,
    );
    if (loc == RouteContinuation.sosAssistant) {
      if (redirect != null) return RouteContinuation.append(redirect, loc);
      RouteContinuation.clearPending();
    }
    return redirect;
  }

  static Future<AuthSnapshot> _instantane(String loc) async {
    final client = Supabase.instance.client;
    if (!_profileCacheLoaded) {
      try {
        final uid = client.auth.currentUser?.id;
        if (uid == null) return _verificationEchouee(client);
        final row = await client
            .from('profiles')
            .select('role, inscription_complete')
            .eq('id', uid)
            .maybeSingle()
            .timeout(const Duration(seconds: 4));
        _roleCache = row?['role']?.toString();
        _completeCache = row?['inscription_complete'] == true;
        _profileCacheLoaded = true;
      } catch (e, stackTrace) {
        developer.log(
          'Vérification du profil temporairement indisponible',
          error: e,
          stackTrace: stackTrace,
          name: 'AppRouter',
        );
        return _verificationEchouee(client);
      }
    }

    var admin = false;
    final verificationAdminRequise =
        loc.startsWith('/admin') ||
        (loc == '/' && AppFlavor.current == AppFlavor.admin);
    if (verificationAdminRequise) {
      try {
        final verifier = _adminAccessVerifier;
        if (verifier == null) {
          throw StateError('Admin access verifier was not configured.');
        }
        _adminCache = await verifier();
        admin = _adminCache!;
      } catch (e, stackTrace) {
        developer.log(
          'Vérification admin temporairement indisponible',
          error: e,
          stackTrace: stackTrace,
          name: 'AppRouter',
        );
        return _verificationEchouee(client);
      }
    }

    _verificationIndisponible = false;
    final user = client.auth.currentUser;
    return AuthSnapshot.utilisateur(
      role: _roleCache,
      inscriptionComplete: _completeCache ?? false,
      isAdmin: admin,
      compteVerifie: _compteVerifie(user),
    );
  }

  static AuthSnapshot _verificationEchouee(SupabaseClient client) {
    _verificationIndisponible = true;
    final user = client.auth.currentUser;
    return AuthSnapshot.utilisateur(
      role: _roleCache,
      inscriptionComplete: _completeCache ?? false,
      compteVerifie: _compteVerifie(user),
      verificationIndisponible: true,
    );
  }

  static AuthSnapshot _sessionAbsente() {
    _verificationIndisponible = false;
    return const AuthSnapshot.visiteur();
  }

  static bool _compteVerifie(User? user) =>
      user == null ||
      (user.emailConfirmedAt ?? '').isNotEmpty ||
      (user.phoneConfirmedAt ?? '').isNotEmpty;

  static void retrySessionRestore() {
    _adminCache = null;
    _roleCache = null;
    _completeCache = null;
    _profileCacheLoaded = false;
    _verificationIndisponible = false;
    router.go(RouteContinuation.takePending() ?? '/');
  }
}

class _AuthRefresh extends ChangeNotifier {
  _AuthRefresh() {
    _sub = Supabase.instance.client.auth.onAuthStateChange.listen((_) {
      AppRouter._adminCache = null;
      AppRouter._roleCache = null;
      AppRouter._completeCache = null;
      AppRouter._profileCacheLoaded = false;
      AppRouter._verificationIndisponible = false;
      notifyListeners();
    });
  }

  late final StreamSubscription<AuthState> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

class _PageIntrouvable extends StatelessWidget {
  const _PageIntrouvable({required this.chemin});

  final String chemin;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Page introuvable')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.explore_off_rounded, size: 64),
              const SizedBox(height: 16),
              Text(
                "Cette page n'existe pas :\n$chemin",
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => context.go('/'),
                icon: const Icon(Icons.home_rounded),
                label: const Text("Retour à l'accueil"),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
