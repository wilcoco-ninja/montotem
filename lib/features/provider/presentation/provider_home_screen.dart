import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart' show Position;
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show RealtimeChannel;
import 'package:montotem/core/map/tuiles_osm.dart';
import 'package:montotem/core/services/resilience_mission.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/map/gps_adaptatif.dart';
import '../../../core/offline/outbox_service.dart';
import '../../../core/services/routing_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/totem_palette.dart';
import '../../../core/theme/app_space.dart';
import '../../../core/utils/responsive.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/action_guard.dart';
import '../../../core/utils/app_request_timeout.dart';
import '../../../core/utils/travel_fee.dart';
import '../../../core/utils/user_error_message.dart';
import '../../../core/widgets/app_ui.dart';
import '../../../core/widgets/bandeau_hors_ligne.dart';
import '../../../core/widgets/resume_pause.dart';
import '../../auth/data/location_service.dart';
import '../../emergency/data/emergency_actions.dart' show ouvrirNavigation;
import '../../requests/data/mission_service.dart';
import '../../requests/domain/mission_model.dart';
import '../data/provider_identity_service.dart';
import '../../wallet/data/wallet_service.dart';
import 'provider_routes.dart';
import 'widgets/provider_gains_sheet.dart';
import 'widgets/provider_wallet_card.dart';

import 'package:montotem/features/requests/presentation/widgets/provider_momo_sheet.dart';

/// Accueil prestataire : carte plein écran, pastille de gains, panneau
/// coulissant (statut, indicateurs, raccourcis) et popup de demande entrante.
class ProviderHomeScreen extends StatefulWidget {
  const ProviderHomeScreen({
    super.key,
    this.onOpenTab,
    this.missionService,
    this.identityService,
    this.locationService,
    this.walletService,
    this.enableRealtime = true,
  });

  /// Dans la coque a onglets : change d'onglet (0 accueil, 1 gains, 2 profil).
  final ValueChanged<int>? onOpenTab;
  final MissionService? missionService;
  final ProviderIdentityService? identityService;
  final LocationService? locationService;
  final WalletService? walletService;
  final bool enableRealtime;

  @override
  State<ProviderHomeScreen> createState() => _ProviderHomeScreenState();
}

class _ProviderHomeScreenState extends State<ProviderHomeScreen>
    with SingleTickerProviderStateMixin {
  late final MissionService _service =
      widget.missionService ?? MissionService();
  late final ProviderIdentityService _identite =
      widget.identityService ?? ProviderIdentityService();
  late final LocationService _location =
      widget.locationService ?? LocationService();
  late final WalletService _walletService =
      widget.walletService ?? WalletService();
  RealtimeChannel? _canalWallet;
  WalletSnapshot? _wallet;
  final MapController _map = MapController();
  final GpsAdaptatif _adaptatif = GpsAdaptatif();
  final RoutingService _routing = RoutingService();
  final ActionGuard _availabilityGuard = ActionGuard();
  StreamSubscription<Position>? _gps;
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  RealtimeChannel? _canal;

  List<Mission> _missions = [];
  Map<String, dynamic>? _stats;
  IdentityStatus? _identity;
  LatLng? _me;
  List<LatLng> _route = const [];
  DateTime _lastRoute = DateTime.fromMillisecondsSinceEpoch(0);

  bool _mapReady = false;
  bool _centered = false;
  bool _isLoading = true;
  bool _togglingDispo = false;
  bool _premierChargement = true;
  bool _gpsOk = true;
  bool _horsLigne = false;
  bool _walletReadErrorShown = false;
  String? _busyId;
  String? _errorMessage;
  int _indexDemande = 0;
  final Set<String> _vues = <String>{};

  /// La carte suit la position GPS ; un geste de la main la libère,
  /// le bouton recentrer la réattache.
  bool _suitGps = true;

  bool get _disponible => _stats?['disponible'] == true;

  bool get _enMission => _missions.any((m) => m.status.actif);

  @override
  void initState() {
    super.initState();
    _charger();
    _localiser();
    _chargerWallet();
    if (widget.enableRealtime) {
      _canalWallet = _walletService.ecouter(() {
        if (mounted) _chargerWallet();
      });
      _canal = _service.ecouterMesMissions(() {
        if (mounted) _charger(silencieux: true);
      }, colonneUtilisateur: 'provider_id');
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    _gps?.cancel();
    unawaited(_adaptatif.arreter());
    _map.dispose();
    final c = _canal;
    if (c != null) _service.arreter(c);
    final w = _canalWallet;
    if (w != null) _walletService.arreter(w);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  void _syncPulse() {
    final animer = _disponible && !MediaQuery.disableAnimationsOf(context);
    if (animer && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!animer && _pulse.isAnimating) {
      _pulse.stop();
    }
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  // â”€â”€ Données â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  Future<void> _charger({bool silencieux = false}) async {
    if (!silencieux) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      // État réseau : alimente la pastille et le bandeau opérationnel.
      final horsLigne = await OutboxService.reseauIndisponible();
      if (mounted && horsLigne != _horsLigne) {
        setState(() => _horsLigne = horsLigne);
      }
      final res = await Future.wait<Object?>([
        _service.mesMissions(),
        _service.maStats(),
        _identite.statut(propagerErreur: true).timeout(appRequestTimeout),
      ]).timeout(appRequestTimeout);
      if (!mounted) return;
      final uid = _service.currentUserId;
      final missions = (res[0] as List<Mission>)
          .where((m) => m.providerId == uid)
          .toList();
      final pendantes = missions
          .where((m) => m.status == MissionStatus.pending)
          .map((m) => m.id)
          .toList();
      final nouvelle = pendantes.any((id) => !_vues.contains(id));
      _vues.addAll(pendantes);

      setState(() {
        _missions = missions;
        _stats = res[1] as Map<String, dynamic>?;
        _identity = res[2] as IdentityStatus?;
        _errorMessage = null;
      });
      _syncPulse();

      if (nouvelle && !_premierChargement) {
        unawaited(HapticFeedback.heavyImpact());
        unawaited(SystemSound.play(SystemSoundType.alert));
      }
      _premierChargement = false;
    } on MissionException catch (e) {
      AppLog.erreur('ProviderHome', 'Chargement des missions impossible', e);
      if (mounted && _missions.isEmpty) {
        setState(
          () => _errorMessage = messageErreurUtilisateur(
            context,
            e,
            source: 'ProviderHome',
          ),
        );
      }
    } catch (error) {
      AppLog.erreur(
        'ProviderHome',
        'Chargement des missions impossible',
        error,
      );
      if (mounted && _missions.isEmpty) {
        setState(
          () => _errorMessage = messageErreurUtilisateur(
            context,
            error,
            source: 'ProviderHome',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
    unawaited(_majItineraire());
  }

  Future<void> _chargerWallet() async {
    try {
      final s = await _walletService.charger().timeout(appRequestTimeout);
      if (mounted) {
        setState(() {
          _wallet = s;
          _walletReadErrorShown = false;
        });
      }
    } catch (error) {
      if (mounted && !_walletReadErrorShown) {
        _walletReadErrorShown = true;
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'ProviderHomeWallet',
          ),
        );
      }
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
      if (_mapReady) {
        _centered = true;
        _map.move(pt, 15);
      }
      // GPS adaptatif : ~1 s en mouvement, battement de coeur à l'arrêt.
      // La carte suit la position tant qu'aucun geste ne l'a libérée.
      _gps = _adaptatif.demarrer().listen(
        (Position q) {
          if (!mounted) return;
          final n = LatLng(q.latitude, q.longitude);
          setState(() {
            _me = n;
            _gpsOk = true;
          });
          if (_suitGps && _mapReady) _map.move(n, 15);
          unawaited(_majItineraire());
        },
        onError: (_) {
          if (mounted) setState(() => _gpsOk = false);
        },
      );
      unawaited(_majItineraire());
    } catch (_) {
      // Position indisponible : la carte reste sur Cotonou, le bandeau
      // opérationnel l'indique au prestataire.
      if (mounted) setState(() => _gpsOk = false);
    }
  }

  /// Itinéraire actif : trace la route vers le client de la première
  /// intervention acceptée (mise à jour au plus toutes les 45 s).
  Future<void> _majItineraire() async {
    final me = _me;
    final actives = _missions
        .where((m) => m.status == MissionStatus.accepted)
        .toList();
    if (me == null || actives.isEmpty) {
      if (mounted && _route.isNotEmpty) setState(() => _route = const []);
      return;
    }
    final now = DateTime.now();
    if (now.difference(_lastRoute) < const Duration(seconds: 45)) return;
    _lastRoute = now;
    final mission = actives.first;
    try {
      final res = await _routing.getRoute(
        origin: me,
        destination: mission.clientPoint,
      );
      if (!mounted) return;
      // Résilience : point exact du client et tracé en cache disque.
      unawaited(
        ResilienceMission.sauverContact(
          mission.id,
          nom: mission.clientName,
          latitude: mission.clientPoint.latitude,
          longitude: mission.clientPoint.longitude,
        ),
      );
      if (res.isFallback) {
        final cache = ResilienceMission.lireItineraire(mission.id);
        if (cache != null) {
          setState(() => _route = cache);
          return;
        }
      } else {
        unawaited(ResilienceMission.sauverItineraire(mission.id, res.geometry));
      }
      setState(() => _route = res.geometry);
    } catch (_) {
      // Itinéraire indisponible : reprise du tracé en cache si présent.
      final cache = ResilienceMission.lireItineraire(mission.id);
      if (mounted && cache != null) setState(() => _route = cache);
    }
  }

  void _centrer() {
    final me = _me;
    if (me != null && _mapReady) {
      _map.move(me, 15);
    } else {
      _localiser();
    }
  }

  Future<void> _basculerDispo(bool value) async {
    if (value && (_wallet?.wallet.blocked ?? false)) {
      _msg(kMessageCompteBloque);
      unawaited(_aller(ProviderRoutes.wallet));
      return;
    }
    if (!_availabilityGuard.tryAcquire()) return;
    setState(() => _togglingDispo = true);
    try {
      await _service.definirDisponibilite(value).timeout(appRequestTimeout);
      if (!mounted) return;
      setState(() => _stats = {...?_stats, 'disponible': value});
      unawaited(HapticFeedback.mediumImpact());
      // Fin de service : résumé clair de la journée (missions + gains),
      // calculé localement — aucune saisie, aucun divertissement.
      if (!value) await _resumerJournee();
    } on MissionException catch (e) {
      if (mounted) {
        _msg(
          messageErreurUtilisateur(
            context,
            e,
            source: 'ProviderHomeAvailability',
            ecriture: true,
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'ProviderHomeAvailability',
            ecriture: true,
          ),
        );
      }
    } finally {
      _availabilityGuard.release();
      if (mounted) setState(() => _togglingDispo = false);
    }
  }

  /// Résumé de fin de service : missions terminées aujourd'hui et gains,
  /// depuis la liste déjà chargée. Silencieux si la journée est vide.
  Future<void> _resumerJournee() async {
    final aujourdhui = DateTime.now();
    var nb = 0;
    var gains = 0;
    for (final m in _missions) {
      if (m.status != MissionStatus.completed) continue;
      final c = m.createdAt;
      final memeJour =
          c.year == aujourdhui.year &&
          c.month == aujourdhui.month &&
          c.day == aujourdhui.day;
      if (!memeJour) continue;
      nb++;
      gains += m.totalFcfa;
    }
    if (!mounted) return;
    await montrerResumePause(
      context,
      libelleAction: 'mission',
      missionsTerminees: nb,
      gainsFcfa: gains,
    );
  }

  Future<void> _agir(Mission m, String action) async {
    if (_busyId != null) return;
    setState(() => _busyId = m.id);
    try {
      await _service.agir(m.id, action);
      if (!mounted) return;
      if (action == 'accept') {
        await context.push('/provider/mission/${m.id}');
      }
      await _charger(silencieux: true);
    } on MissionException catch (e) {
      if (mounted) _msg(e.message);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _ouvrir(Mission m) async {
    unawaited(context.push('/provider/mission/${m.id}'));
    if (mounted) unawaited(_charger(silencieux: true));
  }

  Future<void> _aller(String route) async {
    unawaited(context.push(route));
    if (mounted) unawaited(_charger(silencieux: true));
  }

  void _changerDemande(int delta, List<Mission> nouvelles) {
    if (nouvelles.isEmpty) return;
    final n = nouvelles.length;
    final i = ((_indexDemande + delta) % n + n) % n;
    setState(() => _indexDemande = i);
    if (_mapReady) _map.move(nouvelles[i].clientPoint, 15);
  }

  // â”€â”€ Calculs de gains â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  DateTime get _aujourdhui {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  DateTime get _debutMois {
    final n = DateTime.now();
    return DateTime(n.year, n.month);
  }

  int _gainsDepuis(DateTime d) => _missions
      .where((m) => !m.createdAt.isBefore(d))
      .fold<int>(0, (a, m) => a + m.paidFcfa);

  int get _termineesMois => _missions
      .where(
        (m) =>
            m.status == MissionStatus.completed &&
            !m.createdAt.isBefore(_debutMois),
      )
      .length;

  List<({DateTime date, int montant})> get _serieSemaine {
    final today = _aujourdhui;
    return List.generate(7, (i) {
      final jour = today.subtract(Duration(days: 6 - i));
      final suivant = jour.add(const Duration(days: 1));
      final total = _missions
          .where(
            (m) => !m.createdAt.isBefore(jour) && m.createdAt.isBefore(suivant),
          )
          .fold<int>(0, (a, m) => a + m.paidFcfa);
      return (date: jour, montant: total);
    });
  }

  int? get _tauxAcceptation {
    final traitees = _missions
        .where(
          (m) =>
              m.status != MissionStatus.pending &&
              m.status != MissionStatus.cancelled,
        )
        .length;
    if (traitees == 0) return null;
    final refus = _missions
        .where((m) => m.status == MissionStatus.refused)
        .length;
    return (((traitees - refus) / traitees) * 100).round();
  }

  void _ouvrirProfil() {
    final onglet = widget.onOpenTab;
    if (onglet != null) {
      onglet(2);
    } else {
      _aller(ProviderRoutes.profile);
    }
  }

  int _commissionDepuis(DateTime d) {
    final s = _wallet;
    if (s == null) return 0;
    return s.transactions
        .where((t) => t.estCommission && !t.createdAt.isBefore(d))
        .fold<int>(
          0,
          (a, t) => a + (t.amountFcfa < 0 ? -t.amountFcfa : t.amountFcfa),
        );
  }

  void _ouvrirGains() {
    final onglet = widget.onOpenTab;
    if (onglet != null) {
      onglet(1);
      return;
    }
    final serie = _serieSemaine;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => ProviderGainsSheet(
        jour: _gainsDepuis(_aujourdhui),
        semaine: serie.fold<int>(0, (a, e) => a + e.montant),
        mois: _gainsDepuis(_debutMois),
        serie: serie,
        termineesMois: _termineesMois,
        commissionJour: _commissionDepuis(_aujourdhui),
        commissionSemaine: _commissionDepuis(
          _aujourdhui.subtract(const Duration(days: 6)),
        ),
        config: _wallet?.config,
      ),
    );
  }

  // â”€â”€ UI â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: _body());
  }

  Widget _body() {
    if (_isLoading && _missions.isEmpty && _stats == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_errorMessage != null && _missions.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          child: ErrorState(message: _errorMessage!, onRetry: () => _charger()),
        ),
      );
    }

    final nouvelles = _missions
        .where((m) => m.status == MissionStatus.pending)
        .toList();
    final enCours = _missions.where((m) => m.status.actif).toList();
    final terminees = _missions
        .where((m) => m.status == MissionStatus.completed)
        .take(5)
        .toList();
    final alertes = _alertes();
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent),
      child: Stack(
        children: [
          Positioned.fill(child: _carte(nouvelles, enCours)),
          Positioned.fill(child: _panneau(wide, enCours, terminees, alertes)),
          Positioned.fill(child: _barreHaut(alertes.length)),
          if (nouvelles.isNotEmpty) _demandePopup(nouvelles, wide),
        ],
      ),
    );
  }

  // â”€â”€ Carte â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  Widget _carte(List<Mission> nouvelles, List<Mission> enCours) {
    final scheme = Theme.of(context).colorScheme;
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
          final me = _me;
          if (me != null && !_centered) {
            _centered = true;
            _map.move(me, 15);
          }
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
        // Itinéraire actif vers le client de la première intervention.
        if (_route.length >= 2)
          PolylineLayer(
            polylines: [
              Polyline(
                points: _route,
                color: scheme.primary,
                strokeWidth: 6,
                borderColor: Colors.white,
                borderStrokeWidth: 2,
              ),
            ],
          ),
        MarkerLayer(markers: _marqueurs(nouvelles, enCours)),
      ],
    );
  }

  List<Marker> _marqueurs(List<Mission> nouvelles, List<Mission> enCours) {
    final out = <Marker>[];
    final scheme = Theme.of(context).colorScheme;
    final sel = nouvelles.isEmpty
        ? 0
        : _indexDemande.clamp(0, nouvelles.length - 1).toInt();
    for (var i = 0; i < nouvelles.length; i++) {
      final choisi = i == sel;
      out.add(
        Marker(
          point: nouvelles[i].clientPoint,
          width: choisi ? 60 : 48,
          height: choisi ? 60 : 48,
          alignment: Alignment.topCenter,
          child: Icon(
            Icons.location_on,
            size: choisi ? 56 : 44,
            color: scheme.error,
          ),
        ),
      );
    }
    for (final m in enCours) {
      out.add(
        Marker(
          point: m.clientPoint,
          width: 50,
          height: 50,
          child: Container(
            decoration: BoxDecoration(
              color: scheme.tertiary,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.surfaceLight, width: 3),
            ),
            child: const Icon(
              Icons.build_rounded,
              color: AppColors.surfaceLight,
              size: 24,
            ),
          ),
        ),
      );
    }
    final me = _me;
    if (me != null) {
      out.add(
        Marker(
          point: me,
          width: 44,
          height: 44,
          child: Container(
            decoration: BoxDecoration(
              color: Totem.lagunePale.withValues(alpha: 0.25),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: Totem.lagune,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.surfaceLight, width: 3),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return out;
  }

  // â”€â”€ Barre du haut â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  Widget _barreHaut(int nbAlertes) {
    final bandeau = _bandeauOps;
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final recentrer = _RondBouton(
                    icon: Icons.my_location_rounded,
                    tooltip: 'Recentrer sur ma position',
                    onTap: () {
                      setState(() => _suitGps = true);
                      _centrer();
                    },
                  );
                  final gains = _PastilleGains(
                    montant: _gainsDepuis(_aujourdhui),
                    onTap: _ouvrirGains,
                  );
                  final profil = _RondBouton(
                    icon: Icons.account_circle_rounded,
                    tooltip: 'Mon profil',
                    badge: nbAlertes > 0 ? '$nbAlertes' : null,
                    onTap: _ouvrirProfil,
                  );
                  final status = _pastilleStatut();
                  final capteurs = _etatsCapteurs();

                  if (constraints.maxWidth < 520) {
                    return Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [status, capteurs, recentrer, gains, profil],
                    );
                  }

                  return Row(
                    children: [
                      status,
                      const SizedBox(width: 8),
                      capteurs,
                      const Spacer(),
                      recentrer,
                      const SizedBox(width: 8),
                      gains,
                      const SizedBox(width: 8),
                      profil,
                    ],
                  );
                },
              ),
              if (bandeau != null) ...[const SizedBox(height: 6), bandeau],
              const SizedBox(height: 6),
              // Résilience hors ligne : visible uniquement si des actions
              // (stock, documents, missions) patientent dans l'outbox.
              const BandeauHorsLigne(),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface
                        .withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '© OpenStreetMap contributors',
                    style: TextStyle(
                      fontSize: 11,
                      color: context.textSecondary,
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

  /// Statut opérationnel : En mission > Alertes prêtes > Hors ligne.
  /// L'univers Pro est une RÉCEPTION PASSIVE : quand le travailleur est
  /// disponible (téléphone en poche, en veille), la pastille le dit
  /// explicitement — les alertes arrivent seules, décision en 1 écran.
  Widget _pastilleStatut() {
    final scheme = Theme.of(context).colorScheme;
    final (String label, Color couleur, IconData icone) = _enMission
        ? ('En mission', scheme.tertiary, Icons.navigation_rounded)
        : _disponible
        ? (
            'Alertes prêtes',
            scheme.secondary,
            Icons.notifications_active_rounded,
          )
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

  /// État des capteurs terrain : GPS et réseau, lisibles d'un coup d'Å“il.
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
            SpaceColors.proBg,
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

  // â”€â”€ Panneau coulissant â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  Widget _panneau(
    bool wide,
    List<Mission> enCours,
    List<Mission> terminees,
    List<Widget> alertes,
  ) {
    return LayoutBuilder(
      builder: (context, c) {
        final h = c.maxHeight;
        final mini = (200 / h).clamp(0.12, 0.5).toDouble();
        final init = (340 / h).clamp(mini, 0.7).toDouble();
        final sheet = DraggableScrollableSheet(
          initialChildSize: init,
          minChildSize: mini,
          maxChildSize: 0.92,
          snap: true,
          snapSizes: init > mini ? [init] : null,
          builder: (context, controller) =>
              _feuille(controller, enCours, terminees, alertes),
        );
        if (!wide) return sheet;
        return Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(width: 440, height: h, child: sheet),
        );
      },
    );
  }

  Widget _feuille(
    ScrollController controller,
    List<Mission> enCours,
    List<Mission> terminees,
    List<Widget> alertes,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final note = (_stats?['note_moyenne'] as num?)?.toDouble() ?? 0;
    final taux = _tauxAcceptation;
    final bas = MediaQuery.paddingOf(context).bottom;

    return Container(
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
      child: ListView(
        controller: controller,
        padding: EdgeInsets.fromLTRB(16, 10, 16, 32 + bas),
        children: [
          Center(
            child: Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: scheme.onSurface.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _enteteStatut(),
          const SizedBox(height: 14),
          ProviderWalletCard(
            snap: _wallet,
            onTap: () => _aller(ProviderRoutes.wallet),
          ),
          if (enCours.isNotEmpty) ...[
            const SectionTitle('Intervention en cours'),
            for (final m in enCours) _carteIntervention(m),
          ],
          if (alertes.isNotEmpty) ...[
            const SectionTitle('À faire'),
            for (final a in alertes) ...[a, const SizedBox(height: 10)],
          ],
          const SectionTitle('Mes indicateurs'),
          Row(
            children: [
              Expanded(
                child: _Kpi(
                  icon: Icons.star_rounded,
                  valeur: note.toStringAsFixed(1),
                  label: 'Ma note',
                  color: AppColors.gold,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Kpi(
                  icon: Icons.task_alt_rounded,
                  valeur: '$_termineesMois',
                  label: 'Terminées / mois',
                  color: scheme.secondary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Kpi(
                  icon: Icons.thumb_up_alt_rounded,
                  valeur: taux == null ? '—' : '$taux %',
                  label: 'Acceptation',
                  color: scheme.primary,
                ),
              ),
            ],
          ),
          const SectionTitle('Raccourcis'),
          AdaptiveGrid(
            minItemWidth: 150,
            maxColumns: 2,
            spacing: 12,
            runSpacing: 12,
            children: [
              QuickTile(
                icon: Icons.payments_rounded,
                label: 'Mes gains',
                color: scheme.secondary,
                onTap: _ouvrirGains,
              ),
              QuickTile(
                icon: Icons.account_balance_wallet_outlined,
                label: 'Recevoir mes paiements',
                color: scheme.secondary,
                onTap: () => showProviderMomoSheet(context),
              ),
              QuickTile(
                icon: Icons.psychology_alt_outlined,
                label: 'Mes compétences',
                color: scheme.primary,
                onTap: () => _aller('/provider/competences'),
              ),
              QuickTile(
                icon: Icons.savings_rounded,
                label: 'Mon portefeuille',
                color: AppColors.gold,
                onTap: () => _aller(ProviderRoutes.wallet),
              ),
              QuickTile(
                icon: Icons.shelves,
                label: 'Mon étagère',
                color: scheme.tertiary,
                onTap: () => _aller(ProviderRoutes.atelier),
              ),
              QuickTile(
                icon: Icons.report_problem_rounded,
                label: 'Interventions SOS',
                color: scheme.error,
                onTap: () => _aller('/provider/sos'),
              ),
            ],
          ),
          if (terminees.isNotEmpty) ...[
            const SectionTitle('Dernières interventions'),
            for (final m in terminees) _ligneHistorique(m),
          ],
        ],
      ),
    );
  }

  Widget _enteteStatut() {
    final on = _disponible;
    final aDemande = _missions.any((m) => m.status == MissionStatus.pending);
    final scheme = Theme.of(context).colorScheme;

    final Widget bouton = on
        ? OutlinedButton.icon(
            onPressed: _togglingDispo ? null : () => _basculerDispo(false),
            icon: _togglingDispo
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.6),
                  )
                : const Icon(Icons.pause_rounded, size: 28),
            label: const Text('Se mettre en pause'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(64),
              textStyle: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          )
        : FilledButton.icon(
            onPressed: _togglingDispo ? null : () => _basculerDispo(true),
            icon: _togglingDispo
                ? SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.6,
                      color: scheme.onSecondary,
                    ),
                  )
                : const Icon(Icons.power_settings_new_rounded, size: 30),
            label: const Text('Passer en ligne'),
            style: FilledButton.styleFrom(
              backgroundColor: scheme.secondary,
              foregroundColor: scheme.onSecondary,
              minimumSize: const Size.fromHeight(64),
              textStyle: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SizedBox(
              width: 36,
              height: 36,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (on)
                    AnimatedBuilder(
                      animation: _pulse,
                      builder: (context, _) {
                        final t = _pulse.value;
                        return Container(
                          width: 12 + 24 * t,
                          height: 12 + 24 * t,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: scheme.secondary.withValues(
                              alpha: 0.35 * (1 - t),
                            ),
                          ),
                        );
                      },
                    ),
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: on ? scheme.secondary : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    on ? 'Vous êtes en ligne' : 'Vous êtes hors ligne',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    on
                        ? (aDemande
                              ? 'Une demande vous attend.'
                              : 'Recherche de demandes autour de vous…')
                        : 'Passez en ligne pour recevoir des demandes.',
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.3,
                      color: context.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Ma position',
              iconSize: 28,
              icon: const Icon(Icons.my_location_rounded),
              onPressed: _centrer,
            ),
          ],
        ),
        const SizedBox(height: 14),
        bouton,
      ],
    );
  }

  Widget _carteIntervention(Mission m) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SoftCard(
        onTap: () => _ouvrir(m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  m.status.icone,
                  color: context.readable(m.status.couleur),
                  size: 34,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.problem,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      StatusPill(
                        label: m.status.libelle,
                        color: m.status.couleur,
                        icon: m.status.icone,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            AppButton(
              label: 'Ouvrir l\'intervention',
              icon: Icons.navigation_rounded,
              onPressed: () => _ouvrir(m),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ligneHistorique(Mission m) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        onTap: () => _ouvrir(m),
        child: Row(
          children: [
            Icon(
              m.status.icone,
              color: context.readable(m.status.couleur),
              size: 30,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                m.problem,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              TravelFee.fcfa(m.paidFcfa),
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: context.readable(scheme.secondary),
              ),
            ),
            const Icon(Icons.chevron_right_rounded),
          ],
        ),
      ),
    );
  }

  // â”€â”€ Demande entrante â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  Widget _demandePopup(List<Mission> nouvelles, bool wide) {
    final total = nouvelles.length;
    final i = _indexDemande.clamp(0, total - 1).toInt();
    final m = nouvelles[i];
    final busy = _busyId == m.id;
    final eta = (m.distanceKm / 25 * 60).ceil();
    final vehicule = switch (m.vehicleType) {
      'moto' => Icons.two_wheeler_rounded,
      'camion' => Icons.local_shipping_rounded,
      _ => Icons.directions_car_rounded,
    };
    final scheme = Theme.of(context).colorScheme;

    return Positioned.fill(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Align(
            alignment: wide ? Alignment.bottomLeft : Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 440 : 560),
              child: Material(
                color: scheme.surface,
                elevation: 14,
                shadowColor: Totem.nuit.withValues(alpha: 0.54),
                borderRadius: BorderRadius.circular(26),
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(color: scheme.secondary, width: 2.5),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.secondary,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              'NOUVELLE DEMANDE',
                              style: TextStyle(
                                color: scheme.onSecondary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1,
                              ),
                            ),
                          ),
                          const Spacer(),
                          if (total > 1) ...[
                            IconButton(
                              tooltip: 'Demande précédente',
                              icon: const Icon(Icons.chevron_left_rounded),
                              onPressed: () => _changerDemande(-1, nouvelles),
                            ),
                            Text(
                              '${i + 1}/$total',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Demande suivante',
                              icon: const Icon(Icons.chevron_right_rounded),
                              onPressed: () => _changerDemande(1, nouvelles),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 12),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          TravelFee.fcfa(m.travelFeeFcfa),
                          style: const TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      Text(
                        'Frais de déplacement',
                        style: TextStyle(
                          fontSize: 15,
                          color: context.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: scheme.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Icon(
                              vehicule,
                              color: scheme.primary,
                              size: 28,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  m.problem,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  m.clientName,
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    color: context.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          StatusPill(
                            label: '${m.distanceKm.toStringAsFixed(1)} km',
                            color: scheme.primary,
                            icon: Icons.near_me_rounded,
                          ),
                          StatusPill(
                            label: '≈ $eta min',
                            color: scheme.secondary,
                            icon: Icons.schedule_rounded,
                          ),
                        ],
                      ),
                      if (m.description != null &&
                          m.description!.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          m.description!,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            color: context.textSecondary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      // Actions rapides en 1 clic, accessibles avant même
                      // d'accepter : orientation vers le client ou appel.
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final ok = await ouvrirNavigation(
                                  lat: m.clientPoint.latitude,
                                  lng: m.clientPoint.longitude,
                                  libelle: 'Client',
                                );
                                if (!ok && mounted) {
                                  _msg(
                                    'Aucune application de navigation trouvée.',
                                  );
                                }
                              },
                              icon: const Icon(Icons.route_rounded, size: 20),
                              label: const Text('Itinéraire'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: AppButton(
                              label: 'Refuser',
                              variant: AppButtonVariant.secondary,
                              onPressed: busy ? null : () => _agir(m, 'refuse'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: AppButton(
                              label: 'Accepter',
                              icon: Icons.check_rounded,
                              loading: busy,
                              onPressed: () => _agir(m, 'accept'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // â”€â”€ Alertes â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  List<Widget> _alertes() {
    final liste = <Widget>[];
    final id = _identity;
    final scheme = Theme.of(context).colorScheme;

    if (id != null && !id.soumis) {
      liste.add(
        _Alerte(
          icon: Icons.badge_outlined,
          color: scheme.tertiary,
          titre: 'Envoyez vos documents',
          texte:
              'Sans dossier d\'identité, votre compte ne peut pas être validé.',
          onTap: () => _aller('/provider/identity'),
        ),
      );
    } else if (id != null && id.statutValidation == 'rejected') {
      liste.add(
        _Alerte(
          icon: Icons.error_outline_rounded,
          color: scheme.error,
          titre: 'Dossier refusé',
          texte: (id.motifRefus ?? '').isEmpty
              ? 'Corrigez votre dossier et renvoyez-le.'
              : 'Motif : ${id.motifRefus}',
          onTap: () => _aller('/provider/identity'),
        ),
      );
    } else if (id != null && id.statutValidation == 'pending') {
      liste.add(
        _Alerte(
          icon: Icons.hourglass_top_rounded,
          color: scheme.primary,
          titre: 'Dossier en cours de vérification',
          texte: 'Vous recevrez des demandes dès qu\'il sera validé.',
        ),
      );
    }

    return liste;
  }
}

// ----------------------------------------------------------------------------
// Widgets
// ----------------------------------------------------------------------------

class _RondBouton extends StatelessWidget {
  const _RondBouton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Badge(
        isLabelVisible: badge != null,
        label: badge == null ? null : Text(badge!),
        child: Material(
          color: scheme.surface,
          elevation: 5,
          shadowColor: Totem.nuit.withValues(alpha: 0.45),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 54,
              height: 54,
              child: Icon(icon, size: 28, color: scheme.onSurface),
            ),
          ),
        ),
      ),
    );
  }
}

class _PastilleGains extends StatelessWidget {
  const _PastilleGains({required this.montant, required this.onTap});

  final int montant;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Gains du jour : ${TravelFee.fcfa(montant)}. Ouvrir le détail',
      child: Material(
        color: scheme.surface,
        elevation: 5,
        shadowColor: Totem.nuit.withValues(alpha: 0.54),
        borderRadius: BorderRadius.circular(30),
        child: InkWell(
          borderRadius: BorderRadius.circular(30),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'AUJOURD\'HUI',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                  Text(
                    TravelFee.fcfa(montant),
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.icon,
    required this.valeur,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String valeur;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      child: Column(
        children: [
          Icon(icon, size: 26, color: context.readable(color)),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              valeur,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: TextStyle(fontSize: 13, color: context.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _Alerte extends StatelessWidget {
  const _Alerte({
    required this.icon,
    required this.color,
    required this.titre,
    required this.texte,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String titre;
  final String texte;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fg = context.readable(color);
    final radius = BorderRadius.circular(AppTheme.radiusMd);
    return Material(
      color: color.withValues(alpha: 0.10),
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: color.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              Icon(icon, color: fg, size: 30),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titre,
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: fg,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      texte,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.35,
                        color: context.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null) Icon(Icons.chevron_right_rounded, color: fg),
            ],
          ),
        ),
      ),
    );
  }
}
