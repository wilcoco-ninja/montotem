// lib/features/map/presentation/map_home_screen.dart
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/app_constants.dart';

import 'package:montotem/features/weather/presentation/weather_alert_banner.dart';

import '../../../core/safety/protocole_nuit.dart';
import '../../../core/services/distress_service.dart';
import '../../../core/services/routing_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_ui.dart';
import '../../../core/widgets/client_ui.dart';
import '../../../core/theme/totem_icons.dart';
import '../../../core/theme/totem_palette.dart';
import '../domain/commande_vocale.dart';
import '../../rides/data/ride_service.dart';
import '../../rides/domain/ride_model.dart';
import '../../auth/data/location_service.dart';
import '../../auth/data/matching_service.dart';
import '../../tracking/domain/prestataire_model.dart' hide iconePourMetier;
import 'widgets/auth_gate_sheet.dart';
import 'widgets/feuille_qcm.dart';
import 'widgets/provider_detail_sheet.dart';
import 'widgets/route_overlay.dart';

// ----------------------------------------------------------------------------
// Catégories
// ----------------------------------------------------------------------------

enum _Cat { tous, zemidjan, cloboto, kloboto, depannage }

enum _Genre { zemidjan, cloboto, kloboto, depanneur }

extension on _Genre {
  String get label => switch (this) {
    _Genre.zemidjan => 'Zémidjan',
    _Genre.cloboto => 'Cloboto',
    _Genre.kloboto => 'Kloboto',
    _Genre.depanneur => 'Dépanneur',
  };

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

  /// Encre lisible SUR un aplat de [color] (disques pleins, marqueurs
  /// sélectionnés). Additif — vise ≥ 4,5:1 sur son aplat.
  Color get onColor => switch (this) {
    _Genre.zemidjan => Totem.onSafran,
    _Genre.cloboto => Totem.onLagune,
    _Genre.kloboto => Totem.onLagune,
    _Genre.depanneur => Totem.onLaterite,
  };

  /// Pictogramme Totem dédié (même iconographie que l'accueil, le
  /// sélecteur de course et les métiers prestataire).
  TotemGlyph get glyphe => switch (this) {
    _Genre.zemidjan => TotemGlyph.zemidjan,
    _Genre.cloboto => TotemGlyph.clobotoPassager,
    _Genre.kloboto => TotemGlyph.klobotoColis,
    _Genre.depanneur => TotemGlyph.depannage,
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
  final RoutingService _routingService = RoutingService();
  final LocationService _locationService = LocationService();
  final MatchingService _matchingService = MatchingService();

  StreamSubscription<AuthState>? _authSub;

  LatLng _userPosition = const LatLng(
    AppConstants.initialLatitude,
    AppConstants.initialLongitude,
  );
  bool _positionReelle = false;
  bool _isMapReady = false;
  bool _isLoading = true;
  bool _routeEnCours = false;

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

  /// Reconnaissance vocale de la barre « Où allez-vous ou de quoi avez-vous
  /// besoin ? » (accueil zéro-friction) : micro initialisé à la demande.
  final stt.SpeechToText _parole = stt.SpeechToText();

  /// Vrai pendant l'écoute : le bouton micro bascule en « arrêter ».
  bool _ecouteEnCours = false;

  /// Protocole nuit déjà proposé dans cette session (une seule fois).
  bool _protocoleNuitMontre = false;

  List<Prestataire> _tous = [];
  List<Prestataire> _dansRayon = [];
  List<Prestataire> _visibles = [];
  List<LatLng> _routeGeometry = const [];

  /// id prestataire -> types de véhicules (RPC publique provider_vehicle_map).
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
      unawaited(_chargerDonnees(silencieux: true));
      unawaited(_chargerCourse());
    });
    // Course active : bannière d'accueil.
    unawaited(_chargerCourse());
  }

  @override
  void dispose() {
    _authSub?.cancel();
    if (_ecouteEnCours) unawaited(_parole.stop());
    _mapController.dispose();
    super.dispose();
  }

  // ── Données ──────────────────────────────────────────────────────────────

  Future<void> _chargerDonnees({bool silencieux = false}) async {
    if (!silencieux) {
      setState(() => _isLoading = true);
    }
    try {
      final resultats = await Future.wait([
        _matchingService.obtenirPourCarte(),
        _chargerVehicules(),
      ]);
      if (!mounted) return;
      setState(() {
        _tous = resultats[0] as List<Prestataire>;
        _vehicules = resultats[1] as Map<String, List<String>>;
        _recalculer();
      });
    } catch (_) {
      if (mounted) {
        _msg('Impossible de charger la carte. Vérifiez votre connexion.');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Course active du client pour la bannière d'accueil.
  /// Ne lève jamais : en cas d'échec, pas de bannière (rechargée au
  /// pull-to-refresh, à chaque retour sur l'accueil et à chaque changement
  /// d'authentification).
  Future<void> _chargerCourse() async {
    try {
      final course = await _rideService.courseActiveClient();
      if (!mounted) return;
      setState(() => _course = course);
    } on RideException {
      if (!mounted) return;
      setState(() => _course = null);
    } catch (_) {
      if (!mounted) return;
      setState(() => _course = null);
    }
  }

  /// Ne lève jamais : sans cette RPC, les filtres montrent simplement tout.
  Future<Map<String, List<String>>> _chargerVehicules() async {
    try {
      final data =
          await Supabase.instance.client.rpc('provider_vehicle_map') as List;
      return {
        for (final row in data.whereType<Map<String, dynamic>>())
          '${row['provider_id']}':
              (row['vehicle_types'] as List?)?.map((e) => '$e').toList() ??
              const <String>[],
      };
    } catch (_) {
      return const {};
    }
  }

  /// Ne lève jamais : sans GPS on garde la position de repli (Cotonou).
  Future<void> _localiser({bool message = false}) async {
    try {
      final pos = await _locationService.getCurrentLocation();
      if (!mounted) return;
      setState(() {
        _userPosition = LatLng(pos.latitude, pos.longitude);
        _positionReelle = true;
        _recalculer();
      });
      if (_isMapReady) {
        _mapController.move(_userPosition, AppConstants.defaultZoom);
      }
    } on LocationPermissionException catch (e) {
      if (message && mounted) _msg(e.message);
    } catch (_) {
      if (message && mounted) {
        _msg('Impossible de vous localiser. Activez le GPS.');
      }
    }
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
    _userPosition,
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

  void _choisirCat(_Cat c) {
    _actionDemarree();
    setState(() {
      _cat = c;
      _vehiculePanne = null;
      _seulementDispos = false;
      _selectedId = null;
      _routeGeometry = const [];
      _recalculer();
    });
  }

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
        'Aucun dépanneur disponible pour ce véhicule pour le moment. '
        'Il y en aura bientôt davantage autour de vous.',
      );
    }
  }

  // ── Commande vocale ──────────────────────────────────────────────────────

  /// Efface la bannière contextuelle dès qu'une action démarre (spéc
  /// « accueil zéro-friction »). Réapparaît au retour sur l'accueil.
  void _actionDemarree() {
    if (_banniereVisible) setState(() => _banniereVisible = false);
  }

  /// Livraison : filtre kloboto (fret) autour de l'utilisateur.
  void _lancerLivraison() {
    _choisirCat(_Cat.kloboto);
    if (_visibles.isEmpty) {
      _msg('Aucun kloboto disponible pour une livraison pour le moment.');
    }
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
    switch (interpreterVocal(texte)) {
      case IntentVocal.zemidjan:
        _choisirCat(_Cat.zemidjan);
      case IntentVocal.cloboto:
        _choisirCat(_Cat.cloboto);
      case IntentVocal.kloboto:
        _choisirCat(_Cat.kloboto);
      case IntentVocal.depannage:
        _ouvrirPanne();
      case IntentVocal.urgence:
        context.push('/emergency');
      case IntentVocal.recherche:
        _ouvrirRecherche();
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
        titre: 'Où allez-vous ?',
        sousTitre:
            'Choisissez votre transport : l\'arrivée se trace ensuite '
            'sur la carte, sans taper un mot.',
        choix: [
          ChoixQcm(
            icone: const TotemIcon(
              TotemGlyph.zemidjan,
              size: 28,
              color: AppColors.amberText,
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
            icone: const TotemIcon(
              TotemGlyph.clobotoPassager,
              size: 28,
              color: Totem.lagune,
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
            icone: const TotemIcon(
              TotemGlyph.klobotoColis,
              size: 28,
              color: Totem.palmeFonce,
            ),
            couleur: Totem.palmeFonce,
            titre: 'Kloboto · colis',
            sousTitre: '${_nbGenre(_Genre.kloboto)} disponible(s) près de vous',
            onTap: () {
              Navigator.pop(ctx);
              unawaited(_allerNouvelleCourse('/ride/new?kind=tricycle_fret'));
            },
          ),
          ChoixQcm(
            icone: const Icon(Icons.apps_rounded),
            couleur: Theme.of(ctx).colorScheme.primary,
            titre: 'Voir tout le monde autour de moi',
            sousTitre: '${_visibles.length} prestataire(s) au total',
            onTap: () {
              Navigator.pop(ctx);
              _ouvrirListe();
            },
          ),
        ],
      ),
    );
  }

  /// QCM instantané livraison : commander un kloboto, le repérer sur la
  /// carte, ou diagnostiquer une panne de tricycle.
  void _ouvrirQcmLivraison() {
    _actionDemarree();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => FeuilleQcm(
        titre: 'Quelle livraison ?',
        sousTitre:
            'Le kloboto transporte vos marchandises. Qualifiez votre '
            'besoin en un geste.',
        choix: [
          ChoixQcm(
            icone: const TotemIcon(
              TotemGlyph.klobotoColis,
              size: 28,
              color: Totem.palmeFonce,
            ),
            couleur: Totem.palmeFonce,
            titre: 'Commander une livraison',
            sousTitre: 'Départ et arrivée à tracer sur la carte, prix fixe.',
            onTap: () {
              Navigator.pop(ctx);
              unawaited(_allerNouvelleCourse('/ride/new?kind=tricycle_fret'));
            },
          ),
          ChoixQcm(
            icone: const Icon(Icons.travel_explore_rounded),
            couleur: Totem.lagune,
            titre: 'Kloboto autour de moi',
            sousTitre:
                '${_nbGenre(_Genre.kloboto)} disponible(s) · le plus proche '
                'sera sélectionné',
            onTap: () {
              Navigator.pop(ctx);
              _lancerLivraison();
            },
          ),
          ChoixQcm(
            icone: const TotemIcon(
              TotemGlyph.depannage,
              size: 28,
              color: Totem.laterite,
            ),
            couleur: Totem.laterite,
            titre: 'Mon kloboto est en panne',
            sousTitre: 'Diagnostic rapide et dépanneurs disponibles.',
            onTap: () {
              Navigator.pop(ctx);
              _ouvrirPanne();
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
        origin: _userPosition,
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
      await Supabase.instance.client.auth.signOut();
      if (mounted) _msg('Vous êtes déconnecté.');
    } catch (_) {
      if (mounted) _msg('Déconnexion impossible. Réessayez.');
    }
  }

  void _surMenu(String valeur) {
    if (valeur == 'logout') {
      _deconnecter();
    } else {
      context.push(valeur);
    }
  }

  // ── Feuilles (recherche, panne, liste) ──────────────────────────────────

  void _ouvrirRecherche() {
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
                'Que cherchez-vous ?',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              _OptionTile(
                icon: const TotemIcon(TotemGlyph.zemidjan, size: 30),
                color: _Genre.zemidjan.color,
                titre: 'Zémidjan',
                sousTitre:
                    '${_nbGenre(_Genre.zemidjan)} disponible(s) près '
                    'de vous',
                onTap: () {
                  Navigator.pop(ctx);
                  _choisirCat(_Cat.zemidjan);
                },
              ),
              const SizedBox(height: 10),
              _OptionTile(
                icon: const TotemIcon(TotemGlyph.clobotoPassager, size: 30),
                color: _Genre.cloboto.color,
                titre: 'Cloboto (passagers)',
                sousTitre:
                    '${_nbGenre(_Genre.cloboto)} disponible(s) près '
                    'de vous',
                onTap: () {
                  Navigator.pop(ctx);
                  _choisirCat(_Cat.cloboto);
                },
              ),
              const SizedBox(height: 10),
              _OptionTile(
                icon: const TotemIcon(TotemGlyph.klobotoColis, size: 30),
                color: _Genre.kloboto.color,
                titre: 'Kloboto (colis, marchandises)',
                sousTitre:
                    '${_nbGenre(_Genre.kloboto)} disponible(s) près '
                    'de vous',
                onTap: () {
                  Navigator.pop(ctx);
                  _choisirCat(_Cat.kloboto);
                },
              ),
              const SizedBox(height: 10),
              _OptionTile(
                icon: const TotemIcon(TotemGlyph.depannage, size: 30),
                color: _Genre.depanneur.color,
                titre: 'Dépannage express',
                sousTitre: 'Moto, voiture, camion ou kloboto en panne',
                onTap: () {
                  Navigator.pop(ctx);
                  _ouvrirPanne();
                },
              ),
              const SizedBox(height: 10),
              _OptionTile(
                icon: Icon(
                  Icons.apps_rounded,
                  size: 30,
                  color: Theme.of(ctx).colorScheme.primary,
                ),
                color: Theme.of(ctx).colorScheme.primary,
                titre: 'Voir tout le monde autour de moi',
                sousTitre: '${_visibles.length} prestataire(s) au total',
                onTap: () {
                  Navigator.pop(ctx);
                  _ouvrirListe();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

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
                'Quel véhicule est en panne ?',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Nous affichons les dépanneurs disponibles les plus proches '
                'de vous, pour une réparation express.',
                style: TextStyle(
                  fontSize: 15,
                  height: 1.4,
                  color: context.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              // Diagnostic rapide SOS : véhicule → type de panne → devis
              // garanti, en 4 étapes guidées.
              _OptionTile(
                icon: const TotemIcon(
                  TotemGlyph.sos,
                  size: 30,
                  color: AppColors.emergencyStrong,
                ),
                color: AppColors.emergency,
                titre: 'Diagnostic rapide SOS',
                sousTitre:
                    'Je signale mon véhicule et ma panne, avec devis garanti.',
                onTap: () {
                  Navigator.pop(ctx);
                  context.push('/assistant/panne');
                },
              ),
              const SizedBox(height: 14),
              Text(
                'Ou choisir directement un type de véhicule :',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: context.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              for (final e in _vehiculesPanne.entries) ...[
                _OptionTile(
                  icon: Icon(e.value.icon, size: 30, color: Totem.laterite),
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
            ],
          ),
        ),
      ),
    );
  }

  void _ouvrirListe() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        minChildSize: 0.35,
        maxChildSize: 0.95,
        builder: (ctx, controller) {
          if (_visibles.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Rien à proximité pour le moment.',
                  style: TextStyle(fontSize: 16),
                ),
              ),
            );
          }
          return ListView.separated(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
            itemCount: _visibles.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (ctx, i) {
              final p = _visibles[i];
              final g = _genreDe(p);
              final km = _km(p);
              return ListTile(
                leading: CircleAvatar(
                  backgroundColor: g.color,
                  foregroundColor: g.onColor,
                  child: TotemIcon(g.glyphe, size: 24, color: g.onColor),
                ),
                title: Text(
                  _titre(p),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  '${km.toStringAsFixed(1)} km · ≈ ${_eta(km)} min'
                  ' · ${p.disponible ? 'Disponible' : 'Indisponible'}',
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _voirInfos(p);
                },
              );
            },
          );
        },
      ),
    );
  }

  /// Un visiteur ne voit jamais le nom : seulement le type de prestataire.
  String _titre(Prestataire p) =>
      _connecte ? p.nomAffiche : '${_genreDe(p).label} près de vous';

  // ── UI : accueil plein écran (zéro-friction) ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final nuit = estPeriodeNuit(DateTime.now());
    // Les FAB (ma position, SOS) flottent juste au-dessus de la zone basse ;
    // la carte course active les fait monter pour ne jamais les recouvrir.
    final double fabsBas = _course != null ? 356.0 : 172.0;
    return ClientShell(
      index: 0,
      onSelect: _aller,
      items: const [
        ClientNavItem(
          label: 'Accueil',
          icon: Icons.home_outlined,
          selectedIcon: Icons.home_rounded,
        ),
        ClientNavItem(
          label: 'Mes courses',
          icon: Icons.receipt_long_outlined,
          selectedIcon: Icons.receipt_long_rounded,
        ),
        ClientNavItem(
          label: 'Profil',
          icon: Icons.person_outline_rounded,
          selectedIcon: Icons.person_rounded,
        ),
      ],
      body: Stack(
        children: [
          // Carte 100 % plein écran : tout le contenu flotte dessus.
          Positioned.fill(child: _carte()),
          if (_isLoading || _routeEnCours)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(child: LinearProgressIndicator(minHeight: 3)),
            ),
          Positioned(
            right: 12,
            bottom: fabsBas,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FloatingActionButton.small(
                  heroTag: 'map_home_locate',
                  tooltip: 'Ma position',
                  onPressed: () => _localiser(message: true),
                  child: const Icon(Icons.my_location_rounded),
                ),
                const SizedBox(height: 10),
                _sosFab(context),
              ],
            ),
          ),
          Positioned.fill(
            child: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: _entete(context),
                  ),
                  // Bannière contextuelle (météo, sécurité nuit) : s'efface
                  // dès qu'une action démarre, revient au retour accueil.
                  if (_banniereVisible) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: WeatherAlertBanner(
                        key: ValueKey<String>(
                          'meteo-${_userPosition.latitude.toStringAsFixed(2)}'
                          '-${_userPosition.longitude.toStringAsFixed(2)}',
                        ),
                        position: _userPosition,
                      ),
                    ),
                    if (nuit) _piluleNuit(context),
                  ],
                  if (!_positionReelle) _piluleGps(context),
                  if (_etaZemidjan != null) _piluleEta(context),
                  const Spacer(),
                  _zoneBasse(context),
                ],
              ),
            ),
          ),
        ],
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
    context.go(i == 1 ? '/rides' : '/account');
  }

  /// En-tête minimaliste flottant sur la carte : logo discret à gauche,
  /// icône circulaire de compte à droite (profil, contacts d'urgence,
  /// paramètres).
  Widget _entete(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Material(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(14),
          elevation: 2,
          shadowColor: Colors.black26,
          child: const Padding(
            padding: EdgeInsets.all(7),
            child: TotemIcon(TotemGlyph.mark, size: 24),
          ),
        ),
        const Spacer(),
        _avatar(context),
      ],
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

  /// Indicateur visuel de centrage GPS : preuve que la carte se cale sur la
  /// position réelle (disparaît dès la première position acquise).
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
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 8),
              const Text(
                'Centrage sur votre position GPS…',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ],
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
              Icon(Icons.two_wheeler_rounded, size: 16, color: scheme.primary),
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

  /// Zone basse ergonomie pouce : carte course active, actions rapides,
  /// barre de commande flottante, attribution OpenStreetMap.
  Widget _zoneBasse(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_course != null) ...[
            _courseActive(context),
            const SizedBox(height: 10),
          ],
          _actionsRapides(context),
          const SizedBox(height: 10),
          _barreCommande(context),
          const SizedBox(height: 5),
          Text(
            '© OpenStreetMap contributors',
            style: TextStyle(fontSize: 9.5, color: context.textSecondary),
          ),
        ],
      ),
    );
  }

  /// 4 boutons d'action rapide larges : Transport, Dépannage, Livraison,
  /// Urgence. Le rouge d'urgence reste réservé au FAB SOS (règle visuelle).
  Widget _actionsRapides(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _actionRapide(
            context,
            icone: const TotemIcon(
              TotemGlyph.zemidjan,
              size: 20,
              color: AppColors.amberText,
            ),
            teinte: AppColors.amber.withValues(alpha: 0.16),
            label: 'Transport',
            onTap: _ouvrirQcmTransport,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _actionRapide(
            context,
            icone: const TotemIcon(
              TotemGlyph.depannage,
              size: 20,
              color: Totem.laterite,
            ),
            teinte: Totem.laterite.withValues(alpha: 0.14),
            label: 'Dépannage',
            onTap: _ouvrirPanne,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _actionRapide(
            context,
            icone: const TotemIcon(
              TotemGlyph.klobotoColis,
              size: 20,
              color: Totem.palmeFonce,
            ),
            teinte: Totem.palmeFonce.withValues(alpha: 0.14),
            label: 'Livraison',
            onTap: _ouvrirQcmLivraison,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _actionRapide(
            context,
            icone: const Icon(
              Icons.emergency_rounded,
              size: 20,
              color: Totem.lagune,
            ),
            teinte: Totem.lagune.withValues(alpha: 0.12),
            label: 'Urgence',
            onTap: () => context.push('/emergency'),
          ),
        ),
      ],
    );
  }

  /// Bouton d'action rapide : pastille teintée + libellé, sur carte surface
  /// flottante (lisible sur la carte, thème Totem inchangé).
  Widget _actionRapide(
    BuildContext context, {
    required Widget icone,
    required Color teinte,
    required String label,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        elevation: 2,
        shadowColor: Colors.black26,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: teinte,
                    shape: BoxShape.circle,
                  ),
                  child: Center(child: icone),
                ),
                const SizedBox(height: 5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Barre de recherche/commande flottante unique avec micro proéminent
  /// pour la commande vocale (français, mots-clés MonTotem).
  Widget _barreCommande(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(99),
      elevation: 3,
      shadowColor: Colors.black26,
      child: InkWell(
        onTap: _ouvrirRecherche,
        customBorder: const StadiumBorder(),
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              const SizedBox(width: 18),
              Icon(Icons.search_rounded, size: 24, color: scheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Où allez-vous ou de quoi avez-vous besoin ?',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    color: context.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.all(8),
                child: InkWell(
                  onTap: _ecouter,
                  customBorder: const CircleBorder(),
                  child: CircleAvatar(
                    radius: 22,
                    backgroundColor: _ecouteEnCours
                        ? AppColors.success
                        : scheme.primary,
                    child: Icon(
                      _ecouteEnCours ? Icons.stop_rounded : Icons.mic_rounded,
                      size: 24,
                      color: scheme.onPrimary,
                    ),
                  ),
                ),
              ),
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
      RideStatus.requested => 'Recherche d\'un chauffeur…',
      RideStatus.accepted => 'Chauffeur confirmé • En route vers vous',
      RideStatus.arrived => 'Chauffeur sur place',
      RideStatus.inProgress => 'Course en cours',
      RideStatus.verifying => 'Paiement en cours de vérification…',
      _ => 'Course en cours',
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
                child: Icon(Icons.two_wheeler_rounded, color: texte, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ride.providerName ?? 'Chauffeur MonTotem',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Total estimé : ${ride.fareFcfa} FCFA',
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
              label: const Text(
                'SUIVRE LA COURSE',
                style: TextStyle(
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

  /// Bouton SOS : le SEUL élément de l'accueil autorisé à porter le rouge
  /// d'urgence #D32F2F (règle de sécurité visuelle, blanc dessus 4,98:1 —
  /// icône d'aplat, sans texte).
  Widget _sosFab(BuildContext context) {
    return FloatingActionButton(
      heroTag: 'sos_client',
      tooltip: 'SOS dépannage d\'urgence',
      backgroundColor: AppColors.emergency,
      foregroundColor: AppColors.surfaceLight,
      shape: const CircleBorder(),
      onPressed: () => context.push('/assistant/panne'),
      child: const Icon(Icons.sos_rounded, size: 28),
    );
  }

  Widget _carte() {
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: _userPosition,
        initialZoom: AppConstants.defaultZoom,
        onMapReady: () {
          _isMapReady = true;
          if (_positionReelle) {
            _mapController.move(_userPosition, AppConstants.defaultZoom);
          }
        },
        onTap: (_, _) {
          if (_selectedId != null) setState(() => _selectedId = null);
        },
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'bj.totem.app',
        ),
        if (_routeGeometry.length >= 2) createPolylineLayer(_routeGeometry),
        MarkerLayer(markers: _markers()),
      ],
    );
  }

  List<Marker> _markers() {
    return [
      Marker(
        point: _userPosition,
        width: 48,
        height: 48,
        child: const _UserDot(),
      ),
      ..._visibles.map((p) {
        final sel = p.id == _selectedId;
        final taille = sel ? 58.0 : 44.0;
        return Marker(
          point: LatLng(p.latitude, p.longitude),
          width: taille,
          height: taille,
          child: GestureDetector(
            onTap: () => _voirInfos(p),
            child: _ProviderMarker(
              genre: _genreDe(p),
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

  Widget _avatar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final user = Supabase.instance.client.auth.currentUser;
    final identite = (user?.email?.isNotEmpty ?? false)
        ? user!.email!
        : (user?.phone ?? 'Mon compte');

    return PopupMenuButton<String>(
      tooltip: _connecte ? 'Mon compte' : 'Se connecter',
      offset: const Offset(0, 48),
      onSelected: _surMenu,
      itemBuilder: (_) => _connecte
          ? [
              PopupMenuItem<String>(
                enabled: false,
                child: Text(
                  identite,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              const PopupMenuItem(
                value: '/rides',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.two_wheeler_rounded),
                  title: Text('Mes courses'),
                ),
              ),
              const PopupMenuItem(
                value: '/mes-demandes',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.receipt_long_outlined),
                  title: Text('Mes demandes de dépannage'),
                ),
              ),
              const PopupMenuItem(
                value: '/emergency',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.emergency_rounded),
                  title: Text('Contacts d\'urgence'),
                ),
              ),
              const PopupMenuItem(
                value: '/account',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.person_outline_rounded),
                  title: Text('Mon compte'),
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'logout',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.logout_rounded,
                    color: AppTheme.errorColor,
                  ),
                  title: Text(
                    'Se déconnecter',
                    style: TextStyle(color: AppTheme.errorColor),
                  ),
                ),
              ),
            ]
          : const [
              PopupMenuItem(
                value: '/register/client/email',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.phone_iphone_rounded),
                  title: Text('S\'inscrire / se connecter'),
                ),
              ),
              PopupMenuItem(
                value: '/emergency',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.emergency_rounded),
                  title: Text('Contacts d\'urgence'),
                ),
              ),
              PopupMenuItem(
                value: '/login',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.password_rounded),
                  title: Text('Connexion avec mot de passe'),
                ),
              ),
            ],
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: CircleAvatar(
          radius: 19,
          backgroundColor: scheme.primary,
          child: Icon(
            _connecte ? Icons.person_rounded : Icons.person_outline_rounded,
            color: scheme.onPrimary,
            size: 22,
          ),
        ),
      ),
    );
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

  /// Pictogramme (TotemIcon ou Icon) — la couleur du pastille reste [color].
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
    required this.disponible,
    required this.selected,
  });

  final _Genre genre;
  final bool disponible;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ring = disponible ? genre.color : AppColors.textSecondaryLight;
    return Container(
      decoration: BoxDecoration(
        color: selected ? ring : AppColors.surfaceLight,
        shape: BoxShape.circle,
        border: Border.all(color: ring, width: 3),
        boxShadow: [
          BoxShadow(
            color: Totem.nuit.withValues(alpha: 0.25),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: TotemIcon(
        genre.glyphe,
        size: selected ? 28 : 22,
        color: selected ? AppColors.surfaceLight : ring,
      ),
    );
  }
}
