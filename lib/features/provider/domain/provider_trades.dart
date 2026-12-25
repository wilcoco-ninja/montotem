/// Métiers du dépannage (prestations, déplacement, carte des dépanneurs).
const List<String> kMetiersDepannage = [
  'Mécanicien',
  'Vulcanisateur pneu',
  'Électricien auto & moto',
  'Station d\'essence',
  'Service garage',
  'Dépanneuse / Remorquage',
  'Vendeur de carburant',
  'Lavage auto & moto',
  'Soudeur / Châssis',
  'Mécatronicien (diagnostic auto)',
  'Diéséliste (injection)',
  'Tôlier-Peintre',
  'Hydraulicien PL',
];

/// Métiers du transport (courses). Le libellé détermine provider_kind côté
/// serveur (trigger providers_default_kind) : « Zémidjan » → zemidjan,
/// « Tricycle Passagers » → tricycle_passenger,
/// « Tricycle Fret » → tricycle_fret. Ne pas modifier ces libellés sans
/// adapter provider_kind_from_metier().
const List<String> kMetiersTransport = [
  'Zémidjan',
  'Tricycle Passagers',
  'Tricycle Fret',
];

const List<String> kTousMetiers = [...kMetiersDepannage, ...kMetiersTransport];

bool estMetierTransport(String? metier) =>
    metier != null && kMetiersTransport.contains(metier);
