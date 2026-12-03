// test/widgets/glissiere_confirmation_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/widgets/glissiere_confirmation.dart';

void main() {
  Future<void> pomper(
    WidgetTester tester, {
    bool chargee = false,
    void Function()? onConfirm,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: GlissiereConfirmation(
                libelle: 'Glisser pour confirmer',
                chargee: chargee,
                onConfirm: onConfirm ?? () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('confirme quand le glissement atteint le bout de la piste', (
    tester,
  ) async {
    var confirme = 0;
    await pomper(tester, onConfirm: () => confirme++);
    await tester.drag(find.byType(GlissiereConfirmation), const Offset(400, 0));
    await tester.pump();
    expect(confirme, 1);
  });

  testWidgets('ne confirme pas un petit glissement (retour élastique)', (
    tester,
  ) async {
    var confirme = 0;
    await pomper(tester, onConfirm: () => confirme++);
    await tester.drag(find.byType(GlissiereConfirmation), const Offset(60, 0));
    await tester.pump();
    expect(confirme, 0);
    await tester.pumpAndSettle();
    expect(confirme, 0);
  });

  testWidgets('chargée : le geste est ignoré et la poignée tourne', (
    tester,
  ) async {
    var confirme = 0;
    await pomper(tester, chargee: true, onConfirm: () => confirme++);
    await tester.drag(find.byType(GlissiereConfirmation), const Offset(400, 0));
    await tester.pump();
    expect(confirme, 0);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('invite et cadenas affichés sur la piste', (tester) async {
    await pomper(tester);
    expect(find.text('Glisser pour confirmer'), findsOneWidget);
    expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
  });
}
