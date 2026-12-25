import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/offline/outbox_handler_registration.dart';
import 'package:montotem/core/payments/moneroo_gateway.dart';
import 'package:montotem/core/payments/payment_gateway.dart';
import 'package:montotem/core/router/routes/pro_routes.dart';
import 'package:montotem/core/router/routes/provider_account_routes.dart';
import 'package:montotem/core/router/routes/shared_routes.dart';
import 'package:montotem/core/router/routes/urgence_routes.dart';
import 'package:montotem/features/provider/data/pro_compte_service.dart';
import 'package:montotem/features/provider/data/pro_documents_service.dart';
import 'package:montotem/features/provider/data/pro_stock_service.dart';
import 'package:montotem/features/rides/data/ride_service.dart';
import 'package:montotem/features/requests/data/mission_service.dart';
import 'package:montotem/main.dart';
import 'package:provider/provider.dart';

Future<void> main() async {
  final rides = RideService();
  final missions = MissionService();
  await bootstrap(
    AppFlavor.pro,
    routes: [
      ...sharedRoutes,
      ...urgenceRoutes,
      ...proRoutes,
      ...providerAccountRoutes,
    ],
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
      const OutboxHandlerRegistration(
        kind: ProDocumentsService.kindOutbox,
        handler: ProDocumentsService.rejouerDocument,
      ),
      const OutboxHandlerRegistration(
        kind: ProStockService.kindOutboxStock,
        handler: ProStockService.rejouerStock,
      ),
      const OutboxHandlerRegistration(
        kind: ProStockService.kindOutboxUtilisation,
        handler: ProStockService.rejouerUtilisation,
      ),
      const OutboxHandlerRegistration(
        kind: ProCompteService.kindOutboxDossier,
        handler: ProCompteService.rejouerDossier,
      ),
    ],
    appProviders: [
      Provider<PaymentGatewayRegistry>(
        create: (_) => PaymentGatewayRegistry(
          gateways: {PaymentProvider.moneroo: MonerooGateway.creerDefaut()},
          providerByCountry: {'BJ': PaymentProvider.moneroo},
        ),
      ),
    ],
  );
}
