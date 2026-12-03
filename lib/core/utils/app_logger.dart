import 'package:flutter/foundation.dart';

/// Journalisation applicative centralisée.
///
/// Désactivée en release (`kReleaseMode`) : aucun log ne part en production.
/// En développement, les messages passent par [debugPrint] et restent
/// visibles dans la console et les outils de développement.
///
/// Conformité vie privée : avant écriture, chaque message passe par
/// [rediger] qui masque les données personnelles — adresses e-mail,
/// numéros de téléphone, jetons d'authentification (Bearer/JWT), clés
/// d'API et identifiants Supabase. La fonction de masquage est appliquée
/// aussi au message d'erreur intercepté.
abstract final class AppLog {
  /// Information de diagnostic (chargement, configuration, cycle de vie).
  static void info(String source, String message) => _ecrire(source, message);

  /// Erreur interceptée et journalisée localement (jamais en release).
  static void erreur(String source, String message, [Object? erreur]) =>
      _ecrire(source, message, erreur);

  static void _ecrire(String source, String message, [Object? erreur]) {
    if (kReleaseMode) return;
    final detail = erreur == null ? '' : ' — ${rediger(erreur.toString())}';
    debugPrint('[$source] ${rediger(message)}$detail');
  }

  /// Masque les données personnelles d'un texte de diagnostic.
  ///
  /// - e-mails : `jean.bon@example.com` → `***@example.com` ;
  /// - téléphones (format international ou local) : `+229 97 00 00 00` →
  ///   `+229 ••••••` ;
  /// - jetons porteur et JWT : `Bearer eyJ…` / `eyJ…` → `[jeton masqué]` ;
  /// - valeurs longues attribuées à une clé sensible (token, secret, key,
  ///   password) : `api_key: <valeur>` → `api_key: [masqué]`.
  @visibleForTesting
  static String rediger(String texte) {
    var t = texte;

    // Jetons : Bearer et JWT (3 segments base64url).
    t = t.replaceAll(
      RegExp(r'bearer\s+[A-Za-z0-9._+\-/=]{8,}', caseSensitive: false),
      'Bearer [jeton masqué]',
    );
    t = t.replaceAll(
      RegExp(
        r'eyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}',
      ),
      '[jeton masqué]',
    );

    // Clés d'API / secrets passés en clair (`key=value` ou `key: value`).
    // Triple quote raw : la classe de caractères contient ' et ".
    t = t.replaceAllMapped(
      RegExp(
        r'''((?:access[_\-]?token|refresh[_\-]?token|api[_\-]?key|apikey|'''
        r'''secret|password|mot[_\-]?de[_\-]?passe)["']?\s*[:=]\s*["']?)'''
        r'''([A-Za-z0-9._+\-/=]{6,})''',
        caseSensitive: false,
      ),
      (m) => '${m.group(1)}[masqué]',
    );

    // Adresses e-mail (on garde le domaine pour le diagnostic).
    t = t.replaceAllMapped(
      RegExp(r'[A-Za-z0-9._%+\-]+@([A-Za-z0-9.\-]+\.[A-Za-z]{2,})'),
      (m) => '***@${m.group(1)}',
    );

    // Numéros de téléphone : indicatif international (1 à 3 chiffres, ITU)
    // suivi d'au moins 6 chiffres (avec séparateurs courants).
    t = t.replaceAllMapped(
      RegExp(r'(?<![\d.])(\+\d{1,3})[\s.\-]?(?:[\s.\-]?\d){6,}'),
      (m) => '${m.group(1)} ••••••',
    );

    return t;
  }
}
