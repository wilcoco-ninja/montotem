enum TotemMetierAsset {
  dieseliste,
  electricien,
  garage,
  hydraulicienPl,
  lavage,
  mecanicien,
  mecatronicien,
  remorqueur,
  soudeur,
  specialisteBatteriesVe,
  station,
  tolierPeintre,
  vulcanisateur;

  String get path => '${TotemAssets.metiersDirectory}$fileName.png';

  String get fileName => switch (this) {
    TotemMetierAsset.hydraulicienPl => 'hydraulicien_pl',
    TotemMetierAsset.specialisteBatteriesVe => 'specialiste_batteries_ve',
    TotemMetierAsset.tolierPeintre => 'tolier_peintre',
    _ => name,
  };
}

enum TotemTransportAsset {
  cloboto,
  kloboto,
  zemidjan;

  String get path => '${TotemAssets.transportDirectory}$name.png';
}

class TotemMetierAssetMapping {
  const TotemMetierAssetMapping({
    required this.code,
    required this.asset,
    this.specialiteCode,
  });

  final String code;
  final String? specialiteCode;
  final TotemMetierAsset asset;
}

class TotemAssets {
  TotemAssets._();

  static const String imagesDirectory = 'assets/images/';
  static const String metiersDirectory = '${imagesDirectory}metiers/';
  static const String transportDirectory = '${imagesDirectory}transport/';
  static const String logo = '${imagesDirectory}montotem_logo_horizontal.png';

  static const Map<String, TotemMetierAssetMapping> metiersByLabel = {
    'Mécanicien': TotemMetierAssetMapping(
      code: 'mecanicien',
      asset: TotemMetierAsset.mecanicien,
    ),
    'Vulcanisateur pneu': TotemMetierAssetMapping(
      code: 'vulcanisateur',
      asset: TotemMetierAsset.vulcanisateur,
    ),
    'Électricien auto & moto': TotemMetierAssetMapping(
      code: 'electricien',
      asset: TotemMetierAsset.electricien,
    ),
    'Service garage': TotemMetierAssetMapping(
      code: 'garage',
      asset: TotemMetierAsset.garage,
    ),
    'Vendeur de carburant': TotemMetierAssetMapping(
      code: 'station',
      asset: TotemMetierAsset.station,
    ),
    "Station d'essence": TotemMetierAssetMapping(
      code: 'station',
      asset: TotemMetierAsset.station,
    ),
    'Dépanneuse / Remorquage': TotemMetierAssetMapping(
      code: 'remorquage',
      asset: TotemMetierAsset.remorqueur,
    ),
    'Lavage auto & moto': TotemMetierAssetMapping(
      code: 'lavage',
      asset: TotemMetierAsset.lavage,
    ),
    'Soudeur / Châssis': TotemMetierAssetMapping(
      code: 'garage',
      specialiteCode: 'SOUDURE_CHASSIS',
      asset: TotemMetierAsset.soudeur,
    ),
    'Mécatronicien (diagnostic auto)': TotemMetierAssetMapping(
      code: 'garage',
      specialiteCode: 'DIAG_ELECTRONIQUE',
      asset: TotemMetierAsset.mecatronicien,
    ),
    'Diéséliste (injection)': TotemMetierAssetMapping(
      code: 'garage',
      specialiteCode: 'INJECTION_DIESEL',
      asset: TotemMetierAsset.dieseliste,
    ),
    'Tôlier-Peintre': TotemMetierAssetMapping(
      code: 'garage',
      specialiteCode: 'CARROSSERIE_TOLE',
      asset: TotemMetierAsset.tolierPeintre,
    ),
    'Hydraulicien PL': TotemMetierAssetMapping(
      code: 'garage',
      specialiteCode: 'HYDRAULIQUE_PL',
      asset: TotemMetierAsset.hydraulicienPl,
    ),
    'Spécialiste batteries VE': TotemMetierAssetMapping(
      code: 'specialiste_batteries_ve',
      asset: TotemMetierAsset.specialisteBatteriesVe,
    ),
  };

  static const Map<String, String> transportCodesByLabel = {
    'Zémidjan': 'ZEM_MOTO',
    'Tricycle Passagers': 'CLOBOTO_PAX',
    'Tricycle Fret': 'KLOBOTO_FRET',
  };

  static const Map<String, TotemTransportAsset> transportsByCode = {
    'CLOBOTO_PAX': TotemTransportAsset.cloboto,
    'KLOBOTO_FRET': TotemTransportAsset.kloboto,
    'ZEM_MOTO': TotemTransportAsset.zemidjan,
    'TRICYCLE_PASSENGER': TotemTransportAsset.cloboto,
    'TRICYCLE_FRET': TotemTransportAsset.kloboto,
    'ZEMIDJAN': TotemTransportAsset.zemidjan,
  };

  static Map<String, TotemMetierAsset> get metiersByCode {
    final result = <String, TotemMetierAsset>{};
    for (final mapping in metiersByLabel.values) {
      if (mapping.specialiteCode == null) {
        result.putIfAbsent(mapping.code, () => mapping.asset);
      }
    }
    return Map.unmodifiable(result);
  }

  static Map<String, String> get metierCodesByLabel => {
    for (final entry in metiersByLabel.entries) entry.key: entry.value.code,
  };

  static String? metierPathForCode(String? code) {
    final normalized = code?.trim().toLowerCase();
    if (normalized == null) return null;
    for (final mapping in metiersByLabel.values) {
      if (mapping.code == normalized && mapping.specialiteCode == null) {
        return mapping.asset.path;
      }
    }
    return null;
  }

  static String? metierPathForLabel(String? label) {
    if (label == null) return null;
    final normalized = _normaliserLibelle(label);
    for (final entry in metiersByLabel.entries) {
      if (_normaliserLibelle(entry.key) == normalized) {
        return entry.value.asset.path;
      }
    }
    return null;
  }

  static String? metierPathFor({
    String? code,
    String? label,
    String? specialiteCode,
  }) {
    final normalizedCode = code?.trim().toLowerCase();
    if (specialiteCode != null) {
      final normalizedSpecialite = specialiteCode.trim().toUpperCase();
      final normalizedLabel = label == null ? null : _normaliserLibelle(label);
      for (final entry in metiersByLabel.entries) {
        final mapping = entry.value;
        if (mapping.specialiteCode == normalizedSpecialite &&
            (normalizedCode == null || mapping.code == normalizedCode) &&
            (normalizedLabel == null ||
                _normaliserLibelle(entry.key) == normalizedLabel)) {
          return mapping.asset.path;
        }
      }
      return null;
    }

    if (label != null) {
      final normalizedLabel = _normaliserLibelle(label);
      for (final entry in metiersByLabel.entries) {
        if (_normaliserLibelle(entry.key) == normalizedLabel) {
          return normalizedCode == null || entry.value.code == normalizedCode
              ? entry.value.asset.path
              : null;
        }
      }
      return normalizedCode == 'specialiste_batteries_ve'
          ? metierPathForCode(normalizedCode)
          : null;
    }

    return metierPathForCode(normalizedCode);
  }

  static String _normaliserLibelle(String label) {
    const accentues = 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ';
    const sansAccents = 'aaaaaaceeeeiiiinooooouuuuyy';
    final resultat = StringBuffer();
    final libelleNormalise = label
        .trim()
        .replaceAll(RegExp('[\u2018\u2019\u02bc]'), "'")
        .replaceAll(RegExp('[\u2010-\u2015\u2212]'), '-')
        .toLowerCase();

    for (final rune in libelleNormalise.runes) {
      if (rune >= 0x0300 && rune <= 0x036f) continue;
      final caractere = String.fromCharCode(rune);
      final index = accentues.indexOf(caractere);
      resultat.write(index < 0 ? caractere : sansAccents[index]);
    }

    return resultat.toString();
  }

  static TotemTransportAsset? transportAssetForCode(String? code) {
    final normalized = code?.trim().toUpperCase();
    return normalized == null ? null : transportsByCode[normalized];
  }

  static TotemTransportAsset? transportAssetForLabel(String? label) {
    if (label == null) return null;
    final normalized = _normaliserLibelle(label);
    for (final entry in transportCodesByLabel.entries) {
      if (_normaliserLibelle(entry.key) == normalized) {
        return transportAssetForCode(entry.value);
      }
    }
    return null;
  }

  static TotemTransportAsset? transportAssetFor({String? code, String? label}) {
    final assetForCode = transportAssetForCode(code);
    final assetForLabel = transportAssetForLabel(label);
    if (code != null && label != null) {
      return assetForCode != null && assetForCode == assetForLabel
          ? assetForCode
          : null;
    }
    return assetForCode ?? assetForLabel;
  }

  static String? transportPathForCode(String? code) =>
      transportAssetForCode(code)?.path;

  static String? transportPathForLabel(String? label) =>
      transportAssetForLabel(label)?.path;

  static String? transportPathFor({String? code, String? label}) =>
      transportAssetFor(code: code, label: label)?.path;

  static List<String> get allImagePaths => [
    logo,
    for (final asset in TotemMetierAsset.values) asset.path,
    for (final asset in TotemTransportAsset.values) asset.path,
  ];

  static List<String> get iconImagePaths => [
    for (final asset in TotemMetierAsset.values) asset.path,
    for (final asset in TotemTransportAsset.values) asset.path,
  ];
}
