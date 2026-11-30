import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/fun/presentation/widgets/panneau_attente.dart';
import 'package:montotem/features/weather/application/weather_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Future<void> pomper(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<WeatherProvider>(
          create: (_) => WeatherProvider(),
          child: const Scaffold(
            body: SingleChildScrollView(child: PanneauAttente()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('affiche la météo indisponible sans position, puis un item', (
    tester,
  ) async {
    await pomper(tester);

    expect(find.text('Météo indisponible'), findsOneWidget);
    expect(find.text('🎭'), findsOneWidget);
    expect(find.text('Voir la réponse'), findsOneWidget);
    expect(find.text('Suivante'), findsOneWidget);
  });

  testWidgets('« Voir la réponse » révèle puis se désactive', (tester) async {
    await pomper(tester);

    await tester.tap(find.text('Voir la réponse'));
    await tester.pump();

    final reponse = find.textContaining('La réponse :');
    final chute = find.textContaining('La chute :');
    expect(
      reponse.evaluate().isNotEmpty || chute.evaluate().isNotEmpty,
      isTrue,
      reason: 'devinette → « La réponse : », blague → « La chute : »',
    );

    final bouton = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Voir la réponse'),
    );
    expect(bouton.onPressed, isNull);
  });

  testWidgets('« Suivante » change d’élément et masque la réponse révélée', (
    tester,
  ) async {
    await pomper(tester);

    await tester.tap(find.text('Voir la réponse'));
    await tester.pump();
    final revele = find.textContaining('La réponse :');
    final chute = find.textContaining('La chute :');
    final etaitRevele =
        revele.evaluate().isNotEmpty || chute.evaluate().isNotEmpty;
    expect(etaitRevele, isTrue);

    await tester.tap(find.text('Suivante'));
    await tester.pump();

    expect(revele, findsNothing);
    expect(chute, findsNothing);
    expect(find.text('Voir la réponse'), findsOneWidget);
    expect(find.text('🎭'), findsOneWidget);
  });
}
