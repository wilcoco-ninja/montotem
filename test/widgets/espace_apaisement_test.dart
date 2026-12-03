import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/fun/presentation/widgets/espace_apaisement.dart';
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
            body: SingleChildScrollView(child: EspaceApaisement()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('compose sondage (masqué hors F-32) + panneau d\u2019attente', (
    tester,
  ) async {
    await pomper(tester);

    // Hors tests Supabase non initialisé → sondage masqué silencieusement ;
    // le panneau d'attente (blagues/devinettes) reste seul, utilisable.
    expect(find.text('Sondage de la communauté'), findsNothing);
    expect(find.text('Météo indisponible'), findsOneWidget);
    expect(find.text('Voir la réponse'), findsOneWidget);
    expect(find.text('Suivante'), findsOneWidget);
  });
}
