import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/admin/data/admin_control_service.dart';
import 'package:montotem/features/admin/presentation/admin_control_tower_screen.dart';
import 'package:montotem/features/admin/presentation/widgets/admin_style.dart';
import 'package:montotem/features/auth/data/location_service.dart';
import 'package:montotem/features/driver/data/driver_service.dart';
import 'package:montotem/features/driver/presentation/driver_home_screen.dart';
import 'package:montotem/features/provider/data/provider_identity_service.dart';
import 'package:montotem/features/provider/presentation/provider_home_screen.dart';
import 'package:montotem/features/requests/data/mission_service.dart';
import 'package:montotem/features/requests/domain/mission_model.dart';
import 'package:montotem/features/rides/data/ride_service.dart';
import 'package:montotem/features/rides/domain/ride_model.dart';
import 'package:montotem/features/wallet/data/wallet_service.dart';
import 'package:montotem/features/wallet/domain/wallet_model.dart';

enum _LoadCase { loading, error, empty }

const _widths = [360.0, 390.0, 768.0, 1440.0];
const _scales = [1.0, 1.3];
const _themes = [Brightness.light, Brightness.dark];

Widget _app({
  required Widget home,
  required double textScale,
  required Brightness brightness,
  bool admin = false,
}) {
  final adminTheme = AdminStyle.theme();
  return MaterialApp(
    theme: admin ? adminTheme : ThemeData.light(useMaterial3: true),
    darkTheme: admin ? adminTheme : ThemeData.dark(useMaterial3: true),
    themeMode: admin
        ? ThemeMode.dark
        : brightness == Brightness.dark
        ? ThemeMode.dark
        : ThemeMode.light,
    builder: (context, child) => AppLocalizationsScope(
      locale: const Locale('fr'),
      child: MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child ?? const SizedBox.shrink(),
      ),
    ),
    home: home,
  );
}

void _setViewport(WidgetTester tester, double width) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 900);
  addTearDown(tester.view.reset);
  const connectivityChannel = MethodChannel(
    'dev.fluttercommunity.plus/connectivity',
  );
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    connectivityChannel,
    (call) async => ['wifi'],
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      connectivityChannel,
      null,
    ),
  );
}

Future<void> _pumpState(
  WidgetTester tester, {
  required Widget screen,
  required double width,
  required double scale,
  required Brightness brightness,
  bool admin = false,
  required bool loading,
}) async {
  _setViewport(tester, width);
  await tester.pumpWidget(
    _app(home: screen, textScale: scale, brightness: brightness, admin: admin),
  );
  await tester.pump();
  if (!loading) {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

class _MatrixDriverService extends DriverService {
  _MatrixDriverService(this.mode, this.pending);

  final _LoadCase mode;
  final Completer<DriverInfo?> pending;

  @override
  Future<DriverInfo?> charger({bool propagerErreur = false}) {
    return switch (mode) {
      _LoadCase.loading => pending.future,
      _LoadCase.error => Future<DriverInfo?>.error(
        StateError('driver read failed'),
      ),
      _LoadCase.empty => Future<DriverInfo?>.value(null),
    };
  }
}

class _MatrixRideService extends RideService {
  @override
  String? get currentUserId => 'driver-test';

  @override
  Future<List<Ride>> mesCourses() async => const [];

  @override
  Future<List<NearbyRide>> proches({
    required double lat,
    required double lng,
    double rayonKm = 5,
  }) async => const [];
}

class _UnavailableLocationService extends LocationService {
  @override
  Future<Position> getCurrentLocation() async {
    throw const LocationPermissionException('position unavailable');
  }
}

class _MatrixMissionService extends MissionService {
  _MatrixMissionService(this.mode, this.pending);

  final _LoadCase mode;
  final Completer<List<Mission>> pending;

  @override
  String? get currentUserId => 'provider-test';

  @override
  Future<List<Mission>> mesMissions() {
    return switch (mode) {
      _LoadCase.loading => pending.future,
      _LoadCase.error => Future<List<Mission>>.error(
        StateError('provider read failed'),
      ),
      _LoadCase.empty => Future<List<Mission>>.value(const []),
    };
  }

  @override
  Future<Map<String, dynamic>?> maStats() async => const {'disponible': false};
}

class _MatrixIdentityService extends ProviderIdentityService {
  @override
  Future<IdentityStatus?> statut({bool propagerErreur = false}) async => null;
}

class _MatrixWalletService extends WalletService {
  @override
  Future<WalletSnapshot> charger() async => WalletSnapshot(
    wallet: Wallet.vide('provider-test'),
    config: WalletConfig.fromRows(const []),
    transactions: const [],
    fetchedAt: DateTime(2026),
    fromCache: true,
  );
}

class _MatrixAdminControlService extends AdminControlService {
  _MatrixAdminControlService(this.mode, this.pending);

  final _LoadCase mode;
  final Completer<List<Map<String, dynamic>>> pending;

  @override
  Future<List<Map<String, dynamic>>> missions() {
    return switch (mode) {
      _LoadCase.loading => pending.future,
      _LoadCase.error => Future<List<Map<String, dynamic>>>.error(
        StateError('admin read failed'),
      ),
      _LoadCase.empty => Future<List<Map<String, dynamic>>>.value(const []),
    };
  }

  @override
  Future<Map<String, dynamic>> finances(int jours) async => const {};

  @override
  Future<List<Map<String, dynamic>>> signalements() async => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final width in _widths) {
    for (final scale in _scales) {
      for (final brightness in _themes) {
        for (final mode in _LoadCase.values) {
          testWidgets('Driver home ${width.toInt()} dp · x$scale · '
              '${brightness.name} · ${mode.name}', (tester) async {
            final pending = Completer<DriverInfo?>();
            await _pumpState(
              tester,
              screen: DriverHomeScreen(
                driverService: _MatrixDriverService(mode, pending),
                rideService: _MatrixRideService(),
                locationService: _UnavailableLocationService(),
                enablePolling: false,
              ),
              width: width,
              scale: scale,
              brightness: brightness,
              loading: mode == _LoadCase.loading,
            );

            switch (mode) {
              case _LoadCase.loading:
                expect(find.byType(CircularProgressIndicator), findsOneWidget);
                pending.complete(null);
              case _LoadCase.error:
                expect(find.byType(ErrorState), findsOneWidget);
              case _LoadCase.empty:
                expect(
                  find.text('Ce compte n\'est pas un compte conducteur.'),
                  findsOneWidget,
                );
            }
            for (var i = 0; i < 5; i++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump();
          });
        }
      }
    }
  }

  for (final width in _widths) {
    for (final scale in _scales) {
      for (final brightness in _themes) {
        for (final mode in _LoadCase.values) {
          testWidgets('Pro home ${width.toInt()} dp · x$scale · '
              '${brightness.name} · ${mode.name}', (tester) async {
            final pending = Completer<List<Mission>>();
            await _pumpState(
              tester,
              screen: ProviderHomeScreen(
                missionService: _MatrixMissionService(mode, pending),
                identityService: _MatrixIdentityService(),
                locationService: _UnavailableLocationService(),
                walletService: _MatrixWalletService(),
                enableRealtime: false,
              ),
              width: width,
              scale: scale,
              brightness: brightness,
              loading: mode == _LoadCase.loading,
            );

            switch (mode) {
              case _LoadCase.loading:
                expect(find.byType(CircularProgressIndicator), findsOneWidget);
                pending.complete(const []);
              case _LoadCase.error:
                expect(find.byType(ErrorState), findsOneWidget);
              case _LoadCase.empty:
                expect(find.text('Vous êtes hors ligne'), findsOneWidget);
                expect(
                  find.text('Passez en ligne pour recevoir des demandes.'),
                  findsOneWidget,
                );
            }
            for (var i = 0; i < 5; i++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump();
          });
        }
      }
    }
  }

  for (final width in _widths) {
    for (final scale in _scales) {
      for (final mode in _LoadCase.values) {
        testWidgets(
          'Admin control tower ${width.toInt()} dp · x$scale · ${mode.name}',
          (tester) async {
            final pending = Completer<List<Map<String, dynamic>>>();
            await _pumpState(
              tester,
              screen: AdminControlTowerScreen(
                service: _MatrixAdminControlService(mode, pending),
                enableRealtime: false,
              ),
              width: width,
              scale: scale,
              brightness: Brightness.dark,
              admin: true,
              loading: mode == _LoadCase.loading,
            );

            switch (mode) {
              case _LoadCase.loading:
                expect(find.byType(McLoader), findsOneWidget);
                pending.complete(const []);
              case _LoadCase.error:
                expect(find.byType(McErrorPanel), findsOneWidget);
              case _LoadCase.empty:
                expect(
                  find.text(
                    width >= 900
                        ? 'Aucune opération active'
                        : 'AUCUNE UNITÉ ACTIVE',
                  ),
                  findsOneWidget,
                );
            }
            for (var i = 0; i < 5; i++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump();
          },
        );
      }
    }
  }
}
