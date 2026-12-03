// test/core/safety/protocole_nuit_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/core/safety/protocole_nuit.dart';

void main() {
  group('estPeriodeNuit (21 h – 5 h)', () {
    test('actif de 21 h à 4 h 59', () {
      expect(estPeriodeNuit(DateTime(2026, 1, 1, 21, 0)), isTrue);
      expect(estPeriodeNuit(DateTime(2026, 1, 1, 23, 30)), isTrue);
      expect(estPeriodeNuit(DateTime(2026, 1, 2, 0, 0)), isTrue);
      expect(estPeriodeNuit(DateTime(2026, 1, 2, 4, 59)), isTrue);
    });

    test('inactif avant 21 h et à partir de 5 h', () {
      expect(estPeriodeNuit(DateTime(2026, 1, 1, 20, 59)), isFalse);
      expect(estPeriodeNuit(DateTime(2026, 1, 1, 12, 0)), isFalse);
      expect(estPeriodeNuit(DateTime(2026, 1, 1, 5, 0)), isFalse);
    });
  });

  group('comparerPrioriteNuit', () {
    test('de nuit, le vérifié passe devant le non vérifié, même plus loin', () {
      final r = comparerPrioriteNuit(
        verifieA: true,
        verifieB: false,
        kmA: 5,
        kmB: 1,
        nuit: true,
      );
      expect(r, isNegative);
    });

    test('de nuit, deux vérifiés sont départagés par la distance', () {
      final r = comparerPrioriteNuit(
        verifieA: true,
        verifieB: true,
        kmA: 3,
        kmB: 1,
        nuit: true,
      );
      expect(r, isPositive);
    });

    test('de nuit, deux non vérifiés sont départagés par la distance', () {
      final r = comparerPrioriteNuit(
        verifieA: false,
        verifieB: false,
        kmA: 1,
        kmB: 4,
        nuit: true,
      );
      expect(r, isNegative);
    });

    test('de jour, seule la distance compte', () {
      final r = comparerPrioriteNuit(
        verifieA: true,
        verifieB: false,
        kmA: 9,
        kmB: 1,
        nuit: false,
      );
      expect(r, isPositive);
    });
  });
}
