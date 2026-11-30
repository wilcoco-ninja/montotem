import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/core/offline/outbox_service.dart';

void main() {
  group('OutboxService.cleAction — idempotence des actions en file', () {
    test('la même action logique produit la même clé', () {
      final a = OutboxService.cleAction('ride', 'abc-123', 'cancel');
      final b = OutboxService.cleAction('ride', 'abc-123', 'cancel');
      expect(a, b);
    });

    test('une action différente produit une clé différente', () {
      final annuler = OutboxService.cleAction('ride', 'abc-123', 'cancel');
      final accepter = OutboxService.cleAction('ride', 'abc-123', 'accept');
      expect(annuler, isNot(accepter));
    });

    test('une cible différente produit une clé différente', () {
      final course = OutboxService.cleAction('ride', 'abc-123', 'cancel');
      final mission = OutboxService.cleAction('mission', 'abc-123', 'cancel');
      expect(course, isNot(mission));
    });

    test('la clé porte le préfixe act- (distinct des créations ride-*)', () {
      expect(
        OutboxService.cleAction('ride', 'abc-123', 'accept'),
        startsWith('act-ride-abc-123-accept'),
      );
    });

    test('les missions et les avis suivent la même convention', () {
      expect(
        OutboxService.cleAction('mission', 'm-1', 'avis'),
        'act-mission-m-1-avis',
      );
      expect(
        OutboxService.cleAction('ride', 'r-1', 'confirm-otp'),
        'act-ride-r-1-confirm-otp',
      );
    });
  });
}
