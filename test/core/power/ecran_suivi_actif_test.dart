import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/power/ecran_suivi_actif.dart';

void main() {
  testWidgets(
    'EcranSuiviActif : voile tamisé après inactivité, levé au moindre contact',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: EcranSuiviActif(child: Center(child: Text('carte'))),
          ),
        ),
      );
      await tester.pump();

      // Écran net au départ : voile invisible.
      AnimatedOpacity voile = tester.widget<AnimatedOpacity>(
        find.byType(AnimatedOpacity),
      );
      expect(voile.opacity, 0);

      // 10 s d'inactivité : le voile apparaît (mode Dimmed).
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      voile = tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity));
      expect(voile.opacity, 0.45);

      // Un contact quelconque rétablit l'affichage normal.
      await tester.tap(find.text('carte'), warnIfMissed: false);
      await tester.pumpAndSettle();
      voile = tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity));
      expect(voile.opacity, 0);
    },
  );

  testWidgets(
    'EcranSuiviActif : pas de voile si l\'utilisateur touche l\'écran souvent',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: EcranSuiviActif(child: Center(child: Text('carte'))),
          ),
        ),
      );
      await tester.pump();

      // Contact toutes les 5 s pendant 30 s : jamais de voile.
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 5));
        await tester.tap(find.text('carte'), warnIfMissed: false);
      }
      await tester.pumpAndSettle();
      final voile = tester.widget<AnimatedOpacity>(
        find.byType(AnimatedOpacity),
      );
      expect(voile.opacity, 0);
    },
  );
}
