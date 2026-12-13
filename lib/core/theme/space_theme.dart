import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app_colors.dart';
import 'app_space.dart';
import 'app_theme.dart';

class _Palette {
  const _Palette({
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.field,
    required this.fieldLine,
    required this.ink,
    required this.inkSoft,
    required this.primary,
    required this.onPrimary,
    required this.secondary,
    required this.onSecondary,
    required this.tertiary,
    required this.onTertiary,
    required this.line,
    required this.danger,
    required this.radius,
    required this.buttonHeight,
    this.pill = false,
    this.dense = false,
    this.navAccent,
  });

  final Brightness brightness;
  final Color bg;
  final Color surface;
  final Color field;
  final Color fieldLine;
  final Color ink;
  final Color inkSoft;
  final Color primary;
  final Color onPrimary;

  /// Secondaire de l'espace (palme, lagune…) : chips sélectionnées,
  /// composants tonals ([secondaryContainer] teinté + encre AAA).
  final Color secondary;
  final Color onSecondary;

  /// Accent de l'espace (latérite, safran, lagune pâle…) : navigation,
  /// mises en avant. Certaines valeurs sont décor uniquement (latérite).
  final Color tertiary;
  final Color onTertiary;
  final Color line;
  final Color danger;
  final double radius;
  final double buttonHeight;

  /// Boutons en forme de pilule (client).
  final bool pill;

  /// Champs et boutons compacts (console admin).
  final bool dense;

  /// Couleur d'accent de l'indicateur de navigation (sinon [primary]).
  /// Ex. conducteur : lagune pâle pour la navigation.
  final Color? navAccent;
}

/// Thème Material de chaque espace — client, conducteur, prestataire,
/// admin — QUATRE identités distinctes. Part du thème commun [AppTheme]
/// (police, accessibilité, tailles tactiles) et change l'identité :
/// couleurs, rayons, boutons, champs.
///
/// Palette « Totem » (voir totem_palette.dart) : tous les couples
/// texte / fond sont à 7:1 minimum (AAA).
class SpaceTheme {
  SpaceTheme._();

  static final Map<String, ThemeData> _cache = {};

  /// [platform] n'a d'effet que pour le client (clair ou sombre selon le
  /// système) ; le conducteur et le prestataire sont toujours sombres
  /// (cockpit de nuit / atelier), l'admin toujours clair (console).
  static ThemeData of(AppSpace space, Brightness platform) {
    final key = space == AppSpace.client
        ? 'client-${platform.name}'
        : space.name;
    return _cache.putIfAbsent(key, () => _build(_palette(space, platform)));
  }

  static _Palette _palette(AppSpace space, Brightness platform) {
    switch (space) {
      case AppSpace.client:
        return platform == Brightness.dark ? _clientDark : _clientLight;
      case AppSpace.provider:
        return _provider;
      case AppSpace.driver:
        return _driver;
      case AppSpace.admin:
        return _admin;
    }
  }

  // Client, de jour : sable d'harmattan + bleu lagune.
  static const _clientLight = _Palette(
    brightness: Brightness.light,
    bg: SpaceColors.clientBg,
    surface: SpaceColors.clientSurface,
    field: SpaceColors.clientField,
    fieldLine: SpaceColors.clientFieldLine,
    ink: SpaceColors.clientInk,
    inkSoft: SpaceColors.clientInkSoft,
    primary: SpaceColors.clientPrimary,
    onPrimary: Colors.white,
    secondary: SpaceColors.clientSecondaryText,
    onSecondary: SpaceColors.clientOnSecondaryText,
    tertiary: SpaceColors.clientTertiaryText,
    onTertiary: SpaceColors.clientOnTertiaryText,
    line: SpaceColors.clientLine,
    danger: SpaceColors.clientDanger,
    radius: 18,
    buttonHeight: 58,
    pill: true,
  );

  // Client, de nuit : bleu lagune profond + cyan lumineux.
  static const _clientDark = _Palette(
    brightness: Brightness.dark,
    bg: SpaceColors.clientBgDark,
    surface: SpaceColors.clientSurfaceDark,
    field: SpaceColors.clientFieldDark,
    fieldLine: SpaceColors.clientFieldLineDark,
    ink: SpaceColors.clientInkDark,
    inkSoft: SpaceColors.clientInkSoftDark,
    primary: SpaceColors.clientPrimarySoft,
    onPrimary: SpaceColors.clientOnPrimaryDark,
    secondary: SpaceColors.clientSecondaryDark,
    onSecondary: SpaceColors.clientOnSecondaryDark,
    tertiary: SpaceColors.clientTertiaryDark,
    onTertiary: SpaceColors.clientOnTertiaryDark,
    line: SpaceColors.clientLineDark,
    danger: SpaceColors.clientDangerDark,
    radius: 18,
    buttonHeight: 58,
    pill: true,
  );

  // Conducteur (zem / cloboto / kloboto) : cockpit asphalte noir + jaune
  // safran — l'univers de la route, distinct de l'atelier du prestataire.
  static const _driver = _Palette(
    brightness: Brightness.dark,
    bg: SpaceColors.driverBg,
    surface: SpaceColors.driverSurface,
    field: SpaceColors.driverSurfaceAlt,
    fieldLine: SpaceColors.driverFieldLine,
    ink: SpaceColors.driverInk,
    inkSoft: SpaceColors.driverInkSoft,
    primary: SpaceColors.driverAccent,
    onPrimary: SpaceColors.driverOnAccent,
    secondary: SpaceColors.driverSecondary,
    onSecondary: SpaceColors.driverOnSecondary,
    tertiary: SpaceColors.driverNav,
    onTertiary: SpaceColors.driverOnNav,
    line: SpaceColors.driverLine,
    danger: SpaceColors.driverDanger,
    radius: 10,
    buttonHeight: 58,
    navAccent: SpaceColors.driverNav,
  );

  static const _provider = _Palette(
    brightness: Brightness.dark,
    bg: SpaceColors.proBg,
    surface: SpaceColors.proSurface,
    field: SpaceColors.proSurfaceAlt,
    fieldLine: SpaceColors.proFieldLine,
    ink: SpaceColors.proInk,
    inkSoft: SpaceColors.proInkSoft,
    primary: SpaceColors.proAccent,
    onPrimary: SpaceColors.proOnAccent,
    secondary: SpaceColors.proSecondary,
    onSecondary: SpaceColors.proOnSecondary,
    tertiary: SpaceColors.proTertiaryText,
    onTertiary: SpaceColors.proOnTertiaryText,
    line: SpaceColors.proLine,
    danger: SpaceColors.proDanger,
    radius: 10,
    buttonHeight: 56,
  );

  static const _admin = _Palette(
    brightness: Brightness.light,
    bg: SpaceColors.adminBg,
    surface: SpaceColors.adminSurface,
    field: SpaceColors.adminField,
    fieldLine: SpaceColors.adminFieldLine,
    ink: SpaceColors.adminInk,
    inkSoft: SpaceColors.adminInkSoft,
    primary: SpaceColors.adminPrimary,
    onPrimary: Colors.white,
    secondary: SpaceColors.adminSecondary,
    onSecondary: SpaceColors.adminOnSecondary,
    tertiary: SpaceColors.adminTertiary,
    onTertiary: SpaceColors.adminOnTertiary,
    line: SpaceColors.adminLine,
    danger: AppColors.emergencyStrong,
    radius: 6,
    buttonHeight: 52,
    dense: true,
  );

  static ThemeData _build(_Palette p) {
    final base = p.brightness == Brightness.dark
        ? AppTheme.darkTheme
        : AppTheme.lightTheme;

    final scheme = base.colorScheme.copyWith(
      primary: p.primary,
      onPrimary: p.onPrimary,
      secondary: p.secondary,
      onSecondary: p.onSecondary,
      // Conteneurs tonals (FilledButton.tonal, Switch…) : aplat TEINTÉ +
      // encre de l'espace — texte AAA garanti quelle que soit la teinte.
      secondaryContainer: p.secondary.withValues(alpha: 0.20),
      onSecondaryContainer: p.ink,
      tertiary: p.tertiary,
      onTertiary: p.onTertiary,
      tertiaryContainer: p.tertiary.withValues(alpha: 0.20),
      onTertiaryContainer: p.ink,
      surface: p.surface,
      onSurface: p.ink,
      onSurfaceVariant: p.inkSoft,
      error: p.danger,
      outline: p.line,
      outlineVariant: p.line,
      surfaceContainerHighest: p.field,
    );

    final OutlinedBorder shape = p.pill
        ? const StadiumBorder()
        : RoundedRectangleBorder(borderRadius: BorderRadius.circular(p.radius));

    final label = (base.textTheme.labelLarge ?? const TextStyle()).copyWith(
      fontWeight: FontWeight.w800,
      fontSize: p.dense ? 14.5 : 16.5,
    );

    OutlineInputBorder border(Color c, [double w = 1.3]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(p.radius),
      borderSide: BorderSide(color: c, width: w),
    );

    final overlay =
        (p.brightness == Brightness.dark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark)
            .copyWith(statusBarColor: Colors.transparent);

    final outlinedFg = p.brightness == Brightness.dark ? p.ink : p.primary;

    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: p.bg,
      textTheme: base.textTheme.apply(bodyColor: p.ink, displayColor: p.ink),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: p.bg,
        foregroundColor: p.ink,
        surfaceTintColor: Colors.transparent,
        // Aucune teinte grise quand le contenu passe sous la barre : les
        // surfaces sombres restent maîtrisées (pas de reflet Material 3
        // qui casse le contraste en mode nuit).
        scrolledUnderElevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: p.ink, size: 26),
        titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(color: p.ink),
        systemOverlayStyle: overlay,
      ),
      // « Le futur n'est pas plat » : plus de bordure fine, une ombre
      // colorée (glow) teintée par la couleur primaire de l'espace.
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 6,
        margin: EdgeInsets.zero,
        shadowColor: p.primary.withValues(alpha: 0.35),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.radius),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(64, p.buttonHeight)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          ),
          shape: WidgetStatePropertyAll(shape),
          elevation: const WidgetStatePropertyAll(0),
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? p.field : p.primary,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? p.inkSoft : p.onPrimary,
          ),
          overlayColor: WidgetStatePropertyAll(
            p.onPrimary.withValues(alpha: 0.12),
          ),
          iconSize: const WidgetStatePropertyAll(22),
          textStyle: WidgetStatePropertyAll(label),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(64, p.buttonHeight)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          ),
          shape: WidgetStatePropertyAll(shape),
          elevation: const WidgetStatePropertyAll(0),
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? p.field : p.primary,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? p.inkSoft : p.onPrimary,
          ),
          textStyle: WidgetStatePropertyAll(label),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(64, p.buttonHeight)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          ),
          shape: WidgetStatePropertyAll(shape),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? p.inkSoft : outlinedFg,
          ),
          side: WidgetStateProperty.resolveWith(
            (s) => BorderSide(
              color: s.contains(WidgetState.disabled)
                  ? p.line
                  : p.primary.withValues(alpha: 0.75),
              width: 1.5,
            ),
          ),
          overlayColor: WidgetStatePropertyAll(
            p.primary.withValues(alpha: 0.10),
          ),
          iconSize: const WidgetStatePropertyAll(22),
          textStyle: WidgetStatePropertyAll(label),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(64, AppTheme.minTap)),
          shape: WidgetStatePropertyAll(shape),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? p.inkSoft : p.primary,
          ),
          overlayColor: WidgetStatePropertyAll(
            p.primary.withValues(alpha: 0.10),
          ),
          textStyle: WidgetStatePropertyAll(
            label.copyWith(
              fontWeight: FontWeight.w700,
              fontSize: p.dense ? 14 : 15,
            ),
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: p.primary,
        foregroundColor: p.onPrimary,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.radius),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.field,
        isDense: p.dense,
        contentPadding: EdgeInsets.symmetric(
          horizontal: 16,
          vertical: p.dense ? 14 : 18,
        ),
        border: border(p.fieldLine),
        enabledBorder: border(p.fieldLine),
        focusedBorder: border(p.primary, 2.2),
        errorBorder: border(p.danger, 1.6),
        focusedErrorBorder: border(p.danger, 2.2),
        disabledBorder: border(p.fieldLine.withValues(alpha: 0.4)),
        labelStyle: TextStyle(color: p.inkSoft, fontSize: 15),
        floatingLabelStyle: WidgetStateTextStyle.resolveWith(
          (s) => TextStyle(
            color: s.contains(WidgetState.error)
                ? p.danger
                : s.contains(WidgetState.focused)
                ? p.primary
                : p.inkSoft,
            fontWeight: FontWeight.w700,
          ),
        ),
        hintStyle: TextStyle(color: p.inkSoft, fontSize: 15),
        helperStyle: TextStyle(color: p.inkSoft, fontSize: 13),
        errorStyle: TextStyle(
          color: p.danger,
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
        ),
        errorMaxLines: 3,
        prefixIconColor: WidgetStateColor.resolveWith(
          (s) => s.contains(WidgetState.error)
              ? p.danger
              : s.contains(WidgetState.focused)
              ? p.primary
              : p.inkSoft,
        ),
        suffixIconColor: WidgetStateColor.resolveWith(
          (s) => s.contains(WidgetState.focused) ? p.primary : p.inkSoft,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.primary.withValues(alpha: 0.10),
        // Chip sélectionnée : teinte SECONDaire de l'espace (+ encre AAA).
        selectedColor: p.secondary.withValues(alpha: 0.26),
        labelStyle: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 14.5,
          color: p.ink,
        ),
        side: BorderSide(color: p.line),
        shape: const StadiumBorder(),
      ),
      dividerTheme: DividerThemeData(
        color: p.line.withValues(alpha: 0.45),
        thickness: 1,
        space: 1,
      ),
      listTileTheme: base.listTileTheme.copyWith(iconColor: p.primary),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: p.primary),
      // Snackbar FLOTTANTE : lisible au-dessus d'une carte plein écran
      // (cockpits, carte client) sans masquer la zone de commande.
      snackBarTheme: base.snackBarTheme.copyWith(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.brightness == Brightness.dark ? p.field : p.ink,
        contentTextStyle: TextStyle(
          color: p.brightness == Brightness.dark ? p.ink : p.bg,
          fontWeight: FontWeight.w700,
          fontSize: 15.5,
        ),
        actionTextColor: p.brightness == Brightness.dark
            ? p.primary
            : p.surface,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.radius),
        ),
      ),
      // Feuilles inférieures translucides (verre sombre en mode nuit,
      // surface voilée en mode jour) : la carte se devine derrière.
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.brightness == Brightness.dark
            ? AppColors.verreSombre
            : p.surface.withValues(alpha: 0.92),
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(p.radius)),
        ),
      ),
      navigationBarTheme: base.navigationBarTheme.copyWith(
        height: p.dense ? 64 : 76,
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        // Indicateur : accent de navigation de l'espace (conducteur :
        // lagune pâle), sinon la couleur primaire.
        indicatorColor: (p.navAccent ?? p.primary).withValues(alpha: 0.2),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => TextStyle(
            fontSize: 13.5,
            fontWeight: s.contains(WidgetState.selected)
                ? FontWeight.w800
                : FontWeight.w600,
            color: s.contains(WidgetState.selected) ? p.ink : p.inkSoft,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            size: 26,
            color: s.contains(WidgetState.selected) ? p.ink : p.inkSoft,
          ),
        ),
      ),
    );
  }
}
