import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'totem_palette.dart';

/// Les QUATRE « mondes » de MONTOTEM. Chacun a sa propre identité visuelle,
/// sa propre porte d'entrée et son propre mode de connexion :
///
///  - client      : numéro de téléphone + code SMS (aucun mot de passe) ;
///  - driver      : conducteur Zémidjan / Cloboto / Kloboto, cockpit jaune ;
///  - prestataire : e-mail ou téléphone + mot de passe, dossier vérifié ;
///  - admin       : e-mail + mot de passe, console non liée au site public.
enum AppSpace { client, driver, provider, admin }

/// Couleurs propres à chaque espace (hors thème commun [AppColors]).
class SpaceColors {
  SpaceColors._();

  // ── Client : bleu lagune, fond sable d'harmattan ────────────────────────
  static const Color clientSurface = AppColors.surfaceLight;
  static const Color clientField = AppColors.surfaceLight;
  static const Color clientFieldLine = Color(0xFF7A8591);
  static const Color clientInk = Color(0xFF142130);
  static const Color clientInkSoft = Color(0xFF41505F);
  static const Color clientLine = Color(0xFFE6DDCB);
  static const Color clientDanger = AppColors.emergencyStrong;
  static const Color clientPrimary = Totem.lagune;
  static const Color clientPrimaryDeep = Color(0xFF073A50);
  static const Color clientPrimarySoft = Totem.lagunePale;
  static const Color clientBg = Totem.sable;
  static const Color clientBgDark = Totem.nuit;
  static const Color clientSurfaceDark = Color(0xFF0F2233);
  static const Color clientFieldDark = Color(0xFF152C42);
  static const Color clientFieldLineDark = Color(0xFF6B8CA8);
  static const Color clientInkDark = Color(0xFFE8F1F8);
  static const Color clientInkSoftDark = Color(0xFFB3C4D4);
  static const Color clientOnPrimaryDark = Color(0xFF05202B);
  static const Color clientLineDark = Color(0xFF25405A);
  static const Color clientDangerDark = AppColors.emergencyTextDark;

  // Client — secondaire (palme) et accent (latérite / safran). Les aplats
  // moyens (clientSecondary) ne portent pas de texte AAA : pour du TEXTE sur
  // fond clair, utiliser AppColors.successText (7,3:1) / amberText (7,9:1) ;
  // les chips/badges utilisent l'aplat TEINTÉ (alpha ≤ 0,26) + encre sombre.
  static const Color clientSecondary = Totem.palmeFonce; // palme foncée (jour)
  static const Color clientOnSecondary = Colors.white; // 5,3:1 : gros texte
  static const Color clientSecondaryText = AppColors.successText;
  static const Color clientOnSecondaryText = Colors.white;
  static const Color clientSecondaryDark = Totem.palme; // #3DDC97 (nuit)
  static const Color clientOnSecondaryDark = Totem.onPalme; // 9,7:1
  static const Color clientTertiary = Totem.laterite; // décor uniquement
  static const Color clientOnTertiary = Colors.white; // 4,0:1 : décor
  static const Color clientTertiaryText = AppColors.lateriteText;
  static const Color clientOnTertiaryText = Colors.white;
  static const Color clientTertiaryDark = Totem.safran; // accent nuit
  static const Color clientOnTertiaryDark = Totem.onSafran; // 11,3:1

  // ── Driver : cockpit asphalte noir + jaune safran ───────────────────────
  static const Color driverBg = Color(0xFF0D0F12);
  static const Color driverSurface = Color(0xFF161A20);
  static const Color driverSurfaceAlt = Color(0xFF1E242C);
  static const Color driverFieldLine = Color(0xFF6A7685);
  static const Color driverLine = Color(0xFF2A323C);
  static const Color driverDanger = AppColors.emergencyTextDark;
  // Source unique du jaune (voir AppColors.brandYellow) : #FFC400.
  static const Color driverAccent = AppColors.brandYellow; // jaune safran
  static const Color driverOnAccent = Color(0xFF1A1400); // sur safran
  static const Color driverInk = Color(0xFFF5F7FA);
  static const Color driverInkSoft = Color(0xFFB8C2CF);

  // Driver — secondaire palme (état en ligne, revenus) et accent lagune pâle
  // (navigation). Deux couples AAA : onPalme 9,7:1, onNav 8,9:1.
  static const Color driverSecondary = Totem.palme; // #3DDC97
  static const Color driverOnSecondary = Totem.onPalme; // #052014 : 9,7:1
  static const Color driverNav = Totem.lagunePale; // #5CC8E8 sur asphalte
  static const Color driverOnNav = Color(0xFF05202B); // 8,9:1 sur lagune pâle

  // ── Prestataire : encre + orange signal (toujours sombre) ───────────────
  static const Color proBg = Color(0xFF0E1217);
  static const Color proSurface = Color(0xFF171D26);
  static const Color proSurfaceAlt = Color(0xFF1F2733);
  static const Color proFieldLine = Color(0xFF55657A);
  static const Color proLine = Color(0xFF2C3746);
  static const Color proDanger = AppColors.emergencyTextDark;
  static const Color proTertiaryText = AppColors.orangeTextDark;
  static const Color proOnTertiaryText = Color(0xFF1A1206);
  static const Color proAccent = Totem.signalOrange;
  static const Color proOnAccent = Color(0xFF1A1206);
  static const Color proInk = Color(0xFFF2F4F7);
  static const Color proInkSoft = Color(0xFFB4BFCC);

  // Prestataire — secondaire palme (missions validées, portefeuille) et
  // accent latérite (atelier, outils, décor uniquement : 4,0:1 sur blanc).
  static const Color proSecondary = Totem.palme; // #3DDC97
  static const Color proOnSecondary = Totem.onPalme; // #052014 : 9,7:1
  static const Color proTertiary = Totem.laterite; // #D9542B : décor
  static const Color proOnTertiary = Colors.white; // 4,0:1 : décor

  // ── Admin : ardoise + vert-bleu sobre (toujours clair, dense) ───────────
  static const Color adminBg = Color(0xFFEDF0F4);
  static const Color adminSurface = AppColors.surfaceLight;
  static const Color adminField = AppColors.surfaceLight;
  static const Color adminFieldLine = Color(0xFF7B8794);
  static const Color adminPrimary = Color(0xFF0F4C5C);
  static const Color adminRail = Color(0xFF0B2F39);
  static const Color adminLine = Color(0xFFC9D1DB);
  static const Color adminInk = Color(0xFF16212B);
  static const Color adminInkSoft = AppColors.textSecondaryLight;

  // Admin — secondaire lagune (actions secondaires) et accent safran pour les
  // validations en attente (onSafran 11,3:1). Les incidents critiques
  // restent en rouge : [AppColors.emergencyStrong] / danger du thème.
  static const Color adminSecondary = Totem.lagune; // #0B4F6C : 8,9:1 blanc
  static const Color adminOnSecondary = Colors.white; // 8,9:1
  static const Color adminTertiary = Totem.safran; // #FFC21A
  static const Color adminOnTertiary = Totem.onSafran; // #1A1400 : 11,3:1
}

/// Détermine l'espace d'une adresse.
class AppSpaces {
  AppSpaces._();

  /// Les routes dédiées déterminent leur espace; les routes partagées héritent
  /// du flavor de l'application. Un paramètre d'URL ne peut pas forcer le thème.
  static AppSpace fromUri(
    Uri uri, {
    AppSpace fallback = AppSpace.client,
  }) {
    final p = uri.path;
    if (p == '/admin' || p.startsWith('/admin/')) return AppSpace.admin;
    if (p == '/driver' || p.startsWith('/driver/')) return AppSpace.driver;
    if (p.startsWith('/register/driver')) return AppSpace.driver;
    if (p == '/provider' || p.startsWith('/provider/')) {
      return AppSpace.provider;
    }
    if (p == '/pro' || p.startsWith('/pro/')) return AppSpace.provider;
    if (p.startsWith('/register/provider')) return AppSpace.provider;
    if (p.startsWith('/register/transport')) return AppSpace.provider;
    if (p.startsWith('/register') &&
        uri.queryParameters['role'] == 'provider') {
      return AppSpace.provider;
    }
    return fallback;
  }

  /// Page de connexion propre à chaque espace (une porte par rôle).
  static String door(AppSpace space) => switch (space) {
    AppSpace.client => '/login',
    AppSpace.driver => '/driver/login',
    AppSpace.provider => '/pro/login',
    AppSpace.admin => '/admin/login',
  };
}
