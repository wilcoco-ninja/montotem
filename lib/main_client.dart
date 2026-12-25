import 'dart:developer' as developer;

import 'package:montotem/core/bootstrap/bootstrap_contracts.dart';
import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/offline/outbox_handler_registration.dart';
import 'package:montotem/core/payments/moneroo_gateway.dart';
import 'package:montotem/core/payments/payment_gateway.dart';
import 'package:montotem/core/router/routes/client_routes.dart';
import 'package:montotem/core/router/routes/shared_routes.dart';
import 'package:montotem/core/router/routes/urgence_routes.dart';
import 'package:montotem/core/widgets/client_startup_screen.dart';
import 'package:montotem/features/emergency/data/emergency_bootstrap.dart';
import 'package:montotem/features/emergency/data/emergency_connectivity.dart';
import 'package:montotem/features/rides/data/ride_service.dart';
import 'package:montotem/features/rides/data/ride_tariff_service.dart';
import 'package:montotem/features/requests/data/mission_service.dart';
import 'package:montotem/features/weather/application/weather_provider.dart';
import 'package:montotem/main.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

Future<void> main() async {
  final rides = RideService();
  final missions = MissionService();
  await bootstrap(
    AppFlavor.client,
    routes: [...sharedRoutes, ...urgenceRoutes, ...clientRoutes],
    outboxHandlers: [
      OutboxHandlerRegistration(
        kind: 'create_ride',
        handler: rides.rejouerCreation,
      ),
      OutboxHandlerRegistration(
        kind: 'ride_action',
        handler: rides.rejouerAction,
      ),
      OutboxHandlerRegistration(
        kind: 'ride_confirm_otp',
        handler: rides.rejouerConfirmationFin,
      ),
      OutboxHandlerRegistration(kind: 'ride_avis', handler: rides.rejouerAvis),
      OutboxHandlerRegistration(
        kind: 'create_mission',
        handler: missions.rejouerCreation,
      ),
      OutboxHandlerRegistration(
        kind: 'mission_action',
        handler: missions.rejouerAgir,
      ),
      OutboxHandlerRegistration(
        kind: 'mission_cancel',
        handler: missions.rejouerAnnulation,
      ),
      OutboxHandlerRegistration(
        kind: 'mission_avis',
        handler: missions.rejouerAvis,
      ),
      OutboxHandlerRegistration(
        kind: 'mission_message',
        handler: missions.rejouerMessage,
      ),
    ],
    afterSupabase: [
      const BootstrapTask(
        name: 'donnees urgence',
        run: initialiserDonneesUrgence,
      ),
    ],
    afterDeviceServices: [
      const BootstrapTask(
        name: 'prechargement des tarifs',
        run: _prechargerTarifs,
      ),
    ],
    appProviders: [
      ChangeNotifierProvider(create: (_) => WeatherProvider()),
      Provider<PaymentGatewayRegistry>(
        create: (_) => PaymentGatewayRegistry(
          gateways: {PaymentProvider.moneroo: MonerooGateway.creerDefaut()},
          providerByCountry: {'BJ': PaymentProvider.moneroo},
        ),
      ),
    ],
    startupShell: (status, destination, showOfflineBanner) =>
        ClientStartupScreen(
          status: status,
          destination: destination,
          showOfflineBanner: showOfflineBanner,
        ),
    initialOfflineStatus: estHorsLigne,
  );
}

Future<void> _prechargerTarifs() async {
  if (Supabase.instance.client.auth.currentSession == null) return;
  try {
    await RideTariffService().charger().timeout(const Duration(seconds: 3));
  } catch (error, stackTrace) {
    developer.log(
      'Prechargement des tarifs impossible',
      error: error,
      stackTrace: stackTrace,
      name: 'ClientBootstrap',
    );
  }
}
