import 'package:material_ui/material_ui.dart';

class AppLocaleCatalog {
  AppLocaleCatalog._();

  static const Map<String, Map<String, String>> translations = {
    'clientOrbitalSceneSemantics': {
      'fr': 'Scène orbitale centrée sur votre position',
      'en': 'Orbital scene centered on your location',
    },
    'clientOrbitalSceneLoading': {
      'fr': 'Préparation de la scène orbitale',
      'en': 'Preparing the orbital scene',
    },
    'clientOrbitalSceneUnavailable': {
      'fr': 'Scène orbitale sans position GPS',
      'en': 'Orbital scene without a GPS location',
    },
    'clientOrbitalSceneLabel': {
      'fr': 'Scène orbitale MonTotem',
      'en': 'MonTotem orbital scene',
    },
    'clientTravelOrbitSemantics': {
      'fr': 'Deux arcs safran illustrent le déplacement autour du totem.',
      'en': 'Two saffron arcs illustrate travel around the totem.',
    },
    'clientRepairOrbitSemantics': {
      'fr': 'Trois ondes illustrent l’assistance autour du totem.',
      'en': 'Three waves illustrate assistance around the totem.',
    },
    'planetLocationLoading': {
      'fr': 'Recherche de votre position…',
      'en': 'Getting your location…',
    },
    'planetLocationError': {
      'fr': 'La localisation a échoué. Réessayez.',
      'en': 'Location failed. Try again.',
    },
    'planetLocationTimeout': {
      'fr': 'Le GPS n’a pas répondu en 15 secondes. Réessayez.',
      'en': 'GPS did not respond within 15 seconds. Try again.',
    },
    'planetLocationUnavailable': {
      'fr': 'GPS indisponible. Vérifiez le service et l’autorisation de localisation.',
      'en': 'GPS unavailable. Check location services and permission.',
    },
    'planetLocationSuccess': {
      'fr': 'Position GPS actuelle détectée',
      'en': 'Current GPS location detected',
    },
    'planetLocationFallback': {
      'fr': 'Aucune position GPS n’a été détectée.',
      'en': 'No GPS location has been detected.',
    },
    'planetLocationUpdatesPaused': {
      'fr': 'Position GPS indisponible, dernière position conservée',
      'en': 'GPS unavailable; keeping the last position',
    },
    'planetLocationGps': {
      'fr': 'Position GPS actuelle détectée',
      'en': 'Current GPS location detected',
    },
    'planetLocationCoordinates': {
      'fr': 'Position GPS : {latitude}°, {longitude}°',
      'en': 'GPS location: {latitude}°, {longitude}°',
    },
    'planetRetryLocation': {
      'fr': 'Réessayer la localisation',
      'en': 'Retry location',
    },
    'clientRetryLocationSemantics': {
      'fr': 'Réessayer de détecter la position GPS',
      'en': 'Retry GPS location detection',
    },
    'clientLocationStatusSemantics': {
      'fr': 'État de la localisation GPS',
      'en': 'GPS location status',
    },
    'clientStartAssistantSemantics': {
      'fr': 'Ouvrir l’assistant MonTotem',
      'en': 'Open the MonTotem assistant',
    },
    'clientLocateMeSemantics': {
      'fr': 'Centrer la carte sur ma position GPS',
      'en': 'Center the map on my GPS location',
    },
    'mapChooseDeparture': {
      'fr': 'Choisir le départ sur la carte',
      'en': 'Choose the departure point on the map',
    },
    'mapChosenPosition': {'fr': 'Position choisie', 'en': 'Chosen location'},
    'mapChooseDestination': {
      'fr': 'Choisir la destination sur la carte',
      'en': 'Choose the destination on the map',
    },
    'clientGuestMode': {
      'fr': 'Mode visiteur : explorer sans compte',
      'en': 'Guest mode: explore without an account',
    },
    'clientIntentTravel': {'fr': 'Me déplacer', 'en': 'Get around'},
    'clientTravelZemidjan': {
      'fr': 'Zémidjan',
      'en': 'Zemidjan motorcycle taxi',
    },
    'clientTravelCloboto': {
      'fr': 'Cloboto / Kloboto',
      'en': 'Cloboto / Kloboto',
    },
    'clientTravelOther': {'fr': 'Autres transports', 'en': 'Other transport'},
    'clientIntentRepair': {'fr': 'Dépanner', 'en': 'Get roadside help'},
    'clientRepairBreakdown': {'fr': 'Panne', 'en': 'Breakdown'},
    'clientRepairBattery': {'fr': 'Batterie', 'en': 'Battery'},
    'clientRepairTire': {'fr': 'Pneumatique', 'en': 'Tire'},
    'clientRepairAccident': {'fr': 'Accident', 'en': 'Accident'},
    'clientRepairTowing': {'fr': 'Remorquage', 'en': 'Towing'},
    'clientRepairGarage': {'fr': 'Garage', 'en': 'Garage'},
    'planetWeatherLoading': {
      'fr': 'Synchronisation de la météo locale…',
      'en': 'Syncing local weather…',
    },
    'planetWeatherUnavailable': {
      'fr': 'Météo locale indisponible',
      'en': 'Local weather unavailable',
    },
    'planetWeatherCached': {
      'fr':
          'Météo en cache affichée ; actualisation momentanément indisponible',
      'en': 'Showing cached weather; refresh is temporarily unavailable',
    },
    'planetWeatherWaiting': {
      'fr': 'En attente de la météo locale',
      'en': 'Waiting for local weather',
    },
    'planetWeatherSynced': {
      'fr': 'Météo locale synchronisée',
      'en': 'Local weather synced',
    },
    'planetRetryWeather': {'fr': 'Réessayer la météo', 'en': 'Retry weather'},
    'clientOrbitalTitle': {
      'fr': 'MonTotem, autour de vous',
      'en': 'MonTotem, all around you',
    },
    'clientOrbitalSubtitle': {
      'fr': 'Course ou dépannage : démarrez ici.',
      'en': 'Trips or roadside help, start here.',
    },
    'clientStartAssistant': {'fr': 'Démarrer MonTotem', 'en': 'Start MonTotem'},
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
    'outboxNeedsVerification': {
      'fr': 'Résultat incertain : vérifie l’état de cette action avant toute nouvelle tentative.',
      'en': 'The result is uncertain. Check this action’s status before retrying.',
    },
    'outboxPendingAction': {'fr': 'action en attente', 'en': 'action pending'},
    'outboxPendingActions': {
      'fr': 'actions en attente',
      'en': 'actions pending',
    },
    'outboxPendingAttention': {
      'fr': 'Certaines actions nécessitent votre attention.',
      'en': 'Some actions need your attention.',
    },
    'outboxPendingAutoSend': {
      'fr': 'Enregistrées sur votre téléphone. Elles partiront automatiquement dès le retour du réseau ; continuez à utiliser l’app.',
      'en': 'Saved on your phone. They will be sent automatically when the network returns; keep using the app.',
    },
    'outboxSessionRequired': {
      'fr': 'Session requise : reconnecte-toi puis relance manuellement les actions conservées.',
      'en': 'Session required: sign in again, then manually retry the preserved actions.',
    },
    'outboxSignatureUnavailable': {
      'fr': 'Fonction serveur indisponible : vérifie la version du service avant de relancer.',
      'en': 'Server function unavailable: verify the service version before retrying.',
    },
    'outboxPersistenceFailed': {
      'fr': 'Action non envoyée : son état n’a pas pu être enregistré sur ce téléphone.',
      'en': 'Action not sent: its state could not be saved on this device.',
    },
    'outboxManualRetry': {
      'fr': 'Une action est conservée après plusieurs échecs. Vérifie son état avant de réessayer.',
      'en': 'An action is preserved after repeated failures. Check its status before retrying.',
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
    'activeRideRequested': {
      'fr': 'Recherche d’un chauffeur…',
      'en': 'Looking for a driver…',
    },
    'activeRideAccepted': {
      'fr': 'Chauffeur confirmé · En route vers vous',
      'en': 'Driver confirmed · On the way to you',
    },
    'activeRideArrived': {
      'fr': 'Chauffeur sur place',
      'en': 'Driver has arrived',
    },
    'activeRideInProgress': {'fr': 'Course en cours', 'en': 'Ride in progress'},
    'activeRideVerifying': {
      'fr': 'Paiement en cours de vérification…',
      'en': 'Payment verification in progress…',
    },
    'activeRideProvider': {'fr': 'Chauffeur MonTotem', 'en': 'MonTotem driver'},
    'activeRideFare': {'fr': 'Total estimé :', 'en': 'Estimated total:'},
    'activeRideFollow': {'fr': 'Suivre la course', 'en': 'Track ride'},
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
    'mapEmergencyAccess': {'fr': 'Urgence', 'en': 'Emergency'},
    'addPhotoSemantics': {'fr': 'Ajouter : {label}', 'en': 'Add: {label}'},
    'editPhotoSemantics': {'fr': 'Modifier : {label}', 'en': 'Edit: {label}'},
    'removePhoto': {'fr': 'Supprimer la photo', 'en': 'Remove photo'},
    'sosCallFailedManual': {
      'fr': 'Impossible de lancer l\'appel. Composez le {number} à la main.',
      'en': 'Unable to start the call. Dial {number} manually.',
    },
    'sosCallLaunched': {
      'fr':
          'Appel du {number} lancé. Si la communication est coupée, rappelez.',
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
    'sosSearchLoginRequired': {
      'fr': 'Connectez-vous pour lancer une recherche SOS sécurisée et afficher les prestataires correspondant au diagnostic.',
      'en': 'Sign in to run a secure SOS search and view providers matching the diagnosis.',
    },
    'sosSearchAccessDenied': {
      'fr': 'Le compte connecté n’est pas autorisé à consulter cette recherche SOS. Contactez l’assistance MonTotem.',
      'en': 'The signed-in account is not allowed to access this SOS search. Contact MonTotem support.',
    },
    'sosSearchSignIn': {'fr': 'Se connecter', 'en': 'Sign in'},
    'sosSearchTimeout': {
      'fr': 'Le service de recherche SOS ne répond pas assez vite. Vérifiez votre connexion puis réessayez.',
      'en': 'The SOS search service is taking too long. Check your connection and try again.',
    },
    'sosSearchNetworkError': {
      'fr': 'La recherche SOS n’a pas pu joindre le service. Vérifiez votre réseau puis réessayez.',
      'en': 'The SOS search could not reach the service. Check your connection and try again.',
    },
    'sosSearchRpcUnavailable': {
      'fr': 'Le service de recherche SOS est indisponible ou nécessite une mise à jour côté serveur.',
      'en': 'The SOS search service is unavailable or requires a server-side update.',
    },
    'sosSearchFailed': {
      'fr': 'La recherche SOS a échoué. Les détails techniques ont été journalisés ; réessayez.',
      'en': 'The SOS search failed. Technical details were logged; try again.',
    },
    'sosSearchMapUnavailable': {
      'fr': 'Les positions des prestataires ne sont pas disponibles. La liste peut rester affichée si le service SOS répond.',
      'en': 'Provider locations are unavailable. The list may still be shown if the SOS service responds.',
    },
    'sosSearchCachedNoLiveMatch': {
      'fr': 'Aucun résultat actuel pour ce diagnostic. Les correspondances et devis du cache local peuvent être périmés ; la disponibilité et les tarifs ont pu changer. Relancez une recherche avant toute commande.',
      'en': 'No current match for this diagnosis. Cached matches and quotes may be stale; availability and prices may have changed. Run a fresh search before placing an order.',
    },
    'sosSearchUsingCache': {
      'fr': 'Connexion indisponible ou résultat vide : positions précédemment chargées utilisées sur cet appareil. Leur disponibilité peut avoir changé.',
      'en': 'Connection unavailable or no live results: previously loaded locations on this device are shown. Their availability may have changed.',
    },
    'sosSearchNearbyTitle': {
      'fr': 'Professionnels à proximité',
      'en': 'Nearby professionals',
    },
    'sosSearchNearbyWarning': {
      'fr': 'Ces professionnels sont proches, mais leur compatibilité avec cette panne n’est pas confirmée. Vérifiez le métier et le service avant de choisir.',
      'en': 'These professionals are nearby, but their compatibility with this breakdown is not confirmed. Check their trade and service before choosing.',
    },
    'sosSearchRadiusExpanded': {
      'fr': 'Aucun correspondant dans le rayon initial. La recherche a été élargie jusqu’à 25 km.',
      'en': 'No match in the initial radius. The search was expanded up to 25 km.',
    },
    'sosSearchMatchedCount': {
      'fr': '{count} prestataire(s) correspondant(s) au diagnostic',
      'en': '{count} provider(s) matching the diagnosis',
    },
    'sosSearchMapTitle': {
      'fr': 'Prestataires sur la carte (positions approximatives)',
      'en': 'Providers on the map (approximate locations)',
    },
    'sosSearchMapPartial': {
      'fr': 'La position de {count} prestataire(s) correspondant(s) n’est pas disponible sur la carte.',
      'en': 'The location of {count} matching provider(s) is unavailable on the map.',
    },
    'sosSearchMapUnverified': {
      'fr': 'Ces marqueurs indiquent des professionnels proches, pas des correspondances confirmées avec le diagnostic.',
      'en': 'These markers show nearby professionals, not confirmed matches for the diagnosis.',
    },
    'sosYourPosition': {'fr': 'Votre position', 'en': 'Your location'},
    'sosProviderDistance': {
      'fr': '{distance} km environ',
      'en': 'About {distance} km',
    },
    'sosProviderOnline': {'fr': 'En ligne', 'en': 'Online'},
    'sosProviderOffline': {'fr': 'Hors ligne', 'en': 'Offline'},
    'sosProviderAvailableAtSearch': {
      'fr': 'Disponible au moment de la recherche',
      'en': 'Available at search time',
    },
    'sosSearchExpandedEmpty': {
      'fr': 'Aucun prestataire correspondant au diagnostic n’a été trouvé jusqu’à 25 km. Vous pouvez réessayer plus tard.',
      'en': 'No provider matching the diagnosis was found within 25 km. You can try again later.',
    },
    'sosSearchNoResults': {
      'fr': 'Aucun prestataire correspondant au diagnostic n’a été trouvé pour le moment.',
      'en': 'No provider matching the diagnosis was found at this time.',
    },
    'sosSearchUnavailableEmpty': {
      'fr': 'La recherche SOS n’a pas abouti et aucun résultat SOS déjà chargé n’est disponible dans le cache de cette session.',
      'en': 'The SOS search did not complete and no previously loaded SOS result is available in this session cache.',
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
