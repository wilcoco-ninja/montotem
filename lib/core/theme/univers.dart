import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_space.dart';
import 'space_scope.dart';
import 'totem_palette.dart';

/// Signature visuelle d'un univers MONTOTEM.
///
/// Les QUATRE univers (client, conducteur, prestataire, admin) partagent
/// le même langage futuriste — verre dépoli, glow, titres compacts — mais
/// chacun porte sa propre teinte d'identité :
///
///  - client      : dégradé LAGUNE (bleu Nokoué), glow cyan ;
///  - conducteur  : dégradé SAFRAN (jaune zémidjan), glow ambre — le
///    cockpit lisible en plein soleil comme de nuit ;
///  - prestataire : dégradé SIGNAL (orange atelier), glow orange — la
///    réception passive des interventions ;
///  - admin       : SANS dégradé (console haute densité, sobre, claire) ;
///    le glow reste discret et l'encre suit le thème.
class UniversSignature {
  const UniversSignature({
    required this.nom,
    required this.slogan,
    required this.icone,
    required this.encre,
    required this.glow,
    this.gradient,
  });

  /// Nom d'affichage de l'univers.
  final String nom;

  /// Phrase d'identité affichée sous le titre des en-têtes.
  final String slogan;

  /// Icône ronde d'identité (badge de l'en-tête).
  final IconData icone;

  /// Encre (texte/icônes) LISIBLE sur le dégradé ou la surface de
  /// l'univers : blanc sur les dégradés sombres (lagune), encre quasi
  /// noire sur les dégradés lumineux (safran, signal).
  final Color encre;

  /// Couleur des lueurs (BoxShadow) de l'univers — décor uniquement,
  /// jamais porteuse de texte.
  final Color glow;

  /// Dégradé d'identité de l'univers ; null = univers plat (admin).
  final LinearGradient? gradient;
}

/// Accès aux signatures des univers.
class Univers {
  Univers._();

  /// Signature de l'univers client (lagune, glow cyan).
  static const UniversSignature client = UniversSignature(
    nom: 'MonTotem',
    slogan: 'La carte vivante du Bénin',
    icone: Icons.explore_rounded,
    encre: Colors.white,
    glow: AppColors.neonCyan,
    gradient: AppColors.laguneGradient,
  );

  /// Signature de l'univers conducteur (safran, glow ambre).
  static const UniversSignature driver = UniversSignature(
    nom: 'Cockpit conducteur',
    slogan: 'La route en grand, jour et nuit',
    icone: Icons.two_wheeler_rounded,
    encre: Color(0xFF1A1400),
    glow: AppColors.neonAmbre,
    gradient: AppColors.safranGradient,
  );

  /// Signature de l'univers prestataire (signal, glow orange).
  static const UniversSignature provider = UniversSignature(
    nom: 'MonTotem Pro',
    slogan: 'Prêt pour l’intervention',
    icone: Icons.handyman_rounded,
    encre: Color(0xFF1A1206),
    glow: Totem.signalOrange,
    gradient: AppColors.signalGradient,
  );

  /// Signature de l'univers admin (console plate, haute densité).
  static const UniversSignature admin = UniversSignature(
    nom: 'Console MonTotem',
    slogan: 'Tour de contrôle opérationnelle',
    icone: Icons.admin_panel_settings_rounded,
    encre: SpaceColors.adminInk,
    glow: SpaceColors.adminPrimary,
  );

  /// Signature de l'univers auquel appartient l'écran courant.
  static UniversSignature of(AppSpace space) => switch (space) {
    AppSpace.client => client,
    AppSpace.driver => driver,
    AppSpace.provider => provider,
    AppSpace.admin => admin,
  };

  /// Signature de l'univers courant depuis un BuildContext.
  static UniversSignature ofContext(BuildContext context) =>
      of(SpaceScope.of(context));
}
