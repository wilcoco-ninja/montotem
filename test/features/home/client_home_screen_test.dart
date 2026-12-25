import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/features/home/presentation/client_home_screen.dart';

void main() {
  for (final width in [360.0, 390.0, 768.0, 1440.0]) {
    testWidgets('accueil client sans débordement à ${width.toInt()} dp', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = Size(width, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var starts = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: AppLocalizationsScope(
            locale: const Locale('fr'),
            child: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.3)),
                child: ClientHomeScreen(onStart: () => starts++),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('client_start_assistant')), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
      expect(
        find.byKey(const Key('client_orbital_scene_painter')),
        findsOneWidget,
      );

      final buttonRect = tester.getRect(
        find.byKey(const Key('client_start_assistant')),
      );
      expect(buttonRect.left, greaterThanOrEqualTo(0));
      expect(buttonRect.right, lessThanOrEqualTo(width));
      expect(buttonRect.bottom, lessThanOrEqualTo(640));

      await tester.tap(find.byKey(const Key('client_start_assistant')));
      expect(starts, 1);
    });
  }

  testWidgets('le bouton unique démarre l’assistant', (tester) async {
    var started = false;
    await tester.pumpWidget(
      MaterialApp(
        home: AppLocalizationsScope(
          locale: const Locale('fr'),
          child: ClientHomeScreen(onStart: () => started = true),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('client_start_assistant')));
    expect(started, isTrue);
    expect(find.text('Démarrer MonTotem'), findsOneWidget);
  });

  testWidgets('les appuis répétés ne lancent l’assistant qu’une fois', (
    tester,
  ) async {
    var starts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: AppLocalizationsScope(
          locale: const Locale('fr'),
          child: ClientHomeScreen(onStart: () => starts++),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('client_start_assistant')));
    await tester.tap(find.byKey(const Key('client_start_assistant')));

    expect(starts, 1);
    expect(tester.takeException(), isNull);
  });

  for (final locale in const [Locale('fr'), Locale('en')]) {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets(
        'accueil localisé ${locale.languageCode}, thème ${brightness.name}',
        (tester) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(brightness: brightness),
              home: AppLocalizationsScope(
                locale: locale,
                child: const ClientHomeScreen(onStart: _noop),
              ),
            ),
          );
          await tester.pump();

          final french = locale.languageCode == 'fr';
          expect(
            find.text(
              french ? 'MonTotem, autour de vous' : 'MonTotem, all around you',
            ),
            findsOneWidget,
          );
          expect(
            find.text(french ? 'Démarrer MonTotem' : 'Start MonTotem'),
            findsOneWidget,
          );
          expect(
            find.text(
              french
                  ? 'Recherche de votre position…'
                  : 'Getting your location…',
            ),
            findsOneWidget,
          );
          expect(
            tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
            brightness == Brightness.dark ? Colors.black : isNot(Colors.black),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}

void _noop() {}
