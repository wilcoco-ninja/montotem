import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/constants/app_constants.dart';
import 'package:montotem/core/map/tuiles_osm.dart';
import 'package:montotem/core/services/routing_service.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/utils/responsive.dart';
import 'package:montotem/core/utils/app_request_timeout.dart';
import 'package:montotem/core/utils/user_error_message.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/core/widgets/transport_asset_image.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/features/auth/data/location_service.dart';
import 'package:montotem/features/rides/data/ride_service.dart';
import 'package:montotem/features/rides/data/ride_tariff_service.dart';
import 'package:montotem/features/rides/domain/ride_model.dart';
import 'package:montotem/features/rides/domain/ride_tariff.dart';
import 'package:montotem/features/wallet/domain/montant_local.dart';

/// Demande de course : itinéraire, service, estimation tarifaire et paiement.
class RideRequestScreen extends StatefulWidget {
  const RideRequestScreen({
    super.key,
    this.kind,
    this.departure,
    this.arrival,
    this.rideService,
    this.tariffService,
    this.locationService,
    this.routingService,
  });

  final RideKind? kind;
  final LatLng? departure;
  final LatLng? arrival;
  final RideService? rideService;
  final RideTariffService? tariffService;
  final LocationService? locationService;
  final RoutingService? routingService;

  @override
  State<RideRequestScreen> createState() => _RideRequestScreenState();
}

class _RideRequestScreenState extends State<RideRequestScreen> {
  static const int _tarifMin = 100;
  static const LatLng _dantokpa = LatLng(6.3727119, 2.4335084);
  static const LatLng _positionRepli = LatLng(
    AppConstants.initialLatitude,
    AppConstants.initialLongitude,
  );

  /// Devise de la zone de prise en charge (XOF au Bénin). La ville sera
  /// passée ici quand le parcours client la connaîtra (profil, géocodage).
  Devise get _devise => MontantLocal.deCourse();

  late final RideService _rides = widget.rideService ?? RideService();
  late final RideTariffService _tarifsService =
      widget.tariffService ?? RideTariffService();
  late final LocationService _location =
      widget.locationService ?? LocationService();
  late final RoutingService _routing =
      widget.routingService ?? RoutingService();
  final MapController _mapController = MapController();
  final TextEditingController _repereDepart = TextEditingController();
  final TextEditingController _repereArrivee = TextEditingController(
    text: 'Marché Dantokpa',
  );

  late RideKind _kind = widget.kind ?? RideKind.zemidjan;
  RidePaymentMethod _paiement = RidePaymentMethod.mtn;
  RideTariffs _tarifs = const RideTariffs();

  LatLng? _depart;
  late final LatLng _arrivee = widget.arrival ?? _dantokpa;
  List<LatLng> _routeGeometry = const [];
  int? _distanceM;
  int? _durationSeconds; // Durée réelle récupérée par le service de routage
  int _tarif = 0; // Tarif calculé automatiquement par l'application

  bool _initialisation = true;
  String? _initialisationError;
  bool _calcul = false;
  bool _isSubmitting = false;
  bool _mapReady = false;
  int _calculSeq = 0;

  @override
  void initState() {
    super.initState();
    _depart = widget.departure;
    if (widget.departure != null) {
      _repereDepart.text = 'Point de départ choisi';
    }
    if (widget.arrival != null) {
      _repereArrivee.text = 'Destination choisie';
    }
    _init();
  }

  @override
  void dispose() {
    _mapController.dispose();
    _repereDepart.dispose();
    _repereArrivee.dispose();
    super.dispose();
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _init() async {
    try {
      final active = await _rides.courseActiveClient().timeout(
        appRequestTimeout,
      );
      if (active != null) {
        if (mounted) context.pushReplacement('/rides/${active.id}');
        return;
      }
      final tariffs = await _tarifsService.charger();
      if (!mounted) return;
      setState(() {
        _tarifs = tariffs;
        _initialisationError = null;
        _initialisation = false;
      });
      if (widget.departure == null) {
        unawaited(_localiser());
      } else {
        _ajusterCarte();
        unawaited(_recalculer());
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _tarif = 0;
        _initialisationError = messageErreurUtilisateur(
          context,
          error,
          source: 'RideRequest.initialization',
        );
        _initialisation = false;
      });
    }
  }

  Future<void> _reessayerInitialisation() async {
    if (_initialisation) return;
    setState(() {
      _initialisation = true;
      _initialisationError = null;
    });
    await _init();
  }

  Future<void> _localiser() async {
    try {
      final p = await _location.getCurrentLocation();
      if (!mounted) return;
      setState(() => _depart = LatLng(p.latitude, p.longitude));
      _ajusterCarte();
      unawaited(_recalculer());
    } on LocationPermissionException catch (e) {
      if (mounted) _msg(e.message);
    } catch (_) {
      if (mounted) _msg('Impossible de vous localiser. Activez le GPS.');
    }
  }

  Future<void> _recalculer() async {
    final d = _depart;
    final a = _arrivee;
    if (d == null) return;
    final seq = ++_calculSeq;
    setState(() {
      _calcul = true;
      _routeGeometry = const [];
      _distanceM = null;
      _durationSeconds = null;
      _tarif = 0;
    });
    _ajusterCarte();

    RouteResult routeRes;
    try {
      routeRes = await _routing
          .getRoute(origin: d, destination: a)
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      if (!mounted || seq != _calculSeq) return;
      setState(() => _calcul = false);
      _msg(context.tr('requestTimeout'));
      return;
    } catch (_) {
      if (!mounted || seq != _calculSeq) return;
      setState(() => _calcul = false);
      _msg(context.tr('networkLost'));
      return;
    }
    if (!mounted || seq != _calculSeq) return;

    // Itinéraire indisponible : ligne droite × 1,25 (même coefficient routier
    // que les missions de dépannage).
    final coef = routeRes.isFallback ? 1.25 : 1.0;
    final metres = (routeRes.distanceMeters * coef).round();
    final secondes = (routeRes.durationSeconds * coef).round();

    // Estimation calculée selon la grille tarifaire active.
    final tarifCalcule = _tarifs
        .pour(_kind)
        .estimer(metres, durationSeconds: secondes);

    setState(() {
      _distanceM = metres;
      _durationSeconds = secondes;
      _routeGeometry = routeRes.geometry;
      _calcul = false;
      _tarif = tarifCalcule;
    });
    _ajusterCarte();
  }

  void _ajusterCarte() {
    if (!_mapReady) return;
    final points = _routeGeometry.length >= 2
        ? _routeGeometry
        : [_depart ?? _positionRepli, _arrivee];
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: points,
        padding: const EdgeInsets.fromLTRB(32, 72, 32, 28),
      ),
    );
  }

  int _tarifPour(RideKind kind) {
    final distance = _distanceM;
    if (distance == null) return 0;
    return _tarifs
        .pour(kind)
        .estimer(distance, durationSeconds: _durationSeconds ?? 0);
  }

  void _changerService(RideKind k) {
    if (_kind == k) return;
    final m = _distanceM;
    final s = _durationSeconds ?? 0;

    // Recalcule automatiquement le tarif selon le nouveau type de service choisi (Zémidjan ou Tricycle)
    final nouveauTarif = m != null
        ? _tarifs.pour(k).estimer(m, durationSeconds: s)
        : _tarif;

    setState(() {
      _kind = k;
      _tarif = nouveauTarif;
    });
  }

  String? _texteOuNull(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : t;
  }

  /// Durée estimée du trajet, en minutes (texte vide si inconnue).
  String _dureeTexte() {
    final s = _durationSeconds;
    if (s == null || s <= 0) return '';
    return '≈ ${(s / 60).ceil()} min';
  }

  Future<void> _envoyer() async {
    if (_isSubmitting) return;
    FocusScope.of(context).unfocus();
    final d = _depart;
    final a = _arrivee;
    final m = _distanceM;
    if (d == null) {
      _msg('Indiquez le point de départ.');
      return;
    }
    if (m != null && m < 100) {
      _msg('Le départ et la destination sont trop proches.');
      return;
    }
    if (_tarif < _tarifMin) {
      _msg('Tarif invalide.');
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final id = await _rides.creer(
        kind: _kind,
        depart: d,
        arrivee: a,
        paiement: _paiement,
        adresseDepart: _texteOuNull(_repereDepart),
        adresseArrivee: _texteOuNull(_repereArrivee),
      );
      if (!mounted) return;
      context.pushReplacement('/rides/$id');
    } on RideException catch (e) {
      if (!mounted) return;
      if (e.code == 'COURSE_EN_COURS') {
        // Réseau lent : la première demande est peut-être déjà passée.
        // On ouvre la course existante au lieu d'afficher une erreur.
        try {
          final active = await _rides.courseActiveClient();
          if (active != null && mounted) {
            context.pushReplacement('/rides/${active.id}');
            return;
          }
        } on RideException {
          // On retombe sur le message d'erreur ci-dessous.
        }
      }
      if (mounted) _msg(e.message);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: ContentWidth(
        maxWidth: 720,
        child: Column(
          children: [
            Expanded(flex: 6, child: _carteItineraire(theme)),
            Expanded(
              flex: 4,
              child: Material(
                color: AppColors.clientSheetCream,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    Expanded(
                      child: _initialisation
                          ? const Center(child: CircularProgressIndicator())
                          : _initialisationError != null
                          ? Padding(
                              padding: EdgeInsets.all(context.gutter),
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.cloud_off_outlined,
                                      color: theme.colorScheme.error,
                                      size: 28,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      context.tr('errorGenericTitle'),
                                      style: theme.textTheme.titleMedium,
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      _initialisationError!,
                                      textAlign: TextAlign.center,
                                    ),
                                    TextButton(
                                      onPressed: () =>
                                          unawaited(_reessayerInitialisation()),
                                      style: TextButton.styleFrom(
                                        minimumSize: const Size(48, 48),
                                      ),
                                      child: Text(context.tr('retry')),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ListView(
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              padding: EdgeInsets.fromLTRB(
                                context.gutter,
                                22,
                                context.gutter,
                                20,
                              ),
                              children: _contenu(),
                            ),
                    ),
                    if (!_initialisation && _initialisationError == null)
                      _boutonCommander(theme),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _carteItineraire(ThemeData theme) {
    final depart = _depart ?? _positionRepli;
    final arrivee = _arrivee;
    final centre = LatLng(
      (depart.latitude + arrivee.latitude) / 2,
      (depart.longitude + arrivee.longitude) / 2,
    );
    final geometry = _routeGeometry.length >= 2
        ? _routeGeometry
        : [depart, arrivee];
    final scheme = theme.colorScheme;

    return Stack(
      fit: StackFit.expand,
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: centre,
            initialZoom: 13,
            onMapReady: () {
              _mapReady = true;
              _ajusterCarte();
            },
          ),
          children: [
            const TuilesMonTotem(),
            PolylineLayer(
              polylines: [
                Polyline(
                  points: geometry,
                  strokeWidth: 7,
                  color: scheme.surface,
                ),
                Polyline(
                  points: geometry,
                  strokeWidth: 4,
                  color: AppColors.routeBlue,
                ),
              ],
            ),
            MarkerLayer(
              markers: [
                Marker(
                  point: depart,
                  width: 46,
                  height: 46,
                  child: _RouteMarker(
                    color: scheme.secondary,
                    icon: Icons.trip_origin_rounded,
                  ),
                ),
                Marker(
                  point: arrivee,
                  width: 46,
                  height: 46,
                  child: _RouteMarker(
                    color: scheme.error,
                    icon: Icons.flag_rounded,
                  ),
                ),
              ],
            ),
          ],
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Row(
                children: [
                  _CarteIconButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: 'Retour',
                    onPressed: () => context.pop(),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surface.withValues(alpha: 0.96),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Départ',
                            style: TextStyle(
                              color: context.textSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            _texteOuNull(_repereDepart) ?? 'Ma position',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: scheme.onSurface,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Arrivée',
                            style: TextStyle(
                              color: context.textSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            _texteOuNull(_repereArrivee) ?? 'Destination',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: scheme.onSurface,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _CarteIconButton(
                    icon: Icons.history_rounded,
                    tooltip: 'Mes courses',
                    onPressed: () => context.push('/rides'),
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          right: 10,
          bottom: 10,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface.withValues(alpha: 0.95),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Text(
                '© OpenStreetMap',
                style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _contenu() {
    final kinds = [RideKind.zemidjan, RideKind.tricyclePassagers];
    return [
      const Text(
        'Sélection et paiement',
        style: TextStyle(
          color: AppColors.inkLight,
          fontSize: 22,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 6),
      const SizedBox(height: 10),
      for (final kind in kinds) ...[
        _KindTile(
          kind: kind,
          selected: _kind == kind,
          prix: _tarifPour(kind),
          duree: _dureeTexte(),
          devise: _devise,
          onTap: () => _changerService(kind),
        ),
        const SizedBox(height: 10),
      ],
      const SizedBox(height: 8),
      _cartePaiement(),
    ];
  }

  Widget _boutonCommander(ThemeData theme) {
    final scheme = theme.colorScheme;
    final peutCommander =
        !_isSubmitting && !_calcul && _depart != null && _tarif >= _tarifMin;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(context.gutter, 10, context.gutter, 12),
        child: SizedBox(
          width: double.infinity,
          height: 52,
          child: FilledButton(
            onPressed: peutCommander ? _envoyer : null,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.paymentTeal,
              foregroundColor: AppColors.surfaceLight,
              disabledBackgroundColor: scheme.surfaceContainerHighest,
              disabledForegroundColor: scheme.onSurfaceVariant,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            child: _isSubmitting
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: AppColors.surfaceLight,
                    ),
                  )
                : Text(
                    _calcul ? 'Calcul du trajet...' : 'Commander maintenant',
                    textAlign: TextAlign.center,
                  ),
          ),
        ),
      ),
    );
  }

  Future<void> _choisirPaiement() async {
    final choix = await showModalBottomSheet<RidePaymentMethod>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final method in RidePaymentMethod.values)
              ListTile(
                title: Text(method.libelle),
                leading: Icon(
                  method == _paiement
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: method == _paiement
                      ? AppColors.paymentTeal
                      : AppColors.textSecondaryLight,
                ),
                onTap: () => Navigator.pop(sheetContext, method),
              ),
          ],
        ),
      ),
    );
    if (choix != null && mounted) setState(() => _paiement = choix);
  }

  Widget _cartePaiement() {
    return InkWell(
      onTap: _isSubmitting ? null : _choisirPaiement,
      borderRadius: BorderRadius.circular(16),
      child: Material(
        color: AppColors.surfaceLight,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: AppColors.inkLight.withValues(alpha: 0.10)),
        ),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(
                Icons.account_balance_wallet_rounded,
                color: AppColors.paymentTeal,
                size: 28,
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mobile Money (Moneroo)',
                      style: TextStyle(
                        color: AppColors.inkLight,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Débit sécurisé',
                      style: TextStyle(
                        color: AppColors.textSecondaryLight,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textSecondaryLight,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KindTile extends StatelessWidget {
  const _KindTile({
    required this.kind,
    required this.selected,
    required this.prix,
    required this.duree,
    required this.devise,
    required this.onTap,
  });

  final RideKind kind;
  final bool selected;
  final int prix;
  final String duree;
  final Devise devise;
  final VoidCallback onTap;

  /// Libellé exact de la maquette + badge coloré + couleur TEXTE AAA.
  /// (`RideKind.libelle` reste inchangé : consommé par le suivi, l'historique
  /// et l'app conducteur.)
  static (String, String, Color) _presentation(RideKind k) => switch (k) {
    RideKind.zemidjan => (
      'Zémidjan',
      'Safran',
      AppColors.amberText, // 7,9:1 sur blanc
    ),
    RideKind.tricyclePassagers => (
      'Kloboto Passager',
      'Passagers',
      AppColors.successText, // 7,3:1 sur blanc
    ),
    RideKind.tricycleFret => (
      'Kloboto Colis/Marchandise',
      'Fret',
      AppColors.successText,
    ),
  };

  static Widget _icone(RideKind kind, Color color) => TransportAssetImage(
    code: kind.code,
    semanticLabel: kind.libelle,
    size: 40,
    color: color,
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(18);
    final (libelle, badge, accent) = _presentation(kind);
    return Semantics(
      button: true,
      selected: selected,
      label: '$libelle. ${kind.description}',
      child: Material(
        color: selected
            ? AppColors.paymentTeal.withValues(alpha: 0.07)
            : scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected
                ? AppColors.paymentTeal
                : scheme.onSurface.withValues(alpha: 0.25),
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 76),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  _icone(kind, accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          libelle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: scheme.onSurface,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$badge · ${duree.isEmpty ? 'durée à calculer' : duree}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        prix > 0
                            ? MontantLocal.formater(prix, devise: devise)
                            : 'Calcul...',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          color: scheme.onSurface,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                      if (selected) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Sélectionné',
                          style: TextStyle(
                            color: accent,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ],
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

class _RouteMarker extends StatelessWidget {
  const _RouteMarker({required this.color, required this.icon});

  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 2.5),
        ),
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, color: color, size: 23),
        ),
      ),
    );
  }
}

class _CarteIconButton extends StatelessWidget {
  const _CarteIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface.withValues(alpha: 0.96),
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        constraints: const BoxConstraints.tightFor(width: 52, height: 52),
        icon: Icon(icon, color: scheme.onSurface),
      ),
    );
  }
}
