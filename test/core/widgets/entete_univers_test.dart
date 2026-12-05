import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_space.dart';
import 'package:montotem/core/theme/space_scope.dart';
import 'package:montotem/core/theme/space_theme.dart';
import 'package:montotem/core/widgets/entete_univers.dart';

void main() {
  Widget coque(AppSpace space, {Widget? action, VoidCallback? onRetour}) {
    return MaterialApp(
      theme: SpaceTheme.of(space, Brightness.dark),
      home: SpaceScope(
        space: space,
        child: Scaffold(
          body: EnteteUnivers(
            titre: 'Mes courses',
            sousTitre: 'Sous-titre',
            action: action,
            onRetour: onRetour,
          ),
        ),
      ),
    );
  }

  testWidgets('chaque univers affiche le titre et le sous-titre', (
    tester,
  ) async {
    for (final space in AppSpace.values) {
      await tester.pumpWidget(coque(space));
      expect(find.text('Mes courses'), findsOneWidget);
      expect(find.text('Sous-titre'), findsOneWidget);
    }
  });

  testWidgets('le bouton retour declenche onRetour', (tester) async {
    var touche = false;
    await tester.pumpWidget(
      coque(AppSpace.client, onRetour: () => touche = true),
    );
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    expect(touche, isTrue);
  });

  testWidgets('l action de droite est affichee', (tester) async {
    await tester.pumpWidget(
      coque(AppSpace.provider, action: const Icon(Icons.account_balance)),
    );
    expect(find.byIcon(Icons.account_balance), findsOneWidget);
  });
}
