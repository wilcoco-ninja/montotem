import 'dart:developer' as developer;

import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart' show Geolocator, Position;
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/map/tuiles_osm.dart';
import 'package:montotem/core/router/route_continuation.dart';
import 'package:montotem/core/state/machine_etats.dart';
import 'package:montotem/core/theme/app_theme.dart';
import 'package:montotem/core/theme/totem_assets.dart';
import 'package:montotem/core/widgets/app_button.dart';
import 'package:montotem/core/widgets/transport_asset_image.dart';
import 'package:montotem/features/auth/data/location_service.dart';
import 'package:montotem/features/sos/data/pending_sos_request.dart';
import 'package:montotem/features/sos/data/providers_nearest_service.dart';
import 'package:montotem/features/sos/data/sos_service.dart';
import 'package:montotem/features/sos/domain/sos_constants.dart';
import 'package:montotem/features/sos/presentation/sos_badge.dart';
import 'package:montotem/features/sos/presentation/sos_electric_vehicle_messages.dart';

/// Écran « SOS Je Suis En Panne » — parcours strict en 5 étapes :
///   1. Position exacte sur la route + niveau de sécurité de la chaussée ;
///   2. Véhicule au moment de la panne (14 codes officiels) ;
///   3. Précisions : thermique ou électrique, scooter (courroie) ou moto
///      à vitesses (chaîne) — toujours demandées à l'utilisateur ;
///   4. Type de panne — filtrage dynamique strict + description libre ;
///   5. Prestataires compatibles + devis transparent + commande garantie.
/// Chaque panne décrite est enregistrée en base (journal) pour affiner
/// le diagnostic rapide et savoir quelles pièces acheter avant de venir.
class AssistantPanneScreen extends StatefulWidget {
  const AssistantPanneScreen({
    super.key,
    this.service,
    this.locationService,
    this.nearestService,
    this.mapTileLayer,
  });

  /// Injection pour les tests (R4) — production : [SosService.instance].
  final SosService? service;
  final LocationService? locationService;
  final ProvidersNearestService? nearestService;
  final Widget? mapTileLayer;

  @override
  State<AssistantPanneScreen> createState() => _AssistantPanneScreenState();
}

enum _Etape { position, vehicule, details, panne, resultat }

class _AssistantPanneScreenState extends State<AssistantPanneScreen> {
  late final LocationService _location =
      widget.locationService ?? LocationService();
  late final SosService _sos = widget.service ?? SosService.instance;
  late final ProvidersNearestService _proximite =
      widget.nearestService ?? ProvidersNearestService();

  _Etape _etape = _Etape.position;

  // Étape 1 — position (Cotonou par défaut si le GPS échoue) + sécurité.
  double _lat = 6.3703;
  double _lng = 2.3912;
  String _repere = 'Position GPS en cours...';
  bool _gpsFiable = false;
  SosNiveauSecurite _niveau = SosNiveauSecurite.attention;
  bool _localisationEnCours = true;

  /// Précision du dernier fix GPS (mètres). Au-delà du seuil, la position
  /// est avertie comme imprécise et le repère local devient essentiel.
  double _precisionM = 0;

  /// Repère local saisissable (pré-rempli avec les coordonnées GPS).
  final TextEditingController _repereCtrl = TextEditingController();

  // Étape 2 — véhicule + précisions (motorisation, transmission).
  SosVehicule? _vehicule;

  /// Réponses aux questions obligatoires de l'étape Détails.
  bool? _electrique;

  /// null = non répondu ; true = scooter (courroie) ; false = moto à
  /// vitesses (chaîne). Ne concerne que les deux-roues thermiques.
  bool? _transmissionCourroie;

  /// Description libre de la panne, transmise au dépanneur et journalisée.
  final TextEditingController _description = TextEditingController();

  /// Familles qui existent en version thermique ET électrique.
  static const Map<String, String> _varianteElec = {
    'ZEM_MOTO': 'E_MOTO',
    'SCOOTER_THERM': 'E_SCOOTER',
    'CAR_THERM': 'E_CAR',
  };
  static const Map<String, String> _varianteTherm = {
    'E_MOTO': 'ZEM_MOTO',
    'E_SCOOTER': 'SCOOTER_THERM',
    'E_CAR': 'CAR_THERM',
  };

  bool get _besoinDetails {
    final c = _vehicule?.code;
    if (c == null) return false;
    return _varianteElec.containsKey(c) || _varianteTherm.containsKey(c);
  }

  // Étape 3 — panne.
  List<SosPanne> _pannes = const [];
  bool _pannesEnCours = false;
  String? _pannesErreur;
  SosPanne? _panne;

  // Étape 4 — prestataires + devis.
  List<SosPrestataire> _resultats = const [];
  bool _rechercheEnCours = false;
  String? _resultatsErreur;
  String? _erreurPositions;
  String? _resultatsInfo;
  List<SosNearbyProvider> _contactsSecteur = const [];
  List<SosNearbyProvider> _positionsResultats = const [];
  String? _prestataireSelectionne;
  bool _resultatsDepuisCache = false;
  bool _authentificationRequise = false;
  int _rayonRechercheKm = 15;
  _SosSearchSnapshot? _cacheRecherche;
  String? _commandeEnCours;
  bool _commandeEnvoyee = false;

  // R4 — badges de compatibilité (flag serveur DÉSACTIVÉ par défaut : tant
  // qu'il vaut 0, AUCUN badge n'est affiché et la v1 reste appelée).
  bool _badgesActives = false;

  /// Filtre « uniquement les compétences vérifiées » (option client).
  bool _verifiesSeuls = false;

  /// Avertissement affiché quand aucun professionnel VÉRIFIÉ n'existe pour
  /// la panne mais que des « déclarés » sont proposés (jamais confondus).
  String? _avertissementDeclares;
  bool _confirmationOuverte = false;

  @override
  void initState() {
    super.initState();
    final pending = PendingSosRequestStore.instance.pending;
    final vehicle = sosVehiculeParCode(pending?.vehicleCode);
    if (pending != null &&
        vehicle != null &&
        sosPanneCompatible(vehicule: vehicle.code, panne: pending.panneCode)) {
      _restaurerDemande(pending, vehicle);
    } else {
      PendingSosRequestStore.instance.clear();
      _capturerPosition();
    }
  }

  @override
  void dispose() {
    _description.dispose();
    _repereCtrl.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Étape 1 : GPS + repère local proche
  // ---------------------------------------------------------------------------
  Future<void> _capturerPosition() async {
    if (!mounted) return;
    setState(() {
      _localisationEnCours = true;
      _repere = 'Position GPS en cours...';
    });
    try {
      final Position p = await _location.getCurrentLocation();
      final String repere =
          '${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}';
      if (!mounted) return;
      setState(() {
        _lat = p.latitude;
        _lng = p.longitude;
        _precisionM = p.accuracy;
        _repere = repere;
        _repereCtrl.text = repere;
        _gpsFiable = true;
        _localisationEnCours = false;
      });
    } on LocationPermissionException catch (e) {
      if (!mounted) return;
      setState(() {
        _localisationEnCours = false;
        _gpsFiable = false;
        _repere = e.message;
      });
    } on LocationTimeoutException {
      if (!mounted) return;
      setState(() {
        _localisationEnCours = false;
        _gpsFiable = false;
        _repere = 'Le GPS met trop de temps \u2014 saisissez un repère local.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _localisationEnCours = false;
        _gpsFiable = false;
        _repere = 'GPS indisponible \u2014 position par défaut : Cotonou.';
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Étape 3 : pannes compatibles avec le véhicule choisi
  // ---------------------------------------------------------------------------
  Future<void> _chargerPannes() async {
    final v = _vehicule;
    if (v == null) return;
    if (!mounted) return;
    setState(() {
      _pannesEnCours = true;
      _pannesErreur = null;
      _panne = null;
    });
    try {
      final liste = await _sos.pannesPour(v);
      if (!mounted) return;
      setState(() {
        _pannes = liste;
        _pannesEnCours = false;
      });
    } on SosException catch (e) {
      if (!mounted) return;
      setState(() {
        _pannesErreur = e.message;
        _pannesEnCours = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pannesErreur = 'Impossible de charger la liste des pannes.';
        _pannesEnCours = false;
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Étape 4 : prestataires compatibles + devis transparent
  // ---------------------------------------------------------------------------
  Future<void> _chargerResultats() async {
    final v = _vehicule;
    final p = _panne;
    if (v == null || p == null || _rechercheEnCours || !mounted) return;
    setState(() {
      _rechercheEnCours = true;
      _resultatsErreur = null;
      _erreurPositions = null;
      _resultatsInfo = null;
      _contactsSecteur = const [];
      _resultats = const [];
      _positionsResultats = const [];
      _prestataireSelectionne = null;
      _resultatsDepuisCache = false;
      _authentificationRequise = false;
      _rayonRechercheKm = 15;
      _avertissementDeclares = null;
    });

    if (Supabase.instance.client.auth.currentSession == null) {
      setState(() {
        _rechercheEnCours = false;
        _authentificationRequise = true;
        _resultatsErreur = context.tr('sosSearchLoginRequired');
      });
      return;
    }

    try {
      // R4 : le flag est relu à chaque recherche — bascule sans redémarrage.
      final badges = await _sos.badgesActives();
      if (!mounted) return;
      setState(() => _badgesActives = badges);

      var liste = await _sos.rechercherPrestataires(
        vehicule: v,
        panne: p,
        latitude: _lat,
        longitude: _lng,
        rayonKm: 15,
        badgesActives: badges,
        // Protocole nuit : seuls les prestataires vérifiés sont proposés,
        // même si l'utilisateur n'a pas coché le filtre lui-même.
        verifiesSeuls: _verifiesSeuls || ModeNuit.actif(),
      );
      if (!mounted) return;
      var rayonRecherche = 15.0;
      if (liste.isEmpty) {
        rayonRecherche = 25.0;
        liste = await _sos.rechercherPrestataires(
          vehicule: v,
          panne: p,
          latitude: _lat,
          longitude: _lng,
          rayonKm: rayonRecherche,
          badgesActives: badges,
          verifiesSeuls: _verifiesSeuls || ModeNuit.actif(),
        );
        if (!mounted) return;
      }

      ProvidersNearestLookup? positions;
      String? erreurPositions;
      try {
        positions = await _proximite.chercherAvecEtat(
          position: LatLng(_lat, _lng),
          rayonKm: 25,
          limite: 40,
        );
      } on Object catch (error, stackTrace) {
        developer.log(
          'Impossible de charger les positions autorisées des dépanneurs.',
          name: 'AssistantPanneScreen',
          error: error,
          stackTrace: stackTrace,
        );
        if (!mounted) return;
        erreurPositions = context.tr('sosSearchMapUnavailable');
      }
      if (!mounted) return;

      // R4 point 4 : aucun professionnel vérifié pour cette panne mais des
      // « déclarés » proposés → avertissement clair, jamais de confusion.
      String? avertissement;
      if (badges && liste.isNotEmpty) {
        final nbVerifies = liste.where((x) => x.estVerifie).length;
        final nbDeclares = liste.where((x) => x.estDeclare).length;
        if (nbVerifies == 0 && nbDeclares > 0) {
          avertissement =
              'Aucun dépanneur VÉRIFIÉ pour cette panne dans votre secteur. '
              'Les dépanneurs ci-dessous déclarent la compétence requise, '
              'mais elle n\'a pas encore été vérifiée par MonTotem.';
        }
      }
      if (!mounted) return;

      final cache = _cacheRecherche;
      final utiliserCache = liste.isEmpty && _cacheCompatible(cache, v, p);
      setState(() {
        _resultats = utiliserCache ? cache?.resultats ?? liste : liste;
        final positionsDisponibles = utiliserCache
            ? cache?.positions
            : positions?.providers;
        _positionsResultats = liste.isEmpty
            ? positionsDisponibles ?? const []
            : positionsDisponibles
                      ?.where(
                        (point) => liste.any((item) => item.id == point.id),
                      )
                      .toList(growable: false) ??
                  const [];
        _resultatsDepuisCache = utiliserCache;
        _erreurPositions = erreurPositions;
        _contactsSecteur = liste.isEmpty
            ? positions?.providers ?? const []
            : const [];
        _rayonRechercheKm = rayonRecherche.round();
        _avertissementDeclares = avertissement;
        _resultatsInfo = utiliserCache
            ? context.tr('sosSearchCachedNoLiveMatch')
            : positions?.fromCache == true
            ? context.tr('sosSearchUsingCache')
            : null;
        _rechercheEnCours = false;
      });
      if (!utiliserCache && liste.isNotEmpty) {
        _cacheRecherche = _SosSearchSnapshot(
          vehiculeCode: v.code,
          panneCode: p.code,
          latitude: _lat,
          longitude: _lng,
          resultats: List.unmodifiable(liste),
          positions: List.unmodifiable(
            positions?.providers
                    .where((point) => liste.any((item) => item.id == point.id))
                    .toList() ??
                const [],
          ),
          fetchedAt: DateTime.now(),
        );
      }
    } on Object catch (error, stackTrace) {
      developer.log(
        'Échec de la recherche SOS pour le diagnostic sélectionné.',
        name: 'AssistantPanneScreen',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      ProvidersNearestLookup? nearby;
      try {
        nearby = await _proximite.chercherAvecEtat(
          position: LatLng(_lat, _lng),
          rayonKm: 25,
          limite: 40,
        );
      } on Object catch (nearbyError, nearbyStackTrace) {
        developer.log(
          'La recherche de proximité est également indisponible.',
          name: 'AssistantPanneScreen',
          error: nearbyError,
          stackTrace: nearbyStackTrace,
        );
      }
      final cache = _cacheRecherche;
      final utiliserCache = _cacheCompatible(cache, v, p);
      if (!mounted) return;
      setState(() {
        _resultats = utiliserCache ? cache?.resultats ?? const [] : const [];
        _positionsResultats = utiliserCache
            ? cache?.positions ?? const []
            : nearby?.providers ?? const [];
        _contactsSecteur = _resultats.isEmpty
            ? nearby?.providers ?? const []
            : const [];
        _resultatsDepuisCache = utiliserCache;
        _erreurPositions = nearby == null
            ? context.tr('sosSearchMapUnavailable')
            : null;
        _resultatsInfo =
            utiliserCache ||
                nearby?.fromCache == true ||
                nearby?.requestFailed == true
            ? context.tr('sosSearchUsingCache')
            : null;
        _resultatsErreur = _messageErreurRecherche(error);
        _rayonRechercheKm = 25;
        _rechercheEnCours = false;
      });
    }
  }

  bool _cacheCompatible(
    _SosSearchSnapshot? cache,
    SosVehicule vehicule,
    SosPanne panne,
  ) {
    if (cache == null ||
        cache.vehiculeCode != vehicule.code ||
        cache.panneCode != panne.code ||
        DateTime.now().difference(cache.fetchedAt) > const Duration(hours: 4)) {
      return false;
    }
    return Geolocator.distanceBetween(
          cache.latitude,
          cache.longitude,
          _lat,
          _lng,
        ) <=
        2000;
  }

  String _messageErreurRecherche(Object error) {
    final code = error is SosException ? error.code : null;
    return switch (code) {
      'NON_CONNECTE' ||
      '401' ||
      'PGRST301' => context.tr('sosSearchLoginRequired'),
      '42501' => context.tr('sosSearchAccessDenied'),
      'DELAI_DEPASSE' => context.tr('sosSearchTimeout'),
      'RESEAU' => context.tr('sosSearchNetworkError'),
      'PGRST202' || '42883' || '404' => context.tr('sosSearchRpcUnavailable'),
      _ => context.tr('sosSearchFailed'),
    };
  }

  Future<void> _commander(SosPrestataire pr) async {
    if (_commandeEnCours != null || _commandeEnvoyee) return;
    final v = _vehicule;
    final p = _panne;
    if (v == null || p == null) return;
    if (Supabase.instance.client.auth.currentSession == null) {
      PendingSosRequestStore.instance.remember(
        vehicleCode: v.code,
        panneCode: p.code,
        providerId: pr.id,
        latitude: _lat,
        longitude: _lng,
        levelCode: _niveau.code,
        localLandmark: _repere,
        description: _description.text,
      );
      context.go(
        RouteContinuation.append('/login', RouteContinuation.sosAssistant),
      );
      return;
    }
    if (!mounted) return;
    setState(() => _commandeEnCours = pr.id);
    try {
      final id = await _sos.demanderIntervention(
        vehicule: v,
        panne: p,
        latitude: _lat,
        longitude: _lng,
        prestataireId: pr.id,
        niveau: _niveau,
        repereLocal: _repere,
        description: _description.text,
      );
      if (!mounted) return;
      setState(() {
        _commandeEnCours = null;
        _commandeEnvoyee = true;
      });
      PendingSosRequestStore.instance.clear();
      RouteContinuation.clearPending();
      // Suivi du cycle complet : acceptation, dépannage, paiement, avis.
      await context.push('/sos/intervention/$id');
    } on SosException catch (e) {
      if (!mounted) return;
      setState(() => _commandeEnCours = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: AppTheme.errorColor,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _commandeEnCours = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Commande impossible. Réessayez.'),
          backgroundColor: AppTheme.errorColor,
        ),
      );
    }
  }

  Future<void> _restaurerDemande(
    PendingSosRequest pending,
    SosVehicule vehicle,
  ) async {
    setState(() {
      _vehicule = vehicle;
      _lat = pending.latitude;
      _lng = pending.longitude;
      _niveau = SosNiveauSecurite.fromCode(pending.levelCode);
      _repere = pending.localLandmark;
      _repereCtrl.text = pending.localLandmark;
      _description.text = pending.description;
      _etape = _Etape.panne;
    });

    await _chargerPannes();
    if (!mounted) return;
    SosPanne? panne;
    for (final candidate in _pannes) {
      if (candidate.code == pending.panneCode) {
        panne = candidate;
        break;
      }
    }
    if (panne == null) {
      _annulerRestauration();
      return;
    }
    setState(() {
      _panne = panne;
      _etape = _Etape.resultat;
    });
    await _chargerResultats();
    if (!mounted) return;
    SosPrestataire? provider;
    for (final candidate in _resultats) {
      if (candidate.id == pending.providerId) {
        provider = candidate;
        break;
      }
    }
    if (provider == null) {
      _annulerRestauration();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Le dépanneur choisi n’est plus disponible. '
            'Choisissez-en un autre.',
          ),
        ),
      );
      return;
    }
    if (Supabase.instance.client.auth.currentSession != null) {
      await _confirmerRestauration(pending, provider);
    }
  }

  Future<void> _confirmerRestauration(
    PendingSosRequest pending,
    SosPrestataire provider,
  ) async {
    if (_confirmationOuverte || !mounted) return;
    _confirmationOuverte = true;
    final vehicule = _vehicule?.libelle ?? 'votre véhicule';
    final panne = _panne?.libelle ?? 'la panne sélectionnée';
    final confirmer = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Confirmer la demande SOS'),
        content: Text(
          'Votre formulaire a été restauré. Le SOS pour $vehicule ($panne) '
          'à $_repere sera envoyé à ${provider.nomAffiche}. Aucun dépanneur '
          'ne sera appelé avant votre confirmation.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Confirmer l’envoi SOS'),
          ),
        ],
      ),
    );
    _confirmationOuverte = false;
    if (!mounted) return;
    if (confirmer != true) {
      _annulerRestauration();
      return;
    }

    final claimed = PendingSosRequestStore.instance.take();
    if (claimed == null || !identical(claimed, pending)) {
      _annulerRestauration();
      return;
    }
    await _commander(provider);
  }

  void _annulerRestauration() {
    PendingSosRequestStore.instance.clear();
    RouteContinuation.clearPending();
    if (!mounted) return;
    setState(() {
      _etape = _panne == null ? _Etape.panne : _Etape.resultat;
    });
  }

  void _retour() {
    setState(() {
      if (_etape == _Etape.vehicule) {
        _etape = _Etape.position;
      } else if (_etape == _Etape.details) {
        _etape = _Etape.vehicule;
      } else if (_etape == _Etape.panne) {
        _panne = null;
        _pannes = const [];
        // Retour intelligent : sans question de précisions, on revient
        // directement au choix du véhicule.
        _etape = _besoinDetails ? _Etape.details : _Etape.vehicule;
      } else if (_etape == _Etape.resultat) {
        _etape = _Etape.panne;
        _resultats = const [];
        _contactsSecteur = const [];
        _positionsResultats = const [];
        _resultatsErreur = null;
        _erreurPositions = null;
        _resultatsInfo = null;
        _authentificationRequise = false;
        _commandeEnvoyee = false;
      }
    });
  }

  /// Après le choix du véhicule : étape Détails si des questions sont
  /// nécessaires (thermique/électrique, courroie/chaîne), sinon la panne.
  void _allerApresVehicule() {
    final v = _vehicule;
    if (v == null) return;
    setState(() {
      _electrique = !v.thermique;
      _transmissionCourroie = v.code == 'SCOOTER_THERM' ? true : null;
      _etape = _besoinDetails ? _Etape.details : _Etape.panne;
    });
    if (_etape == _Etape.panne) _chargerPannes();
  }

  /// Code final du véhicule après réponses aux questions de précision.
  String _codeFinal() {
    final v = _vehicule;
    if (v == null) return '';
    final elec = _electrique ?? !v.thermique;
    var code = v.code;
    if (elec && _varianteElec.containsKey(code)) {
      code = _varianteElec[code]!;
    }
    if (!elec && _varianteTherm.containsKey(code)) {
      code = _varianteTherm[code]!;
    }
    if (!elec &&
        _transmissionCourroie != null &&
        (code == 'ZEM_MOTO' || code == 'SCOOTER_THERM')) {
      code = _transmissionCourroie! ? 'SCOOTER_THERM' : 'ZEM_MOTO';
    }
    return code;
  }

  /// Applique les précisions puis passe à l'étape panne.
  void _appliquerDetails() {
    final code = _codeFinal();
    final res = sosVehiculeParCode(code);
    setState(() {
      if (res != null) _vehicule = res;
      _etape = _Etape.panne;
    });
    _chargerPannes();
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('SOS Je suis en panne'),
        leading: _etape == _Etape.position
            ? null
            : IconButton(
                tooltip: 'Retour',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: _retour,
              ),
      ),
      body: Column(
        children: [
          _EnteteEtapes(etape: _etape),
          Divider(height: 1, color: scheme.outlineVariant),
          Expanded(
            child: switch (_etape) {
              _Etape.position => _etapePosition(),
              _Etape.vehicule => _etapeVehicule(),
              _Etape.details => _etapeDetails(),
              _Etape.panne => _etapePanne(),
              _Etape.resultat => _etapeResultat(),
            },
          ),
        ],
      ),
    );
  }

  Widget _etapePosition() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            leading: _localisationEnCours
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    _gpsFiable
                        ? Icons.my_location_rounded
                        : Icons.location_off_rounded,
                    color: _gpsFiable
                        ? AppTheme.successColor
                        : AppTheme.warningColor,
                  ),
            title: const Text('Votre position sur la route'),
            subtitle: Text(_repere),
            trailing: IconButton(
              tooltip: 'Actualiser ma position',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _capturerPosition,
            ),
          ),
        ),
        if (_gpsFiable && _precisionM > LocationService.precisionSeuilM) ...[
          const SizedBox(height: 8),
          _AvertissementPrecision(precisionM: _precisionM),
        ],
        const SizedBox(height: 8),
        TextField(
          controller: _repereCtrl,
          maxLength: 120,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            labelText: 'Repère local (recommandé)',
            hintText: 'Exemple : devant la pharmacie du Carrefour Sainte Rita',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Niveau de sécurité de la chaussée',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        RadioGroup<SosNiveauSecurite>(
          groupValue: _niveau,
          onChanged: (v) {
            if (v != null) setState(() => _niveau = v);
          },
          child: Column(
            children: [
              for (final n in SosNiveauSecurite.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: RadioListTile<SosNiveauSecurite>(
                    value: n,
                    secondary: Icon(_iconeNiveau(n), color: _couleurNiveau(n)),
                    title: Text(n.libelle),
                    subtitle: Text(n.consigne),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AppButton(
          label: 'Continuer : mon véhicule',
          icon: Icons.arrow_forward_rounded,
          onPressed: _localisationEnCours
              ? null
              : () {
                  setState(() {
                    _repere = _repereCtrl.text.trim().isEmpty
                        ? _repere
                        : _repereCtrl.text.trim();
                    _etape = _Etape.vehicule;
                  });
                },
        ),
      ],
    );
  }

  /// Étape 3 — précisions obligatoires sur le véhicule : thermique ou
  /// électrique, et pour les deux-roues thermiques : scooter à courroie
  /// (juste accélérer) ou moto à vitesses (chaîne). Toutes les variantes
  /// de véhicule sont proposées pour un diagnostic au plus juste.
  Widget _etapeDetails() {
    final theme = Theme.of(context);
    final v = _vehicule;
    if (v == null) return const SizedBox.shrink();
    final elec = _electrique ?? !v.thermique;
    var code = v.code;
    if (elec && _varianteElec.containsKey(code)) {
      code = _varianteElec[code]!;
    }
    if (!elec && _varianteTherm.containsKey(code)) {
      code = _varianteTherm[code]!;
    }
    final deuxRouesTherm =
        !elec && (code == 'ZEM_MOTO' || code == 'SCOOTER_THERM');
    final peutContinuer =
        _electrique != null &&
        (!deuxRouesTherm || _transmissionCourroie != null);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Précisions sur votre véhicule',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        Text(
          'Votre ${_libelleFamille(code)} est-elle thermique ou électrique ?',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        _CarteChoix(
          selected: elec == false,
          icon: Icons.local_gas_station_rounded,
          titre: 'Thermique',
          sousTitre: "Fonctionne à l'essence (ou diesel)",
          onTap: () => setState(() => _electrique = false),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 8),
          child: _CarteChoix(
            selected: elec,
            icon: Icons.electric_bolt_rounded,
            titre: 'Électrique',
            sousTitre: 'Fonctionne sur batterie (recharge / swap)',
            onTap: () => setState(() => _electrique = true),
          ),
        ),
        if (deuxRouesTherm) ...[
          const SizedBox(height: 8),
          Text(
            'Comment avance votre deux-roues ?',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          _CarteChoix(
            selected: _transmissionCourroie == true,
            icon: Icons.speed_rounded,
            titre: 'Scooter : je fais juste accélérer',
            sousTitre:
                'Transmission par courroie et variateur — pas de vitesses',
            onTap: () => setState(() => _transmissionCourroie = true),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 8),
            child: _CarteChoix(
              selected: _transmissionCourroie == false,
              icon: Icons.settings_rounded,
              titre: 'Moto : je passe les vitesses',
              sousTitre: 'Transmission par chaîne avec changement de vitesses',
              onTap: () => setState(() => _transmissionCourroie = false),
            ),
          ),
        ],
        const SizedBox(height: 16),
        AppButton(
          label: 'Continuer : ma panne',
          icon: Icons.arrow_forward_rounded,
          onPressed: peutContinuer
              ? () {
                  _appliquerDetails();
                }
              : null,
        ),
      ],
    );
  }

  String _libelleFamille(String code) => switch (code) {
    'E_MOTO' || 'ZEM_MOTO' => 'moto',
    'E_SCOOTER' || 'SCOOTER_THERM' => 'scooter',
    'E_CAR' || 'CAR_THERM' => 'voiture',
    _ => 'véhicule',
  };

  Widget _etapeVehicule() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Quel véhicule rouliez-vous au moment de la panne ?',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        for (final g in SosGroupe.values) ...[
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Text(
              g.libelle,
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: Theme.of(context).colorScheme.primary),
            ),
          ),
          for (final v in kSosVehicules.where((v) => v.groupe == g))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _CarteChoix(
                selected: _vehicule?.code == v.code,
                icon: v.icone,
                iconWidget: TotemAssets.transportAssetForCode(v.code) == null
                    ? null
                    : TransportAssetImage(
                        code: v.code,
                        semanticLabel: v.libelle,
                        size: 24,
                      ),
                titre: v.libelle,
                sousTitre: v.detail,
                onTap: () => setState(() => _vehicule = v),
              ),
            ),
        ],
        const SizedBox(height: 16),
        AppButton(
          label: 'Continuer',
          icon: Icons.arrow_forward_rounded,
          onPressed: _vehicule == null
              ? null
              : () {
                  _allerApresVehicule();
                },
        ),
      ],
    );
  }

  Widget _etapePanne() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Quel est le type de panne ?',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        if (_vehicule != null && !_pannesEnCours)
          Text(
            'Véhicule : ${_vehicule!.libelle} — '
            '${_pannes.length} panne(s) prise(s) en charge',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: Theme.of(context).colorScheme.outline),
          ),
        const SizedBox(height: 12),
        if (_pannesEnCours)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_pannesErreur != null)
          _BlocErreur(message: _pannesErreur!, onRetraiter: _chargerPannes)
        else
          for (final p in _pannes)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _CarteChoix(
                selected: _panne?.code == p.code,
                icon: p.icone,
                titre: p.libelle,
                sousTitre: p.description,
                onTap: () => setState(() => _panne = p),
              ),
            ),
        const SizedBox(height: 8),
        TextField(
          controller: _description,
          maxLines: 2,
          maxLength: 300,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            labelText: 'Décrivez votre panne (facultatif)',
            hintText:
                'Exemple : la courroie a cassé en plein trajet, le scooter '
                'ne répond plus…',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        AppButton(
          label: 'Trouver un dépanneur',
          icon: Icons.search_rounded,
          onPressed: _panne == null
              ? null
              : () {
                  _passerAuxResultats();
                },
        ),
      ],
    );
  }

  /// Passe à l'étape résultats ET enregistre la panne décrite par
  /// l'usager (journal des pannes pour le diagnostic rapide et les
  /// pièces à acheter). Jamais bloquant : la recherche continue même
  /// si la journalisation échoue.
  void _passerAuxResultats() {
    final v = _vehicule;
    final p = _panne;
    if (v == null || p == null) return;
    _sos.journaliserPanne(
      vehicule: v,
      panne: p,
      description: _description.text,
      latitude: _lat,
      longitude: _lng,
    );
    setState(() => _etape = _Etape.resultat);
    _chargerResultats();
  }

  Widget _etapeResultat() {
    if (_rechercheEnCours) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: _chargerResultats,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_panne != null)
            _CarteResume(
              vehicule: _vehicule,
              panne: _panne,
              repere: _repere,
              niveau: _niveau,
              description: _description.text,
            ),
          const SizedBox(height: 16),
          if (_resultatsErreur != null) ...[
            _BlocErreur(
              message: _resultatsErreur!,
              onRetraiter: _chargerResultats,
            ),
            if (_authentificationRequise) ...[
              const SizedBox(height: 8),
              AppButton(
                label: context.tr('sosSearchSignIn'),
                icon: Icons.login_rounded,
                onPressed: () => context.go(
                  RouteContinuation.append(
                    '/login',
                    RouteContinuation.sosAssistant,
                  ),
                ),
              ),
            ],
          ],
          if (_resultatsInfo != null) ...[
            _BandeauInfo(message: _resultatsInfo!),
            const SizedBox(height: 8),
          ],
          if (_erreurPositions != null) ...[
            _BlocErreur(
              message: _erreurPositions!,
              onRetraiter: _chargerResultats,
            ),
            const SizedBox(height: 8),
          ],
          if (_resultats.isNotEmpty || _contactsSecteur.isNotEmpty) ...[
            _carteResultats(),
            const SizedBox(height: 16),
          ],
          if (_resultats.isEmpty && !_authentificationRequise) ...[
            _BandeauInfo(
              message: context.tr(
                _resultatsErreur != null
                    ? 'sosSearchUnavailableEmpty'
                    : _rayonRechercheKm > 15
                    ? 'sosSearchExpandedEmpty'
                    : 'sosSearchNoResults',
              ),
            ),
            const SizedBox(height: 8),
            if (_resultatsErreur == null)
              Align(
                alignment: Alignment.center,
                child: TextButton.icon(
                  onPressed: _chargerResultats,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(context.tr('retry')),
                ),
              ),
            SosElectricVehicleMessages(
              vehicleCode: _vehicule?.code,
              resultCount: _resultats.length,
              hasSearchError: _resultatsErreur != null,
            ),
            if (_contactsSecteur.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                context.tr('sosSearchNearbyTitle'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              _BandeauInfo(message: context.tr('sosSearchNearbyWarning')),
              for (final provider in _contactsSecteur)
                _NearbyProviderTile(
                  provider: provider,
                  selected: _prestataireSelectionne == provider.id,
                  onTap: () =>
                      setState(() => _prestataireSelectionne = provider.id),
                ),
            ],
          ] else ...[
            if (_rayonRechercheKm > 15) ...[
              _BandeauInfo(message: context.tr('sosSearchRadiusExpanded')),
              const SizedBox(height: 8),
            ],
            if (_badgesActives) ...[
              // R4 point 2 : option « uniquement les compétences vérifiées ».
              Align(
                alignment: Alignment.centerLeft,
                child: FilterChip(
                  selected: _verifiesSeuls,
                  onSelected: (v) {
                    setState(() => _verifiesSeuls = v);
                    _chargerResultats();
                  },
                  avatar: const Icon(
                    Icons.verified_rounded,
                    size: 18,
                    color: AppTheme.successColor,
                  ),
                  label: const Text('Uniquement les compétences vérifiées'),
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (ModeNuit.actif()) ...[
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.warningColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppTheme.warningColor.withValues(alpha: 0.5),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.dark_mode_rounded,
                      size: 20,
                      color: AppTheme.warningColor,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Protocole nuit : seuls les dépanneurs vérifiés par '
                        'MonTotem sont proposés.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppTheme.warningColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_avertissementDeclares != null) ...[
              // Ambre (jamais le rouge d'urgence, réservé au SOS) : ni
              // erreur ni critique — un simple avertissement transparent.
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.warningColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppTheme.warningColor.withValues(alpha: 0.5),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      size: 20,
                      color: AppTheme.warningColor,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _avertissementDeclares!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppTheme.warningColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            Text(
              context
                  .tr('sosSearchMatchedCount')
                  .replaceAll('{count}', '${_resultats.length}'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < _resultats.length; i++) ...[
              // Séparation visible vérifiés / déclarés (R4 point 1 & 4) :
              // un « déclaré » n'est JAMAIS présenté comme « vérifié ».
              if (_badgesActives &&
                  i > 0 &&
                  _resultats[i].estDeclare &&
                  !_resultats[i - 1].estDeclare)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 8),
                  child: Text(
                    'Compétence déclarée, non vérifiée',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: AppTheme.warningColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              _CartePrestataire(
                prestataire: _resultats[i],
                enCommande: _commandeEnvoyee || _commandeEnCours != null,
                readOnly: _resultatsDepuisCache,
                selected: _prestataireSelectionne == _resultats[i].id,
                onSelect: () =>
                    setState(() => _prestataireSelectionne = _resultats[i].id),
                onCommander: () => _commander(_resultats[i]),
              ),
            ],
            if (_resultatsDepuisCache && _resultatsErreur == null) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.center,
                child: TextButton.icon(
                  onPressed: _chargerResultats,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(context.tr('retry')),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _carteResultats() {
    final points = _positionsResultats;
    final markers = <Marker>[
      Marker(
        point: LatLng(_lat, _lng),
        width: 48,
        height: 48,
        child: Semantics(
          image: true,
          label: context.tr('sosYourPosition'),
          child: const Icon(
            Icons.my_location_rounded,
            color: AppTheme.errorColor,
            size: 36,
          ),
        ),
      ),
      for (final point in points)
        Marker(
          point: point.position,
          width: 52,
          height: 52,
          child: _MarqueurPrestataire(
            provider: point,
            selected: _prestataireSelectionne == point.id,
            onTap: () => setState(() => _prestataireSelectionne = point.id),
          ),
        ),
    ];
    final idsAvecPosition = points.map((point) => point.id).toSet();
    final resultatsSansPosition = _resultats
        .where((provider) => !idsAvecPosition.contains(provider.id))
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr('sosSearchMapTitle'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        SizedBox(
          key: const ValueKey('sos_results_map'),
          height: 240,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            child: FlutterMap(
              options: MapOptions(
                initialCenter: LatLng(_lat, _lng),
                initialZoom: 11,
                minZoom: 8,
                maxZoom: 18,
              ),
              children: [
                widget.mapTileLayer ??
                    const TuilesMonTotem(showAttribution: true),
                MarkerLayer(markers: markers),
              ],
            ),
          ),
        ),
        if (resultatsSansPosition > 0) ...[
          const SizedBox(height: 8),
          _BandeauInfo(
            message: context
                .tr('sosSearchMapPartial')
                .replaceAll('{count}', '$resultatsSansPosition'),
          ),
        ],
        if (_contactsSecteur.isNotEmpty && _resultats.isEmpty) ...[
          const SizedBox(height: 8),
          _BandeauInfo(message: context.tr('sosSearchMapUnverified')),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Widgets privés de l'écran
// ---------------------------------------------------------------------------

IconData _iconeNiveau(SosNiveauSecurite n) => switch (n) {
  SosNiveauSecurite.ok => Icons.check_circle_outline_rounded,
  SosNiveauSecurite.attention => Icons.warning_amber_rounded,
  SosNiveauSecurite.danger => Icons.dangerous_rounded,
};

Color _couleurNiveau(SosNiveauSecurite n) => switch (n) {
  SosNiveauSecurite.ok => AppTheme.successColor,
  SosNiveauSecurite.attention => AppTheme.warningColor,
  SosNiveauSecurite.danger => AppTheme.errorColor,
};

String _fcfa(int montant) {
  final s = montant.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    b.write(s[i]);
    final reste = s.length - 1 - i;
    if (reste > 0 && reste % 3 == 0) b.write(' ');
  }
  return '${b.toString()} FCFA';
}

class _EnteteEtapes extends StatelessWidget {
  const _EnteteEtapes({required this.etape});

  final _Etape etape;

  @override
  Widget build(BuildContext context) {
    const titres = ['Position', 'Véhicule', 'Détails', 'Panne', 'Dépanneur'];
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            for (var i = 0; i < titres.length; i++) ...[
              Expanded(
                child: Column(
                  children: [
                    Icon(
                      i <= etape.index
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 20,
                      color: i <= etape.index
                          ? AppTheme.successColor
                          : scheme.outline,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      titres[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Bandeau affiché quand la précision GPS dépasse le seuil : le client
/// est averti et orienté vers le repère local.
class _AvertissementPrecision extends StatelessWidget {
  const _AvertissementPrecision({required this.precisionM});

  final double precisionM;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.warningColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.warningColor),
      ),
      child: Row(
        children: [
          const Icon(Icons.gps_not_fixed_rounded, color: AppTheme.warningColor),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Position imprécise (±${precisionM.round()} m). '
              'Précisez un repère local ci-dessous pour guider le dépanneur.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _CarteChoix extends StatelessWidget {
  const _CarteChoix({
    required this.selected,
    required this.icon,
    required this.titre,
    required this.sousTitre,
    required this.onTap,
    this.iconWidget,
  });

  final bool selected;
  final IconData icon;
  final Widget? iconWidget;
  final String titre;
  final String sousTitre;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: selected ? 2 : 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant,
          width: selected ? 2 : 1,
        ),
      ),
      child: ListTile(
        onTap: onTap,
        leading:
            iconWidget ??
            Icon(icon, color: selected ? scheme.primary : scheme.outline),
        title: Text(titre),
        subtitle: Text(sousTitre, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: Icon(
          selected
              ? Icons.check_circle_rounded
              : Icons.radio_button_unchecked_rounded,
          color: selected ? scheme.primary : scheme.outline,
        ),
      ),
    );
  }
}

class _BlocErreur extends StatelessWidget {
  const _BlocErreur({required this.message, required this.onRetraiter});

  final String message;
  final VoidCallback onRetraiter;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: AppTheme.errorColor.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            const Icon(Icons.error_outline_rounded, color: AppTheme.errorColor),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: onRetraiter,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Réessayer'),
            ),
          ],
        ),
      ),
    );
  }
}

class _BandeauInfo extends StatelessWidget {
  const _BandeauInfo({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, color: scheme.onSecondaryContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSecondaryContainer),
            ),
          ),
        ],
      ),
    );
  }
}

class _NearbyProviderTile extends StatelessWidget {
  const _NearbyProviderTile({
    required this.provider,
    required this.selected,
    required this.onTap,
  });

  final SosNearbyProvider provider;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final distance = (provider.distanceMeters / 1000).toStringAsFixed(1);
    final status = context.tr(
      provider.available ? 'sosProviderOnline' : 'sosProviderOffline',
    );
    return Card(
      child: Semantics(
        selected: selected,
        child: ListTile(
          selected: selected,
          onTap: onTap,
          leading: Icon(
            selected ? Icons.location_on_rounded : Icons.build_circle_outlined,
          ),
          title: Text(provider.metier),
          subtitle: Text(
            '${context.tr('sosProviderDistance').replaceAll('{distance}', distance)} · $status',
          ),
          trailing: selected
              ? const Icon(Icons.check_circle_rounded)
              : const Icon(Icons.chevron_right_rounded),
        ),
      ),
    );
  }
}

class _MarqueurPrestataire extends StatelessWidget {
  const _MarqueurPrestataire({
    required this.provider,
    required this.selected,
    required this.onTap,
  });

  final SosNearbyProvider provider;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final distance = (provider.distanceMeters / 1000).toStringAsFixed(1);
    final label = [
      provider.metier,
      context.tr('sosProviderDistance').replaceAll('{distance}', distance),
      context.tr(
        provider.available ? 'sosProviderOnline' : 'sosProviderOffline',
      ),
    ].join(', ');
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: selected ? scheme.tertiary : scheme.primary,
              shape: BoxShape.circle,
              border: Border.all(color: scheme.surface, width: 2),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Icon(Icons.build_rounded, color: scheme.onPrimary, size: 24),
          ),
        ),
      ),
    );
  }
}

class _CarteResume extends StatelessWidget {
  const _CarteResume({
    required this.vehicule,
    required this.panne,
    required this.repere,
    required this.niveau,
    this.description,
  });

  final SosVehicule? vehicule;
  final SosPanne? panne;
  final String repere;
  final SosNiveauSecurite niveau;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final diagnostic = diagnosticPourPanne(panne?.code);
    final currentVehicle = vehicule;
    final vehicleIcon =
        currentVehicle != null &&
            TotemAssets.transportAssetForCode(currentVehicle.code) != null
        ? TransportAssetImage(
            code: currentVehicle.code,
            semanticLabel: currentVehicle.libelle,
            size: 20,
          )
        : null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Récapitulatif',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                vehicleIcon ??
                    Icon(
                      currentVehicle?.icone ?? Icons.help_outline_rounded,
                      size: 20,
                    ),
                const SizedBox(width: 8),
                Expanded(child: Text(currentVehicle?.libelle ?? '—')),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(panne?.icone ?? Icons.help_outline_rounded, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(panne?.libelle ?? '—')),
              ],
            ),
            if ((description ?? '').trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.notes_rounded, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      description!.trim(),
                      style: const TextStyle(fontStyle: FontStyle.italic),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.location_on_rounded, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(repere)),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  _iconeNiveau(niveau),
                  size: 20,
                  color: _couleurNiveau(niveau),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(niveau.libelle)),
              ],
            ),
            if (diagnostic case final d?) ...[
              const Divider(height: 24),
              Text(
                'Diagnostic pro',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.engineering_rounded, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Métier requis : ${d.metier}')),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.miscellaneous_services_rounded, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Service : ${d.service}')),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.tips_and_updates_rounded, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      d.conseil,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CartePrestataire extends StatelessWidget {
  const _CartePrestataire({
    required this.prestataire,
    required this.enCommande,
    required this.readOnly,
    required this.selected,
    required this.onSelect,
    required this.onCommander,
  });

  final SosPrestataire prestataire;
  final bool enCommande;
  final bool readOnly;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onCommander;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final d = prestataire.devis;
    final lignes = <(String, int)>[
      ("Main-d'œuvre / intervention", d.mainOeuvreFcfa),
      if (d.pieceCode != null)
        ('Pièce : ${d.pieceLibelle ?? d.pieceCode}', d.piecePrixFcfa),
      ('Déplacement', d.deplacementFcfa),
    ];

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant,
          width: selected ? 2 : 1,
        ),
      ),
      child: Semantics(
        selected: selected,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          onTap: onSelect,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (selected) ...[
                      Icon(Icons.check_circle_rounded, color: scheme.primary),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        prestataire.nomAffiche,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      '${prestataire.distanceKm.toStringAsFixed(1)} km',
                      style: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(color: scheme.primary),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    if (prestataire.metier.isNotEmpty) prestataire.metier,
                    if (prestataire.noteMoyenne > 0)
                      '${prestataire.noteMoyenne.toStringAsFixed(1)} ★',
                    context.tr('sosProviderAvailableAtSearch'),
                    'Tarif au km : ${_fcfa(d.tarifKmGaranti)}',
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: scheme.outline),
                ),
                // R4 — badges de compatibilité + qualifications dérivées :
                // masqués tant que le flag serveur est désactivé. Jamais de
                // document ni de pièce ici (les devis restent les seuls montants).
                SosBadgesPrestataire(
                  compatibilite: prestataire.compatibilite,
                  qualifications: prestataire.qualifications,
                  nbInterventionsReussies: prestataire.nbInterventionsReussies,
                ),
                if (prestataire.services.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final s in prestataire.services)
                        Chip(
                          label: Text(
                            sosServiceLibelle(s),
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                if (readOnly)
                  _BandeauInfo(message: context.tr('sosSearchStaleQuote'))
                else ...[
                  Text(
                    'Devis transparent (garanti)',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  for (final (libelle, montant) in lignes)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              libelle,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          Text(
                            _fcfa(montant),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  const Divider(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Total garanti',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        _fcfa(d.totalFcfa),
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: AppTheme.successColor,
                            ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: AppButton(
                          label: 'Commander cette intervention',
                          icon: Icons.sos_rounded,
                          onPressed: enCommande ? null : onCommander,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

@immutable
class _SosSearchSnapshot {
  const _SosSearchSnapshot({
    required this.vehiculeCode,
    required this.panneCode,
    required this.latitude,
    required this.longitude,
    required this.resultats,
    required this.positions,
    required this.fetchedAt,
  });

  final String vehiculeCode;
  final String panneCode;
  final double latitude;
  final double longitude;
  final List<SosPrestataire> resultats;
  final List<SosNearbyProvider> positions;
  final DateTime fetchedAt;
}
