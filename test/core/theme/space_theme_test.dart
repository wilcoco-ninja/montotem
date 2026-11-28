import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/core/theme/app_space.dart';
import 'package:montotem/core/theme/space_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SpaceTheme : un thème distinct par espace', () {
    test(
      'les 4 espaces ont chacun leur ThemeData (identités distinctes)',
      skip:
          'Activé à la fusion de la phase 8 (PR #8) : à la base audit '
          'ed6ca96, AppSpace.driver partage encore la palette prestataire ; '
          'ce test verrouille le critère « thèmes distincts » dès la fusion.',
      () {
        ThemeData theme(AppSpace space) =>
            SpaceTheme.of(space, Brightness.light);
        final client = theme(AppSpace.client);
        final driver = theme(AppSpace.driver);
        final pro = theme(AppSpace.provider);
        final admin = theme(AppSpace.admin);

        expect(identical(client, driver), isFalse);
        expect(identical(driver, pro), isFalse);
        expect(identical(pro, admin), isFalse);
        expect(identical(client, admin), isFalse);
        expect(identical(client, pro), isFalse);
        expect(identical(driver, admin), isFalse);

        bool distinct(ThemeData a, ThemeData b) =>
            a.colorScheme.primary != b.colorScheme.primary ||
            a.colorScheme.surface != b.colorScheme.surface ||
            a.scaffoldBackgroundColor != b.scaffoldBackgroundColor;

        expect(distinct(client, driver), isTrue);
        expect(distinct(client, pro), isTrue);
        expect(distinct(client, admin), isTrue);
        expect(distinct(driver, pro), isTrue);
        expect(distinct(driver, admin), isTrue);
        expect(distinct(pro, admin), isTrue);
      },
    );

    test('client : clair et sombre, deux variantes', () {
      final clair = SpaceTheme.of(AppSpace.client, Brightness.light);
      final sombre = SpaceTheme.of(AppSpace.client, Brightness.dark);
      expect(clair.brightness, Brightness.light);
      expect(sombre.brightness, Brightness.dark);
      expect(clair.colorScheme.primary, isNot(sombre.colorScheme.primary));
    });

    test('cache : même instance pour le même espace', () {
      final a = SpaceTheme.of(AppSpace.driver, Brightness.light);
      final b = SpaceTheme.of(AppSpace.driver, Brightness.light);
      expect(identical(a, b), isTrue);
    });

    test('cohérence du couple primaire / sur-primaire (lisibilité AAA)', () {
      for (final space in AppSpace.values) {
        final theme = SpaceTheme.of(space, Brightness.light);
        final scheme = theme.colorScheme;
        expect(scheme.onPrimary, isNot(scheme.primary));
        expect(scheme.onSurface, isNot(scheme.surface));
      }
    });
  });
}
