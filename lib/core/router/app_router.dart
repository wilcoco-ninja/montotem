import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/router/route_guard.dart';

// ── Admin ──────────────────────────────────────────────────────────────
import 'package:montotem/features/admin/presentation/admin_control_tower_screen.dart';
import 'package:montotem/features/admin/presentation/admin_lieux_screen.dart';
import 'package:montotem/features/admin/presentation/admin_stock_pro_screen.dart';
import 'package:montotem/features/admin/presentation/admin_finance_screen.dart';
import 'package:montotem/features/admin/presentation/admin_dashboard_screen.dart';
import 'package:montotem/features/admin/presentation/admin_leaderboard_screen.dart';
import 'package:montotem/features/admin/presentation/admin_notifications_screen.dart';
import 'package:montotem/features/admin/presentation/admin_revenue_screen.dart';
import 'package:montotem/features/admin/presentation/admin_providers_screen.dart';
import 'package:montotem/features/admin/presentation/admin_settings_screen.dart';
import 'package:montotem/features/admin/presentation/admin_parametres_screen.dart';
import 'package:montotem/features/admin/presentation/admin_sos_screen.dart';
import 'package:montotem/features/admin/presentation/admin_tariffs_screen.dart';
import 'package:montotem/features/admin/presentation/admin_tracking_screen.dart';
import 'package:montotem/features/admin/presentation/admin_users_screen.dart';
import 'package:montotem/features/admin/presentation/admin_reports_screen.dart';
import 'package:montotem/features/admin/presentation/admin_rides_screen.dart';
import 'package:montotem/features/admin/presentation/admin_roles_screen.dart';
import 'package:montotem/features/admin/presentation/admin_topups_screen.dart';
import 'package:montotem/features/admin/presentation/admin_pieces_screen.dart';
import 'package:montotem/features/admin/presentation/admin_propositions_screen.dart';
import 'package:montotem/features/admin/presentation/admin_mfa_enrolement_screen.dart';
import 'package:montotem/features/admin/presentation/admin_session_garde.dart';

// ── Auth & Onboarding ──────────────────────────────────────────────────
import 'package:montotem/features/auth/presentation/admin_login_screen.dart';
import 'package:montotem/features/auth/presentation/client_auth_screen.dart';
import 'package:montotem/features/auth/presentation/client_email_signup_screen.dart';
import 'package:montotem/features/auth/presentation/client_registration_screen.dart';
import 'package:montotem/features/auth/presentation/email_otp_verify_screen.dart';
import 'package:montotem/features/auth/presentation/politique_confidentialite_screen.dart';
import 'package:montotem/features/atelier/presentation/atelier_etagere_screen.dart';
import 'package:montotem/features/auth/presentation/otp_verify_screen.dart';
import 'package:montotem/features/auth/presentation/password_setup_screen.dart';
import 'package:montotem/features/auth/presentation/phone_entry_screen.dart';
import 'package:montotem/features/driver/presentation/driver_home_screen.dart';
import 'package:montotem/features/driver/presentation/driver_profile_screen.dart';
import 'package:montotem/features/driver/presentation/driver_rides_screen.dart';
import 'package:montotem/features/driver/presentation/driver_onboarding_screen.dart';
import 'package:montotem/features/auth/presentation/pro_login_screen.dart';
import 'package:montotem/features/auth/presentation/quick_name_screen.dart';
import 'package:montotem/features/auth/presentation/quick_signup_screen.dart';
import 'package:montotem/features/auth/presentation/role_selection_screen.dart';

// ── Urgence & SOS ──────────────────────────────────────────────────────
import 'package:montotem/features/sos/presentation/provider_sos_detail_screen.dart';
import 'package:montotem/features/sos/presentation/provider_sos_screen.dart';
import 'package:montotem/features/sos/presentation/sos_suivi_screen.dart';
import 'package:montotem/features/emergency/data/emergency_places_repository.dart';
import 'package:montotem/features/emergency/domain/emergency_models.dart';
import 'package:montotem/features/emergency/presentation/emergency_route_screen.dart';
import 'package:montotem/features/emergency/presentation/emergency_services_screen.dart';
import 'package:montotem/features/emergency/presentation/sos_screen.dart';

// ── Client & Carte ─────────────────────────────────────────────────────
import 'package:montotem/features/map/presentation/matching_screen.dart';
import 'package:montotem/features/map/presentation/map_home_screen.dart';
import 'package:montotem/features/fun/presentation/coffres_screen.dart';
import 'package:montotem/features/home/presentation/client_profile_screen.dart';
import 'package:montotem/features/home/presentation/decouverte_screen.dart';

import 'package:montotem/features/payment/presentation/payment_screen.dart';
import 'package:montotem/features/requests/presentation/client_request_detail_screen.dart';
import 'package:montotem/features/requests/presentation/mes_demandes_screen.dart';
import 'package:montotem/features/requests/presentation/nouvelle_demande_screen.dart';

// ── Prestataire ────────────────────────────────────────────────────────
import 'package:montotem/features/provider/presentation/provider_catalog_screen.dart';
import 'package:montotem/features/provider/presentation/provider_identity_screen.dart';
import 'package:montotem/features/provider/presentation/provider_justificatif_ajout_screen.dart';
import 'package:montotem/features/provider/presentation/provider_lieu_screen.dart';
import 'package:montotem/features/provider/presentation/provider_stock_screen.dart';
import 'package:montotem/features/provider/presentation/provider_dossier_etat_screen.dart';
import 'package:montotem/features/provider/presentation/provider_metiers_screen.dart';
import 'package:montotem/features/provider/presentation/provider_mission_screen.dart';
import 'package:montotem/features/provider/presentation/provider_registration_screen.dart';
import 'package:montotem/features/provider/presentation/provider_skills_screen.dart';
import 'package:montotem/features/provider/presentation/provider_shell.dart';
import 'package:montotem/features/rides/presentation/provider_ride_screen.dart';
import 'package:montotem/features/rides/presentation/provider_rides_screen.dart';
import 'package:montotem/features/rides/presentation/ride_request_screen.dart';
import 'package:montotem/features/rides/presentation/ride_tracking_screen.dart';
import 'package:montotem/features/rides/presentation/rides_history_screen.dart';
import 'package:montotem/features/rides/domain/ride_model.dart';
import 'package:montotem/features/sos/presentation/assistant_panne_screen.dart';
import 'package:montotem/features/wallet/presentation/provider_wallet_screen.dart';
import 'package:montotem/features/tracking/domain/prestataire_model.dart';

// ── Extensions Totem ───────────────────────────────────────────────────
import 'totem_routes.dart';

class AppRouter {
  AppRouter._();

  static bool? _adminCache;
  static String? _roleCache;
  static bool? _completeCache;
  static final _AuthRefresh _refresh = _AuthRefresh();

  static Future<String?> _redirectGuard(
    BuildContext context,
    GoRouterState state,
  ) async {
    final loc = state.matchedLocation;
    final session = Supabase.instance.client.auth.currentSession;

    final AuthSnapshot auth = session == null
        ? const AuthSnapshot.visiteur()
        : await _instantane(loc);

    return RouteGuard.decide(
      location: loc,
      flavor: AppFlavor.current,
      auth: auth,
      releaseMode: kReleaseMode,
    );
  }

  /// Construit l'instantané d'authentification : rôle et complétude depuis
  /// `profiles`, statut admin depuis la RPC `is_admin` (seulement pour les
  /// routes /admin). Caches invalidés à chaque changement d'état auth.
  static Future<AuthSnapshot> _instantane(String loc) async {
    final client = Supabase.instance.client;
    var role = _roleCache;
    var complete = _completeCache;
    if (role == null || complete == null) {
      try {
        final uid = client.auth.currentUser?.id;
        if (uid == null) return const AuthSnapshot.visiteur();
        final row = await client
            .from('profiles')
            .select('role, inscription_complete')
            .eq('id', uid)
            .maybeSingle();
        role = row?['role']?.toString();
        complete = row?['inscription_complete'] == true;
        _roleCache = role;
        _completeCache = complete;
      } catch (_) {
        complete = false;
      }
    }
    final admin = loc.startsWith('/admin') ? await _estAdmin() : false;
    // 2.3 Compte vérifié : e-mail ou téléphone confirmé côté Supabase.
    final user = client.auth.currentUser;
    final verifie =
        user == null ||
        (user.emailConfirmedAt ?? '').isNotEmpty ||
        (user.phoneConfirmedAt ?? '').isNotEmpty;
    return AuthSnapshot.utilisateur(
      role: role,
      inscriptionComplete: complete,
      isAdmin: admin,
      compteVerifie: verifie,
    );
  }

  static Future<bool> _estAdmin() async {
    if (_adminCache != null) return _adminCache!;
    try {
      final result = await Supabase.instance.client.rpc('is_admin');
      _adminCache = result == true;
      return _adminCache!;
    } catch (_) {
      return false;
    }
  }

  /// Clé du navigateur racine : permet aux services (passerelles de
  /// paiement) d'ouvrir un écran plein écran sans propager un BuildContext.
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static final GoRouter router = GoRouter(
    navigatorKey: navigatorKey,
    // Chaque application s'ouvre sur SA porte : le client sur la carte,
    // le driver et le pro sur leur porte, l'admin sur la console.
    initialLocation: AppFlavor.current == AppFlavor.client
        ? '/'
        : AppFlavor.current.doorRoute,
    refreshListenable: _refresh,
    redirect: _redirectGuard,
    errorBuilder: (context, state) =>
        _PageIntrouvable(chemin: state.uri.toString()),
    routes: [
      GoRoute(path: '/', builder: (_, _) => const MapHomeScreen()),
      GoRoute(path: '/explore', redirect: (_, _) => '/'),
      // Découverte : premier écran d'un visiteur de l'app client, avant la
      // carte et sa position (présentation des 3 interfaces MonTotem).
      GoRoute(path: '/decouverte', builder: (_, _) => const DecouverteScreen()),
      GoRoute(path: '/welcome', redirect: (_, _) => '/login'),
      GoRoute(path: '/login', builder: (_, _) => const ClientAuthScreen()),

      // Politique de confidentialité : publique (consentement à l'inscription,
      // exigences Google Play / App Store, mentions APDP).
      GoRoute(
        path: '/confidentialite',
        builder: (_, _) => const PolitiqueConfidentialiteScreen(),
      ),

      GoRoute(path: '/pro', redirect: (_, _) => '/pro/login'),
      GoRoute(path: '/pro/login', builder: (_, _) => const ProLoginScreen()),

      // ── Espace conducteur (app MonTotem Driver) ───────────────────────────
      GoRoute(path: '/driver/login', builder: (_, _) => const ProLoginScreen()),
      GoRoute(
        path: '/register/driver',
        builder: (_, s) =>
            DriverOnboardingScreen(kindInitial: s.uri.queryParameters['kind']),
      ),
      GoRoute(
        path: '/driver/home',
        builder: (_, _) => const DriverHomeScreen(),
      ),
      GoRoute(
        path: '/driver/profile',
        builder: (_, _) => const DriverProfileScreen(),
      ),
      GoRoute(
        path: '/driver/rides',
        builder: (_, _) => const DriverRidesScreen(),
      ),
      GoRoute(
        path: '/driver/rides/:id',
        builder: (_, s) => ProviderRideScreen(rideId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/pro/register',
        redirect: (_, _) => '/register/signup?role=provider',
      ),
      GoRoute(
        path: '/forgot-password',
        builder: (_, _) => const PasswordSetupScreen(isReset: true),
      ),
      GoRoute(
        path: '/admin/login',
        builder: (_, _) => const AdminLoginScreen(),
      ),

      // R7-F — sécurité MFA du poste admin : enrôlement TOTP forcé à la
      // première connexion, re-vérification (step-up) ensuite.
      GoRoute(
        path: '/admin/mfa',
        builder: (_, _) => const AdminMfaEnrolementScreen(),
      ),

      GoRoute(path: '/join', builder: (_, _) => const RoleSelectionScreen()),
      GoRoute(
        path: '/register/role',
        builder: (_, _) => const RoleSelectionScreen(),
      ),
      GoRoute(
        path: '/register/quick',
        builder: (_, _) => const ClientAuthScreen(),
      ),
      GoRoute(
        path: '/register/quick/name',
        builder: (_, _) => const QuickNameScreen(),
      ),
      GoRoute(
        path: '/register/phone',
        builder: (_, s) =>
            PhoneEntryScreen(role: s.uri.queryParameters['role']),
      ),
      GoRoute(
        path: '/register/verify-phone',
        builder: (_, s) => OtpVerifyScreen(
          // Sur le web, `extra` est perdu au rechargement : repli sur le paramètre d'URL.
          phone: s.extra as String? ?? s.uri.queryParameters['phone'] ?? '',
          role: s.uri.queryParameters['role'],
        ),
      ),
      GoRoute(
        path: '/register/signup',
        builder: (_, s) =>
            QuickSignupScreen(role: s.uri.queryParameters['role']),
      ),
      GoRoute(
        path: '/register/password',
        builder: (_, _) => const PasswordSetupScreen(),
      ),
      GoRoute(
        path: '/register/client/email',
        builder: (_, _) => const ClientEmailSignupScreen(),
      ),
      GoRoute(
        path: '/register/verify/email',
        builder: (_, s) => EmailOtpVerifyScreen(
          email: s.uri.queryParameters['email'] ?? '',
          destination: s.uri.queryParameters['next'] ?? '/register/client',
        ),
      ),
      GoRoute(
        path: '/register/client',
        builder: (_, _) => const ClientRegistrationScreen(),
      ),

      // ── Routes personnalisées / étendues (totemRoutes) ───────────────
      ...totemRoutes,

      GoRoute(
        path: '/register/provider/classic',
        builder: (_, _) => const ProviderRegistrationScreen(),
      ),

      // Diagnostic de panne (SOS) — signaler son véhicule et son type de panne.
      GoRoute(
        path: '/assistant/panne',
        builder: (_, _) => const AssistantPanneScreen(),
      ),
      GoRoute(
        path: '/assistant/course',
        builder: (_, _) => const RideRequestScreen(),
      ),
      GoRoute(
        path: '/sos',
        builder: (_, s) {
          final t = s.uri.queryParameters['type'];
          final type = EmergencyType.values
              .where((e) => e.name == t)
              .firstOrNull;
          final partage = s.uri.queryParameters['partage'] == '1';
          return SosScreen(initialType: type, partageDirect: partage);
        },
      ),
      GoRoute(
        path: '/emergency',
        builder: (_, _) => const EmergencyServicesScreen(),
      ),
      GoRoute(
        path: '/emergency/route',
        builder: (_, s) {
          final lieu = s.extra;
          if (lieu is! EmergencyPlace) return const EmergencyServicesScreen();
          return EmergencyRouteScreen(lieu: lieu);
        },
      ),

      // Après connexion, le client revient sur la carte.
      GoRoute(
        path: '/sos/intervention/:id',
        builder: (_, s) =>
            SosSuiviScreen(interventionId: s.pathParameters['id']!),
      ),
      GoRoute(path: '/home', redirect: (_, _) => '/'),
      GoRoute(path: '/rides', builder: (_, _) => const RidesHistoryScreen()),
      GoRoute(
        path: '/rides/:id',
        builder: (_, s) => RideTrackingScreen(rideId: s.pathParameters['id']!),
      ),
      GoRoute(path: '/account', builder: (_, _) => const ClientProfileScreen()),
      GoRoute(path: '/coffres', builder: (_, _) => const CoffresScreen()),
      GoRoute(path: '/matching', builder: (_, _) => const MatchingScreen()),
      GoRoute(
        path: '/ride/new',
        builder: (_, s) => RideRequestScreen(
          kind: switch (s.uri.queryParameters['kind']) {
            'tricycle_fret' => RideKind.tricycleFret,
            'tricycle_passenger' => RideKind.tricyclePassagers,
            _ => RideKind.zemidjan,
          },
        ),
      ),
      GoRoute(
        path: '/nouvelle-demande',
        builder: (_, s) {
          final p = s.extra;
          if (p is! Prestataire) return const MatchingScreen();
          return NouvelleDemandeScreen(prestataire: p);
        },
      ),
      GoRoute(
        path: '/mes-demandes',
        builder: (_, _) => const MesDemandesScreen(),
      ),
      GoRoute(
        path: '/mes-demandes/:id',
        builder: (_, s) =>
            ClientRequestDetailScreen(requestId: s.pathParameters['id']!),
      ),
      GoRoute(path: '/payment', builder: (_, _) => const PaymentScreen()),

      GoRoute(path: '/provider/home', builder: (_, _) => const ProviderShell()),
      GoRoute(
        path: '/provider/earnings',
        builder: (_, _) => const ProviderShell(initialTab: 1),
      ),
      GoRoute(
        path: '/provider/catalog',
        builder: (_, _) => const ProviderCatalogScreen(),
      ),
      GoRoute(
        path: '/provider/profile',
        builder: (_, _) => const ProviderShell(initialTab: 2),
      ),
      GoRoute(
        path: '/provider/identity',
        builder: (_, _) => const ProviderIdentityScreen(),
      ),
      GoRoute(
        path: '/provider/mission/:id',
        builder: (_, s) =>
            ProviderMissionScreen(missionId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/provider/competences',
        builder: (_, _) => const ProviderSkillsScreen(),
      ),
      GoRoute(
        path: '/provider/metiers',
        builder: (_, _) => const ProviderMetiersScreen(),
      ),
      GoRoute(
        path: '/provider/justificatif',
        builder: (_, _) => const ProviderJustificatifAjoutScreen(),
      ),
      // R6 (E) — « Mon lieu de travail » (fixe et/ou mobile) et
      // « Mon stock de pièces » (étagère PRIVÉE, flag-gated).
      GoRoute(
        path: '/provider/lieu',
        builder: (_, _) => const ProviderLieuScreen(),
      ),
      GoRoute(
        path: '/provider/stock',
        builder: (_, _) => const ProviderStockScreen(),
      ),
      // R7 (A+B) — « Mon dossier d'inscription » : états du compte,
      // confirmation du contact (OTP natif), soumission (flag
      // `pro.onboarding_v2.enabled`, machine à états SERVEUR).
      GoRoute(
        path: '/provider/dossier',
        builder: (_, _) => const ProviderDossierEtatScreen(),
      ),
      GoRoute(
        path: '/provider/wallet',
        builder: (_, _) => const ProviderWalletScreen(),
      ),
      GoRoute(
        path: '/provider/atelier',
        builder: (_, _) => const AtelierEtagereScreen(),
      ),
      GoRoute(
        path: '/provider/sos',
        builder: (_, _) => const ProviderSosScreen(),
      ),
      GoRoute(
        path: '/provider/sos/:id',
        builder: (_, s) =>
            ProviderSosDetailScreen(interventionId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/provider/rides',
        builder: (_, _) => const ProviderRidesScreen(),
      ),
      GoRoute(
        path: '/provider/rides/:id',
        builder: (_, s) => ProviderRideScreen(rideId: s.pathParameters['id']!),
      ),

      // ── Routes Administrateur ────────────────────────────────────────
      GoRoute(
        path: '/admin/dashboard',
        builder: (_, _) =>
            const AdminSessionGarde(child: AdminDashboardScreen()),
      ),
      GoRoute(
        path: '/admin/control',
        builder: (_, s) => AdminSessionGarde(
          child: AdminControlTowerScreen(
            initialTab: int.tryParse(s.uri.queryParameters['tab'] ?? '') ?? 0,
          ),
        ),
      ),
      GoRoute(
        path: '/admin/users',
        builder: (_, _) => const AdminSessionGarde(child: AdminUsersScreen()),
      ),
      GoRoute(
        path: '/admin/providers',
        builder: (_, _) =>
            const AdminSessionGarde(child: AdminProvidersScreen()),
      ),
      // Poste « Responsable Partenaires » (phase R5) — pièces justificatives
      // et propositions de référentiel.
      GoRoute(
        path: '/admin/partenaires/pieces',
        builder: (_, _) => const AdminSessionGarde(child: AdminPiecesScreen()),
      ),
      GoRoute(
        path: '/admin/partenaires/propositions',
        builder: (_, _) =>
            const AdminSessionGarde(child: AdminPropositionsScreen()),
      ),
      // R6 (G) — lieux à vérifier + consultation LECTURE SEULE du stock
      // d'un pro (chaque ouverture auditée côté serveur).
      GoRoute(
        path: '/admin/partenaires/lieux',
        builder: (_, _) => const AdminSessionGarde(child: AdminLieuxScreen()),
      ),
      GoRoute(
        path: '/admin/partenaires/stock',
        builder: (_, s) => AdminSessionGarde(
          child: AdminStockProScreen(
            providerId: s.uri.queryParameters['provider'] ?? '',
            nom: s.uri.queryParameters['nom'],
          ),
        ),
      ),
      GoRoute(
        path: '/admin/revenue',
        builder: (_, _) => const AdminSessionGarde(child: AdminRevenueScreen()),
      ),
      GoRoute(
        path: '/admin/tracking',
        builder: (_, _) =>
            const AdminSessionGarde(child: AdminTrackingScreen()),
      ),
      GoRoute(
        path: '/admin/leaderboard',
        builder: (_, _) =>
            const AdminSessionGarde(child: AdminLeaderboardScreen()),
      ),
      GoRoute(
        path: '/admin/notifications',
        builder: (_, _) =>
            const AdminSessionGarde(child: AdminNotificationsScreen()),
      ),
      GoRoute(
        path: '/admin/settings',
        builder: (_, _) =>
            const AdminSessionGarde(child: AdminSettingsScreen()),
      ),
      // Supervision SOS temps réel : alertes terrain avec GPS exact,
      // identité du demandeur et statut de prise en charge.
      GoRoute(
        path: '/admin/sos',
        builder: (_, _) => const AdminSessionGarde(child: AdminSosScreen()),
      ),
      // Paramètres opérationnels : règles du mode nuit + sondages.
      GoRoute(
        path: '/admin/parametres',
        builder: (_, _) =>
            const AdminSessionGarde(child: AdminParametresScreen()),
      ),
      GoRoute(
        path: '/admin/tariffs',
        builder: (_, _) => const AdminSessionGarde(child: AdminTariffsScreen()),
      ),
      GoRoute(
        path: '/admin/reports',
        builder: (_, _) => const AdminSessionGarde(child: AdminReportsScreen()),
      ),
      GoRoute(
        path: '/admin/rides',
        builder: (_, _) => const AdminSessionGarde(child: AdminRidesScreen()),
      ),
      GoRoute(
        path: '/admin/roles',
        builder: (_, _) => const AdminSessionGarde(child: AdminRolesScreen()),
      ),
      GoRoute(
        path: '/admin/topups',
        builder: (_, _) => const AdminSessionGarde(child: AdminTopupsScreen()),
      ),
      GoRoute(
        path: '/admin/finance',
        builder: (_, _) => const AdminSessionGarde(child: AdminFinanceScreen()),
      ),
    ],
  );
}

class _AuthRefresh extends ChangeNotifier {
  _AuthRefresh() {
    _sub = Supabase.instance.client.auth.onAuthStateChange.listen((_) {
      AppRouter._adminCache = null;
      AppRouter._roleCache = null;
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
    const double size = 64;
    return Scaffold(
      appBar: AppBar(title: const Text('Page introuvable')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.explore_off_rounded, size: size),
              const SizedBox(height: 16),
              Text(
                "Cette page n'existe pas :\n$chemin",
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16),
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

final GoRouter appRouter = AppRouter.router;
