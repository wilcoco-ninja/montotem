import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Supprime un répertoire temporaire en tolérant les verrous transitoires
/// de Windows (errno 32 : fichier utilisé par un autre processus).
///
/// Les boxes Hive libèrent leurs handles avec un léger décalage après
/// `effacerDonneesUtilisateur()` ; on retente donc quelques fois avant
/// d'abandonner. Au pire, le répertoire reste dans %TEMP% : cela ne doit
/// jamais faire échouer le run de tests.
Future<void> supprimerRepertoireTolerant(Directory repertoire) async {
  for (var essai = 0; essai < 5; essai++) {
    try {
      if (repertoire.existsSync()) {
        await repertoire.delete(recursive: true);
      }
      return;
    } on FileSystemException catch (e) {
      if (essai == 4) {
        // Dernier essai : on avise, on ne fait pas échouer le run.
        // ignore: avoid_print
        print('Avertissement : ${repertoire.path} non supprimé (${e.message})');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}