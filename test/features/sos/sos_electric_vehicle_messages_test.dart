import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/features/sos/presentation/sos_electric_vehicle_messages.dart';

const _noTechnicianMessage =
    'Aucun technicien véhicules électriques n\'est disponible près de vous pour le moment.';
const _contactsWarning =
    'Ces professionnels ne sont pas vérifiés pour les véhicules électriques. Avant toute intervention, demandez-leur s\'ils sont habilités.';

Widget _app({
  required String vehicleCode,
  int resultCount = 0,
  bool hasSearchError = false,
  bool showSectorContactsWarning = false,
  double width = 390,
  double textScale = 1,
}) => MaterialApp(
  home: AppLocalizationsScope(
    locale: const Locale('fr'),
    child: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 800),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Aucun prestataire compatible disponible pour le moment. '
                'Réessayez dans quelques instants.',
              ),
              SosElectricVehicleMessages(
                vehicleCode: vehicleCode,
                resultCount: resultCount,
                hasSearchError: hasSearchError,
                showSectorContactsWarning: showSectorContactsWarning,
              ),
              const Text('Professionnels du secteur'),
            ],
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('E_CAR vide affiche le message après le texte existant', (
    tester,
  ) async {
    await tester.pumpWidget(_app(vehicleCode: 'E_CAR'));

    expect(find.text(_noTechnicianMessage), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(_noTechnicianMessage)).dy,
      greaterThan(
        tester
            .getTopLeft(
              find.text(
                'Aucun prestataire compatible disponible pour le moment. '
                'Réessayez dans quelques instants.',
              ),
            )
            .dy,
      ),
    );
  });

  testWidgets('les véhicules thermiques ne montrent pas le message dédié', (
    tester,
  ) async {
    for (final code in ['ZEM_MOTO', 'CAR_THERM']) {
      await tester.pumpWidget(_app(vehicleCode: code));
      expect(find.text(_noTechnicianMessage), findsNothing);
    }
  });

  testWidgets('une erreur ou un résultat positif supprime le message vide', (
    tester,
  ) async {
    await tester.pumpWidget(_app(vehicleCode: 'E_CAR', hasSearchError: true));
    expect(find.text(_noTechnicianMessage), findsNothing);

    await tester.pumpWidget(_app(vehicleCode: 'E_CAR', resultCount: 1));
    expect(find.text(_noTechnicianMessage), findsNothing);
  });

  testWidgets('avertissement affiché seulement pour les trois véhicules VE', (
    tester,
  ) async {
    for (final code in ['E_MOTO', 'E_SCOOTER', 'E_CAR']) {
      await tester.pumpWidget(
        _app(vehicleCode: code, showSectorContactsWarning: true),
      );
      expect(find.text(_contactsWarning), findsOneWidget);
    }

    for (final code in ['ZEM_MOTO', 'CAR_THERM']) {
      await tester.pumpWidget(
        _app(vehicleCode: code, showSectorContactsWarning: true),
      );
      expect(find.text(_contactsWarning), findsNothing);
    }
  });

  testWidgets('les messages passent à 360 dp avec un texte agrandi', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _app(
        vehicleCode: 'E_CAR',
        showSectorContactsWarning: true,
        width: 360,
        textScale: 1.3,
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text(_noTechnicianMessage), findsOneWidget);
    expect(find.text(_contactsWarning), findsOneWidget);
  });

  testWidgets('les deux messages ont une sémantique de texte annoncée', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(vehicleCode: 'E_CAR', showSectorContactsWarning: true),
    );

    expect(find.bySemanticsLabel(_noTechnicianMessage), findsOneWidget);
    expect(find.bySemanticsLabel(_contactsWarning), findsOneWidget);
    semantics.dispose();
  });
}
