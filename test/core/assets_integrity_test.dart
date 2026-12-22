import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/totem_assets.dart';
import 'package:montotem/core/widgets/totem_asset_image.dart';

String _relativePath(File file) =>
    file.path.replaceAll('\\', '/').replaceFirst('./', '');

List<File> _filesRecursively(Directory directory) => directory
    .listSync(recursive: true)
    .whereType<File>()
    .where((file) => !file.uri.pathSegments.last.startsWith('.'))
    .toList();

void main() {
  group('Totem assets registry', () {
    test('every registered path exists and is declared in pubspec', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('    - assets/images/'));
      expect(pubspec, contains('    - assets/images/metiers/'));
      expect(pubspec, contains('    - assets/images/transport/'));

      for (final path in TotemAssets.allImagePaths) {
        expect(File(path).existsSync(), isTrue, reason: path);
      }
    });

    test('all image files are registered and are PNGs with valid names', () {
      final imageFiles = _filesRecursively(Directory('assets/images'))
          .map(_relativePath)
          .toSet();
      expect(imageFiles, containsAll(TotemAssets.allImagePaths));
      expect(imageFiles, unorderedEquals(TotemAssets.allImagePaths));

      for (final path in imageFiles) {
        expect(path.toLowerCase(), endsWith('.png'), reason: path);
        expect(
          path.split('/').last,
          matches(RegExp(r'^[a-z0-9_]+\.png$')),
          reason: path,
        );
      }
    });

    test('all icon PNGs are transparent 512px images under 150 KiB', () {
      for (final path in TotemAssets.iconImagePaths) {
        final file = File(path);
        expect(file.lengthSync(), lessThan(150 * 1024), reason: path);
        final decoded = image.decodeImage(file.readAsBytesSync());
        expect(decoded, isNotNull, reason: path);
        expect(decoded!.width, 512, reason: path);
        expect(decoded.height, 512, reason: path);
        expect(decoded.getPixel(0, 0).a, lessThan(255), reason: path);
      }
    });

    test('asset directory contains no vector, document, or video files', () {
      final forbidden = _filesRecursively(Directory('assets'))
          .where(
            (file) => const {
              '.svg',
              '.pdf',
              '.xml',
              '.mov',
            }.contains('.${file.path.split('.').last.toLowerCase()}'),
          )
          .map(_relativePath)
          .toList();
      expect(forbidden, isEmpty);
    });

    test('design SVGs do not contain executable or external content', () {
      final svgFiles = _filesRecursively(Directory('design/metiers'))
          .where((file) => file.path.toLowerCase().endsWith('.svg'));
      expect(svgFiles.length, 13);
      final unsafe = RegExp(
        r'<\s*script\b|\b(?:xlink:)?href\s*=|\bon[a-z]+\s*=|<\s*image\b',
        caseSensitive: false,
      );
      for (final file in svgFiles) {
        expect(
          unsafe.hasMatch(file.readAsStringSync()),
          isFalse,
          reason: _relativePath(file),
        );
      }
    });

    test(
      'code lookups use stable identifiers and return null for unknowns',
      () {
        for (final entry in TotemAssets.metiersByCode.entries) {
          expect(TotemAssets.metierPathForCode(entry.key), entry.value.path);
        }
        for (final entry in TotemAssets.transportsByCode.entries) {
          expect(TotemAssets.transportPathForCode(entry.key), entry.value.path);
          expect(TotemAssets.metierPathForCode(entry.key), isNull);
        }
        expect(TotemAssets.metierPathForCode('unknown'), isNull);
        expect(TotemAssets.transportPathForCode('UNKNOWN'), isNull);
        for (final entry in TotemAssets.transportCodesByLabel.entries) {
          expect(
            TotemAssets.transportPathForLabel(entry.key),
            TotemAssets.transportPathForCode(entry.value),
          );
          expect(TotemAssets.metierPathForLabel(entry.key), isNull);
        }
      },
    );
  });

  group('TotemAssetImage', () {
    testWidgets('loads an asset and exposes the semantic image label', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TotemAssetImage(
              assetPath: TotemAssets.metiersByCode['mecanicien']!.path,
              width: 64,
              height: 64,
              semanticLabel: 'Mécanicien',
              fallbackIcon: Icons.build_outlined,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Image), findsOneWidget);
      expect(find.bySemanticsLabel('Mécanicien'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('uses the supplied Material icon if an asset is missing', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: TotemAssetImage(
              assetPath: 'assets/images/not_present.png',
              width: 48,
              height: 48,
              semanticLabel: 'Image de métier',
              fallbackIcon: Icons.build_outlined,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.build_outlined), findsOneWidget);
      expect(find.bySemanticsLabel('Image de métier'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
