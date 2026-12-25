import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/widgets/metier_or_transport_icon.dart';
import 'package:montotem/core/widgets/totem_asset_image.dart';
import 'package:montotem/core/widgets/transport_asset_image.dart';
import 'package:montotem/features/auth/data/location_service.dart';
import 'package:montotem/features/auth/data/matching_service.dart';
import 'package:montotem/features/map/presentation/matching_screen.dart';
import 'package:montotem/features/tracking/domain/prestataire_model.dart';

class _FixedLocationService extends LocationService {
  @override
  Future<Position> getCurrentLocation() async => Position(
    longitude: 2.0,
    latitude: 6.0,
    timestamp: DateTime(2026),
    accuracy: 1,
    altitude: 0,
    altitudeAccuracy: 1,
    heading: 0,
    headingAccuracy: 1,
    speed: 0,
    speedAccuracy: 1,
  );
}

class _TransportMatchingService extends MatchingService {
  @override
  Future<List<Prestataire>> trouverPrestatairesProches(
    double latitude,
    double longitude,
    double distanceMaxKm,
  ) async => const [
    Prestataire(
      id: 'provider-1',
      nom: 'Prestataire',
      metier: 'Zémidjan',
      latitude: 6,
      longitude: 2,
      disponible: true,
      kind: 'zemidjan',
    ),
  ];
}

void main() {
  testWidgets('matching affiche le PNG transport du registre à 360 dp / 1.3', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 844);
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();

    try {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: MaterialApp(
            home: MatchingScreen(
              locationService: _FixedLocationService(),
              matchingService: _TransportMatchingService(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MetierOrTransportIcon), findsOneWidget);
      expect(find.byType(TransportAssetImage), findsOneWidget);
      final asset = tester.widget<TotemAssetImage>(
        find.byType(TotemAssetImage),
      );
      expect(asset.assetPath, 'assets/images/transport/zemidjan.png');
      expect(find.byIcon(Icons.build_outlined), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });
}
