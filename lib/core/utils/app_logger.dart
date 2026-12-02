import 'package:flutter/foundation.dart';

/// Journalisation applicative centralisée.
///
/// Désactivée en release (`kReleaseMode`) : aucun log ne part en production.
/// En développement, les messages passent par [debugPrint] et restent
/// visibles dans la console et les outils de développement.
abstract final class AppLog {
  /// Information de diagnostic (chargement, configuration, cycle de vie).
  static void info(String source, String message) => _ecrire(source, message);

  /// Erreur interceptée et journalisée localement (jamais en release).
  static void erreur(String source, String message, [Object? erreur]) =>
      _ecrire(source, message, erreur);

  static void _ecrire(String source, String message, [Object? erreur]) {
    if (kReleaseMode) return;
    debugPrint(
      erreur == null ? '[$source] $message' : '[$source] $message — $erreur',
    );
  }
}
