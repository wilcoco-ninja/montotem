import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/theme/totem_icons.dart';
import 'package:montotem/core/widgets/sos_button.dart';
import 'package:montotem/features/map/presentation/map_home_screen.dart';
import 'package:montotem/features/map/presentation/widgets/service_tile.dart';
import 'package:montotem/features/weather/application/weather_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _NoNetworkWeatherProvider extends WeatherProvider {
  @override
  void surveiller(double latitude, double longitude) {}
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-publishable-key',
    );
  });

  for (final width in [360.0, 390.0, 768.0, 1440.0]) {
    for (final height in [560.0, 640.0, 844.0]) {
      testWidgets(
        'accueil sans débordement à ${width.toInt()} × ${height.toInt()} dp',
        (tester) async {
          tester.view
            ..devicePixelRatio = 1
            ..physicalSize = Size(width, height);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          AppFlavor.current = AppFlavor.client;
          final routerListenable = ValueNotifier<int>(0);
          addTearDown(routerListenable.dispose);

          await tester.pumpWidget(
            MaterialApp(
              home: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    padding: const EdgeInsets.only(top: 44, bottom: 24),
                    viewPadding: const EdgeInsets.only(top: 44, bottom: 24),
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: wrapWithSosOverlayForFlavor(
                        flavor: AppFlavor.client,
                        routerListenable: routerListenable,
                        currentPath: () => '/home',
                        onSos: () {},
                        child: ChangeNotifierProvider<WeatherProvider>(
                          create: (_) => _NoNetworkWeatherProvider(),
                          child: const MapHomeScreen(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          await tester.pump();

          expect(tester.takeException(), isNull);
          expect(find.byKey(const Key('sos_floating_button')), findsOneWidget);

          await tester.drag(
            find.byKey(const Key('sos_floating_button')),
            const Offset(0, 300),
          );
          await tester.pump();

          final sosRect = tester.getRect(
            find.byKey(const Key('sos_floating_button')),
          );
          final positionRect = tester.getRect(find.byTooltip('Ma position'));
          expect(sosRect.overlaps(positionRect), isFalse);
          final sheetRect = tester.getRect(
            find.byKey(const Key('map_home_services_sheet')),
          );
          expect(sosRect.bottom, lessThanOrEqualTo(sheetRect.top));

          final headerRect = tester.getRect(
            find.byKey(const Key('map_home_header')),
          );
          final bannersRect = tester.getRect(
            find.byKey(const Key('map_home_banners')),
          );
          expect(headerRect.overlaps(bannersRect), isFalse);

          await tester.drag(
            find.byKey(const Key('map_home_services_sheet')),
            const Offset(0, -220),
          );
          await tester.pump(const Duration(milliseconds: 350));
          expect(find.byKey(const Key('intent_move')), findsOneWidget);
          expect(find.byKey(const Key('intent_repair')), findsOneWidget);
          expect(find.text('ME DÉPLACER'), findsOneWidget);
          expect(find.text('DÉPANNER'), findsOneWidget);
          expect(
            tester
                .widget<TotemIcon>(
                  find.descendant(
                    of: find.byKey(const Key('intent_move')),
                    matching: find.byType(TotemIcon),
                  ),
                )
                .glyph,
            TotemGlyph.zemidjan,
          );
          expect(
            tester
                .widget<TotemIcon>(
                  find.descendant(
                    of: find.byKey(const Key('intent_repair')),
                    matching: find.byType(TotemIcon),
                  ),
                )
                .glyph,
            TotemGlyph.depannage,
          );
          final servicesSheet = find.byKey(
            const Key('map_home_services_sheet'),
          );
          final sheetList = find.descendant(
            of: servicesSheet,
            matching: find.byType(ListView),
          );
          await tester.drag(sheetList.first, const Offset(0, -300));
          await tester.pump(const Duration(milliseconds: 350));
          expect(find.byKey(const Key('service_zemidjan')), findsOneWidget);
          expect(find.byKey(const Key('service_cloboto')), findsOneWidget);
          expect(find.byKey(const Key('service_kloboto_fret')), findsOneWidget);
          expect(
            tester
                .widget<ServiceTile>(find.byKey(const Key('service_zemidjan')))
                .glyph,
            TotemGlyph.zemidjan,
          );
          expect(
            tester
                .widget<ServiceTile>(find.byKey(const Key('service_cloboto')))
                .glyph,
            TotemGlyph.clobotoPassager,
          );
          expect(
            tester
                .widget<ServiceTile>(
                  find.byKey(const Key('service_kloboto_fret')),
                )
                .glyph,
            TotemGlyph.klobotoColis,
          );
          final tiles = find.byType(ServiceTile);
          expect(tiles, findsNWidgets(3));
          for (var i = 0; i < 3; i++) {
            expect(
              tester.getSize(tiles.at(i)).height,
              inInclusiveRange(48, 56),
            );
          }
        },
      );
    }
  }
}
