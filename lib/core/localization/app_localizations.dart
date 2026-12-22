import 'package:material_ui/material_ui.dart';

class AppLocaleCatalog {
  AppLocaleCatalog._();

  static const Map<String, Map<String, String>> translations = {
    'search': {'fr': 'Rechercher', 'en': 'Search'},
    'searchProviders': {'fr': 'Rechercher', 'en': 'Search'},
    'retry': {'fr': 'Réessayer', 'en': 'Retry'},
    'errorGenericTitle': {
      'fr': 'Une erreur est survenue',
      'en': 'Something went wrong',
    },
    'loadError': {
      'fr': 'Impossible de charger ces informations. Vérifiez votre connexion puis réessayez.',
      'en': 'These details could not be loaded. Check your connection and try again.',
    },
    'emptyCatalog': {
      'fr': 'Aucun catalogue de prestations n’est configuré.',
      'en': 'No service catalog has been configured.',
    },
    'adminDefaultsNotLoaded': {
      'fr': 'Les valeurs par défaut ne sont pas chargées. Réessayez avant de modifier ces paramètres.',
      'en': 'Default values have not loaded. Retry before changing these settings.',
    },
    'readTimeout': {
      'fr': 'Connexion trop lente, réessaie.',
      'en': 'The connection is too slow. Try again.',
    },
    'writeTimeoutUncertain': {
      'fr': 'Résultat incertain : vérifie si l’opération a abouti avant de réessayer.',
      'en': 'The result is uncertain. Check whether the operation completed before retrying.',
    },
    'networkError': {
      'fr': 'Connexion impossible. Vérifie ton réseau puis réessaie.',
      'en': 'Unable to connect. Check your network and try again.',
    },
    'sessionExpired': {
      'fr': 'Ta session a expiré. Reconnecte-toi puis réessaie.',
      'en': 'Your session expired. Sign in again and retry.',
    },
    'accessDenied': {
      'fr': 'Accès refusé : ton compte n’est pas autorisé à effectuer cette action.',
      'en':
          'Access denied: your account is not allowed to perform this action.',
    },
    'unexpectedError': {
      'fr': 'Une erreur inattendue est survenue. Réessaie.',
      'en': 'An unexpected error occurred. Try again.',
    },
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
    'addPhotoSemantics': {
      'fr': 'Ajouter : {label}',
      'en': 'Add: {label}',
    },
    'editPhotoSemantics': {
      'fr': 'Modifier : {label}',
      'en': 'Edit: {label}',
    },
    'removePhoto': {'fr': 'Supprimer la photo', 'en': 'Remove photo'},
    'sosCallFailedManual': {
      'fr': 'Impossible de lancer l\'appel. Composez le {number} à la main.',
      'en': 'Unable to start the call. Dial {number} manually.',
    },
    'sosCallLaunched': {
      'fr': 'Appel du {number} lancé. Si la communication est coupée, rappelez.',
      'en': 'Call to {number} started. Call again if the connection drops.',
    },
    'sosNavigationFailed': {
      'fr': 'Impossible d\'ouvrir l\'écran SOS. Réessayez.',
      'en': 'Unable to open the SOS screen. Try again.',
    },
    'sosElectricNoTechnician': {
      'fr': 'Aucun technicien véhicules électriques n\'est disponible près de vous pour le moment.',
      'en':
          'No electric-vehicle technician is available near you at the moment.',
    },
    'sosElectricContactsWarning': {
      'fr': 'Ces professionnels ne sont pas vérifiés pour les véhicules électriques. Avant toute intervention, demandez-leur s\'ils sont habilités.',
      'en': 'These professionals are not verified for electric vehicles. Before any work, ask whether they are qualified.',
    },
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
