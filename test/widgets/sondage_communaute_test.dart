import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/fun/data/sondage_service.dart';
import 'package:montotem/features/fun/domain/sondage.dart';
import 'package:montotem/features/fun/presentation/widgets/sondage_communaute.dart';

/// Service déterministe pour les tests : renvoie ce qu'on lui donne,
/// sans toucher au réseau.
class _ServiceFixe extends SondageService {
  _ServiceFixe(this._actuel, {this.votes});

  Sondage? _actuel;
  final Map<String, Sondage> votes;

  @override
  Future<Sondage?> sondageActuel() async => _actuel;

  @override
  Future<Sondage?> voter(String sondageId, String optionId) async {
    _actuel = votes[optionId] ?? _actuel;
    return _actuel;
  }
}

Sondage _sondage({String? monVote}) => Sondage(
      id: 's1',
      question: 'Le zémidjan le plus rapide ?',
      monVote: monVote,
      options: const [
        OptionSondage(id: 'o1', libelle: 'Raccourcis', voix: 3),
        OptionSondage(id: 'o2', libelle: 'Doucement', voix: 1),
      ],
    );

void main() {
  testWidgets('affiche la question et les options avec pourcentages', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SondageCommunaute(service: _ServiceFixe(_sondage())),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));

    expect(find.text('Sondage de la communauté'), findsOneWidget);
    expect(find.text('Le zémidjan le plus rapide ?'), findsOneWidget);
    expect(find.text('Raccourcis'), findsOneWidget);
    expect(find.text('Doucement'), findsOneWidget);
    expect(find.text('75 %'), findsOneWidget);
    expect(find.text('25 %'), findsOneWidget);
  });

  testWidgets('un tap vote puis met à jour compteurs et vote courant', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SondageCommunaute(
              service: _ServiceFixe(
                _sondage(),
                votes: {
                  'o2': _sondage(monVote: 'o2'),
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));

    await tester.tap(find.text('Doucement'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));

    expect(find.byIcon(Icons.check_circle_rounded), findsWidgets);
    expect(
      find.text('Merci ! Votre vote est compté, vous pouvez le changer.'),
      findsOneWidget,
    );
  });

  testWidgets('aucun sondage actif → le module se masque complètement', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SondageCommunaute(service: _ServiceFixe(null)),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));

    expect(find.text('Sondage de la communauté'), findsNothing);
    expect(find.text('Le zémidjan le plus rapide ?'), findsNothing);
  });
}
