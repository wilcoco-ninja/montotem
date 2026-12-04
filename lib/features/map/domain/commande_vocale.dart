// lib/features/map/domain/commande_vocale.dart

/// Intention reconnue dans une commande vocale dictée sur l'accueil
/// (barre « Réparateur ou course ? Laissez-vous guider… »).
enum IntentVocal {
  /// Transport zémidjan (moto-taxi).
  zemidjan,

  /// Transport cloboto (tricycle passagers).
  cloboto,

  /// Livraison / fret kloboto (tricycle marchandises).
  kloboto,

  /// Dépannage / SOS panne.
  depannage,

  /// Contacts et services d'urgence.
  urgence,

  /// Aucun mot-clé reconnu : ouvrir la recherche classique.
  recherche,
}

/// Retire les accents d'une phrase dictée (« dépannage » -> « depannage »)
/// pour un routage robuste quelle que soit la qualité de la reconnaissance
/// vocale.
String sansAccents(String texte) {
  const accents = <String, String>{
    'à': 'a',
    'á': 'a',
    'â': 'a',
    'ä': 'a',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'î': 'i',
    'ï': 'i',
    'ô': 'o',
    'ö': 'o',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
    'œ': 'oe',
  };
  return texte.split('').map((c) => accents[c] ?? c).join();
}

/// Interprète une phrase dictée en français et retourne l'intention
/// correspondante. Fonction pure : testable sans Flutter ni microphone.
/// Les mots-clés reprennent le vocabulaire métier de MonTotem (zémidjan,
/// cloboto, kloboto, dépannage, SOS, urgence).
IntentVocal interpreterVocal(String texte) {
  final t = sansAccents(texte.toLowerCase());
  // L'urgence est évaluée en premier : « urgence panne » doit aller aux
  // contacts d'urgence, pas à la feuille de diagnostic.
  if (t.contains('urgence') ||
      t.contains('urgent') ||
      t.contains('police') ||
      t.contains('hopital') ||
      t.contains('ambulance') ||
      t.contains('gendarmerie') ||
      t.contains('secours')) {
    return IntentVocal.urgence;
  }
  if (t.contains('panne') ||
      t.contains('depann') ||
      t.contains('sos') ||
      t.contains('remorquage') ||
      t.contains('repar') ||
      t.contains('mecano')) {
    return IntentVocal.depannage;
  }
  if (t.contains('zem')) return IntentVocal.zemidjan;
  if (t.contains('clob')) return IntentVocal.cloboto;
  if (t.contains('klob') ||
      t.contains('colis') ||
      t.contains('marchandise') ||
      t.contains('livraison') ||
      t.contains('livrer') ||
      t.contains('fret')) {
    return IntentVocal.kloboto;
  }
  return IntentVocal.recherche;
}
