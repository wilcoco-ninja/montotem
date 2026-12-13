/// Domaine partagé des données publiques et de mission de l'étagère atelier.
///
/// Catalogue HYBRIDE (décision utilisateur) : référentiel standard (seed
/// serveur, `code` non null) + pièces personnalisées créées par le pro
/// (RPC `atelier_piece_personnalisee_creer`). Le pro fixe librement ses
/// prix et ses quantités ; le client consulte l'étagère depuis le profil.
///
/// Types de véhicule : codes alignés sur la migration
/// 20261107000001_atelier_etagere.sql (providers.vehicle_types + électrique).
library;

/// Familles de pièces — les « rayons » de l'étagère.
class AtelierCategorie {
  const AtelierCategorie({
    required this.id,
    required this.code,
    required this.nom,
    required this.dureeMaxMinutes,
    required this.ordre,
  });

  final String id;
  final String code;
  final String nom;

  /// Durée d'intervention estimée pour cette famille (≤ 30 min / ≤ 1 h…).
  final int dureeMaxMinutes;
  final int ordre;

  factory AtelierCategorie.fromJson(Map<String, dynamic> j) => AtelierCategorie(
    id: j['id'] as String,
    code: j['code'] as String,
    nom: j['nom'] as String,
    dureeMaxMinutes: (j['duree_max_minutes'] as num).toInt(),
    ordre: (j['ordre'] as num?)?.toInt() ?? 0,
  );
}

/// Une pièce du référentiel (standard ou personnalisée du pro).
class AtelierPiece {
  const AtelierPiece({
    required this.id,
    required this.categorieId,
    required this.nom,
    required this.typesVehicule,
    required this.personnalisee,
  });

  final String id;
  final String categorieId;
  final String nom;

  /// Codes de véhicules compatibles (moto, tricycle, voiture, camion,
  /// electrique).
  final List<String> typesVehicule;

  /// true = pièce personnalisée du pro (supprimable) ;
  /// false = pièce standard du référentiel (insupprimable côté serveur).
  final bool personnalisee;

  factory AtelierPiece.fromJson(Map<String, dynamic> j) => AtelierPiece(
    id: j['id'] as String,
    categorieId: j['categorie_id'] as String,
    nom: j['nom'] as String,
    typesVehicule: (j['types_vehicule'] as List? ?? const [])
        .whereType<String>()
        .toList(growable: false),
    personnalisee: j['proprietaire_id'] != null,
  );
}

/// Une pièce avec son état sur l'étagère du pro (fusion pièce + stock).
class AtelierPieceStock {
  const AtelierPieceStock({
    required this.piece,
    required this.quantite,
    required this.prixFcfa,
    required this.manquante,
  });

  final AtelierPiece piece;
  final int quantite;
  final int prixFcfa;

  /// Déclaration explicite « je n'ai pas cette pièce en rechange »
  /// (au serveur de l'imposer à 1 quand la quantité tombe à 0 après
  /// consommation).
  final bool manquante;

  bool get enRupture => quantite <= 0 || manquante;

  /// Fusionne la pièce avec sa ligne de stock (absente → quantité 0,
  /// non marquée manquante : le pro n'a simplement jamais noté cette pièce).
  static AtelierPieceStock fusionner(
    AtelierPiece piece,
    Map<String, dynamic>? stock,
  ) {
    if (stock == null) {
      return AtelierPieceStock(
        piece: piece,
        quantite: 0,
        prixFcfa: 0,
        manquante: false,
      );
    }
    return AtelierPieceStock(
      piece: piece,
      quantite: (stock['quantite'] as num?)?.toInt() ?? 0,
      prixFcfa: (stock['prix_fcfa'] as num?)?.toInt() ?? 0,
      manquante: stock['manquante'] as bool? ?? false,
    );
  }
}

/// Capacité d'une station-service : litres max transportables par type
/// de carburant + prix du litre (fixés par la station).
class StationCarburant {
  const StationCarburant({
    required this.typeCarburant,
    required this.litresMax,
    required this.prixLitreFcfa,
  });

  final String typeCarburant;
  final int litresMax;
  final int prixLitreFcfa;

  factory StationCarburant.fromJson(Map<String, dynamic> j) => StationCarburant(
    typeCarburant: j['type_carburant'] as String,
    litresMax: (j['litres_max'] as num).toInt(),
    prixLitreFcfa: (j['prix_litre_fcfa'] as num).toInt(),
  );
}

/// Vue CLIENT de l'étagère d'un pro (profil public). Seules les pièces
/// notées par le pro (ligne de stock) apparaissent : l'étagère vide ne
/// montre rien, la pièce manquante est affichée comme telle pour ne pas
/// faire patienter le client inutilement.
class AtelierEtagerePublique {
  const AtelierEtagerePublique({
    required this.active,
    required this.pieces,
    required this.carburants,
  });

  /// Kill switch `app_config.atelier_etagere_active` — masque la section
  /// côté client ; le serveur reste la seule autorité.
  final bool active;
  final List<AtelierPieceStock> pieces;
  final List<StationCarburant> carburants;

  static const AtelierEtagerePublique vide = AtelierEtagerePublique(
    active: false,
    pieces: [],
    carburants: [],
  );

  /// Fusionne le référentiel visible (pièces standard + personnalisées du
  /// pro) avec le stock noté par ce pro — uniquement les pièces notées.
  factory AtelierEtagerePublique.fusionner({
    required List<AtelierPiece> pieces,
    required List<Map<String, dynamic>> stockParPiece,
    required List<StationCarburant> carburants,
    required bool active,
  }) {
    final stock = <String, Map<String, dynamic>>{
      for (final r in stockParPiece) r['piece_id'] as String: r,
    };
    final fusionnees = pieces
        .where((p) => stock.containsKey(p.id))
        .map((p) => AtelierPieceStock.fusionner(p, stock[p.id]))
        .toList(growable: false);
    return AtelierEtagerePublique(
      active: active,
      pieces: fusionnees,
      carburants: carburants,
    );
  }

  /// Types de véhicules présents sur l'étagère, dans l'ordre du
  /// référentiel (`kLabelsTypesVehicule`), codes inconnus à la fin.
  List<String> get typesVehiculePresents {
    final codes = <String>{for (final p in pieces) ...p.piece.typesVehicule};
    final ordre = kLabelsTypesVehicule.keys.toList(growable: false);
    final connus = ordre.where(codes.contains).toList(growable: false);
    final inconnus = codes.where((c) => !ordre.contains(c)).toList()..sort();
    return <String>[...connus, ...inconnus];
  }

  /// Pièces compatibles avec [code] (null ou « tous » = tout afficher).
  List<AtelierPieceStock> piecesPourType(String? code) {
    if (code == null || code == 'tous') return pieces;
    return pieces
        .where((p) => p.piece.typesVehicule.contains(code))
        .toList(growable: false);
  }

  /// Rien à afficher (section masquée côté client).
  bool get estVide => pieces.isEmpty && carburants.isEmpty;
}

/// Pièce consommée sur une mission (consignée par le serveur au prix de
/// l'étagère du moment). Vue par le client et le pro de la mission.
class AtelierMissionPiece {
  const AtelierMissionPiece({
    required this.missionId,
    required this.pieceId,
    required this.quantite,
    required this.prixUnitaireFcfa,
    this.nom,
  });

  final String missionId;
  final String pieceId;
  final int quantite;
  final int prixUnitaireFcfa;

  /// Nom résolu côté client depuis le référentiel (optionnel).
  final String? nom;

  int get totalFcfa => quantite * prixUnitaireFcfa;

  factory AtelierMissionPiece.fromJson(Map<String, dynamic> j, {String? nom}) =>
      AtelierMissionPiece(
        missionId: j['mission_id'] as String,
        pieceId: j['piece_id'] as String,
        quantite: (j['quantite'] as num).toInt(),
        prixUnitaireFcfa: (j['prix_unitaire_fcfa'] as num? ?? 0).toInt(),
        nom: nom,
      );
}

/// Libellés français des types de véhicule (UI uniquement — les codes
/// servent au serveur et ne doivent jamais être renommés).
const Map<String, String> kLabelsTypesVehicule = <String, String>{
  'moto': 'Moto',
  'tricycle': 'Kloboto',
  'voiture': 'Voiture',
  'camion': 'Camion',
  'electrique': 'Électrique',
};

String labelTypeVehicule(String code) => kLabelsTypesVehicule[code] ?? code;

String labelTypesVehicule(List<String> codes) =>
    codes.map(labelTypeVehicule).join(' · ');
