import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/app_theme.dart';
import 'package:montotem/core/theme/app_space.dart';
import 'package:montotem/core/theme/space_theme.dart';

void _expectAaa(Color foreground, Color background, String label) {
  expect(
    AppColors.contrast(foreground, background),
    greaterThanOrEqualTo(7),
    reason: label,
  );
}

Color _composite(Color foreground, Color background) =>
    Color.lerp(background, foreground, foreground.a)!;

Size _minimumSize(ButtonStyle? style) {
  final size = style?.minimumSize?.resolve({});
  expect(size, isNotNull);
  return size!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  group('SpaceTheme : un thème distinct par espace', () {
    test('les 4 espaces ont chacun leur ThemeData (identités distinctes)', () {
      ThemeData theme(AppSpace space) => SpaceTheme.of(space, Brightness.light);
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
    });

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

    test('toutes les encres de texte et conteneurs respectent WCAG AAA', () {
      final themes = [
        for (final space in AppSpace.values)
          SpaceTheme.of(space, Brightness.light),
        SpaceTheme.of(AppSpace.client, Brightness.dark),
      ];

      for (final theme in themes) {
        final scheme = theme.colorScheme;
        _expectAaa(scheme.onPrimary, scheme.primary, 'onPrimary');
        _expectAaa(scheme.onSecondary, scheme.secondary, 'onSecondary');
        _expectAaa(scheme.onTertiary, scheme.tertiary, 'onTertiary');
        _expectAaa(scheme.onSurface, scheme.surface, 'onSurface');
        _expectAaa(scheme.onSurfaceVariant, scheme.surface, 'onSurfaceVariant');
        _expectAaa(
          scheme.onSurface,
          scheme.surfaceContainerHighest,
          'onSurface / surfaceContainerHighest',
        );
        _expectAaa(
          scheme.onSurfaceVariant,
          scheme.surfaceContainerHighest,
          'onSurfaceVariant / surfaceContainerHighest',
        );
        _expectAaa(
          scheme.onSecondaryContainer,
          _composite(scheme.secondaryContainer, scheme.surface),
          'onSecondaryContainer',
        );
        _expectAaa(
          scheme.onTertiaryContainer,
          _composite(scheme.tertiaryContainer, scheme.surface),
          'onTertiaryContainer',
        );
      }
    });

    test('client clair utilise des accents texte AAA', () {
      final scheme = SpaceTheme.of(
        AppSpace.client,
        Brightness.light,
      ).colorScheme;

      expect(scheme.secondary, SpaceColors.clientSecondaryText);
      expect(scheme.tertiary, SpaceColors.clientTertiaryText);
      _expectAaa(
        AppColors.textTertiaryLight,
        AppColors.bgLight,
        'textTertiaryLight / bgLight',
      );
    });

    test('cartes : rayons harmonisés par espace', () {
      const expectedRadii = {
        AppSpace.client: 18.0,
        AppSpace.driver: 10.0,
        AppSpace.provider: 10.0,
        AppSpace.admin: 6.0,
      };

      for (final entry in expectedRadii.entries) {
        final theme = SpaceTheme.of(entry.key, Brightness.light);
        final shape = theme.cardTheme.shape;

        expect(shape, isA<RoundedRectangleBorder>(), reason: '${entry.key}');
        expect(
          (shape! as RoundedRectangleBorder).borderRadius,
          BorderRadius.circular(entry.value),
          reason: '${entry.key}',
        );
      }
    });

    test('tous les boutons et TextButton mesurent de 52 à 58 dp', () {
      expect(AppTheme.minTap, 52);

      for (final space in AppSpace.values) {
        final theme = SpaceTheme.of(space, Brightness.light);
        final styles = <ButtonStyle?>[
          theme.elevatedButtonTheme.style,
          theme.filledButtonTheme.style,
          theme.outlinedButtonTheme.style,
          theme.textButtonTheme.style,
          theme.iconButtonTheme.style,
          theme.segmentedButtonTheme.style,
        ];

        for (final style in styles) {
          final height = _minimumSize(style).height;
          expect(
            height,
            inInclusiveRange(52, 58),
            reason: '$space button height',
          );
        }
      }
    });
  });
}
