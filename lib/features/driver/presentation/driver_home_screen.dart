import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart' show Position;
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:montotem/core/constants/app_constants.dart';
import 'package:montotem/core/map/gps_adaptatif.dart';
import 'package:montotem/core/offline/outbox_service.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/totem_palette.dart';
import 'package:montotem/core/theme/totem_icons.dart';
import 'package:montotem/core/utils/action_guard.dart';
import 'package:montotem/core/utils/app_request_timeout.dart';
import 'package:montotem/core/utils/travel_fee.dart';
import 'package:montotem/core/utils/user_error_message.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/core/widgets/bandeau_hors_ligne.dart';
import 'package:montotem/core/widgets/resume_pause.dart';
import 'package:montotem/features/auth/data/location_service.dart';
import 'package:montotem/features/driver/data/driver_service.dart';
import 'package:montotem/features/emergency/data/emergency_actions.dart'
    show ouvrirNavigation;
import 'package:montotem/features/rides/data/ride_service.dart';
import 'package:montotem/features/rides/domain/ride_model.dart';
import 'package:montotem/core/map/tuiles_osm.dart';

/// Pictogramme Totem d'un mode de course (mapping ADDITIF — le contrat
/// [RideKind.icone] reste intact et sert de repli). Même iconographie que
/// le côté client : Zémidjan, Cloboto passager, Kloboto Colis.
Widget _iconeModeCourse(RideKind? kind, Color couleur) {
  final TotemGlyph? glyphe = switch (kind) {
    RideKind.zemidjan => TotemGlyph.zemidjan,
    RideKind.tricyclePassagers => TotemGlyph.clobotoPassager,
    RideKind.tricycleFret => TotemGlyph.klobotoColis,
    null => null,
  };
  if (glyphe != null) {
    return TotemIcon(glyphe, size: 32, color: couleur);
  }
  return Icon(
    kind?.icone ?? Icons.two_wheeler_rounded,
    size: 32,
    color: couleur,
  );
}

/// Accueil conducteur (Zémidjan / Cloboto / Kloboto) :
/// carte plein écran, statut en ligne/hors ligne, courses proches.
class DriverHomeScreen extends StatefulWidget {
  const DriverHomeScreen({
    super.key,
    this.driverService,
    this.rideService,
    this.locationService,
    this.enablePolling = true,
  });

  final DriverService? driverService;
  final RideService? rideService;
  final LocationService? locationService;
  final bool enablePolling;

  @override
  State<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends State<DriverHomeScreen> {
  static const Duration _intervalle = Duration(seconds: 15);

  late final DriverService _driver =
      widget.driverService ?? DriverService();
  late final RideService _rides = widget.rideService ?? RideService();
  late final LocationService _location =
      widget.locationService ?? LocationService();
  final MapController _map = MapController();

  final GpsAdaptatif _adaptatif = GpsAdaptatif();
  final ActionGuard _availabilityGuard = ActionGuard();

  StreamSubscription<Position>? _gps;
  Timer? _poll;

  DriverInfo? _info;
  List<NearbyRide> _proches = const [];
  Ride? _courseActive;
  LatLng? _me;
  bool _loading = true;
  bool _toggling = false;
  bool _mapReady = false;
  bool _gpsOk = true;
  bool _horsLigne = false;
  bool _courseReadErrorShown = false;
  bool _nearbyReadErrorShown = false;
  String? _loadError;

  /// La carte suit la position GPS ; un geste de la main la libère,
  /// le bouton recentrer la réattache.
  bool _suitGps = true;

  /// Courses refusées sur cet écran (en mémoire, le temps de la session) :
  /// refuser = ne pas prendre la course, elle reste visible des autres
  /// conducteurs tant que personne ne l'accepte.
  final Set<String> _refusees = <String>{};

  bool get _enMission => _courseActive != null;

  @override
  void initState() {
    super.initState();
    _charger();
    _localiser();
    if (widget.enablePolling) {
      _poll = Timer.periodic(_intervalle, (_) {
        if (mounted) _chargerProches();
      });
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _gps?.cancel();
    unawaited(_adaptatif.arreter());
    _map.dispose();
    super.dispose();
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _charger() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final info = await _driver
          .charger(propagerErreur: true)
          .timeout(appRequestTimeout);
      if (!mounted) return;
      setState(() => _info = info);
      unawaited(_chargerProches());
    } catch (error) {
      if (mounted) {
        setState(
          () => _loadError = messageErreurUtilisateur(
            context,
            error,
            source: 'DriverHome',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _localiser() async {
    try {
      final p = await _location.getCurrentLocation();
      if (!mounted) return;
      final pt = LatLng(p.latitude, p.longitude);
      setState(() {
        _me = pt;
        _gpsOk = true;
      });
      if (_mapReady) _map.move(pt, 14);
      // GPS adaptatif : ~1 s en mouvement, battement de coeur à l'arrêt.
      _gps = _adaptatif.demarrer().listen(
        (Position q) {
          if (!mounted) return;
          final n = LatLng(q.latitude, q.longitude);
          setState(() {
            _me = n;
            _gpsOk = true;
          });
          if (_suitGps && _mapReady) _map.move(n, 14);
          _envoyerPosition(q);
        },
        onError: (_) {
          if (mounted) setState(() => _gpsOk = false);
        },
      );
      unawaited(_chargerProches());
    } catch (_) {
      // GPS indisponible : la carte reste sur Cotonou, le bandeau l'indique.
      if (mounted) setState(() => _gpsOk = false);
    }
  }

  Future<void> _envoyerPosition(Position p) async {
    final info = _info;
    if (info == null || !info.conducteur) return;
    try {
      await _driver.mettreAJourPosition(p.latitude, p.longitude);
    } catch (_) {}
  }

  Future<void> _chargerProches() async {
    final info = _info;
    if (info == null || !info.conducteur) return;

    // État réseau : alimente la pastille et le bandeau opérationnel.
    final horsLigne = await OutboxService.reseauIndisponible();
    if (mounted && horsLigne != _horsLigne) {
      setState(() => _horsLigne = horsLigne);
    }

    // Course en cours : statut « En mission » + carte d'action rapide.
    try {
      final uid = _rides.currentUserId;
      final courses = await _rides.mesCourses().timeout(appRequestTimeout);
      if (!mounted) return;
      Ride? active;
      for (final r in courses) {
        if (r.providerId == uid && !r.status.termine) {
          active = r;
          break;
        }
      }
      setState(() {
        _courseActive = active;
        _courseReadErrorShown = false;
      });
    } catch (error) {
      if (mounted && !_courseReadErrorShown) {
        _courseReadErrorShown = true;
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'DriverHomeActiveRide',
          ),
        );
      }
    }

    final me = _me;
    if (!info.disponible || me == null) {
      if (mounted) setState(() => _proches = const []);
      return;
    }
    try {
      final liste = await _rides
          .proches(lat: me.latitude, lng: me.longitude)
          .timeout(appRequestTimeout);
      if (mounted) {
        setState(() {
          _proches = liste
              .where((n) => !_refusees.contains(n.id))
              .toList(growable: false);
          _nearbyReadErrorShown = false;
        });
      }
    } catch (error) {
      if (mounted && !_nearbyReadErrorShown) {
        _nearbyReadErrorShown = true;
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'DriverHomeNearbyRides',
          ),
        );
      }
    }
  }

  /// Le conducteur ne prend pas cette course : la carte disparaît de la
  /// liste (en mémoire uniquement, voir [_refusees]).
  void _refuser(NearbyRide n) {
    setState(() {
      _refusees.add(n.id);
      _proches = _proches.where((e) => e.id != n.id).toList(growable: false);
    });
    unawaited(HapticFeedback.selectionClick());
    unawaited(_chargerProches());
  }

  /// Itinéraire en 1 clic vers le point de prise en charge (coordonnées
  /// renvoyées par rides_nearby, migration 20261203000001).
  Future<void> _yAller(NearbyRide n) async {
    final lat = n.pickupLat;
    final lng = n.pickupLng;
    if (lat == null || lng == null) {
      _msg('Position de départ inconnue pour cette course.');
      return;
    }
    final ok = await ouvrirNavigation(
      lat: lat,
      lng: lng,
      libelle: 'Prise en charge',
    );
    if (!ok && mounted) _msg('Aucune application de navigation trouvée.');
  }

  Future<void> _basculer() async {
    final info = _info;
    if (info == null || !_availabilityGuard.tryAcquire()) return;
    final passeHorsLigne = info.disponible;
    setState(() => _toggling = true);
    try {
      await _driver
          .definirDisponibilite(!info.disponible)
          .timeout(appRequestTimeout);
      await _charger();
      // Fin de service : résumé clair de la journée (courses + gains),
      // sans formulaire ni divertissement — la pause prime sur tout.
      if (passeHorsLigne && mounted) await _resumerJournee();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              messageErreurUtilisateur(
                context,
                error,
                source: 'DriverHome',
                ecriture: true,
              ),
            ),
          ),
        );
      }
    } finally {
      _availabilityGuard.release();
      if (mounted) setState(() => _toggling = false);
    }
  }

  /// Résumé de fin de service : courses terminées aujourd'hui et gains du
  /// jour, calculés localement depuis l'historique déjà connu. Silencieux
  /// si la donnée est indisponible ou si la journée est vide.
  Future<void> _resumerJournee() async {
    try {
      final aujourdhui = DateTime.now();
      final courses = await _rides.mesCourses();
      var nb = 0;
      var gains = 0;
      for (final r in courses) {
        if (r.status != RideStatus.completed) continue;
        final c = r.createdAt;
        final memeJour =
            c.year == aujourdhui.year &&
            c.month == aujourdhui.month &&
            c.day == aujourdhui.day;
        if (!memeJour) continue;
        nb++;
        gains += r.prixFcfa;
      }
      if (!mounted) return;
      await montrerResumePause(
        context,
        libelleAction: 'course',
        missionsTerminees: nb,
        gainsFcfa: gains,
      );
    } on RideException {
      // Pas de résumé si la donnée est indisponible : la pause prime.
    }
  }

  Future<void> _accepter(NearbyRide n) async {
    try {
      await _rides.action(n.id, 'accept');
      if (!mounted) return;
      await context.push('/driver/rides/${n.id}');
      if (mounted) unawaited(_chargerProches());
    } on RideException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_loadError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Espace conducteur')),
        body: Center(
          child: SingleChildScrollView(
            child: ErrorState(message: _loadError!, onRetry: _charger),
          ),
        ),
      );
    }
    if (_info == null || !_info!.conducteur) {
      return Scaffold(
        appBar: AppBar(title: const Text('Espace conducteur')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Ce compte n\'est pas un compte conducteur.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Inscrivez-vous comme Zémidjan, Cloboto ou Kloboto pour '
                  'recevoir des courses.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => context.go('/register/driver'),
                  child: const Text('Devenir conducteur'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: Stack(children: [_carte(), _barreHaut(), _panneauBas()]),
    );
  }

  Widget _carte() {
    final centre =
        _me ??
        const LatLng(
          AppConstants.initialLatitude,
          AppConstants.initialLongitude,
        );
    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: centre,
        initialZoom: 14,
        onMapReady: () {
          _mapReady = true;
          if (_me != null) _map.move(_me!, 14);
        },
        // Un geste de la main libère la carte du suivi GPS.
        onPositionChanged: (pos, hasGesture) {
          if (hasGesture && _suitGps && mounted) {
            setState(() => _suitGps = false);
          }
        },
      ),
      children: [
        const TuilesMonTotem(),
        // Offres de course à proximité (points de prise en charge).
        if (_proches.isNotEmpty) MarkerLayer(markers: _marqueursOffres()),
        if (_me != null)
          MarkerLayer(
            markers: [
              Marker(
                point: _me!,
                width: 44,
                height: 44,
                child: Container(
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
                        border: Border.all(
                          color: AppColors.surfaceLight,
                          width: 3,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }

  /// Marqueurs des points de prise en charge des offres visibles
  /// (coordonnées renvoyées par rides_nearby depuis la migration
  /// 20261203000001 ; les offres sans coordonnées restent hors carte).
  List<Marker> _marqueursOffres() {
    final out = <Marker>[];
    final scheme = Theme.of(context).colorScheme;
    for (final n in _proches) {
      final lat = n.pickupLat;
      final lng = n.pickupLng;
      if (lat == null || lng == null) continue;
      out.add(
        Marker(
          point: LatLng(lat, lng),
          width: 48,
          height: 48,
          alignment: Alignment.topCenter,
          child: Icon(Icons.location_on, size: 44, color: scheme.error),
        ),
      );
    }
    return out;
  }

  // ── Barre du haut : statut, capteurs, profil ─────────────────────────

  Widget _barreHaut() {
    final bandeau = _bandeauOps;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final recentrer = _rond(
                  icon: Icons.my_location_rounded,
                  tooltip: 'Recentrer sur ma position',
                  couleur: Theme.of(context).colorScheme.surface,
                  iconeCouleur: null,
                  onTap: () {
                    setState(() => _suitGps = true);
                    final me = _me;
                    if (me != null && _mapReady) _map.move(me, 14);
                  },
                );
                final profil = _rond(
                  icon: Icons.account_circle_rounded,
                  tooltip: 'Mon profil',
                  couleur: Theme.of(context).colorScheme.surface,
                  iconeCouleur: null,
                  onTap: () => context.push('/driver/profile'),
                );
                final portefeuille = _rond(
                  icon: Icons.account_balance_wallet_rounded,
                  tooltip: 'Mon portefeuille',
                  couleur: Theme.of(context).colorScheme.surface,
                  iconeCouleur: null,
                  onTap: () => context.push('/provider/wallet'),
                );
                final statut = _pastilleStatut();
                final capteurs = _etatsCapteurs();

                if (constraints.maxWidth < 520) {
                  return Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      statut,
                      capteurs,
                      recentrer,
                      portefeuille,
                      profil,
                    ],
                  );
                }

                return Row(
                  children: [
                    statut,
                    const SizedBox(width: 8),
                    capteurs,
                    const Spacer(),
                    recentrer,
                    const SizedBox(width: 8),
                    portefeuille,
                    const SizedBox(width: 8),
                    profil,
                  ],
                );
              },
            ),
            if (bandeau != null) ...[const SizedBox(height: 6), bandeau],
            const SizedBox(height: 6),
            // Résilience hors ligne : visible uniquement si des actions
            // patientent dans la boîte d'envoi locale (outbox).
            const BandeauHorsLigne(),
          ],
        ),
      ),
    );
  }

  /// Statut opérationnel : En mission > En ligne > Hors ligne.
  Widget _pastilleStatut() {
    final scheme = Theme.of(context).colorScheme;
    final (String label, Color couleur, IconData icone) = _enMission
        ? ('En mission', scheme.tertiary, Icons.navigation_rounded)
        : (_info?.disponible ?? false)
        ? ('En ligne', scheme.secondary, Icons.power_rounded)
        : ('Hors ligne', scheme.onSurfaceVariant, Icons.power_off_rounded);
    return Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: 4,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: StatusPill(label: label, color: couleur, icon: icone),
      ),
    );
  }

  /// État des capteurs terrain : GPS et réseau, lisibles d'un coup d'œil.
  Widget _etatsCapteurs() {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      elevation: 4,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Tooltip(
              message: _gpsOk ? 'Position GPS active' : 'GPS indisponible',
              child: Icon(
                _gpsOk ? Icons.gps_fixed_rounded : Icons.gps_off_rounded,
                size: 18,
                color: _gpsOk ? scheme.secondary : scheme.error,
              ),
            ),
            const SizedBox(width: 10),
            Tooltip(
              message: _horsLigne ? 'Réseau coupé' : 'Réseau actif',
              child: Icon(
                _horsLigne ? Icons.wifi_off_rounded : Icons.wifi_rounded,
                size: 18,
                color: _horsLigne ? scheme.error : scheme.secondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Bandeau opérationnel urgent : il s'affiche dès que l'état le justifie
  /// et s'efface automatiquement dès qu'il est résolu (réseau revenu,
  /// GPS retrouvé, jour levé). Priorité : réseau > GPS > mode nuit.
  Widget? get _bandeauOps {
    final maintenant = DateTime.now();
    final nuit = maintenant.hour >= 21 || maintenant.hour < 5;
    final scheme = Theme.of(context).colorScheme;

    final (IconData, String, Color)? etat = _horsLigne
        ? (
            Icons.wifi_off_rounded,
            'Réseau coupé — les données partiront au retour du réseau',
            scheme.error,
          )
        : !_gpsOk
        ? (
            Icons.gps_off_rounded,
            'GPS indisponible — position figée',
            scheme.tertiary,
          )
        : nuit
        ? (
            Icons.dark_mode_rounded,
            'Mode nuit (21 h – 5 h) — restez vigilant',
            scheme.surface,
          )
        : null;
    if (etat == null) return null;
    final (icone, texte, fond) = etat;
    return Material(
      color: fond,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          children: [
            Icon(icone, size: 16, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                texte,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Bouton rond générique de la barre du haut (52 dp de frappe).
  Widget _rond({
    required IconData icon,
    required String tooltip,
    required Color couleur,
    required Color? iconeCouleur,
    required VoidCallback onTap,
  }) {
    return Material(
      color: couleur,
      elevation: 4,
      shape: const CircleBorder(),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 52,
            height: 52,
            child: Icon(
              icon,
              size: 26,
              color: iconeCouleur ?? Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }

  Widget _panneauBas() {
    final scheme = Theme.of(context).colorScheme;
    final enLigne = _info!.disponible;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(maxHeight: 400),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: [
            BoxShadow(
              color: Totem.nuit.withValues(alpha: 0.6),
              blurRadius: 24,
              offset: const Offset(0, -6),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    // Pictogramme Totem dédié (même iconographie que le côté
                    // client) ; repli sur l'icône Material du contrat
                    // [RideKind.icone], qui reste la source de vérité.
                    _iconeModeCourse(_info!.rideKind, scheme.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _info!.rideKind?.libelle ?? 'Conducteur',
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    StatusPill(
                      label: enLigne ? 'En ligne' : 'Hors ligne',
                      color: enLigne
                          ? scheme.secondary
                          : scheme.onSurfaceVariant,
                      icon: enLigne
                          ? Icons.wifi_rounded
                          : Icons.wifi_off_rounded,
                    ),
                  ],
                ),
                _bandeauValidation(Theme.of(context)),
                const SizedBox(height: 12),
                if (_courseActive != null) ...[
                  _carteCourseActive(_courseActive!),
                  const SizedBox(height: 12),
                ],
                if (enLigne && !_enMission) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_proches.length} '
                          'course${_proches.length > 1 ? 's' : ''} à proximité',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Actualiser les courses',
                        onPressed: _chargerProches,
                        icon: const Icon(Icons.refresh_rounded, size: 22),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_proches.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'Aucune course pour le moment. Restez en ligne.',
                        style: TextStyle(
                          fontSize: 14,
                          color: context.textSecondary,
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: RefreshIndicator(
                        onRefresh: _chargerProches,
                        child: ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          itemCount: _proches.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, i) => _carteProche(_proches[i]),
                        ),
                      ),
                    ),
                ] else
                  Text(
                    'Passez en ligne pour recevoir des courses',
                    style: TextStyle(
                      fontSize: 15,
                      color: context.textSecondary,
                    ),
                  ),
                const SizedBox(height: 12),
                _bandeIndicateurs(scheme),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _toggling ? null : _basculer,
                  icon: Icon(
                    enLigne
                        ? Icons.power_settings_new_rounded
                        : Icons.play_arrow_rounded,
                    size: 26,
                  ),
                  label: Text(
                    enLigne ? 'PASSER HORS LIGNE' : 'PASSER EN LIGNE',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(58),
                    backgroundColor: enLigne ? scheme.error : scheme.secondary,
                    foregroundColor: enLigne
                        ? scheme.onError
                        : scheme.onSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Bandeau d'alerte quand le dossier n'est pas encore validé.
  Widget _bandeauValidation(ThemeData theme) {
    final info = _info!;
    if (info.valide) return const SizedBox.shrink();
    if (info.rejete) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Material(
          color: theme.colorScheme.error.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Dossier refusé${info.rejectionReason == null ? '' : ' : ${info.rejectionReason}'}',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: theme.colorScheme.error,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          Icon(
            Icons.hourglass_top_rounded,
            size: 18,
            color: theme.colorScheme.tertiary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Dossier en attente de validation par MonTotem.',
              style: TextStyle(fontSize: 13.5, color: context.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  /// Note, courses terminées et raccourci vers l'historique complet.
  Widget _bandeIndicateurs(ColorScheme scheme) {
    final info = _info!;
    return SoftCard(
      onTap: () => context.push('/driver/rides'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final indicateurs = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.star_rounded, size: 20, color: scheme.tertiary),
              const SizedBox(width: 4),
              Text(
                info.noteMoyenne.toStringAsFixed(1),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 12),
              Icon(Icons.task_alt_rounded, size: 20, color: scheme.primary),
              const SizedBox(width: 4),
              Text(
                '${info.missionsCompletees} courses',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          );
          final action = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Mes courses',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: scheme.primary,
                ),
              ),
              const Icon(Icons.chevron_right_rounded, size: 20),
            ],
          );
          if (constraints.maxWidth < 360) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [indicateurs, const SizedBox(height: 6), action],
            );
          }
          return Row(children: [indicateurs, const Spacer(), action]);
        },
      ),
    );
  }

  /// Carte d'offre de mission : type de demande, distance, estimation de
  /// gain, itinéraire en 1 clic et boutons larges Accepter / Refuser.
  Widget _carteProche(NearbyRide n) {
    final scheme = Theme.of(context).colorScheme;
    return SoftCard(
      onTap: null,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final montant = Text(
                TravelFee.fcfa(n.fareFcfa),
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  color: scheme.secondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              );
              final titre = Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(n.kind.icone, size: 28, color: scheme.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            n.kind.libelle,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Départ à ${formaterDistance(n.distanceToPickupM)} · '
                            'Trajet ${formaterDistance(n.tripDistanceM)}',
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
              );
              if (constraints.maxWidth < 300) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [titre]),
                    const SizedBox(height: 8),
                    Align(alignment: Alignment.centerLeft, child: montant),
                  ],
                );
              }
              return Row(children: [titre, const SizedBox(width: 10), montant]);
            },
          ),
          if (n.pickupAddress != null && n.pickupAddress!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              n.pickupAddress!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: context.textSecondary),
            ),
          ],
          const SizedBox(height: 8),
          // Réponse QCM du client « Comment payez-vous ? » : visible AVANT
          // d'accepter, pour éviter toute surprise à la fin de la course.
          Row(
            children: [
              Icon(
                n.payment.mobileMoney
                    ? Icons.phone_android_rounded
                    : Icons.payments_outlined,
                size: 16,
                color: context.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                n.payment.libelle,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: context.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final actions = [
                OutlinedButton.icon(
                  onPressed: () => unawaited(_yAller(n)),
                  icon: const Icon(Icons.navigation_rounded, size: 20),
                  label: const Text('Itinéraire'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(96, 52),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => _refuser(n),
                  icon: const Icon(Icons.close_rounded, size: 20),
                  label: const Text('Refuser'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: scheme.error,
                    minimumSize: const Size(64, 52),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => unawaited(_accepter(n)),
                  icon: const Icon(Icons.check_rounded, size: 20),
                  label: const Text('Accepter'),
                  style: FilledButton.styleFrom(
                    backgroundColor: scheme.secondary,
                    foregroundColor: scheme.onSecondary,
                    minimumSize: const Size(64, 52),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ];
              if (constraints.maxWidth < 300) {
                return Wrap(spacing: 8, runSpacing: 8, children: actions);
              }
              return Row(
                children: [
                  actions[0],
                  const Spacer(),
                  actions[1],
                  const SizedBox(width: 10),
                  actions[2],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  /// Course en cours du conducteur : statut, cible et actions rapides
  /// en 1 clic (itinéraire, contact client, SOS, ouvrir la course).
  Widget _carteCourseActive(Ride r) {
    final scheme = Theme.of(context).colorScheme;
    final enRoute = r.status == RideStatus.inProgress;
    final cible = enRoute ? r.dropoff : r.pickup;
    final libelleCible = enRoute ? 'Destination' : 'Prise en charge';

    return SoftCard(
      onTap: null,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _iconeModeCourse(r.kind, scheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.status.libelle,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      r.pickupAddress ?? libelleCible,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: context.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              StatusPill(
                label: TravelFee.fcfa(r.fareFcfa),
                color: scheme.secondary,
                icon: Icons.payments_rounded,
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final itinerary = _actionRapide(
                icon: Icons.navigation_rounded,
                label: 'Itinéraire',
                onTap: () => unawaited(
                  ouvrirNavigation(
                    lat: cible.latitude,
                    lng: cible.longitude,
                    libelle: libelleCible,
                  ),
                ),
              );
              final sos = _actionRapide(
                icon: Icons.emergency_rounded,
                label: 'SOS',
                onTap: () => unawaited(context.push('/sos')),
              );
              final open = FilledButton.tonal(
                onPressed: () =>
                    unawaited(context.push('/driver/rides/${r.id}')),
                style: FilledButton.styleFrom(minimumSize: const Size(72, 48)),
                child: const Text('Ouvrir'),
              );
              if (constraints.maxWidth < 300) {
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [itinerary, sos, open],
                );
              }
              return Row(
                children: [
                  itinerary,
                  const SizedBox(width: 8),
                  sos,
                  const Spacer(),
                  open,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  /// Action rapide en 1 clic (au moins 48 dp de frappe).
  Widget _actionRapide({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool enabled = true,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 24,
                color: enabled
                    ? scheme.primary
                    : scheme.onSurface.withValues(alpha: 0.3),
              ),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: enabled
                      ? scheme.onSurface
                      : scheme.onSurface.withValues(alpha: 0.3),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
