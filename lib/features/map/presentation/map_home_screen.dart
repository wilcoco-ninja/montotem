// lib/features/map/presentation/map_home_screen.dart
import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:dio/dio.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/router/route_continuation.dart';

import 'package:montotem/features/weather/application/weather_provider.dart';
import 'package:montotem/features/weather/presentation/live_weather_chip.dart';
import 'package:montotem/features/weather/presentation/weather_alert_banner.dart';
import 'package:montotem/core/map/tuiles_osm.dart';

import '../../../core/safety/protocole_nuit.dart';
import '../../../core/services/distress_service.dart';
import '../../../core/services/routing_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_ui.dart';
import '../../auth/data/auth_service.dart';
import '../../../core/widgets/bandeau_hors_ligne.dart';
import '../../../core/widgets/client_ui.dart';
import '../../../core/theme/totem_palette.dart';
import '../../../core/utils/user_error_message.dart';
import '../../../core/widgets/metier_or_transport_icon.dart';
import '../../../core/widgets/transport_asset_image.dart';
import '../domain/commande_vocale.dart';
import '../../rides/data/ride_service.dart';
import '../../rides/domain/ride_model.dart';
import '../../rides/presentation/ride_point_picker_screen.dart';
import '../../auth/data/location_service.dart';
import '../../auth/data/matching_service.dart';
import '../../tracking/domain/prestataire_model.dart';
import 'widgets/auth_gate_sheet.dart';
import 'widgets/feuille_qcm.dart';
import 'widgets/provider_detail_sheet.dart';
import 'widgets/route_overlay.dart';
import 'widgets/services_sheet.dart';
import 'widgets/map_marker_badge.dart';
import 'widgets/map_status_banner.dart';

// ----------------------------------------------------------------------------
// Catégories
// ----------------------------------------------------------------------------

enum _Cat { tous, zemidjan, cloboto, kloboto, depannage }

enum _Genre { zemidjan, cloboto, kloboto, depanneur }

extension on _Genre {
  // Sources uniques de la palette (Totem) — plus aucune couleur hex locale.
  // Le rouge d'urgence (#D32F2F/#A31515/#FF9C94) reste réservé : la catégorie
  // « Dépanneur » utilise l'accent Latérite (décor « atelier et outils »),
  // jamais le rouge SOS.
  Color get color => switch (this) {
    _Genre.zemidjan => Totem.safran,
    _Genre.cloboto => Totem.lagune,
    _Genre.kloboto => Totem.palmeFonce,
    _Genre.depanneur => Totem.laterite,
  };
}

/// Véhicule en panne : clé = valeur stockée dans providers.vehicle_types.
const _vehiculesPanne = <String, ({String label, IconData icon})>{
  'moto': (label: 'Moto', icon: Icons.two_wheeler_rounded),
  'voiture': (label: 'Voiture', icon: Icons.directions_car_rounded),
  'camion': (label: 'Camion', icon: Icons.local_shipping_rounded),
  'tricycle': (label: 'Kloboto', icon: Icons.electric_rickshaw_rounded),
};

_Genre _genreDe(Prestataire p) {
  final k = (p.kind ?? '').toLowerCase();
  if (k.isNotEmpty) {
    if (k == 'zemidjan') return _Genre.zemidjan;
    if (k == 'tricycle_fret') return _Genre.kloboto;
    if (k == 'tricycle_passenger') return _Genre.cloboto;
    return _Genre.depanneur;
  }
  final m = p.metier.toLowerCase();
  if (m.contains('zémidjan') || m.contains('zemidjan')) {
    return _Genre.zemidjan;
  }
  if (m.contains('kloboto') || m.contains('klobot')) return _Genre.kloboto;
  if (m.contains('cloboto') || m.contains('clobot')) return _Genre.cloboto;
  return _Genre.depanneur;
}

// ----------------------------------------------------------------------------
// Écran
// ----------------------------------------------------------------------------

/// Écran d'ouverture de MonTotem : la carte plein écran, comme Google Maps.
///
/// - Visiteur : voit la carte et les points (zémidjan, kloboto, dépanneurs),
///   circule librement, mais doit se connecter pour voir les infos d'un
///   prestataire ou commander une course.
/// - Connecté : mêmes écrans, plus fiches complètes, courses et demandes.
class MapHomeScreen extends StatefulWidget {
  const MapHomeScreen({super.key});

  @override
  State<MapHomeScreen> createState() => _MapHomeScreenState();
}

/// Feuille de question (recherche, panne) : contenu scrollable et borné à
/// 70 % de l'écran. Sans elle, la question « Quel véhicule est en panne ? »
/// débordait de 206 px et ses tuiles de véhicules devenaient inaccessibles.
class _FeuilleQuestion extends StatelessWidget {
  const _FeuilleQuestion({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: SingleChildScrollView(child: child),
      ),
    );
  }
}

class _MapHomeScreenState extends State<MapHomeScreen> {
  static const double _rayonKm = 15;
  static const Distance _distance = Distance();

  final MapController _mapController = MapController();
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  final RoutingService _routingService = RoutingService();
  final LocationService _locationService = LocationService();
  final MatchingService _matchingService = MatchingService();

  StreamSubscription<AuthState>? _authSub;

  LatLng _centreCarte = const LatLng(
    AppConstants.initialLatitude,
    AppConstants.initialLongitude,
  );
  bool _positionReelle = false;
  bool _localisationEnCours = false;
  String? _erreurLocalisation;
  String _locationLabel = '';
  String _rideKind = 'zemidjan';
  String? _destinationLabel;
  LatLng? _departurePoint;
  LatLng? _destinationPoint;
  bool _isMapReady = false;
  bool _isLoading = true;
  bool _providersLoaded = false;
  String? _providersError;
  bool _routeEnCours = false;
  bool _rechercheEnCours = false;
  bool _courseLoading = true;
  String? _courseError;

  /// Bannière contextuelle (météo, sécurité nuit) : visible tant qu'aucune
  /// action n'a démarré, réaffichée au retour sur l'accueil.
  bool _banniereVisible = true;

  _Cat _cat = _Cat.tous;
  String? _vehiculePanne; // seulement si _cat == depannage
  bool _seulementDispos = false;
  String? _selectedId;

  /// Course active du client (null = aucune) : bannière « nouvelle apparence ».
  Ride? _course;

  final RideService _rideService = RideService();

  /// Reconnaissance vocale du champ Destination, initialisée à la demande.
  final stt.SpeechToText _parole = stt.SpeechToText();

  /// Vrai pendant l'écoute : le bouton micro bascule en « arrêter ».
  bool _ecouteEnCours = false;

  /// Protocole nuit déjà proposé dans cette session (une seule fois).
  bool _protocoleNuitMontre = false;

  List<Prestataire> _tous = [];
  List<Prestataire> _dansRayon = [];
  List<Prestataire> _visibles = [];
  List<LatLng> _routeGeometry = const [];

  /// id prestataire -> types de véhicules (RPC authenticated provider_vehicle_map).
  Map<String, List<String>> _vehicules = const {};

  bool get _connecte => Supabase.instance.client.auth.currentSession != null;

  @override
  void initState() {
    super.initState();
    // La carte s'affiche tout de suite ; position et données arrivent après.
    unawaited(_localiser());
    unawaited(_chargerDonnees());
    // Connexion / déconnexion : on recharge (un visiteur ne reçoit que des
    // points anonymes, un connecté reçoit les fiches complètes).
    _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((_) {
      if (!mounted) return;
      setState(() => _selectedId = null);
      if (!_positionReelle) {
        unawaited(_localiser());
      } else {
        unawaited(_chargerDonnees(silencieux: true));
      }
      unawaited(_chargerCourse());
    });
    // Course active : bannière d'accueil.
    unawaited(_chargerCourse());
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _sheetController.dispose();
    if (_ecouteEnCours) unawaited(_parole.stop());
    _mapController.dispose();
    super.dispose();
  }

  // ── Données ──────────────────────────────────────────────────────────────

  Future<void> _chargerDonnees({bool silencieux = false}) async {
    if (!silencieux) {
      setState(() => _isLoading = true);
    }
    if (!_positionReelle) {
      if (mounted) {
        setState(() {
          _tous = [];
          _vehicules = const {};
          _providersLoaded = false;
          _providersError = null;
          _recalculer();
          _isLoading = false;
        });
      }
      return;
    }
    try {
      final resultats = await Future.wait([
        _matchingService.obtenirPourCarte(
          latitude: _centreCarte.latitude,
          longitude: _centreCarte.longitude,
        ),
        _chargerVehicules(),
      ]).timeout(const Duration(seconds: 8));
      if (!mounted) return;
      setState(() {
        _tous = resultats[0] as List<Prestataire>;
        _vehicules = resultats[1] as Map<String, List<String>>;
        _providersLoaded = true;
        _providersError = null;
        _recalculer();
      });
    } catch (error) {
      if (!mounted) return;
      final message = error is MatchingException
          ? context.tr('providersError')
          : messageErreurUtilisateur(
              context,
              error,
              source: 'MapHome.providers',
            );
      setState(() => _providersError = message);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Course active du client pour la bannière d'accueil.
  /// Ne lève jamais : en cas d'échec, pas de bannière (rechargée au
  /// pull-to-refresh, à chaque retour sur l'accueil et à chaque changement
  /// d'authentification).
  Future<void> _chargerCourse() async {
    if (!_connecte) {
      if (!mounted) return;
      setState(() {
        _course = null;
        _courseError = null;
        _courseLoading = false;
      });
      return;
    }
    if (mounted) {
      setState(() {
        _courseLoading = true;
        _courseError = null;
      });
    }
    try {
      final course = await _rideService.courseActiveClient().timeout(
        const Duration(seconds: 5),
      );
      if (!mounted) return;
      setState(() {
        _course = course;
        _courseError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _course = null;
        _courseError = messageErreurUtilisateur(
          context,
          error,
          source: 'MapHome.activeRide',
        );
      });
    } finally {
      if (mounted) setState(() => _courseLoading = false);
    }
  }

  /// Ne lève jamais : sans cette RPC, les filtres montrent simplement tout.
  Future<Map<String, List<String>>> _chargerVehicules() async {
    if (!_connecte) return const {};
    try {
      final data =
          await Supabase.instance.client.rpc('provider_vehicle_map') as List;
      return {
        for (final row in data.whereType<Map<String, dynamic>>())
          '${row['provider_id']}':
              (row['vehicle_types'] as List?)?.map((e) => '$e').toList() ??
              const <String>[],
      };
    } catch (error, stackTrace) {
      developer.log(
        'Chargement des types de véhicules indisponible',
        error: error,
        stackTrace: stackTrace,
        name: 'MapHome',
      );
      return const {};
    }
  }

  /// La carte reste exploratoire ; aucune recherche n’utilise son centre sans GPS réel.
  Future<void> _localiser({bool message = false}) async {
    if (!mounted || _localisationEnCours) return;
    _localisationEnCours = true;
    if (mounted) setState(() => _erreurLocalisation = null);
    try {
      final pos = await _locationService.getCurrentLocation();
      if (!mounted) return;
      setState(() {
        _centreCarte = LatLng(pos.latitude, pos.longitude);
        _positionReelle = true;
        _recalculer();
        _erreurLocalisation = null;
      });
      unawaited(_chargerDonnees(silencieux: true));
      unawaited(_chargerNomPosition(_centreCarte));
      if (_isMapReady) {
        _mapController.move(_centreCarte, AppConstants.defaultZoom);
      }
    } catch (error) {
      if (mounted) {
        final convertedMessage = messageErreurUtilisateur(
          context,
          error,
          source: 'MapHome.location',
          ecriture: false,
        );
        final userMessage = error is LocationPermissionException
            ? context.tr('planetLocationUnavailable')
            : error is LocationTimeoutException
            ? context.tr('planetLocationTimeout')
            : convertedMessage;
        setState(() => _erreurLocalisation = userMessage);
        if (message) _msg(userMessage);
      }
    } finally {
      _localisationEnCours = false;
      if (mounted) setState(() {});
    }
  }

  String _libellePosition(BuildContext context) {
    if (_positionReelle) {
      if (_locationLabel.isNotEmpty) return _locationLabel;
      return context
          .tr('planetLocationCoordinates')
          .replaceAll('{latitude}', _centreCarte.latitude.toStringAsFixed(3))
          .replaceAll('{longitude}', _centreCarte.longitude.toStringAsFixed(3));
    }
    if (_erreurLocalisation != null) return _erreurLocalisation!;
    return context.tr(
      _localisationEnCours
          ? 'planetLocationLoading'
          : 'planetLocationUnavailable',
    );
  }

  Future<void> _chargerNomPosition(LatLng position) async {
    try {
      final response =
          await Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 8),
            ),
          ).get(
            'https://nominatim.openstreetmap.org/reverse',
            queryParameters: {
              'lat': position.latitude,
              'lon': position.longitude,
              'format': 'jsonv2',
            },
            options: Options(
              headers: kIsWeb
                  ? <String, String>{}
                  : <String, String>{
                      'User-Agent': 'MonTotemApp/1.0 (contact@montotem.com)',
                    },
            ),
          );
      final address = response.data?['address'] as Map?;
      final city =
          address?['city'] ??
          address?['town'] ??
          address?['village'] ??
          address?['suburb'];
      final suburb =
          address?['suburb'] ??
          address?['neighbourhood'] ??
          address?['quarter'];
      if (!mounted) return;
      final parts = [
        if (city is String && city.trim().isNotEmpty) city.trim(),
        if (suburb is String && suburb.trim().isNotEmpty) suburb.trim(),
      ];
      if (parts.isNotEmpty) setState(() => _locationLabel = parts.join(' – '));
    } catch (_) {}
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  // ── Filtres ──────────────────────────────────────────────────────────────

  bool _typeOk(Prestataire p, String type) {
    final types = _vehicules[p.id];
    if (types == null || types.isEmpty) return true; // ancien dossier
    return types.contains(type);
  }

  bool _passe(Prestataire p) {
    final g = _genreDe(p);
    if (_cat == _Cat.zemidjan && g != _Genre.zemidjan) return false;
    if (_cat == _Cat.cloboto && g != _Genre.cloboto) return false;
    if (_cat == _Cat.kloboto && g != _Genre.kloboto) return false;
    if (_cat == _Cat.depannage) {
      if (g != _Genre.depanneur) return false;
      final v = _vehiculePanne;
      if (v != null && !_typeOk(p, v)) return false;
    }
    if (_seulementDispos && !p.disponible) return false;
    return true;
  }

  double _km(Prestataire p) => _distance.as(
    LengthUnit.Kilometer,
    _centreCarte,
    LatLng(p.latitude, p.longitude),
  );

  int _eta(double km) => math.max(1, (km * 1.25 / 25 * 60).ceil());

  /// Résultats triés : de nuit (21 h – 5 h), les prestataires vérifiés
  /// passent devant les autres ; sinon (et à égalité) distance croissante.
  void _recalculer() {
    _dansRayon = _tous.where((p) => _km(p) <= _rayonKm).toList();
    final nuit = estPeriodeNuit(DateTime.now());
    _visibles = _dansRayon.where(_passe).toList()
      ..sort(
        (a, b) => comparerPrioriteNuit(
          verifieA: a.verifie,
          verifieB: b.verifie,
          kmA: _km(a),
          kmB: _km(b),
          nuit: nuit,
        ),
      );
  }

  int _nbGenre(_Genre g) =>
      _dansRayon.where((p) => _genreDe(p) == g && p.disponible).length;

  int _nbPanne(String type) => _dansRayon
      .where(
        (p) =>
            _genreDe(p) == _Genre.depanneur && p.disponible && _typeOk(p, type),
      )
      .length;

  /// Dépannage express : on ne garde que les dépanneurs disponibles qui
  /// prennent en charge ce véhicule, et on présélectionne le plus proche.
  Future<void> _lancerDepannage(String vehicule) async {
    _actionDemarree();
    await _protocoleNuit();
    if (!mounted) return;
    setState(() {
      _cat = _Cat.depannage;
      _vehiculePanne = vehicule;
      _seulementDispos = true;
      _selectedId = null;
      _routeGeometry = const [];
      _recalculer();
    });
    if (_visibles.isNotEmpty) {
      _selectionner(_visibles.first);
      _voirInfos(_visibles.first);
    } else {
      _msg(
        'Aucun dépanneur disponible n’est actuellement affiché pour ce véhicule.',
      );
    }
  }

  // ── Commande vocale ──────────────────────────────────────────────────────

  /// Efface la bannière contextuelle dès qu'une action démarre (spéc
  /// « accueil zéro-friction »). Réapparaît au retour sur l'accueil.
  void _actionDemarree() {
    if (_banniereVisible) setState(() => _banniereVisible = false);
  }

  /// Démarre/arrête l'écoute vocale. Ne lève jamais : sans micro ni
  /// permission, l'utilisateur reste sur la recherche classique.
  Future<void> _ecouter() async {
    if (_ecouteEnCours) {
      await _parole.stop();
      if (mounted) setState(() => _ecouteEnCours = false);
      return;
    }
    _actionDemarree();
    try {
      final dispo = await _parole.initialize(
        onStatus: (statut) {
          if ((statut == 'done' || statut == 'notListening') &&
              _ecouteEnCours &&
              mounted) {
            setState(() => _ecouteEnCours = false);
          }
        },
      );
      if (!dispo) {
        if (mounted) _msg('Commande vocale indisponible sur cet appareil.');
        return;
      }
      if (!mounted) return;
      setState(() => _ecouteEnCours = true);
      unawaited(
        _parole.listen(
          listenOptions: stt.SpeechListenOptions(
            partialResults: false,
            cancelOnError: true,
            localeId: 'fr_FR',
          ),
          onResult: (r) {
            if (r.finalResult && r.recognizedWords.trim().isNotEmpty) {
              _traiterVocal(r.recognizedWords);
            }
          },
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _ecouteEnCours = false);
        _msg('Commande vocale indisponible sur cet appareil.');
      }
    }
  }

  /// Route la phrase dictée vers la bonne action de l'accueil.
  void _traiterVocal(String texte) {
    if (!mounted) return;
    final intent = interpreterVocal(texte);
    final destination = _destinationDepuisCommande(texte, intent);
    switch (intent) {
      case IntentVocal.zemidjan:
        _choisirService('zemidjan');
        setState(() => _destinationLabel = destination);
      case IntentVocal.cloboto:
        _choisirService('tricycle_passenger');
        setState(() => _destinationLabel = destination);
      case IntentVocal.kloboto:
        _choisirService('tricycle_fret');
        setState(() => _destinationLabel = destination);
      case IntentVocal.depannage:
        _msg('Pour le dépannage, choisissez « Dépannage Pro ».');
      case IntentVocal.urgence:
        context.push('/sos');
      case IntentVocal.recherche:
        setState(() => _destinationLabel = destination);
    }
  }

  String? _destinationDepuisCommande(String texte, IntentVocal intent) {
    final match = RegExp(
      r'\b(?:vers|a|à|au|aux)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(texte.trim());
    final place = match?.group(1)?.trim();
    if (place != null && place.isNotEmpty) return place;
    return intent == IntentVocal.recherche ? texte.trim() : null;
  }

  void _choisirService(String kind) {
    setState(() => _rideKind = kind);
  }

  Future<void> _choisirPoint({required bool depart}) async {
    final point = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute<LatLng>(
        builder: (_) => RidePointPickerScreen(
          titre: depart ? 'Choisir le départ' : 'Choisir la destination',
          consigne: depart
              ? 'Déplacez la carte sur votre point de départ.'
              : 'Déplacez la carte sur votre destination.',
          positionInitiale: depart
              ? _departurePoint ?? _centreCarte
              : _destinationPoint ?? _centreCarte,
          couleur: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
    if (!mounted || point == null) return;
    setState(() {
      if (depart) {
        _departurePoint = point;
      } else {
        _destinationPoint = point;
        _destinationLabel = 'Position sélectionnée';
      }
    });
  }

  Future<void> _rechercherCourse() async {
    if (_rechercheEnCours) return;
    _rechercheEnCours = true;
    setState(() {});
    _actionDemarree();
    try {
      if (_destinationPoint == null) {
        await _choisirPoint(depart: false);
        if (!mounted || _destinationPoint == null) return;
      }

      if (_departurePoint == null && !_positionReelle) {
        await _choisirPoint(depart: true);
        if (!mounted || _departurePoint == null) return;
      }
      final depart = _departurePoint ?? _centreCarte;
      final arrivee = _destinationPoint!;
      final destination = RouteContinuation.rideRequest(
        kind: _rideKind,
        departLat: depart.latitude,
        departLon: depart.longitude,
        arriveeLat: arrivee.latitude,
        arriveeLon: arrivee.longitude,
      );
      await requireAuth(
        context,
        action: GatedAction.course,
        destination: destination,
        onAllowed: () => unawaited(_allerNouvelleCourse(destination)),
      );
    } finally {
      _rechercheEnCours = false;
      if (mounted) setState(() {});
    }
  }

  // ── Assistant autonome & protocole nuit ──────────────────────────────

  /// QCM instantané transport : qualifier la demande en un geste, sans
  /// clavier. L'arrivée se trace ensuite sur la carte (écran de commande).
  void _ouvrirQcmTransport() {
    _actionDemarree();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => FeuilleQcm(
        key: const Key('transport_qcm'),
        titre: 'Où allez-vous ?',
        sousTitre:
            'Choisissez votre transport : l\'arrivée se trace ensuite '
            'sur la carte, sans taper un mot.',
        choix: [
          ChoixQcm(
            icone: const TransportAssetImage(
              label: 'Zémidjan',
              semanticLabel: 'Zémidjan',
              size: 34,
              fallbackIcon: Icons.two_wheeler_rounded,
            ),
            couleur: AppColors.amber,
            titre: 'Zémidjan · moto-taxi',
            sousTitre:
                '${_nbGenre(_Genre.zemidjan)} disponible(s) près de vous',
            onTap: () {
              Navigator.pop(ctx);
              unawaited(_allerNouvelleCourse('/ride/new'));
            },
          ),
          ChoixQcm(
            icone: const TransportAssetImage(
              label: 'Tricycle Passagers',
              semanticLabel: 'Cloboto',
              size: 34,
              fallbackIcon: Icons.electric_rickshaw_rounded,
            ),
            couleur: Totem.lagune,
            titre: 'Cloboto · passagers',
            sousTitre: '${_nbGenre(_Genre.cloboto)} disponible(s) près de vous',
            onTap: () {
              Navigator.pop(ctx);
              unawaited(
                _allerNouvelleCourse('/ride/new?kind=tricycle_passenger'),
              );
            },
          ),
          ChoixQcm(
            icone: const TransportAssetImage(
              label: 'Tricycle Fret',
              semanticLabel: 'Kloboto',
              size: 34,
              fallbackIcon: Icons.inventory_2_rounded,
            ),
            couleur: Totem.palmeFonce,
            titre: 'Kloboto · colis',
            sousTitre: '${_nbGenre(_Genre.kloboto)} disponible(s) près de vous',
            onTap: () {
              Navigator.pop(ctx);
              unawaited(_allerNouvelleCourse('/ride/new?kind=tricycle_fret'));
            },
          ),
        ],
      ),
    );
  }

  /// Ouvre l'écran de commande après le protocole nuit éventuel.
  Future<void> _allerNouvelleCourse(String route) async {
    await _protocoleNuit();
    if (!mounted) return;
    unawaited(context.push(route));
  }

  /// Protocole nuit (21 h – 5 h) : propose une fois par session le partage
  /// de position avec le contact de confiance, avant un déplacement
  /// nocturne. Reste silencieux de jour. Ne lève jamais.
  Future<void> _protocoleNuit() async {
    if (_protocoleNuitMontre || !estPeriodeNuit(DateTime.now())) return;
    _protocoleNuitMontre = true;
    final numero = await DistressService.contact();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => FeuilleQcm(
        titre: 'Protocole nuit (21 h – 5 h)',
        sousTitre:
            'Avant de partir, prévenez une personne de confiance : '
            'votre position continuera d\'être suivie pendant la course.',
        choix: [
          if (numero.isNotEmpty)
            ChoixQcm(
              icone: const Icon(Icons.sms_rounded),
              couleur: AppColors.success,
              titre: 'Prévenir mon contact de confiance',
              sousTitre:
                  'SMS prêt avec votre position — marche même sans '
                  'internet.',
              onTap: () {
                Navigator.pop(ctx);
                unawaited(_partagerPositionNuit());
              },
            )
          else
            ChoixQcm(
              icone: const Icon(Icons.contact_page_rounded),
              couleur: AppColors.success,
              titre: 'Enregistrer un contact de confiance',
              sousTitre: 'Une minute suffit, dans le kit de survie.',
              onTap: () {
                Navigator.pop(ctx);
                context.push('/survie');
              },
            ),
          ChoixQcm(
            icone: const Icon(Icons.lock_outline_rounded),
            couleur: Totem.lagune,
            titre: 'Continuer sans partager',
            sousTitre: 'Votre choix : la demande démarre normalement.',
            onTap: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }

  /// Compose le SMS de partage de position (canal hors ligne : le réseau
  /// téléphonique) vers le contact de confiance.
  Future<void> _partagerPositionNuit() async {
    final numero = await DistressService.contact();
    final pos = await DistressService.position();
    final ok = await DistressService.ouvrirSms(
      numero: numero,
      corps: DistressService.composerMessage(
        pos: pos,
        maintenant: DateTime.now(),
      ),
    );
    if (!mounted) return;
    _msg(
      ok
          ? 'SMS prêt : envoyez-le pour partager votre position en direct.'
          : 'Impossible d\'ouvrir les SMS. Votre position reste suivie dans '
                'la course.',
    );
  }

  // ── Actions ──────────────────────────────────────────────────────────────

  void _selectionner(Prestataire p) {
    setState(() => _selectedId = p.id);
    if (_isMapReady) {
      _mapController.move(
        LatLng(p.latitude, p.longitude),
        math.max(_mapController.camera.zoom, 15),
      );
    }
  }

  /// Infos complètes d'un prestataire : compte obligatoire.
  void _voirInfos(Prestataire p) {
    _actionDemarree();
    requireAuth(
      context,
      action: GatedAction.voirInfos,
      onAllowed: () {
        showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          constraints: const BoxConstraints(maxWidth: 640),
          showDragHandle: true,
          useSafeArea: true,
          builder: (_) => ProviderDetailSheet(
            prestataire: p,
            distanceKm: _km(p),
            onItineraire: () => _itineraire(p),
          ),
        );
      },
    );
  }

  Future<void> _itineraire(Prestataire p) async {
    if (_routeEnCours) return;
    setState(() => _routeEnCours = true);
    try {
      // getRoutes ne lève pas : repli sur une ligne droite si OSRM échoue.
      final routes = await _routingService.getRoutes(
        origin: _centreCarte,
        destination: LatLng(p.latitude, p.longitude),
      );
      if (!mounted || routes.isEmpty) return;
      final geom = routes.first.geometry;
      setState(() => _routeGeometry = geom);
      if (_isMapReady && geom.length >= 2) {
        _mapController.fitCamera(
          CameraFit.coordinates(
            coordinates: geom,
            padding: const EdgeInsets.fromLTRB(40, 160, 40, 300),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _routeEnCours = false);
    }
  }

  Future<void> _deconnecter() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Se déconnecter ?'),
        content: const Text(
          'Vous pourrez vous reconnecter à tout moment.',
          style: TextStyle(fontSize: 16),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppTheme.errorColor),
            child: const Text('Se déconnecter'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      if (!await AuthService().signOut()) return;
      if (mounted) _msg('Vous êtes déconnecté.');
    } catch (_) {
      if (mounted) _msg('Déconnexion impossible. Réessayez.');
    }
  }

  // ignore: unused_element
  void _surMenu(String valeur) {
    if (valeur == 'logout') {
      _deconnecter();
    } else {
      context.push(valeur);
    }
  }

  // ── Feuilles (recherche, panne, liste) ──────────────────────────────────

  void _ouvrirPanne() {
    _actionDemarree();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => _FeuilleQuestion(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Assistant MonTotem',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Démarrer la discussion : dites-nous quel véhicule vous '
                'conduisez, répondez à 2 questions, et nous cherchons les '
                'réparateurs disponibles les plus proches de vous.',
                style: TextStyle(
                  fontSize: 15,
                  height: 1.4,
                  color: context.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              _OptionTile(
                icon: const Icon(
                  Icons.assignment_turned_in_outlined,
                  size: 30,
                  color: Totem.lagune,
                ),
                color: AppColors.routeBlue,
                titre: 'Diagnostic guidé',
                sousTitre:
                    'Identifier la panne avec l’assistant étape par étape.',
                onTap: () {
                  Navigator.pop(ctx);
                  context.push('/assistant/panne');
                },
              ),
              const SizedBox(height: 10),
              _OptionTile(
                icon: const Icon(
                  Icons.sos_rounded,
                  size: 30,
                  color: AppColors.emergencyStrong,
                ),
                color: AppColors.emergencyStrong,
                titre: 'Assistance et SOS',
                sousTitre: 'Accéder immédiatement aux urgences disponibles.',
                onTap: () {
                  Navigator.pop(ctx);
                  context.push('/sos');
                },
              ),
              const SizedBox(height: 10),
              _OptionTile(
                icon: const Icon(
                  Icons.local_hospital_outlined,
                  size: 30,
                  color: AppColors.secoursFeu,
                ),
                color: AppColors.secoursFeu,
                titre: 'Services d’urgence',
                sousTitre: 'Police, pompiers, santé et points de secours.',
                onTap: () {
                  Navigator.pop(ctx);
                  context.push('/emergency');
                },
              ),
              const SizedBox(height: 14),
              Text(
                'Ou choisir directement votre véhicule :',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: context.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              for (final e in _vehiculesPanne.entries) ...[
                _OptionTile(
                  icon: TransportAssetImage(
                    code: e.key == 'tricycle' ? 'KLOBOTO_FRET' : null,
                    semanticLabel: e.value.label,
                    size: 30,
                    color: Totem.laterite,
                    fallbackIcon: e.value.icon,
                  ),
                  color: _Genre.depanneur.color,
                  titre: e.value.label,
                  sousTitre: _isLoading
                      ? 'Recherche…'
                      : '${_nbPanne(e.key)} dépanneur(s) disponible(s)',
                  onTap: () {
                    Navigator.pop(ctx);
                    unawaited(_lancerDepannage(e.key));
                  },
                ),
                const SizedBox(height: 10),
              ],
              const SizedBox(height: 4),
              _OptionTile(
                icon: const TransportAssetImage(
                  code: 'ZEM_MOTO',
                  semanticLabel: 'Zémidjan',
                  size: 30,
                ),
                color: _Genre.zemidjan.color,
                titre: 'Démarrer une course',
                sousTitre:
                    'Zémidjan, cloboto ou kloboto : le plus proche '
                    'vient à vous.',
                onTap: () {
                  Navigator.pop(ctx);
                  _ouvrirQcmTransport();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── UI : accueil plein écran (zéro-friction) ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final nuit = estPeriodeNuit(DateTime.now());
    // Divulgation progressive : UN SEUL objectif météo à la fois. Tant
    // qu'une alerte (orage, pluie, vent) est active, la pilule discrète
    // s'efface — l'alerte reste la seule voix de la météo.
    final alerteMeteoActive = context.watch<WeatherProvider>().alerte != null;
    return ClientShell(
      index: 0,
      onSelect: _aller,
      items: const [
        ClientNavItem(
          label: 'Accueil',
          icon: Icons.explore_outlined,
          selectedIcon: Icons.explore_rounded,
        ),
        ClientNavItem(
          label: 'Mes activités',
          icon: Icons.receipt_long_outlined,
          selectedIcon: Icons.receipt_long_rounded,
        ),
        ClientNavItem(
          label: 'Compte',
          icon: Icons.person_outline_rounded,
          selectedIcon: Icons.person_rounded,
        ),
      ],
      body: LayoutBuilder(
        builder: (context, constraints) {
          final safeTop = MediaQuery.paddingOf(context).top;
          final maxSheetExtent = (1 - safeTop / constraints.maxHeight)
              .clamp(0.26, 0.78)
              .toDouble();
          return Stack(
            children: [
              Positioned.fill(child: RepaintBoundary(child: _carte(context))),
              Positioned.fill(
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_isLoading || _courseLoading || _routeEnCours)
                          const LinearProgressIndicator(minHeight: 3),
                        KeyedSubtree(
                          key: const Key('map_home_header'),
                          child: _entete(context),
                        ),
                        if (_course != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: _courseActive(context),
                          )
                        else if (_courseError != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: MapStatusBanner(
                              message: _courseError!,
                              isError: true,
                              onRetry: () => unawaited(_chargerCourse()),
                            ),
                          ),
                        if (_providersError != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 360,
                                ),
                                child: MapStatusBanner(
                                  message: _providersError!,
                                  isError: true,
                                  onRetry: () => unawaited(_chargerDonnees()),
                                ),
                              ),
                            ),
                          )
                        else if (_providersLoaded && _visibles.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 360,
                                ),
                                child: MapStatusBanner(
                                  message: context.tr('emptyProviders'),
                                  isError: false,
                                ),
                              ),
                            ),
                          ),
                        if (_banniereVisible) ...[
                          const SizedBox(height: 8),
                          KeyedSubtree(
                            key: const Key('map_home_banners'),
                            child: Align(
                              alignment: Alignment.topLeft,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 320,
                                ),
                                child: Material(
                                  color: Theme.of(context).colorScheme.surface
                                      .withValues(alpha: 0.96),
                                  borderRadius: BorderRadius.circular(20),
                                  child: ExpansionTile(
                                    key: const PageStorageKey<String>(
                                      'map_home_status_panel',
                                    ),
                                    leading: Icon(
                                      Icons.info_outline_rounded,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                    ),
                                    title: Text(
                                      _libellePosition(context),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    collapsedShape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    children: [
                                      SizedBox(
                                        height: 180,
                                        child: SingleChildScrollView(
                                          padding: const EdgeInsets.fromLTRB(
                                            12,
                                            0,
                                            12,
                                            12,
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              if (!alerteMeteoActive &&
                                                  _positionReelle)
                                                Align(
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  child: FittedBox(
                                                    alignment:
                                                        Alignment.centerLeft,
                                                    fit: BoxFit.scaleDown,
                                                    child: LiveWeatherChip(
                                                      position: _centreCarte,
                                                    ),
                                                  ),
                                                ),
                                              if (_positionReelle)
                                                WeatherAlertBanner(
                                                  key: ValueKey<String>(
                                                    'meteo-${_centreCarte.latitude.toStringAsFixed(2)}'
                                                    '-${_centreCarte.longitude.toStringAsFixed(2)}',
                                                  ),
                                                  position: _centreCarte,
                                                ),
                                              if (nuit) _piluleNuit(context),
                                              if (!_positionReelle)
                                                _piluleGps(context),
                                              if (_etaZemidjan != null)
                                                _piluleEta(context),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const BandeauHorsLigne(),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              AnimatedBuilder(
                animation: _sheetController,
                builder: (context, _) {
                  final extent = _sheetController.isAttached
                      ? _sheetController.size
                      : 0.40;
                  final sheetTop = constraints.maxHeight * (1 - extent);
                  final positionTop = (sheetTop - 68)
                      .clamp(0, constraints.maxHeight - 56)
                      .toDouble();
                  return Positioned(
                    left: 16,
                    top: positionTop,
                    child: FloatingActionButton(
                      heroTag: 'ma_position',
                      tooltip: context.tr('clientLocateMeSemantics'),
                      backgroundColor: Totem.sable,
                      foregroundColor: Totem.lagune,
                      elevation: 4,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      onPressed: () => _localiser(message: true),
                      child: const Icon(Icons.my_location_rounded),
                    ),
                  );
                },
              ),
              DraggableScrollableSheet(
                controller: _sheetController,
                initialChildSize: 0.40,
                minChildSize: 0.26,
                maxChildSize: maxSheetExtent,
                snap: true,
                snapSizes: [0.40, maxSheetExtent],
                builder: (sheetContext, scrollController) {
                  return ServicesSheet(
                    key: const Key('map_home_services_sheet'),
                    scrollController: scrollController,
                    departureLabel: _departurePoint == null
                        ? _positionReelle
                              ? context.tr('planetLocationGps')
                              : context.tr('mapChooseDeparture')
                        : context.tr('mapChosenPosition'),
                    destinationLabel:
                        _destinationLabel ?? context.tr('mapChooseDestination'),
                    selectedKind: _rideKind,
                    isListening: _ecouteEnCours,
                    onDepartureTap: () =>
                        unawaited(_choisirPoint(depart: true)),
                    onDestinationTap: () =>
                        unawaited(_choisirPoint(depart: false)),
                    onVoice: () => unawaited(_ecouter()),
                    onSearch: () => unawaited(_rechercherCourse()),
                    onZemidjan: () => _choisirService('zemidjan'),
                    onCloboto: () => _choisirService('tricycle_passenger'),
                    onKloboto: () => _choisirService('tricycle_fret'),
                    onRepair: _ouvrirPanne,
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  /// Onglet 0 : on reste et on rafraîchit (une course peut avoir évolué).
  /// Onglets 1 et 2 : navigation vers Mes courses / Profil.
  void _aller(int i) {
    if (i == 0) {
      // Retour à l'accueil : la bannière contextuelle réapparaît.
      setState(() => _banniereVisible = true);
      unawaited(_chargerCourse());
      return;
    }
    context.go(i == 1 ? '/mes-demandes' : '/account');
  }

  /// Profil à gauche et ville centrée.
  Widget _entete(BuildContext context) {
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          ClientAvatar(radius: 20, onTap: () => context.push('/account')),
          const SizedBox(width: 8),
          Expanded(
            child: Center(
              child: Material(
                color: AppColors.surfaceLight,
                shape: const StadiumBorder(),
                elevation: 2,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.location_on_rounded,
                        size: 18,
                        color: AppColors.inkLight,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _libellePosition(context),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.inkLight,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            key: const Key('assistant_emergency_entry'),
            onPressed: () => context.push('/sos'),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.emergencyStrong,
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            icon: const Icon(Icons.emergency_rounded, size: 19),
            label: Text(
              context.tr('mapEmergencyAccess'),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  /// Fine pilule « sécurité nuit » (de 21 h à 5 h) : fait partie de la
  /// bannière contextuelle, effacée par _actionDemarree.
  Widget _piluleNuit(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Material(
        color: Totem.nuit.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(99),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              const Icon(
                Icons.dark_mode_rounded,
                size: 16,
                color: Totem.lagunePale,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Mode nuit : restez visible et partagez votre course.',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white.withValues(alpha: 0.95),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// État GPS de la carte, avec nouvelle tentative tant qu’aucun fix réel n’existe.
  Widget _piluleGps(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(99),
        elevation: 2,
        shadowColor: Colors.black26,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Semantics(
            liveRegion: true,
            label: context.tr('clientLocationStatusSemantics'),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_localisationEnCours)
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.primary,
                    ),
                  )
                else
                  Icon(
                    _erreurLocalisation == null
                        ? Icons.location_searching_rounded
                        : Icons.location_off_rounded,
                    size: 20,
                    color: _erreurLocalisation == null
                        ? scheme.primary
                        : scheme.error,
                  ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    _libellePosition(context),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (!_localisationEnCours)
                  IconButton(
                    tooltip: context.tr('clientRetryLocationSemantics'),
                    onPressed: () => unawaited(_localiser(message: true)),
                    constraints: const BoxConstraints.tightFor(
                      width: 48,
                      height: 48,
                    ),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Rappel ETA du zémidjan disponible le plus proche (si aucun, rien).
  Widget _piluleEta(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final eta = _etaZemidjan;
    if (eta == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(99),
        elevation: 2,
        shadowColor: Colors.black26,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const TransportAssetImage(
                code: 'ZEM_MOTO',
                semanticLabel: 'Zémidjan',
                size: 18,
              ),
              const SizedBox(width: 6),
              Text(
                'Zémidjan à ~$eta min',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Recherche universelle, avec loupe et commande vocale indépendantes.
  // ignore: unused_element
  Widget _barreCommande(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const label = 'Où allez-vous ou de quel service avez-vous besoin ?';
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: scheme.surface,
        shape: const StadiumBorder(),
        elevation: 2,
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: _ouvrirPanne,
                  customBorder: const StadiumBorder(),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16, right: 4),
                    child: Row(
                      children: [
                        Icon(
                          Icons.search_rounded,
                          size: 23,
                          color: scheme.onSurface,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.15,
                              fontWeight: FontWeight.w600,
                              color: context.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Tooltip(
                message: _ecouteEnCours
                    ? 'Arrêter la commande vocale'
                    : 'Rechercher par la voix',
                child: InkWell(
                  onTap: _ecouter,
                  customBorder: const CircleBorder(),
                  child: SizedBox.square(
                    dimension: 52,
                    child: Center(
                      child: CircleAvatar(
                        radius: 21,
                        backgroundColor: _ecouteEnCours
                            ? AppColors.successText
                            : scheme.primary,
                        child: Icon(
                          _ecouteEnCours
                              ? Icons.stop_rounded
                              : Icons.mic_rounded,
                          size: 21,
                          color: scheme.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }

  /// Bannière d'état + carte chauffeur quand une course est active.
  /// Vert « confirmé » / ambre « en attente » : textes AAA uniquement.
  Widget _courseActive(BuildContext context) {
    final ride = _course!;
    final enAttente = ride.status == RideStatus.requested;
    final String libelle = switch (ride.status) {
      RideStatus.requested => context.tr('activeRideRequested'),
      RideStatus.accepted => context.tr('activeRideAccepted'),
      RideStatus.arrived => context.tr('activeRideArrived'),
      RideStatus.inProgress => context.tr('activeRideInProgress'),
      RideStatus.verifying => context.tr('activeRideVerifying'),
      _ => context.tr('activeRideInProgress'),
    };
    final Color texte = enAttente ? AppColors.amberText : AppColors.successText;
    final Color aplat = enAttente ? AppColors.amber : AppColors.success;

    return ClientCard(
      color: aplat.withValues(alpha: 0.10),
      borderColor: aplat.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                enAttente ? Icons.schedule_rounded : Icons.check_circle_rounded,
                size: 22,
                color: texte,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  libelle,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: texte,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: aplat.withValues(alpha: 0.16),
                child: TransportAssetImage(
                  code: ride.kind.code,
                  semanticLabel: ride.kind.libelle,
                  size: 24,
                  color: texte,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ride.providerName ?? context.tr('activeRideProvider'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${context.tr('activeRideFare')} ${ride.fareFcfa} FCFA',
                      style: TextStyle(
                        fontSize: 13.5,
                        color: context.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => context.push('/rides/${ride.id}'),
              icon: const Icon(Icons.navigation_rounded, size: 20),
              label: Text(
                context.tr('activeRideFollow').toUpperCase(),
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _carte(BuildContext context) {
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        initialCenter: _centreCarte,
        initialZoom: AppConstants.defaultZoom,
        onMapReady: () {
          _isMapReady = true;
          if (_positionReelle) {
            _mapController.move(_centreCarte, AppConstants.defaultZoom);
          }
        },
        onTap: (_, _) {
          if (_selectedId != null) setState(() => _selectedId = null);
        },
      ),
      children: [
        const TuilesMonTotem(showAttribution: true),
        if (_routeGeometry.length >= 2) createPolylineLayer(_routeGeometry),
        MarkerLayer(markers: _markers()),
      ],
    );
  }

  List<Marker> _markers() {
    return [
      if (_positionReelle)
        Marker(
          point: _centreCarte,
          width: 48,
          height: 48,
          child: const _UserDot(),
        ),
      ..._visibles.map((p) {
        final sel = p.id == _selectedId;
        const taille = 44.0;
        return Marker(
          point: LatLng(p.latitude, p.longitude),
          width: taille,
          height: taille,
          child: GestureDetector(
            onTap: () => _voirInfos(p),
            child: _ProviderMarker(
              genre: _genreDe(p),
              prestataire: p,
              disponible: p.disponible,
              selected: sel,
            ),
          ),
        );
      }),
    ];
  }

  /// ETA du zémidjan disponible le plus proche (null si aucun).
  int? get _etaZemidjan {
    final zs =
        _dansRayon
            .where((p) => _genreDe(p) == _Genre.zemidjan && p.disponible)
            .toList()
          ..sort((a, b) => _km(a).compareTo(_km(b)));
    if (zs.isEmpty) return null;
    return _eta(_km(zs.first));
  }
}

// ----------------------------------------------------------------------------
// Widgets
// ----------------------------------------------------------------------------

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.icon,
    required this.color,
    required this.titre,
    required this.sousTitre,
    required this.onTap,
  });

  /// Illustration métier ou transport du fournisseur.
  final Widget icon;
  final Color color;
  final String titre;
  final String sousTitre;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Center(child: icon),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titre,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  sousTitre,
                  style: TextStyle(
                    fontSize: 14.5,
                    color: context.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
    );
  }
}

class _UserDot extends StatelessWidget {
  const _UserDot();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Totem.lagunePale.withValues(alpha: 0.2),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: Totem.lagunePale,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.surfaceLight, width: 3),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProviderMarker extends StatelessWidget {
  const _ProviderMarker({
    required this.genre,
    required this.prestataire,
    required this.disponible,
    required this.selected,
  });

  final _Genre genre;
  final Prestataire prestataire;
  final bool disponible;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ring = disponible ? genre.color : AppColors.textSecondaryLight;
    return MapMarkerBadge(
      icon: MetierOrTransportIcon(
        prestataire.metier,
        code: prestataire.kind,
        size: 24,
        color: AppColors.inkLight,
        transportFallbackIcon: Icons.directions_transit_rounded,
      ),
      background: selected ? ring : AppColors.brandYellow,
    );
  }
}
