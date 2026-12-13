import 'package:go_router/go_router.dart';

import 'package:montotem/core/router/app_router.dart';
import 'package:montotem/core/router/route_continuation.dart';
import 'package:montotem/features/auth/presentation/client_auth_screen.dart';
import 'package:montotem/features/auth/presentation/client_email_signup_screen.dart';
import 'package:montotem/features/auth/presentation/client_registration_screen.dart';
import 'package:montotem/features/auth/presentation/quick_name_screen.dart';
import 'package:montotem/features/fun/presentation/coffres_screen.dart';
import 'package:montotem/features/home/presentation/client_profile_screen.dart';
import 'package:montotem/features/map/presentation/map_home_screen.dart';
import 'package:montotem/features/map/presentation/matching_screen.dart';
import 'package:montotem/features/payment/presentation/payment_screen.dart';
import 'package:montotem/features/requests/presentation/client_request_detail_screen.dart';
import 'package:montotem/features/requests/presentation/mes_demandes_screen.dart';
import 'package:montotem/features/requests/presentation/nouvelle_demande_screen.dart';
import 'package:montotem/features/rides/domain/ride_model.dart';
import 'package:montotem/features/rides/presentation/ride_request_screen.dart';
import 'package:montotem/features/rides/presentation/ride_tracking_screen.dart';
import 'package:montotem/features/rides/presentation/rides_history_screen.dart';
import 'package:montotem/features/sos/presentation/assistant_panne_screen.dart';
import 'package:montotem/features/tracking/domain/prestataire_model.dart';

final List<RouteBase> clientRoutes = [
  GoRoute(path: '/', builder: (_, _) => const MapHomeScreen()),
  GoRoute(path: '/explore', redirect: (_, _) => '/'),
  GoRoute(path: '/welcome', redirect: (_, _) => '/login'),
  GoRoute(
    path: '/login',
    builder: (_, s) => ClientAuthScreen(
      destination: RouteContinuation.validate(s.uri.queryParameters['next']),
    ),
  ),
  GoRoute(
    path: '/register/quick',
    builder: (_, s) => ClientAuthScreen(
      destination: RouteContinuation.validate(s.uri.queryParameters['next']),
    ),
  ),
  GoRoute(
    path: '/register/quick/name',
    builder: (_, s) => QuickNameScreen(
      destination: RouteContinuation.validate(s.uri.queryParameters['next']),
      onProfileUpdated: AppRouter.invalidateProfileCache,
    ),
  ),
  GoRoute(
    path: '/register/client/email',
    builder: (_, s) => ClientEmailSignupScreen(
      destination: RouteContinuation.validate(s.uri.queryParameters['next']),
    ),
  ),
  GoRoute(
    path: '/register/client',
    builder: (_, s) => ClientRegistrationScreen(
      destination: RouteContinuation.validate(s.uri.queryParameters['next']),
      onProfileUpdated: AppRouter.invalidateProfileCache,
    ),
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
      final provider = s.extra;
      if (provider is! Prestataire) return const MatchingScreen();
      return NouvelleDemandeScreen(prestataire: provider);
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
  GoRoute(
    path: '/assistant/panne',
    builder: (_, _) => const AssistantPanneScreen(),
  ),
  GoRoute(
    path: '/assistant/course',
    builder: (_, _) => const RideRequestScreen(),
  ),
];
