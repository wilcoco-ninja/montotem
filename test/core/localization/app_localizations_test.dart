import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/core/localization/app_localizations.dart';

void main() {
  test('Toutes les clés de traduction existent en français et anglais', () {
    for (final entry in AppLocaleCatalog.translations.entries) {
      expect(
        AppLocaleCatalog.isComplete(entry.key),
        isTrue,
        reason: 'Clé incomplète: ${entry.key}',
      );
    }
  });

  test('La résolution de langue conserve FR par défaut et accepte EN', () {
    expect(
      appLocaleResolution(const Locale('fr'), const [
        Locale('fr'),
        Locale('en'),
      ]).languageCode,
      'fr',
    );
    expect(
      appLocaleResolution(const Locale('en'), const [
        Locale('fr'),
        Locale('en'),
      ]).languageCode,
      'en',
    );
  });
}
