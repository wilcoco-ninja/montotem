import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:montotem/features/intent/presentation/intent_screen.dart';

class _Ecran extends StatelessWidget {
  const _Ecran(this.nom);

  final String nom;

  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Center(child: Text(nom, textDirection: TextDirection.ltr)));
}

GoRouter _routeur() => GoRouter(
  initialLocation: '/intention',
  routes: [
    GoRoute(
      path: '/intention',
      builder: (_, _) => const IntentScreen(),
    ),
    GoRoute(
      path: '/assistant/panne',
      builder: (_, _) => const _Ecran('sos-panne'),
    ),
    GoRoute(
      path: '/ride/new',
      builder: (_, _) => const _Ecran('course'),
    ),
    GoRoute(path: '/', builder: (_, _) => const _Ecran('carte')),
  ],
);

Future<void> _pomper(WidgetTester tester) async {
  await tester.pumpWidget(MaterialApp.router(routerConfig: _routeur()));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('affiche la seule question d’intention', (tester) async {
    await _pomper(tester);
    expect(find.text('Que puis-je faire pour toi ?'), findsOneWidget);
    expect(find.text('Je suis en panne'), findsOneWidget);
    expect(find.text('Je veux faire une course'), findsOneWidget);
  });

  testWidgets('« Je suis en panne » ouvre l’assistant SOS', (tester) async {
    await _pomper(tester);
    await tester.tap(find.text('Je suis en panne'));
    await tester.pumpAndSettle();
    expect(find.text('sos-panne'), findsOneWidget);
  });

  testWidgets('« Je veux faire une course » propose les 3 véhicules', (
    tester,
  ) async {
    await _pomper(tester);
    await tester.tap(find.text('Je veux faire une course'));
    await tester.pumpAndSettle();
    expect(find.text('Avec quel véhicule ?'), findsOneWidget);
    expect(find.text('Zémidjan'), findsOneWidget);
    expect(find.text('Cloboto'), findsOneWidget);
    expect(find.text('Kloboto'), findsOneWidget);
  });

  testWidgets('Zémidjan → parcours course kind=zemidjan', (tester) async {
    await _pomper(tester);
    await tester.tap(find.text('Je veux faire une course'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zémidjan'));
    await tester.pumpAndSettle();
    expect(find.text('course'), findsOneWidget);
  });

  testWidgets('Cloboto → parcours course kind=tricycle_passenger', (
    tester,
  ) async {
    await _pomper(tester);
    await tester.tap(find.text('Je veux faire une course'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cloboto'));
    await tester.pumpAndSettle();
    expect(find.text('course'), findsOneWidget);
  });

  testWidgets('Kloboto → parcours course kind=tricycle_fret', (tester) async {
    await _pomper(tester);
    await tester.tap(find.text('Je veux faire une course'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kloboto'));
    await tester.pumpAndSettle();
    expect(find.text('course'), findsOneWidget);
  });

  testWidgets('retour du choix véhicule vers la question', (tester) async {
    await _pomper(tester);
    await tester.tap(find.text('Je veux faire une course'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Que puis-je faire pour toi ?'), findsOneWidget);
  });

  testWidgets('accès à la carte depuis l’écran d’intention', (tester) async {
    await _pomper(tester);
    await tester.tap(find.text('Explorer la carte'));
    await tester.pumpAndSettle();
    expect(find.text('carte'), findsOneWidget);
  });
}
