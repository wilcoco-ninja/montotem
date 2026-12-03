import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/fun/domain/sondage.dart';

void main() {
  group('Sondage.depuisJson', () {
    test('parse un sondage complet avec vote courant', () {
      final s = Sondage.depuisJson(<String, dynamic>{
        'id': 's1',
        'question': 'Le zémidjan le plus rapide ?',
        'mon_vote': 'o2',
        'options': [
          {'id': 'o1', 'libelle': 'Raccourcis', 'voix': 3},
          {'id': 'o2', 'libelle': 'Doucement', 'voix': 1},
        ],
      });

      expect(s, isNotNull);
      expect(s!.id, 's1');
      expect(s.question, 'Le zémidjan le plus rapide ?');
      expect(s.options.length, 2);
      expect(s.options[0].libelle, 'Raccourcis');
      expect(s.options[0].voix, 3);
      expect(s.monVote, 'o2');
      expect(s.totalVoix, 4);
    });

    test('mon_vote absent ou vide → null', () {
      final s = Sondage.depuisJson(<String, dynamic>{
        'id': 's1',
        'question': 'Question ?',
        'mon_vote': null,
        'options': [
          {'id': 'o1', 'libelle': 'A', 'voix': 0},
        ],
      });
      expect(s!.monVote, isNull);

      final s2 = Sondage.depuisJson(<String, dynamic>{
        'id': 's1',
        'question': 'Question ?',
        'mon_vote': '',
        'options': [
          {'id': 'o1', 'libelle': 'A', 'voix': 0},
        ],
      });
      expect(s2!.monVote, isNull);
    });

    test('options absentes, vides ou mal formées → null (module masqué)', () {
      expect(Sondage.depuisJson(null), isNull);
      expect(Sondage.depuisJson('pas une carte'), isNull);
      expect(
        Sondage.depuisJson(<String, dynamic>{'id': 's1', 'question': 'Q ?'}),
        isNull,
        reason: 'aucune option exploitable → sondage ignoré',
      );
      expect(
        Sondage.depuisJson(<String, dynamic>{
          'id': 's1',
          'question': 'Q ?',
          'options': [
            {'libelle': 'sans id'},
            'pas une carte',
          ],
        }),
        isNull,
      );
    });

    test('options mal formées individuellement sont ignorées, pas fatales', () {
      final s = Sondage.depuisJson(<String, dynamic>{
        'id': 's1',
        'question': 'Q ?',
        'options': [
          {'libelle': 'sans id', 'voix': 9},
          {'id': 'o1', 'libelle': 'Valide', 'voix': 2},
        ],
      });
      expect(s!.options.length, 1);
      expect(s.options.first.id, 'o1');
      expect(s.totalVoix, 2);
    });

    test('champs numériques absents → voix 0', () {
      final s = Sondage.depuisJson(<String, dynamic>{
        'id': 's1',
        'question': 'Q ?',
        'options': [
          {'id': 'o1', 'libelle': 'A'},
        ],
      });
      expect(s!.options.first.voix, 0);
    });
  });
}
