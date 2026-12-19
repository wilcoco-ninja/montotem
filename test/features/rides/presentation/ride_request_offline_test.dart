import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/services/routing_service.dart';
import 'package:montotem/features/rides/data/ride_service.dart';
import 'package:montotem/features/rides/data/ride_tariff_service.dart';
import 'package:montotem/features/rides/domain/ride_model.dart';
import 'package:montotem/features/rides/domain/ride_tariff.dart';
import 'package:montotem/features/rides/presentation/ride_request_screen.dart';

class _NoActiveRideService extends RideService {
  @override
  Future<Ride?> courseActiveClient() async => null;
}

class _CachedTariffService extends RideTariffService {
  @override
  Future<RideTariffs> charger() async => const RideTariffs();
}

class _OfflineRoutingService extends RoutingService {
  @override
  Future<RouteResult> getRoute({
    required LatLng origin,
    required LatLng destination,
    String profile = 'driving',
  }) async {
    throw const SocketException('network unavailable');
  }
}

void main() {
  testWidgets('la perte réseau affiche une erreur sans écran vide', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: AppLocalizationsScope(
          locale: const Locale('fr'),
          child: RideRequestScreen(
            departure: const LatLng(6.4, 2.4),
            arrival: const LatLng(6.5, 2.5),
            rideService: _NoActiveRideService(),
            tariffService: _CachedTariffService(),
            routingService: _OfflineRoutingService(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      find.text('Connexion perdue. Vérifiez votre réseau puis réessayez.'),
      findsOneWidget,
    );
    expect(find.byTooltip('Retour'), findsOneWidget);
    expect(find.text('Commander maintenant'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
