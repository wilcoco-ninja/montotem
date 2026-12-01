import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/features/atelier/domain/atelier_models.dart';

void main() {
  group("AtelierEtagerePublique — vue client de l'étagère", () {
    const bougie = AtelierPiece(
      id: 'p-1',
      categorieId: 'moteur',
      nom: 'Bougie',
      typesVehicule: <String>['moto', 'tricycle'],
      personnalisee: false,
    );
    const pneu = AtelierPiece(
      id: 'p-2',
      categorieId: 'pneumatique',
      nom: 'Pneu',
      typesVehicule: <String>['moto', 'tricycle', 'voiture', 'camion'],
      personnalisee: false,
    );
    const jamaisNotee = AtelierPiece(
      id: 'p-3',
      categorieId: 'eclairage',
      nom: 'Ampoule de phare avant',
      typesVehicule: <String>['moto'],
      personnalisee: false,
    );

    test('fusionner : seules les pièces notées par le pro apparaissent', () {
      final etagere = AtelierEtagerePublique.fusionner(
        pieces: <AtelierPiece>[pneu, jamaisNotee, bougie],
        stockParPiece: <Map<String, dynamic>>[
          <String, dynamic>{
            'piece_id': 'p-1',
            'quantite': 5,
            'prix_fcfa': 1500,
            'manquante': false,
          },
          <String, dynamic>{
            'piece_id': 'p-2',
            'quantite': 0,
            'prix_fcfa': 8000,
            'manquante': false,
          },
        ],
        carburants: const <StationCarburant>[],
        active: true,
      );

      expect(etagere.pieces, hasLength(2)); // p-3 jamais notée : masquée
      expect(etagere.pieces[0].piece.id, 'p-2'); // ordre des pièces reçu
      expect(etagere.pieces[0].enRupture, isTrue); // quantité 0
      expect(etagere.pieces[1].quantite, 5);
      expect(etagere.pieces[1].prixFcfa, 1500);
      expect(etagere.estVide, isFalse);
    });

    test('typesVehiculePresents : ordre du référentiel, sans doublon', () {
      const pieceElectrique = AtelierPiece(
        id: 'p-4',
        categorieId: 'electricite',
        nom: 'Contrôleur',
        typesVehicule: <String>['electrique'],
        personnalisee: false,
      );
      final etagere = AtelierEtagerePublique.fusionner(
        pieces: <AtelierPiece>[pieceElectrique, pneu],
        stockParPiece: <Map<String, dynamic>>[
          <String, dynamic>{
            'piece_id': 'p-2',
            'quantite': 3,
            'prix_fcfa': 8000,
            'manquante': false,
          },
          <String, dynamic>{
            'piece_id': 'p-4',
            'quantite': 1,
            'prix_fcfa': 25000,
            'manquante': false,
          },
        ],
        carburants: const <StationCarburant>[],
        active: true,
      );

      expect(etagere.typesVehiculePresents, <String>[
        'moto',
        'tricycle',
        'voiture',
        'camion',
        'electrique',
      ]);
    });

    test('piecesPourType : filtre par véhicule, null = tout', () {
      const pieceMoto = AtelierPiece(
        id: 'p-5',
        categorieId: 'eclairage',
        nom: 'Ampoule clignotant',
        typesVehicule: <String>['moto'],
        personnalisee: false,
      );
      final etagere = AtelierEtagerePublique.fusionner(
        pieces: <AtelierPiece>[pneu, pieceMoto],
        stockParPiece: <Map<String, dynamic>>[
          <String, dynamic>{
            'piece_id': 'p-2',
            'quantite': 3,
            'prix_fcfa': 8000,
            'manquante': false,
          },
          <String, dynamic>{
            'piece_id': 'p-5',
            'quantite': 7,
            'prix_fcfa': 700,
            'manquante': false,
          },
        ],
        carburants: const <StationCarburant>[],
        active: true,
      );

      expect(etagere.piecesPourType(null), hasLength(2));
      expect(etagere.piecesPourType('tous'), hasLength(2));
      expect(etagere.piecesPourType('moto'), hasLength(2));
      expect(etagere.piecesPourType('camion'), hasLength(1));
      expect(etagere.piecesPourType('camion').single.piece.id, 'p-2');
      expect(etagere.piecesPourType('electrique'), isEmpty);
    });

    test('pièce manquante déclarée reste visible pour le client', () {
      final etagere = AtelierEtagerePublique.fusionner(
        pieces: <AtelierPiece>[bougie],
        stockParPiece: <Map<String, dynamic>>[
          <String, dynamic>{
            'piece_id': 'p-1',
            'quantite': 0,
            'prix_fcfa': 1500,
            'manquante': true,
          },
        ],
        carburants: const <StationCarburant>[],
        active: true,
      );

      expect(etagere.pieces, hasLength(1));
      expect(etagere.pieces.single.manquante, isTrue);
      expect(etagere.pieces.single.enRupture, isTrue);
    });
  });
}
