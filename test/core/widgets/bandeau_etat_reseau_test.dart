import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/widgets/bandeau_etat_reseau.dart';

void main() {
  testWidgets('affiche l’état réseau sans le confondre avec l’outbox', (
    tester,
  ) async {
    var smsAppels = 0;
    var kitAppels = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BandeauEtatReseau(
            estHorsLigne: true,
            onSmsPosition: () => smsAppels++,
            onOuvrirKit: () => kitAppels++,
          ),
        ),
      ),
    );

    expect(find.text('Hors ligne'), findsOneWidget);
    expect(find.byIcon(Icons.wifi_off_rounded), findsOneWidget);
    expect(find.textContaining('action en attente'), findsNothing);

    final sms = find.byTooltip('SMS position');
    final kit = find.byTooltip('Kit');
    expect(tester.getSize(sms).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(sms).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(kit).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(kit).height, greaterThanOrEqualTo(48));

    await tester.tap(sms);
    await tester.tap(kit);
    expect(smsAppels, 1);
    expect(kitAppels, 1);
  });

  testWidgets('reste invisible quand le réseau est disponible', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: BandeauEtatReseau(estHorsLigne: false)),
      ),
    );

    expect(find.byType(BandeauEtatReseau), findsOneWidget);
    expect(find.byIcon(Icons.wifi_off_rounded), findsNothing);
    expect(find.text('Hors ligne'), findsNothing);
  });
}
