import 'package:go_router/go_router.dart';

import 'package:montotem/features/auth/presentation/pro_login_screen.dart';
import 'package:montotem/features/driver/presentation/driver_home_screen.dart';
import 'package:montotem/features/driver/presentation/driver_onboarding_screen.dart';
import 'package:montotem/features/driver/presentation/driver_profile_screen.dart';
import 'package:montotem/features/driver/presentation/driver_rides_screen.dart';
import 'package:montotem/features/rides/presentation/provider_ride_screen.dart';
import 'package:montotem/features/transport/presentation/transport_register_screen.dart';

final List<RouteBase> driverRoutes = [
  GoRoute(
    path: '/driver/login',
    builder: (_, _) => const ProLoginScreen(isDriver: true),
  ),
  GoRoute(
    path: '/register/driver',
    builder: (_, s) =>
        DriverOnboardingScreen(kindInitial: s.uri.queryParameters['kind']),
  ),
  GoRoute(
    path: '/register/transport',
    builder: (_, _) => const TransportRegisterScreen(),
  ),
  GoRoute(path: '/driver/home', builder: (_, _) => const DriverHomeScreen()),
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
];
