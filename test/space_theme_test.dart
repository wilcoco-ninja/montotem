import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/app_space.dart';
import 'package:montotem/core/theme/space_theme.dart';
import 'package:montotem/core/theme/totem_palette.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUpAll(() async {
    for (final space in AppSpace.values) {
      SpaceTheme.of(space, Brightness.light);
      SpaceTheme.of(space, Brightness.dark);
    }
    await GoogleFonts.pendingFonts();
  });

  group('SpaceTheme — quatre thèmes distincts par espace', () {
    test('le conducteur et le prestataire ne partagent plus le même thème', () {
      final driver = SpaceTheme.of(AppSpace.driver, Brightness.light);
      final provider = SpaceTheme.of(AppSpace.provider, Brightness.light);
      expect(driver, isNot(provider));
      expect(driver.colorScheme.primary, isNot(provider.colorScheme.primary));
    });

    test('conducteur : cockpit sombre + jaune safran', () {
      final t = SpaceTheme.of(AppSpace.driver, Brightness.light);
      expect(t.colorScheme.brightness, Brightness.dark);
      expect(t.colorScheme.primary, SpaceColors.driverAccent);
      expect(t.scaffoldBackgroundColor, SpaceColors.driverBg);
    });

    test('prestataire : atelier sombre + orange signal', () {
      final t = SpaceTheme.of(AppSpace.provider, Brightness.dark);
      expect(t.colorScheme.brightness, Brightness.dark);
      expect(t.colorScheme.primary, SpaceColors.proAccent);
      expect(t.scaffoldBackgroundColor, SpaceColors.proBg);
    });

    test('admin : console claire', () {
      final t = SpaceTheme.of(AppSpace.admin, Brightness.dark);
      expect(t.colorScheme.brightness, Brightness.light);
      expect(t.colorScheme.primary, SpaceColors.adminPrimary);
    });

    test('client : suit la luminosité du système (jour / nuit)', () {
      final jour = SpaceTheme.of(AppSpace.client, Brightness.light);
      final nuit = SpaceTheme.of(AppSpace.client, Brightness.dark);
      expect(jour.colorScheme.brightness, Brightness.light);
      expect(nuit.colorScheme.brightness, Brightness.dark);
      expect(jour.scaffoldBackgroundColor, Totem.sable);
      expect(nuit.scaffoldBackgroundColor, SpaceColors.clientBgDark);
      expect(jour, isNot(nuit));
    });

    test('client : fonds sable chaud et nuit lagune (spécification)', () {
      final jour = SpaceTheme.of(AppSpace.client, Brightness.light);
      final nuit = SpaceTheme.of(AppSpace.client, Brightness.dark);
      expect(jour.scaffoldBackgroundColor, const Color(0xFFFAF5EC));
      expect(nuit.scaffoldBackgroundColor, const Color(0xFF08141F));
      expect(jour.colorScheme.primary, const Color(0xFF0B4F6C));
      expect(nuit.colorScheme.primary, const Color(0xFF5CC8E8));
    });

    test('secondaire / tertiaire câblés dans chaque ColorScheme', () {
      final attendus = {
        AppSpace.client: (
          SpaceColors.clientSecondaryText,
          SpaceColors.clientTertiaryText,
        ),
        AppSpace.driver: (SpaceColors.driverSecondary, SpaceColors.driverNav),
        AppSpace.provider: (
          SpaceColors.proSecondary,
          SpaceColors.proTertiaryText,
        ),
        AppSpace.admin: (SpaceColors.adminSecondary, SpaceColors.adminTertiary),
      };
      attendus.forEach((space, couple) {
        final scheme = SpaceTheme.of(space, Brightness.light).colorScheme;
        expect(scheme.secondary, couple.$1, reason: 'secondary $space');
        expect(scheme.tertiary, couple.$2, reason: 'tertiary $space');
        expect(scheme.onSecondary, isNot(scheme.secondary));
        expect(scheme.onTertiary, isNot(scheme.tertiary));
      });
    });

    test(
      'secondaires : distincts entre espaces (palme partagée driver/pro)',
      () {
        // Spécification : conducteur ET prestataire partagent la palme #3DDC97.
        final driver = SpaceTheme.of(
          AppSpace.driver,
          Brightness.light,
        ).colorScheme.secondary;
        final pro = SpaceTheme.of(
          AppSpace.provider,
          Brightness.light,
        ).colorScheme.secondary;
        expect(driver, SpaceColors.driverSecondary);
        expect(pro, SpaceColors.proSecondary);
        expect(driver, pro); // palme commune, assumée
        final secondaires = <Color>{
          SpaceTheme.of(
            AppSpace.client,
            Brightness.light,
          ).colorScheme.secondary,
          driver,
          pro,
          SpaceTheme.of(AppSpace.admin, Brightness.light).colorScheme.secondary,
        };
        expect(secondaires.length, 3);
      },
    );

    test('conducteur : navigation en lagune pâle (accent dédié)', () {
      final t = SpaceTheme.of(AppSpace.driver, Brightness.light);
      expect(
        t.navigationBarTheme.indicatorColor,
        SpaceColors.driverNav.withValues(alpha: 0.2),
      );
    });

    test('les quatre espaces ont quatre couleurs primaires distinctes', () {
      final primaires = <Color>{
        SpaceTheme.of(AppSpace.client, Brightness.light).colorScheme.primary,
        SpaceTheme.of(AppSpace.driver, Brightness.light).colorScheme.primary,
        SpaceTheme.of(AppSpace.provider, Brightness.light).colorScheme.primary,
        SpaceTheme.of(AppSpace.admin, Brightness.light).colorScheme.primary,
      };
      expect(primaires.length, 4);
    });
  });

  group('Conformité à la spécification des espaces (hex exacts)', () {
    // Ratio de contraste WCAG 2.x entre deux couleurs (1:1 → 21:1).
    double ratio(Color a, Color b) {
      double canal(double c) => c <= 0.03928
          ? c / 12.92
          : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

      double lum(Color c) =>
          0.2126 * canal(c.r) + 0.7152 * canal(c.g) + 0.0722 * canal(c.b);
      final clair = lum(a) > lum(b) ? lum(a) : lum(b);
      final sombre = lum(a) > lum(b) ? lum(b) : lum(a);
      return (clair + 0.05) / (sombre + 0.05);
    }

    void verifieCouple(ColorScheme s, String nom) {
      // onPrimary : porté par les libellés de boutons → AAA (≥ 7:1) partout.
      expect(
        ratio(s.primary, s.onPrimary),
        greaterThanOrEqualTo(7),
        reason: 'onPrimary/$nom',
      );
      // onSurface / onSurfaceVariant : textes courants → AAA.
      expect(
        ratio(s.surface, s.onSurface),
        greaterThanOrEqualTo(7),
        reason: 'onSurface/$nom',
      );
    }

    test('client : sable, nuit lagune, lagune/palme/latérite-safran', () {
      final themeJour = SpaceTheme.of(AppSpace.client, Brightness.light);
      final jour = themeJour.colorScheme;
      expect(themeJour.scaffoldBackgroundColor, const Color(0xFFFAF5EC));
      expect(jour.primary, const Color(0xFF0B4F6C)); // Lagune
      expect(
        jour.secondary,
        SpaceColors.clientSecondaryText,
      ); // Palme, variante texte AAA
      expect(
        jour.tertiary,
        SpaceColors.clientTertiaryText,
      ); // Latérite, variante texte AAA
      verifieCouple(jour, 'client-jour');

      final themeNuit = SpaceTheme.of(AppSpace.client, Brightness.dark);
      final nuit = themeNuit.colorScheme;
      expect(themeNuit.scaffoldBackgroundColor, const Color(0xFF08141F));
      expect(nuit.primary, const Color(0xFF5CC8E8)); // Lagune pâle
      expect(nuit.secondary, const Color(0xFF3DDC97)); // Palme
      expect(nuit.tertiary, const Color(0xFFFFC21A)); // Safran
      verifieCouple(nuit, 'client-nuit');
    });

    test(
      'conducteur : asphalte, safran/onPrimary sombre, palme, lagune pâle',
      () {
        final t = SpaceTheme.of(AppSpace.driver, Brightness.light);
        final s = t.colorScheme;
        expect(t.scaffoldBackgroundColor, const Color(0xFF0D0F12));
        expect(s.primary, const Color(0xFFFFC400)); // Safran conducteur
        expect(s.onPrimary, const Color(0xFF1A1400)); // texte sombre sur safran
        expect(
          s.secondary,
          const Color(0xFF3DDC97),
        ); // Palme (en ligne, revenus)
        expect(s.tertiary, const Color(0xFF5CC8E8)); // Lagune pâle (navigation)
        verifieCouple(s, 'driver');
        expect(ratio(s.secondary, s.onSecondary), greaterThanOrEqualTo(7));
        expect(ratio(s.tertiary, s.onTertiary), greaterThanOrEqualTo(7));
      },
    );

    test('prestataire : atelier, orange signal, palme, latérite', () {
      final t = SpaceTheme.of(AppSpace.provider, Brightness.light);
      final s = t.colorScheme;
      expect(t.scaffoldBackgroundColor, const Color(0xFF0E1217));
      expect(s.primary, const Color(0xFFFF8A1F)); // Orange signal
      expect(s.secondary, const Color(0xFF3DDC97)); // Palme (missions, wallet)
      expect(
        s.tertiary,
        SpaceColors.proTertiaryText,
      ); // Orange clair (texte AAA sur fond sombre)
      verifieCouple(s, 'provider');
      expect(ratio(s.secondary, s.onSecondary), greaterThanOrEqualTo(7));
      expect(ratio(s.tertiary, s.onTertiary), greaterThanOrEqualTo(7));
    });

    test('admin : tour de contrôle, sarcelle, lagune, safran', () {
      final t = SpaceTheme.of(AppSpace.admin, Brightness.light);
      final s = t.colorScheme;
      expect(t.scaffoldBackgroundColor, const Color(0xFFEDF0F4));
      expect(s.primary, const Color(0xFF0F4C5C)); // Sarcelle
      expect(s.secondary, const Color(0xFF0B4F6C)); // Lagune
      expect(s.tertiary, const Color(0xFFFFC21A)); // Safran (validations)
      verifieCouple(s, 'admin');
      expect(ratio(s.secondary, s.onSecondary), greaterThanOrEqualTo(7));
      expect(ratio(s.tertiary, s.onTertiary), greaterThanOrEqualTo(7));
    });

    test('le rouge d’urgence n’est ni primary, ni secondary, ni tertiary', () {
      final rouges = [
        AppColors.emergency,
        AppColors.emergencyStrong,
        Totem.urgence,
        Totem.urgenceProfond,
        Totem.urgenceClair,
      ];
      for (final space in AppSpace.values) {
        final s = SpaceTheme.of(space, Brightness.light).colorScheme;
        expect(rouges, isNot(contains(s.primary)), reason: 'primary $space');
        expect(
          rouges,
          isNot(contains(s.secondary)),
          reason: 'secondary $space',
        );
        expect(rouges, isNot(contains(s.tertiary)), reason: 'tertiary $space');
      }
    });

    test('variantes TEXTE AAA de la latérite et de l’orange signal', () {
      expect(AppColors.lateriteText, const Color(0xFF8C2F13));
      expect(
        ratio(AppColors.lateriteText, Colors.white),
        greaterThanOrEqualTo(7),
      );
      expect(AppColors.orangeText, const Color(0xFF8A4500));
      expect(
        ratio(AppColors.orangeText, Colors.white),
        greaterThanOrEqualTo(7),
      );
    });

    test('sources uniques : SpaceColors pointe vers Totem / AppColors', () {
      // Consolidation additive : mêmes valeurs hex, sources de marque.
      expect(SpaceColors.clientSecondary, Totem.palmeFonce);
      expect(SpaceColors.clientSecondary, const Color(0xFF1B7A54));
      expect(SpaceColors.driverAccent, AppColors.brandYellow);
      expect(SpaceColors.proAccent, Totem.signalOrange);
      expect(SpaceColors.proAccent, const Color(0xFFFF8A1F));
    });
  });
}
