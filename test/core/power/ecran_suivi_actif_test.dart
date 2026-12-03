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

  testWidgets(
    'EcranSuiviActif : en mouvement, pas de voile même après inactivité',
    (tester) async {
      final arrete = ValueNotifier<bool>(false);
      addTearDown(arrete.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EcranSuiviActif(
              arrete: arrete,
              child: const Center(child: Text('carte')),
            ),
          ),
        ),
      );
      await tester.pump();

      // 15 s sans contact mais véhicule en route : l'écran reste net,
      // la navigation doit rester lisible.
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();
      final voile = tester.widget<AnimatedOpacity>(
        find.byType(AnimatedOpacity),
      );
      expect(voile.opacity, 0);
    },
  );

  testWidgets(
    'EcranSuiviActif : à l\'arrêt après un trajet, le voile revient',
    (tester) async {
      final arrete = ValueNotifier<bool>(false);
      addTearDown(arrete.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EcranSuiviActif(
              arrete: arrete,
              child: const Center(child: Text('carte')),
            ),
          ),
        ),
      );
      await tester.pump();

      // 6 s de route, puis le véhicule s'arrête : le compte à rebours
      // repart du temps restant depuis le dernier contact d'écran
      // (aucun contact ici, donc ~10 s pleines).
      await tester.pump(const Duration(seconds: 6));
      arrete.value = true;
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      final voile = tester.widget<AnimatedOpacity>(
        find.byType(AnimatedOpacity),
      );
      expect(voile.opacity, 0.45);
    },
  );

  testWidgets(
    'EcranSuiviActif : ça roule à nouveau, le voile se lève et reste levé',
    (tester) async {
      final arrete = ValueNotifier<bool>(true);
      addTearDown(arrete.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EcranSuiviActif(
              arrete: arrete,
              child: const Center(child: Text('carte')),
            ),
          ),
        ),
      );
      await tester.pump();

      // Arrêté 11 s sans contact : voile tamisé.
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      var voile = tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity));
      expect(voile.opacity, 0.45);

      // Le véhicule repart : voile levé immédiatement, et le compte à
      // rebours gelé le maintient levé sans nouveau contact.
      arrete.value = false;
      await tester.pumpAndSettle();
      voile = tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity));
      expect(voile.opacity, 0);

      await tester.pump(const Duration(seconds: 20));
      await tester.pumpAndSettle();
      voile = tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity));
      expect(voile.opacity, 0);
    },
  );
}
