import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/features/auth/data/location_service.dart';
import 'package:montotem/features/home/presentation/client_home_screen.dart';

void main() {
  testWidgets('la scène nuit est noire et reste sans carte interactive', (
    tester,
  ) async {
    final locations = _ControlledLocationService();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await locations.close();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: AppLocalizationsScope(
            locale: const Locale('fr'),
            child: ClientHomeScreen(onStart: () {}, locationService: locations),
          ),
        ),
      ),
    );

    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      Colors.black,
    );
    expect(
      find.byKey(const Key('client_orbital_scene_painter')),
      findsOneWidget,
    );
    expect(find.byType(FlutterMap), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('affiche les états GPS sans inventer une position', (
    tester,
  ) async {
    final locations = _ControlledLocationService();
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

    expect(find.text('Recherche de votre position…'), findsOneWidget);
    expect(find.textContaining('Cotonou'), findsNothing);
    expect(find.textContaining('Position GPS :'), findsNothing);

    locations.requests.first.completeError(const LocationTimeoutException());
    await tester.pump();

    expect(
      find.text('Le GPS n’a pas répondu en 15 secondes. Réessayez.'),
      findsOneWidget,
    );
    final retry = find.byTooltip('Réessayer de détecter la position GPS');
    expect(retry, findsOneWidget);

    await tester.tap(retry);
    await tester.pump();
    expect(locations.requests, hasLength(2));

    locations.requests.last.completeError(
      const LocationPermissionException('Permission refusée.'),
    );
    await tester.pump();

    expect(
      find.text(
        'GPS indisponible. Vérifiez le service et l’autorisation de localisation.',
      ),
      findsOneWidget,
    );
    expect(retry, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ignore une réponse GPS arrivée après le timeout', (
    tester,
  ) async {
    final locations = _ControlledLocationService();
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
    await tester.pump(const Duration(seconds: 15));

    expect(
      find.text('Le GPS n’a pas répondu en 15 secondes. Réessayez.'),
      findsOneWidget,
    );
    locations.requests.first.complete(_position(6.1234, 2.3456));
    await tester.pump();

    expect(find.textContaining('Position GPS :'), findsNothing);
    expect(
      find.text('Le GPS n’a pas répondu en 15 secondes. Réessayez.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('le refus définitif garde un état GPS indisponible', (
    tester,
  ) async {
    final locations = _ControlledLocationService();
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
    locations.requests.first.completeError(
      const LocationPermissionException(
        'Permission de localisation refusée définitivement.',
      ),
    );
    await tester.pump();

    expect(
      find.text(
        'GPS indisponible. Vérifiez le service et l’autorisation de localisation.',
      ),
      findsOneWidget,
    );
    expect(
      find.byTooltip('Réessayer de détecter la position GPS'),
      findsOneWidget,
    );
    expect(find.textContaining('Position GPS :'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ignore une position tardive après destruction de l’écran', (
    tester,
  ) async {
    final locations = _ControlledLocationService();
    addTearDown(locations.close);

    await tester.pumpWidget(
      MaterialApp(
        home: AppLocalizationsScope(
          locale: const Locale('fr'),
          child: ClientHomeScreen(onStart: () {}, locationService: locations),
        ),
      ),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    locations.requests.first.complete(_position(6.1234, 2.3456));
    await tester.pump();

    expect(find.byType(ClientHomeScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('suspend puis reprend les demandes GPS avec la vie de l’app', (
    tester,
  ) async {
    final locations = _ControlledLocationService();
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

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(locations.requests, hasLength(2));
    locations.requests.first.complete(_position(6.1234, 2.3456));
    await tester.pump();
    expect(find.textContaining('Position GPS :'), findsNothing);

    locations.requests.last.complete(_position(8.7654, -1.2345));
    await tester.pump();
    expect(find.text('Position GPS : 8.765°, -1.234°'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('les animations désactivées ne programment pas de répétition', (
    tester,
  ) async {
    final locations = _ControlledLocationService();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await locations.close();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: AppLocalizationsScope(
            locale: const Locale('fr'),
            child: ClientHomeScreen(onStart: () {}, locationService: locations),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 90));

    expect(tester.binding.transientCallbackCount, 0);
    expect(
      find.byKey(const Key('client_orbital_scene_painter')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('fait apparaître le totem après un fix GPS réel', (tester) async {
    final locations = _ControlledLocationService();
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
    locations.requests.first.complete(_position(6.1234, 2.3456));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1300));

    expect(find.text('Position GPS : 6.123°, 2.346°'), findsOneWidget);
    expect(
      find.byKey(const Key('client_orbital_scene_painter')),
      findsOneWidget,
    );
    expect(find.text('Recherche de votre position…'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _ControlledLocationService extends LocationService {
  final List<Completer<Position>> requests = [];
  final StreamController<Position> _positions =
      StreamController<Position>.broadcast();

  @override
  Future<Position> getCurrentLocation() {
    final request = Completer<Position>();
    requests.add(request);
    return request.future;
  }

  @override
  Stream<Position> watchPosition() => _positions.stream;

  Future<void> close() => _positions.close();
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
