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

class TotemAssets {
  TotemAssets._();

  static const String imagesDirectory = 'assets/images/';
  static const String metiersDirectory = '${imagesDirectory}metiers/';
  static const String transportDirectory = '${imagesDirectory}transport/';
  static const String logo = '${imagesDirectory}montotem_logo_horizontal.png';

  static const Map<String, TotemMetierAsset> metiersByCode = {
    'electricien': TotemMetierAsset.electricien,
    'garage': TotemMetierAsset.garage,
    'lavage': TotemMetierAsset.lavage,
    'mecanicien': TotemMetierAsset.mecanicien,
    'remorquage': TotemMetierAsset.remorqueur,
    'station': TotemMetierAsset.station,
    'vulcanisateur': TotemMetierAsset.vulcanisateur,
  };

  static const Map<String, TotemTransportAsset> transportsByCode = {
    'CLOBOTO_PAX': TotemTransportAsset.cloboto,
    'KLOBOTO_FRET': TotemTransportAsset.kloboto,
    'ZEM_MOTO': TotemTransportAsset.zemidjan,
  };

  static String? metierPathForCode(String? code) {
    final normalized = code?.trim().toLowerCase();
    return normalized == null ? null : metiersByCode[normalized]?.path;
  }

  static String? transportPathForCode(String? code) {
    final normalized = code?.trim().toUpperCase();
    return normalized == null ? null : transportsByCode[normalized]?.path;
  }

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
