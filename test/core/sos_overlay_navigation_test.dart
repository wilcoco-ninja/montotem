import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/core/widgets/sos_button.dart';

Widget _app({
  required ValueNotifier<int> routeChanges,
  required String Function() currentPath,
  required VoidCallback onSos,
  required Locale locale,
}) {
  return MaterialApp(
    locale: locale,
    supportedLocales: const [Locale('fr'), Locale('en')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(
      body: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: SosOverlay(
          routerListenable: routeChanges,
          currentPath: currentPath,
          onSos: onSos,
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'signale visiblement une redirection SOS et expose une cible accessible à 360 dp',
    (tester) async {
      final semantics = tester.ensureSemantics();
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      final routeChanges = ValueNotifier(0);
      var path = '/';

      await tester.pumpWidget(
        _app(
          routeChanges: routeChanges,
          currentPath: () => path,
          onSos: () {
            path = '/login';
            routeChanges.value++;
          },
          locale: const Locale('en'),
        ),
      );

      final button = find.byKey(const Key('sos_floating_button'));
      expect(button, findsOneWidget);
      expect(tester.getSize(button).width, 64);
      expect(tester.getSize(button).height, 64);
      expect(
        tester.getSemantics(button).label,
        'Urgence SOS. Ouvrir les secours',
      );

      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Unable to open the SOS screen. Try again.'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      routeChanges.dispose();
      semantics.dispose();
    },
  );

  testWidgets(
    'masque le bouton SOS sur l’écran Urgence à 360 dp',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      final routeChanges = ValueNotifier(0);
      await tester.pumpWidget(
        _app(
          routeChanges: routeChanges,
          currentPath: () => '/sos',
          onSos: () {},
          locale: const Locale('fr'),
        ),
      );

      expect(find.byKey(const Key('sos_floating_button')), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      routeChanges.dispose();
    },
  );
}
