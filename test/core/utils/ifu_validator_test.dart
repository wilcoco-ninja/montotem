import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/core/utils/ifu_validator.dart';

void main() {
  group('IfuValidator', () {
    test('clean retire tous les espaces', () {
      expect(IfuValidator.clean(' 1234 5678 9012 3 '), '1234567890123');
      expect(IfuValidator.clean(''), '');
    });

    test('champ requis vide → erreur', () {
      expect(IfuValidator.validate(null, required: true), isNotNull);
      expect(IfuValidator.validate('', required: true), isNotNull);
      expect(IfuValidator.validate('   ', required: true), isNotNull);
    });

    test('champ optionnel vide → pas d\'erreur', () {
      expect(IfuValidator.validate(null, required: false), isNull);
      expect(IfuValidator.validate('', required: false), isNull);
      expect(IfuValidator.validate('  ', required: false), isNull);
    });

    test('13 chiffres exactement → valide', () {
      expect(IfuValidator.validate('1234567890123', required: true), isNull);
      expect(
        IfuValidator.validate('1234 5678 9012', required: true),
        isNotNull,
        reason: '12 chiffres seulement',
      );
    });

    test('trop court, trop long, lettres → erreurs', () {
      expect(IfuValidator.validate('123456789012', required: true), isNotNull);
      expect(
        IfuValidator.validate('12345678901234', required: true),
        isNotNull,
      );
      expect(IfuValidator.validate('123456789012a', required: true), isNotNull);
      expect(IfuValidator.validate('IFU1234567890', required: true), isNotNull);
    });

    test('espaces à l\'intérieur sont tolérés après nettoyage', () {
      expect(
        IfuValidator.validate('1 2 3 4 5 6 7 8 9 0 1 2 3', required: true),
        isNull,
      );
    });
  });
}
