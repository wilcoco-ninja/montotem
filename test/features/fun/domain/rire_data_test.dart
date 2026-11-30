import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/fun/domain/rire_data.dart';

void main() {
  group('Catalogue kItemsRire (panneau d\'attente)', () {
    test('au moins 100 éléments, stockés localement (hors-ligne)', () {
      expect(kItemsRire.length, greaterThanOrEqualTo(100));
    });

    test('identifiants uniques (anti-répétition fiable)', () {
      final ids = kItemsRire.map((i) => i.id).toSet();
      expect(
        ids.length,
        kItemsRire.length,
        reason: 'tous les ids doivent être uniques',
      );
    });

    test('chaque item a un texte avant et une réponse non vides', () {
      for (final item in kItemsRire) {
        expect(item.avant.trim(), isNotEmpty, reason: 'id ${item.id}');
        expect(item.reponse.trim(), isNotEmpty, reason: 'id ${item.id}');
      }
    });

    test('contenu tous publics : pas de propos choquants', () {
      final interdits = RegExp(
        r'\b(alcool|ivresse|drogue|sexe|putain|merde|con\b|fdp|kill|tuer)\b',
        caseSensitive: false,
      );
      for (final item in kItemsRire) {
        expect(
          interdits.hasMatch('${item.avant} ${item.reponse}'),
          isFalse,
          reason: 'id ${item.id} contient un terme inadapté',
        );
      }
    });

    test('devinettes : mots acceptés fournis pour la validation', () {
      for (final item in kItemsRire.where(
        (i) => i.type == RireType.devinette,
      )) {
        expect(
          item.motsAcceptes,
          isNotEmpty,
          reason: 'devinette ${item.id} sans mots acceptés',
        );
      }
    });

    test('étiquettes cohérentes', () {
      for (final item in kItemsRire) {
        expect(
          item.etiquette,
          item.type == RireType.devinette ? 'Devinette' : 'Blague',
        );
      }
    });
  });
}
