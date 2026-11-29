import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:montotem/features/fun/presentation/widgets/fun_waiting_banner.dart';

void main() {
  testWidgets(
    "FunWaitingBanner : affiché pendant l'attente, mène aux coffres d'étoiles",
    (tester) async {
      final router = GoRouter(
        initialLocation: '/attente',
        routes: [
          GoRoute(
            path: '/attente',
            builder: (_, _) =>
                const Scaffold(body: Center(child: FunWaitingBanner())),
          ),
          GoRoute(
            path: '/coffres',
            builder: (_, _) => const Scaffold(body: Text('COFFRES_ETOILES')),
          ),
        ],
      );
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));

      expect(find.text('Patientez en riant'), findsOneWidget);
      expect(find.text('🎭'), findsOneWidget);

      await tester.tap(find.text('Patientez en riant'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('COFFRES_ETOILES'), findsOneWidget);
    },
  );

  testWidgets('FunWaitingBanner : libère son animation à la destruction', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: FunWaitingBanner())),
    );
    expect(find.text('Patientez en riant'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Patientez en riant'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
