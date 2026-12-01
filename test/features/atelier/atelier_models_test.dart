import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/features/atelier/domain/atelier_models.dart';

void main() {
  group("Atelier — modèles de l'étagère (catalogue hybride)", () {
    test('AtelierCategorie.fromJson lit le rayon complet', () {
      final c = AtelierCategorie.fromJson(<String, dynamic>{
        'id': 'cat-1',
        'code': 'eclairage',
        'nom': 'Éclairage',
        'duree_max_minutes': 30,
        'ordre': 2,
      });
      expect(c.code, 'eclairage');
      expect(c.dureeMaxMinutes, 30);
      expect(c.ordre, 2);
    });

    test('AtelierPiece.fromJson distingue standard et personnalisée', () {
      final standard = AtelierPiece.fromJson(<String, dynamic>{
        'id': 'p-1',
        'categorie_id': 'cat-1',
        'nom': 'Ampoule de phare avant',
        'types_vehicule': ['moto', 'tricycle', 'electrique'],
        'proprietaire_id': null,
      });
      final perso = AtelierPiece.fromJson(<String, dynamic>{
        'id': 'p-2',
        'categorie_id': 'cat-1',
        'nom': 'Durite spéciale',
        'types_vehicule': ['moto'],
        'proprietaire_id': 'pro-1',
      });
      expect(standard.personnalisee, isFalse);
      expect(standard.typesVehicule, contains('electrique'));
      expect(perso.personnalisee, isTrue);
    });

    test(
      'fusionner : stock absent = quantité 0 sans déclaration manquante',
      () {
        const piece = AtelierPiece(
          id: 'p-1',
          categorieId: 'cat-1',
          nom: 'Bougie',
          typesVehicule: <String>['moto'],
          personnalisee: false,
        );
        final vide = AtelierPieceStock.fusionner(piece, null);
        expect(vide.quantite, 0);
        expect(vide.manquante, isFalse);
        expect(vide.enRupture, isTrue); // étagère vide pour cette pièce
      },
    );

    test('fusionner : le stock noté par le pro fait foi', () {
      const piece = AtelierPiece(
        id: 'p-1',
        categorieId: 'cat-1',
        nom: 'Bougie',
        typesVehicule: <String>['moto'],
        personnalisee: false,
      );
      final ok = AtelierPieceStock.fusionner(piece, <String, dynamic>{
        'piece_id': 'p-1',
        'quantite': 5,
        'prix_fcfa': 1500,
        'manquante': false,
      });
      expect(ok.quantite, 5);
      expect(ok.prixFcfa, 1500);
      expect(ok.enRupture, isFalse);

      final rupture = AtelierPieceStock.fusionner(piece, <String, dynamic>{
        'piece_id': 'p-1',
        'quantite': 0,
        'prix_fcfa': 1500,
        'manquante': true,
      });
      expect(rupture.enRupture, isTrue);
    });

    test(
      'libellés véhicules : codes serveur jamais renommés, UI française',
      () {
        expect(labelTypeVehicule('tricycle'), 'Kloboto');
        expect(labelTypeVehicule('electrique'), 'Électrique');
        // un code inconnu reste lisible (jamais de crash)
        expect(labelTypeVehicule('code_inconnu'), 'code_inconnu');
        expect(labelTypesVehicule(const ['moto', 'camion']), 'Moto · Camion');
      },
    );

    test('StationCarburant.fromJson lit litres max et prix du litre', () {
      final s = StationCarburant.fromJson(<String, dynamic>{
        'type_carburant': 'essence',
        'litres_max': 5000,
        'prix_litre_fcfa': 825,
      });
      expect(s.litresMax, 5000);
      expect(s.prixLitreFcfa, 825);
    });
  });
}
