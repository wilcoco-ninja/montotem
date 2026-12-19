import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/features/auth/data/location_service.dart';
import 'package:montotem/features/auth/data/matching_service.dart';
import 'package:montotem/features/map/presentation/matching_screen.dart';
import 'package:montotem/core/widgets/app_button.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _NetworkLostLocationService extends LocationService {
  @override
  Future<Position> getCurrentLocation() async {
    throw const LocationPermissionException('Réseau indisponible.');
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-publishable-key',
    );
  });

  testWidgets('recherche prestataire sans réseau garde l’écran utilisable', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 844);

    await tester.pumpWidget(
      MaterialApp(
        home: MatchingScreen(
          locationService: _NetworkLostLocationService(),
          matchingService: MatchingService(),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(
      find.text('Impossible de charger les prestataires.'),
      findsOneWidget,
    );
    expect(find.text('Réessayer'), findsOneWidget);
    expect(
      tester.getSize(find.byType(AppButton)).height,
      greaterThanOrEqualTo(48),
    );
  });
}
