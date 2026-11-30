import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:montotem/features/intent/presentation/intent_screen.dart';

GoRouter _routeur() => GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(
      path: '/',
      builder: (_, _) => const Scaffold(body: IntentScreen()),
    ),
    GoRoute(
      path: '/assistant/panne',
      builder: (_, _) => const Scaffold(body: Text('ECRAN_PANNE')),
    ),
    GoRoute(
      path: '/ride/new',
      builder: (context, state) =>
          Scaffold(body: Text('COURSE_${state.uri.queryParameters['kind']}')),
    ),
  ],
);

Future<void> _pomper(WidgetTester tester) async {
  await tester.pumpWidget(MaterialApp.router(routerConfig: _routeur()));
  await tester.pump();
}

void main() {
  testWidgets('affiche une seule question avec les deux parcours', (
    tester,
  ) async {
    await _pomper(tester);

    expect(find.text('Que puis-je faire pour toi ?'), findsOneWidget);
    expect(find.text('Je suis en panne'), findsOneWidget);
    expect(find.text('Je veux faire une course'), findsOneWidget);
    expect(find.text('Zémidjan'), findsNothing);
  });

  testWidgets('« Je suis en panne » mène au parcours SOS', (tester) async {
    await _pomper(tester);

    await tester.tap(find.text('Je suis en panne'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('ECRAN_PANNE'), findsOneWidget);
  });

  testWidgets('« Je veux faire une course » propose les 3 véhicules', (
    tester,
  ) async {
    await _pomper(tester);

    await tester.tap(find.text('Je veux faire une course'));
    await tester.pump();

    expect(find.text('Avec quel véhicule ?'), findsOneWidget);
    expect(find.text('Zémidjan'), findsOneWidget);
    expect(find.text('Cloboto'), findsOneWidget);
    expect(find.text('Kloboto'), findsOneWidget);
    expect(find.text('Que puis-je faire pour toi ?'), findsNothing);
  });

  testWidgets('Zémidjan ouvre le parcours course avec le bon véhicule', (
    tester,
  ) async {
    await _pomper(tester);

    await tester.tap(find.text('Je veux faire une course'));
    await tester.pump();
    await tester.tap(find.text('Zémidjan'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('COURSE_zemidjan'), findsOneWidget);
  });

  testWidgets('le retour depuis le choix véhicule revient à la question', (
    tester,
  ) async {
    await _pomper(tester);

    await tester.tap(find.text('Je veux faire une course'));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pump();

    expect(find.text('Que puis-je faire pour toi ?'), findsOneWidget);
    expect(find.text('Je suis en panne'), findsOneWidget);
  });
}
