import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/features/auth/data/location_service.dart';
import 'package:montotem/features/home/presentation/client_home_screen.dart';

void main() {
  testWidgets('centre la scène sur le GPS initial puis ses mises à jour', (
    tester,
  ) async {
    final locations = _FakeLocationService(_position(6.1234, 2.3456));
    final semantics = tester.ensureSemantics();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await locations.close();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: AppLocalizationsScope(
          locale: const Locale('fr'),
          child: ClientHomeScreen(onStart: () {}, locationService: locations),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.bySemanticsLabel(
        'Scène orbitale centrée sur votre position · '
        'Position GPS : 6.123°, 2.346°',
      ),
      findsOneWidget,
    );
    expect(find.text('Position GPS : 6.123°, 2.346°'), findsOneWidget);

    locations.positions.add(_position(8.7654, -1.2345));
    await tester.pump();

    expect(
      find.bySemanticsLabel(
        'Scène orbitale centrée sur votre position · '
        'Position GPS : 8.765°, -1.234°',
      ),
      findsOneWidget,
    );
    expect(find.text('Position GPS : 8.765°, -1.234°'), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });
}

class _FakeLocationService extends LocationService {
  _FakeLocationService(this.currentPosition);

  final Position currentPosition;
  final StreamController<Position> positions =
      StreamController<Position>.broadcast();

  @override
  Future<Position> getCurrentLocation() async => currentPosition;

  @override
  Stream<Position> watchPosition() => positions.stream;

  Future<void> close() => positions.close();
}

Position _position(double latitude, double longitude) => Position(
  latitude: latitude,
  longitude: longitude,
  timestamp: DateTime.utc(2025),
  accuracy: 3,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);
