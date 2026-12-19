import 'package:material_ui/material_ui.dart';

class AppLocaleCatalog {
  AppLocaleCatalog._();

  static const Map<String, Map<String, String>> translations = {
    'search': {'fr': 'Rechercher', 'en': 'Search'},
    'searchProviders': {'fr': 'Rechercher', 'en': 'Search'},
    'retry': {'fr': 'Réessayer', 'en': 'Retry'},
    'offline': {'fr': 'Hors ligne', 'en': 'Offline'},
    'loading': {'fr': 'Chargement...', 'en': 'Loading...'},
    'emptyProviders': {
      'fr': 'Aucun prestataire trouvé',
      'en': 'No provider found',
    },
    'providersError': {
      'fr': 'Impossible de charger les prestataires.',
      'en': 'Providers could not be loaded.',
    },
    'networkLost': {
      'fr': 'Connexion perdue. Vérifiez votre réseau puis réessayez.',
      'en': 'Connection lost. Check your network and try again.',
    },
    'requestTimeout': {
      'fr': 'La demande prend trop de temps. Réessayez.',
      'en': 'The request timed out. Please try again.',
    },
    'continueExplore': {
      'fr': 'Continuer à explorer',
      'en': 'Continue exploring',
    },
    'signIn': {'fr': 'Se connecter', 'en': 'Sign in'},
    'createAccount': {'fr': 'Créer mon compte', 'en': 'Create my account'},
    'cancel': {'fr': 'Annuler', 'en': 'Cancel'},
    'payment': {'fr': 'Paiement', 'en': 'Payment'},
    'profile': {'fr': 'Mon compte', 'en': 'My account'},
    'rides': {'fr': 'Mes courses', 'en': 'My rides'},
    'requests': {'fr': 'Mes demandes', 'en': 'My requests'},
  };

  static bool hasKey(String key) => translations.containsKey(key);

  static bool isComplete(String key) {
    final values = translations[key];
    return values != null &&
        values.containsKey('fr') &&
        values.containsKey('en');
  }

  static String text(Locale locale, String key) {
    final values = translations[key];
    if (values == null) return key;
    final language = locale.languageCode.toLowerCase();
    return values[language == 'en' ? 'en' : 'fr'] ?? values['fr']!;
  }
}

class AppLocalizationsScope extends InheritedWidget {
  const AppLocalizationsScope({
    super.key,
    required this.locale,
    required super.child,
  });

  final Locale locale;

  static AppLocalizationsScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLocalizationsScope>() ??
      const AppLocalizationsScope(
        locale: Locale('fr'),
        child: SizedBox.shrink(),
      );

  String tr(String key) => AppLocaleCatalog.text(locale, key);

  @override
  bool updateShouldNotify(AppLocalizationsScope oldWidget) =>
      oldWidget.locale != locale;
}

extension AppTranslationExtension on BuildContext {
  String tr(String key) => AppLocalizationsScope.of(this).tr(key);

  Locale get appLocale => AppLocalizationsScope.of(this).locale;
}

Locale appLocaleResolution(Locale? locale, Iterable<Locale> supportedLocales) {
  if (locale == null) return const Locale('fr');
  if (locale.languageCode == 'en') return const Locale('en');
  return const Locale('fr');
}
