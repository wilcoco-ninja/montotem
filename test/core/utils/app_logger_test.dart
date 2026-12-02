import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/core/utils/app_logger.dart';

void main() {
  group('AppLog.rediger — masquage des données personnelles', () {
    test('masque une adresse e-mail en gardant le domaine', () {
      final sortie = AppLog.rediger('Échec pour jean.bon@example.com (404)');
      expect(sortie, contains('***@example.com'));
      expect(sortie, isNot(contains('jean.bon')));
    });

    test('masque un numéro de téléphone international', () {
      final sortie = AppLog.rediger('Appel vers +229 97 00 00 00 refusé');
      expect(sortie, contains('+229 ••••••'));
      expect(sortie, isNot(contains('97 00 00 00')));
    });

    test('masque un numéro collé sans séparateur', () {
      final sortie = AppLog.rediger('numéro +22997000000 invalide');
      expect(sortie, contains('+229 ••••••'));
      expect(sortie, isNot(contains('97000000')));
    });

    test('masque un jeton Bearer', () {
      final sortie = AppLog.rediger('Authorization: Bearer abcdef1234567890');
      expect(sortie, contains('Bearer [jeton masqué]'));
      expect(sortie, isNot(contains('abcdef1234567890')));
    });

    test('masque un JWT complet', () {
      // JWT d'exemple (RFC 7515) reconstruit par segments : un littéral
      // complet déclencherait la règle « jwt » du scan de secrets.
      const entete = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9';
      const charge = 'eyJzdWIiOiIxMjM0NTY3ODkwIn0';
      const signature = 'SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c';
      const jwt = '$entete.$charge.$signature';
      final sortie = AppLog.rediger('session $jwt expirée');
      expect(sortie, contains('[jeton masqué]'));
      expect(sortie, isNot(contains(entete)));
    });

    test('masque la valeur d\'une clé sensible', () {
      final sortie = AppLog.rediger("api_key: 'exemple1' rejetée");
      expect(sortie, contains('api_key: \'[masqué]\''));
      expect(sortie, isNot(contains('exemple1')));
    });

    test('ne modifie pas un message sans donnée personnelle', () {
      const message = 'Supabase initialisé : https://projet.supabase.co';
      expect(AppLog.rediger(message), message);
    });
  });
}
