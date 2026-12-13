import 'package:go_router/go_router.dart';

import 'package:montotem/features/emergency/data/emergency_places_repository.dart';
import 'package:montotem/features/emergency/domain/emergency_models.dart';
import 'package:montotem/features/emergency/presentation/emergency_route_screen.dart';
import 'package:montotem/features/emergency/presentation/emergency_services_screen.dart';
import 'package:montotem/features/emergency/presentation/sos_screen.dart';
import 'package:montotem/features/emergency/presentation/survival_kit_screen.dart';
import 'package:montotem/features/sos/presentation/sos_suivi_screen.dart';

final List<RouteBase> urgenceRoutes = [
  GoRoute(
    path: '/sos',
    builder: (_, s) {
      final type = EmergencyType.values
          .where((e) => e.name == s.uri.queryParameters['type'])
          .firstOrNull;
      final partage = s.uri.queryParameters['partage'] == '1';
      return SosScreen(initialType: type, partageDirect: partage);
    },
  ),
  GoRoute(
    path: '/sos/intervention/:id',
    builder: (_, s) =>
        SosSuiviScreen(interventionId: s.pathParameters['id']!),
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
  GoRoute(path: '/survie', builder: (_, _) => const SurvivalKitScreen()),
];
