// test/features/map/feuille_qcm_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/features/map/presentation/widgets/feuille_qcm.dart';

void main() {
  testWidgets('FeuilleQcm : titre, sous-titre et gros boutons de choix', (
    tester,
  ) async {
    var transportChoisi = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FeuilleQcm(
            titre: 'Où allez-vous ?',
            sousTitre: 'Choisissez votre transport.',
            choix: [
              ChoixQcm(
                icone: const Icon(Icons.two_wheeler_rounded),
                couleur: const Color(0xFFFFC21A),
                titre: 'Zémidjan · moto-taxi',
                sousTitre: '3 disponible(s) près de vous',
                onTap: () => transportChoisi++,
              ),
              ChoixQcm(
                icone: const Icon(Icons.local_shipping_rounded),
                couleur: const Color(0xFF1B7A54),
                titre: 'Kloboto · colis',
                sousTitre: '1 disponible(s) près de vous',
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Où allez-vous ?'), findsOneWidget);
    expect(find.text('Choisissez votre transport.'), findsOneWidget);
    expect(find.text('Zémidjan · moto-taxi'), findsOneWidget);
    expect(find.text('Kloboto · colis'), findsOneWidget);

    await tester.tap(find.text('Zémidjan · moto-taxi'));
    await tester.pump();
    expect(transportChoisi, 1);
  });
}
