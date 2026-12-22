import 'package:material_ui/material_ui.dart';

/// PALETTE « TOTEM » — l'identité visuelle originale de MonTotem.
///
/// Inspirée du Bénin, pas d'une application concurrente :
///  - Safran  : le jaune des chemises des Zémidjans de Cotonou ;
///  - Lagune  : le bleu profond du lac Nokoué et de la nuit sur l'eau ;
///  - Palme   : le vert des palmiers (tricycles Kloboto, transport de fret) ;
///  - Latérite: la terre rouge des pistes (décor, jamais du texte) ;
///  - Sable   : le fond chaud de l'harmattan (jour).
///
/// Les variantes dédiées au texte respectent WCAG 2.x AAA (≥ 7:1).
/// Les couleurs qualifiées de décoratives ne doivent pas porter de texte.
///
/// C'est la source des couleurs de marque consommées par les thèmes des
/// espaces (app_space.dart, space_theme.dart) et par les icônes Totem
/// (totem_icons.dart). Le thème Material de chaque espace est construit par
/// [SpaceTheme] — unique mécanisme de thème du projet.
class Totem {
  Totem._();

  // ── Couleurs de marque ──────────────────────────────────────────────────
  static const Color safran = Color(0xFFFFC21A);
  static const Color onSafran = Color(0xFF1A1400); // sur safran : 11,3:1
  static const Color lagune = Color(0xFF0B4F6C); // blanc dessus : 8,9:1
  static const Color lagunePale = Color(0xFF5CC8E8);
  static const Color nuit = Color(0xFF08141F);
  static const Color palme = Color(0xFF3DDC97);
  static const Color onPalme = Color(0xFF052014); // sur palme : 9,7:1

  /// Palme foncée (secondaire « jour » des espaces). Blanc dessus = 5,3:1 :
  /// aplat/gros texte uniquement ; pour un texte AAA sur fond clair, utiliser
  /// AppColors.successText (7,3:1).
  static const Color palmeFonce = Color(0xFF1B7A54);

  /// Orange signal de l'atelier prestataire (primary de l'espace).
  static const Color signalOrange = Color(0xFFFF8A1F);

  static const Color laterite = Color(0xFFD9542B); // décor uniquement
  static const Color lateriteSombre = Color(0xFFC74724);
  static const Color onLateriteSombre = Color(0xFFFFFFFF); // contraste 4,82:1
  static const Color sable = Color(0xFFFAF5EC);
  static const Color iconPlate = Color(0xFFFAF7EF);

  // ── Dégradés de marque (Le futur n'est pas plat) ──────────────────────
  // Réservés aux aplats décoratifs, en-têtes et effets de lueur : JAMAIS
  // de texte normal posé directement dessus (les extrémités dégradées
  // n'ont pas de ratio WCAG garanti).

  /// Dégradé Safran : du jaune des Zémidjans vers l'orange signal.
  static const LinearGradient safranDeg = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [safran, signalOrange],
  );

  /// Dégradé Lagune : du bleu du lac Nokoué vers la nuit sur l'eau.
  static const LinearGradient laguneDeg = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [lagune, Color(0xFF123A6B)],
  );

  // ── Encres sur aplats (source unique : ne plus écrire `Colors.white` sur
  // un aplat de marque — utiliser l'encre documentée ici) ──────
  /// Sur lagune #0B4F6C : 8,9:1 (AAA tout texte).
  static const Color onLagune = Color(0xFFFFFFFF);

  /// Contraste 5,3:1 sur palme foncée : décor uniquement, pas de texte courant.
  static const Color onPalmeFonce = Color(0xFFFFFFFF);

  /// Contraste 4,0:1 sur latérite : décor uniquement, pas de texte courant.
  static const Color onLaterite = Color(0xFFFFFFFF);

  // ── Urgence ─────────────────────────────────────────────────────────────
  static const Color urgence = Color(0xFFD32F2F); // gros texte blanc seulement
  static const Color urgenceProfond = Color(0xFFA31515); // blanc : 7,85:1
  static const Color urgenceBordure = Color(0xFFFAF7EF);
  static const Color urgenceClair = Color(
    0xFFFF9C94,
  ); // sur fond sombre : 9,2:1
}
