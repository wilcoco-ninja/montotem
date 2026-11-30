import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:montotem/core/widgets/sos_button.dart';

GoRouter _router() => GoRouter(
  initialLocation: '/accueil',
  routes: [
    GoRoute(
      path: '/accueil',
      builder: (_, _) => Scaffold(
        appBar: AppBar(actions: const [SosAppBarButton()]),
        body: const Center(child: SosLink()),
      ),
    ),
    GoRoute(
      path: '/sos',
      builder: (_, _) => const Scaffold(body: Text('ECRAN_SOS')),
    ),
  ],
);

void main() {
  testWidgets('SosAppBarButton : visible, ≥ 52 dp, navigue vers /sos', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: _router()));
    expect(find.text('SOS'), findsOneWidget);

    final taille = tester.getSize(find.byType(FilledButton));
    expect(taille.height, greaterThanOrEqualTo(52));
    expect(taille.width, greaterThanOrEqualTo(52));

    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(find.text('ECRAN_SOS'), findsOneWidget);
  });

  testWidgets('SosLink : navigue vers /sos', (tester) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: _router()));

    await tester.tap(find.text('Urgence ? SOS'));
    await tester.pumpAndSettle();
    expect(find.text('ECRAN_SOS'), findsOneWidget);
  });

  testWidgets("SosBanner : navigue vers /sos depuis l'accueil", (tester) async {
    final router = GoRouter(
      initialLocation: '/accueil',
      routes: [
        GoRoute(
          path: '/accueil',
          builder: (_, _) => const Scaffold(body: Center(child: SosBanner())),
        ),
        GoRoute(
          path: '/sos',
          builder: (_, _) => const Scaffold(body: Text('ECRAN_SOS')),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));

    await tester.tap(find.text('Urgence vitale ?'));
    await tester.pumpAndSettle();
    expect(find.text('ECRAN_SOS'), findsOneWidget);
  });

  testWidgets(
    'SosOverlay : visible ailleurs, masquée sur /sos et clavier ouvert',
    (tester) async {
      var sosAppele = 0;
      var chemin = '/accueil';
      var clavierOuvert = false;
      final notificateur = ValueNotifier(0);
      final router = GoRouter(
        initialLocation: '/accueil',
        routes: [
          GoRoute(
            path: '/accueil',
            builder: (_, _) => const Scaffold(body: Text('ACCUEIL')),
          ),
          GoRoute(
            path: '/sos',
            builder: (_, _) => const Scaffold(body: Text('ECRAN_SOS')),
          ),
        ],
      );
      Finder pastille() => find.descendant(
        of: find.byType(SosOverlay),
        matching: find.text('SOS'),
      );

      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => AnimatedBuilder(
            animation: notificateur,
            builder: (context, _) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                viewInsets: clavierOuvert
                    ? const EdgeInsets.all(300)
                    : EdgeInsets.zero,
              ),
              child: SosOverlay(
                routerListenable: notificateur,
                currentPath: () => chemin,
                onSos: () {
                  sosAppele++;
                  router.push('/sos');
                },
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        pastille(),
        findsOneWidget,
        reason: 'pastille visible sur /accueil',
      );

      await tester.tap(pastille(), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('ECRAN_SOS'), findsOneWidget);
      expect(sosAppele, 1);

      chemin = '/sos';
      notificateur.value++;
      await tester.pump();
      expect(
        pastille(),
        findsNothing,
        reason: 'la pastille se masque toute seule sur /sos',
      );

      chemin = '/accueil';
      notificateur.value++;
      await tester.pump();
      expect(pastille(), findsOneWidget);

      clavierOuvert = true;
      notificateur.value++;
      await tester.pump();
      expect(
        pastille(),
        findsNothing,
        reason: 'la pastille ne gêne jamais la saisie',
      );
    },
  );
}
