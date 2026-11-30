import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/core/theme/app_space.dart';
import 'package:montotem/core/theme/space_theme.dart';
import 'package:montotem/core/theme/totem_palette.dart';

void main() {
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
          SpaceColors.clientSecondary,
          SpaceColors.clientTertiary,
        ),
        AppSpace.driver: (SpaceColors.driverSecondary, SpaceColors.driverNav),
        AppSpace.provider: (SpaceColors.proSecondary, SpaceColors.proTertiary),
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
}
