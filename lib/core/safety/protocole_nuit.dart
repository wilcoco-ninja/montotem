// lib/core/safety/protocole_nuit.dart

/// Protocole nuit MonTotem : de 21 h à 5 h, les déplacements nocturnes
/// déclenchent des garde-fous supplémentaires (partage de position avec un
/// contact de confiance, priorité aux prestataires vérifiés).
///
/// Fonctions pures, testables sans Flutter ni GPS.
library;

/// Vrai si l'heure donnée tombe dans la période nocturne (21 h 00 – 5 h 00).
bool estPeriodeNuit(DateTime t) => t.hour >= 21 || t.hour < 5;

/// Compare deux prestataires pour l'ordre d'affichage de la carte et des
/// listes.
///
/// De nuit ([nuit] vrai), un prestataire vérifié passe toujours devant un
/// non vérifié, même s'il est plus loin ; à égalité de vérification (ou de
/// jour), l'ordre reste la distance croissante. Renvoie < 0 si A vient
/// avant B, > 0 sinon (contrat de `List.sort`).
int comparerPrioriteNuit({
  required bool verifieA,
  required bool verifieB,
  required double kmA,
  required double kmB,
  required bool nuit,
}) {
  if (nuit && verifieA != verifieB) return verifieA ? -1 : 1;
  return kmA.compareTo(kmB);
}
