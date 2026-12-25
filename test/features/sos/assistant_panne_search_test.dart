import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/features/auth/data/location_service.dart';
import 'package:montotem/features/sos/data/providers_nearest_service.dart';
import 'package:montotem/features/sos/data/sos_service.dart';
import 'package:montotem/features/sos/domain/sos_constants.dart';
import 'package:montotem/features/sos/presentation/assistant_panne_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-publishable-key',
    );
  });

  setUp(_signInTestUser);

  testWidgets('affiche les correspondances SOS sur la carte et en liste', (
    tester,
  ) async {
    final service = _FakeSosService(
      responses: [
        [_matchingProvider()],
      ],
    );
    final nearest = _FakeNearestService(
      result: ProvidersNearestLookup(
        providers: [_nearbyProvider(id: 'provider-1')],
      ),
    );

    await _reachResults(tester, service: service, nearest: nearest);

    expect(find.byKey(const ValueKey('sos_results_map')), findsOneWidget);
    final markerLayer = tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    expect(markerLayer.markers, hasLength(2));
    expect(service.searchRadii, [15]);
    await _scrollToEnd(tester);
    expect(find.textContaining('Atelier poids lourd'), findsOneWidget);
    expect(find.text('2.4 km'), findsOneWidget);
    expect(service.searchRadii, [15]);

    await tester.tap(find.textContaining('Atelier poids lourd').last);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('état vide explicite après élargissement à 25 km', (
    tester,
  ) async {
    final service = _FakeSosService(responses: [[], []]);
    final nearest = _FakeNearestService(
      result: const ProvidersNearestLookup(providers: []),
    );

    await _reachResults(tester, service: service, nearest: nearest);

    expect(service.searchRadii, [15, 25]);
    await _scrollToEnd(tester);
    expect(
      find.text(
        'Aucun prestataire correspondant au diagnostic n’a été trouvé '
        'jusqu’à 25 km. Vous pouvez réessayer plus tard.',
      ),
      findsOneWidget,
    );
    expect(find.text('Réessayer'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('affiche le cache local après une erreur réseau', (tester) async {
    final service = _FakeSosService(
      error: const SosException('offline', code: 'RESEAU'),
    );
    final nearest = _FakeNearestService(
      result: ProvidersNearestLookup(
        providers: [_nearbyProvider(id: 'cached-provider')],
        fromCache: true,
        requestFailed: true,
        cachedAt: DateTime.now().subtract(const Duration(minutes: 5)),
      ),
    );

    await _reachResults(tester, service: service, nearest: nearest);

    expect(nearest.calls, 1);
    expect(
      find.textContaining('La recherche SOS n’a pas pu joindre le service'),
      findsOneWidget,
    );
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    scroll.position.jumpTo(450);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Connexion indisponible ou résultat vide'),
      findsOneWidget,
    );
    await _scrollToEnd(tester);
    expect(find.text('Professionnels à proximité'), findsOneWidget);
    expect(find.textContaining('Mécanicien Poids Lourd'), findsWidgets);
    expect(
      find.textContaining('compatibilité avec cette panne n’est pas confirmée'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}

Future<void> _reachResults(
  WidgetTester tester, {
  required _FakeSosService service,
  required _FakeNearestService nearest,
}) async {
  final location = _FakeLocationService();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await location.close();
  });

  await tester.pumpWidget(
    MaterialApp(
      home: AppLocalizationsScope(
        locale: const Locale('fr'),
        child: AssistantPanneScreen(
          service: service,
          nearestService: nearest,
          locationService: location,
          mapTileLayer: const ColoredBox(color: Color(0xFFE0E0E0)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 100));
  expect(find.text('Votre position sur la route'), findsOneWidget);
  await _scrollToText(tester, 'Continuer : mon véhicule');
  final continuePositionButton = find.widgetWithText(
    FilledButton,
    'Continuer : mon véhicule',
  );
  expect(
    tester.widget<FilledButton>(continuePositionButton).onPressed,
    isNotNull,
  );
  await tester.tap(continuePositionButton);
  await tester.pumpAndSettle();

  final vehicle = sosVehiculeParCode('CAMION_6_ROUES')!;
  await _scrollToText(tester, vehicle.libelle);
  await tester.tap(find.widgetWithText(ListTile, vehicle.libelle));
  await tester.pump();
  await _scrollToText(tester, 'Continuer');
  await tester.tap(find.widgetWithText(FilledButton, 'Continuer'));
  await tester.pumpAndSettle();

  final panne = const ParCode().pannes.firstWhere(
    (item) => item.code == 'PNEU_PL',
  );
  await _scrollToText(tester, panne.libelle);
  await tester.tap(find.widgetWithText(ListTile, panne.libelle));
  await tester.pump();
  await _scrollToText(tester, 'Trouver un dépanneur');
  await tester.tap(find.widgetWithText(FilledButton, 'Trouver un dépanneur'));
  await tester.pumpAndSettle();
}

Future<void> _scrollToText(
  WidgetTester tester,
  String text, {
  bool searchFromEnd = true,
}) async {
  final finder = find.textContaining(text);
  if (searchFromEnd) {
    for (
      var attempt = 0;
      finder.evaluate().isEmpty && attempt < 12;
      attempt++
    ) {
      await tester.drag(find.byType(ListView).first, const Offset(0, 450));
      await tester.pumpAndSettle();
    }
  }
  for (var attempt = 0; finder.evaluate().isEmpty && attempt < 12; attempt++) {
    await tester.drag(find.byType(ListView).first, const Offset(0, -450));
    await tester.pumpAndSettle();
  }
  if (finder.evaluate().isEmpty) {
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(finder);
}

Future<void> _scrollToEnd(WidgetTester tester) async {
  final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
  scroll.position.jumpTo(scroll.position.maxScrollExtent);
  await tester.pumpAndSettle();
}

class _FakeSosService extends SosService {
  _FakeSosService({this.responses = const [], this.error});

  final List<List<SosPrestataire>> responses;
  final Object? error;
  final List<double> searchRadii = [];
  int _searchIndex = 0;

  @override
  Future<List<SosPanne>> pannesPour(SosVehicule vehicule) async {
    final codes = sosPanneCodesPour(vehicule.code);
    return const ParCode().pannes
        .where((panne) => codes.contains(panne.code))
        .toList();
  }

  @override
  Future<bool> badgesActives() async => false;

  @override
  Future<List<SosPrestataire>> rechercherPrestataires({
    required SosVehicule vehicule,
    required SosPanne panne,
    required double latitude,
    required double longitude,
    double rayonKm = 15,
    int limite = 8,
    bool badgesActives = false,
    bool verifiesSeuls = false,
    String pays = 'BJ',
  }) async {
    searchRadii.add(rayonKm);
    if (error != null) throw error!;
    if (_searchIndex >= responses.length) return const [];
    return responses[_searchIndex++];
  }

  @override
  Future<void> journaliserPanne({
    required SosVehicule vehicule,
    required SosPanne panne,
    String? description,
    double? latitude,
    double? longitude,
  }) async {}
}

class _FakeNearestService extends ProvidersNearestService {
  _FakeNearestService({required this.result});

  final ProvidersNearestLookup result;
  int calls = 0;

  @override
  Future<ProvidersNearestLookup> chercherAvecEtat({
    required LatLng position,
    String? kind,
    String? vehicule,
    double rayonKm = 15,
    int limite = 20,
  }) async {
    calls++;
    return result;
  }
}

class _FakeLocationService extends LocationService {
  @override
  Future<Position> getCurrentLocation() async => Position(
    latitude: 6.40534,
    longitude: 2.30184,
    timestamp: DateTime.utc(2025),
    accuracy: 3,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );

  @override
  Stream<Position> watchPosition() => const Stream<Position>.empty();

  Future<void> close() async {}
}

SosPrestataire _matchingProvider() => const SosPrestataire(
  id: 'provider-1',
  nom: 'Atelier poids lourd',
  metier: 'Mécanicien Poids Lourd',
  distanceKm: 2.4,
  devis: SosDevis(
    mainOeuvreFcfa: 12000,
    pieceCode: null,
    pieceLibelle: null,
    piecePrixFcfa: 0,
    pieceStock: 0,
    deplacementFcfa: 0,
    totalFcfa: 12000,
    tarifKmGaranti: 0,
  ),
  services: ['Vulcanisateur mobile Poids Lourd'],
  competences: [],
  habilitations: [],
);

SosNearbyProvider _nearbyProvider({required String id}) => SosNearbyProvider(
  id: id,
  metier: 'Mécanicien Poids Lourd',
  position: const LatLng(6.406, 2.302),
  distanceMeters: 2400,
  available: true,
);

Future<void> _signInTestUser() async {
  final expiresAt =
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
      1000;
  final payload = base64Url
      .encode(utf8.encode(jsonEncode({'exp': expiresAt})))
      .replaceAll('=', '');
  await Supabase.instance.client.auth.recoverSession(
    jsonEncode({
      'access_token': 'e30.$payload.test-signature',
      'expires_in': 3600,
      'refresh_token': 'test-refresh-token',
      'token_type': 'bearer',
      'user': {
        'id': 'test-user',
        'aud': 'authenticated',
        'role': 'authenticated',
        'email': 'test@example.com',
        'created_at': DateTime.now().toIso8601String(),
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
      },
    }),
  );
}
