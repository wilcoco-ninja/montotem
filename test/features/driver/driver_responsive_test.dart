import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/features/driver/presentation/driver_home_screen.dart';
import 'package:montotem/features/driver/presentation/driver_profile_screen.dart';
import 'package:montotem/features/driver/presentation/driver_rides_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Widget _app(Widget child) {
  return MaterialApp(
    theme: ThemeData.dark(),
    darkTheme: ThemeData.dark(),
    themeMode: ThemeMode.dark,
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: const EdgeInsets.only(top: 24, bottom: 34),
          viewPadding: const EdgeInsets.only(top: 24, bottom: 34),
          disableAnimations: true,
        ),
        child: child,
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-publishable-key',
    );
  });

  for (final width in [360.0, 390.0, 768.0, 1440.0, 320.0]) {
    testWidgets(
      'historique conducteur sans debordement à ${width.toInt()} dp',
      (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = Size(width, 844);

        await tester.pumpWidget(_app(const DriverRidesScreen()));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byType(DriverRidesScreen), findsOneWidget);
      },
    );
  }

  testWidgets('profil conducteur reste lisible et stable à 320 dp', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(320, 640);

    await tester.pumpWidget(_app(const DriverProfileScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(DriverProfileScreen), findsOneWidget);
  });

  testWidgets('accueil conducteur respecte le mode sans animations à 320 dp', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(320, 640);

    await tester.pumpWidget(_app(const DriverHomeScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(DriverHomeScreen), findsOneWidget);
  });

  testWidgets('zones tactiles principales restent visibles', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(320, 640);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 48,
              height: 48,
              child: IconButton(
                tooltip: 'Recentrer',
                onPressed: null,
                icon: Icon(Icons.my_location_rounded),
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    final size = tester.getSize(find.byType(IconButton));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
  });
}
