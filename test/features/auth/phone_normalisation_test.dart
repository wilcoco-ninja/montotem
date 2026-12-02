import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/features/auth/data/auth_service.dart';

void main() {
  group('AuthService.normalizePhone — Bénin (+229)', () {
    test('format local à 8 chiffres → E.164 avec préfixe mobile 01', () {
      expect(AuthService.normalizePhone('97000001'), '+2290197000001');
    });

    test('format nouveau à 10 chiffres déjà préfixé 01', () {
      expect(AuthService.normalizePhone('0197000001'), '+2290197000001');
    });

    test('indicatif 229 collé au numéro local', () {
      expect(AuthService.normalizePhone('2290197000001'), '+2290197000001');
    });

    test('format international 00229 avec espaces et tirets', () {
      expect(
        AuthService.normalizePhone('00229 01 97-00-00-01'),
        '+2290197000001',
      );
    });

    test('conversion legacy 11 chiffres (+229 + 8 chiffres)', () {
      expect(AuthService.normalizePhone('+22997000001'), '+2290197000001');
    });

    test('E.164 déjà correct reste inchangé', () {
      expect(AuthService.normalizePhone('+2290197000001'), '+2290197000001');
    });

    test('chaîne vide → chaîne vide', () {
      expect(AuthService.normalizePhone(''), '');
      expect(AuthService.normalizePhone('   '), '');
    });
  });

  group('AuthService.normalizePhone — hors Bénin', () {
    test('numéro international conservé tel quel', () {
      expect(AuthService.normalizePhone('+33612345678'), '+33612345678');
    });

    test('00233 (Ghana) converti en +233', () {
      expect(AuthService.normalizePhone('0023312345678'), '+23312345678');
    });
  });
}
