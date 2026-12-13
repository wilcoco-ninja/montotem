import 'package:go_router/go_router.dart';

import 'package:montotem/features/auth/presentation/pro_login_screen.dart';
import 'package:montotem/features/atelier/presentation/atelier_etagere_screen.dart';
import 'package:montotem/features/onboarding/presentation/provider_onboarding_screen.dart';
import 'package:montotem/features/provider/presentation/provider_catalog_screen.dart';
import 'package:montotem/features/provider/presentation/provider_dossier_etat_screen.dart';
import 'package:montotem/features/provider/presentation/provider_identity_screen.dart';
import 'package:montotem/features/provider/presentation/provider_justificatif_ajout_screen.dart';
import 'package:montotem/features/provider/presentation/provider_lieu_screen.dart';
import 'package:montotem/features/provider/presentation/provider_metiers_screen.dart';
import 'package:montotem/features/provider/presentation/provider_mission_screen.dart';
import 'package:montotem/features/provider/presentation/provider_profile_screen.dart';
import 'package:montotem/features/provider/presentation/provider_registration_screen.dart';
import 'package:montotem/features/provider/presentation/provider_shell.dart';
import 'package:montotem/features/provider/presentation/provider_skills_screen.dart';
import 'package:montotem/features/provider/presentation/provider_stock_screen.dart';
import 'package:montotem/features/rides/presentation/provider_ride_screen.dart';
import 'package:montotem/features/rides/presentation/provider_rides_screen.dart';
import 'package:montotem/features/sos/presentation/provider_sos_detail_screen.dart';
import 'package:montotem/features/sos/presentation/provider_sos_screen.dart';
import 'package:montotem/features/wallet/presentation/provider_wallet_screen.dart';

final List<RouteBase> proRoutes = [
  GoRoute(path: '/pro', redirect: (_, _) => '/pro/login'),
  GoRoute(path: '/pro/login', builder: (_, _) => const ProLoginScreen()),
  GoRoute(
    path: '/register/provider',
    redirect: (_, _) => '/register/provider/depannage',
  ),
  GoRoute(
    path: '/register/provider/depannage',
    builder: (_, _) => const ProviderOnboardingScreen(),
  ),
  GoRoute(
    path: '/register/provider/classic',
    builder: (_, _) => const ProviderRegistrationScreen(),
  ),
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
    builder: (_, _) => const ProviderProfileScreen(),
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
  GoRoute(path: '/provider/lieu', builder: (_, _) => const ProviderLieuScreen()),
  GoRoute(path: '/provider/stock', builder: (_, _) => const ProviderStockScreen()),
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
];
