import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/features/map/presentation/widgets/provider_detail_sheet.dart';
import 'package:montotem/features/tracking/domain/prestataire_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void _noOpItineraire() {}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-publishable-key',
    );
  });

  testWidgets('provider discovery details never show an Appeler action', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ProviderDetailSheet(
            prestataire: Prestataire(
              id: 'provider-1',
              nom: 'Prestataire',
              metier: 'Mécanicien',
              latitude: 6.37,
              longitude: 2.39,
              telephone: '+22990000000',
            ),
            distanceKm: 1,
            onItineraire: _noOpItineraire,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Appeler'), findsNothing);
  });
}
