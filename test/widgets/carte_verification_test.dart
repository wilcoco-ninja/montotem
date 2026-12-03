import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/fun/presentation/widgets/carte_verification_conducteur.dart';

void main() {
  Future<void> pomper(
    WidgetTester tester,
    CarteVerificationConducteur carte,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: carte)),
      ),
    );
    await tester.pump();
  }

  testWidgets('affiche photo de repli, nom, plaque et code de sécurité', (
    tester,
  ) async {
    await pomper(
      tester,
      const CarteVerificationConducteur(
        nom: 'Sylvain G.',
        plaque: 'RB-1234-BJ',
        code: '042157',
      ),
    );

    expect(find.text('Vérifiez avant de monter'), findsOneWidget);
    expect(find.text('Sylvain G.'), findsOneWidget);
    expect(find.text('Plaque : RB-1234-BJ'), findsOneWidget);
    expect(find.text('Code de sécurité'), findsOneWidget);
    expect(find.text('042157'), findsOneWidget);
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
  });

  testWidgets(
    'plaque manquante → libellé explicite, jamais de donnée inventée',
    (tester) async {
      await pomper(
        tester,
        const CarteVerificationConducteur(nom: 'Conducteur', code: '123456'),
      );

      expect(find.text('Plaque non renseignée'), findsOneWidget);
    },
  );

  testWidgets('code absent → « Non communiqué », pas de code vide', (
    tester,
  ) async {
    await pomper(
      tester,
      const CarteVerificationConducteur(nom: 'Conducteur', plaque: 'RB-1'),
    );

    expect(find.text('Non communiqué'), findsOneWidget);
    expect(find.text('042157'), findsNothing);
  });
}
