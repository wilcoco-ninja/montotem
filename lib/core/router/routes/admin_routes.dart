import 'package:go_router/go_router.dart';

import 'package:montotem/features/admin/presentation/admin_control_tower_screen.dart';
import 'package:montotem/features/admin/presentation/admin_dashboard_screen.dart';
import 'package:montotem/features/admin/presentation/admin_finance_screen.dart';
import 'package:montotem/features/admin/presentation/admin_leaderboard_screen.dart';
import 'package:montotem/features/admin/presentation/admin_lieux_screen.dart';
import 'package:montotem/features/admin/presentation/admin_mfa_enrolement_screen.dart';
import 'package:montotem/features/admin/presentation/admin_notifications_screen.dart';
import 'package:montotem/features/admin/presentation/admin_parametres_screen.dart';
import 'package:montotem/features/admin/presentation/admin_pieces_screen.dart';
import 'package:montotem/features/admin/presentation/admin_propositions_screen.dart';
import 'package:montotem/features/admin/presentation/admin_providers_screen.dart';
import 'package:montotem/features/admin/presentation/admin_reports_screen.dart';
import 'package:montotem/features/admin/presentation/admin_revenue_screen.dart';
import 'package:montotem/features/admin/presentation/admin_rides_screen.dart';
import 'package:montotem/features/admin/presentation/admin_roles_screen.dart';
import 'package:montotem/features/admin/presentation/admin_session_garde.dart';
import 'package:montotem/features/admin/presentation/admin_settings_screen.dart';
import 'package:montotem/features/admin/presentation/admin_sos_screen.dart';
import 'package:montotem/features/admin/presentation/admin_stock_pro_screen.dart';
import 'package:montotem/features/admin/presentation/admin_tariffs_screen.dart';
import 'package:montotem/features/admin/presentation/admin_topups_screen.dart';
import 'package:montotem/features/admin/presentation/admin_tracking_screen.dart';
import 'package:montotem/features/admin/presentation/admin_users_screen.dart';
import 'package:montotem/features/admin/presentation/admin_login_screen.dart';

final List<RouteBase> adminRoutes = [
  GoRoute(
    path: '/admin/login',
    builder: (_, _) => const AdminLoginScreen(),
  ),
  GoRoute(
    path: '/admin/mfa',
    builder: (_, _) => const AdminMfaEnrolementScreen(),
  ),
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
  GoRoute(
    path: '/admin/partenaires/pieces',
    builder: (_, _) => const AdminSessionGarde(child: AdminPiecesScreen()),
  ),
  GoRoute(
    path: '/admin/partenaires/propositions',
    builder: (_, _) =>
        const AdminSessionGarde(child: AdminPropositionsScreen()),
  ),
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
    builder: (_, _) => const AdminSessionGarde(child: AdminTrackingScreen()),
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
    builder: (_, _) => const AdminSessionGarde(child: AdminSettingsScreen()),
  ),
  GoRoute(
    path: '/admin/sos',
    builder: (_, _) => const AdminSessionGarde(child: AdminSosScreen()),
  ),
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
];
