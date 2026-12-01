import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/features/atelier/domain/atelier_models.dart';

void main() {
  group('AtelierMissionPiece — pièces consommées sur une mission', () {
    test('fromJson : champs serveur + nom résolu', () {
      final p = AtelierMissionPiece.fromJson(<String, dynamic>{
        'mission_id': 'm-1',
        'piece_id': 'p-1',
        'quantite': 2,
        'prix_unitaire_fcfa': 700,
      }, nom: 'Ampoule de clignotant');

      expect(p.missionId, 'm-1');
      expect(p.pieceId, 'p-1');
      expect(p.quantite, 2);
      expect(p.prixUnitaireFcfa, 700);
      expect(p.nom, 'Ampoule de clignotant');
      expect(p.totalFcfa, 1400);
    });

    test('totalFcfa : prix unitaire 0 (sur devis) = total 0', () {
      const p = AtelierMissionPiece(
        missionId: 'm-1',
        pieceId: 'p-2',
        quantite: 3,
        prixUnitaireFcfa: 0,
      );
      expect(p.totalFcfa, 0);
      expect(p.nom, isNull);
    });
  });
}
