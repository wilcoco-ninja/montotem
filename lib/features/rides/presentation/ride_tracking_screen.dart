import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show RealtimeChannel;
import 'package:url_launcher/url_launcher.dart';

import 'package:montotem/features/rides/presentation/widgets/moyens_paiement_row.dart';

import 'package:montotem/core/offline/outbox_service.dart';
import 'package:montotem/core/power/ecran_suivi_actif.dart';
import 'package:montotem/core/storage/local_cache.dart';
import 'package:montotem/core/services/routing_service.dart';
import 'package:montotem/core/state/machine_etats.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/totem_palette.dart';
import 'package:montotem/core/theme/app_theme.dart';
import 'package:montotem/core/widgets/app_button.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/core/widgets/bandeau_securite_nuit.dart';
import 'package:montotem/features/emergency/data/emergency_connectivity.dart';
import 'package:montotem/features/fun/presentation/widgets/carte_verification_conducteur.dart';
import 'package:montotem/features/fun/presentation/widgets/espace_apaisement.dart';
import 'package:montotem/features/fun/presentation/widgets/panneau_attente.dart';
import 'package:montotem/features/rides/data/ride_service.dart';
import 'package:montotem/features/rides/domain/ride_model.dart';
import 'package:montotem/features/rides/presentation/widgets/section_avis.dart';
import 'package:montotem/features/wallet/domain/montant_local.dart';
import 'package:montotem/core/map/tuiles_osm.dart';
import 'package:montotem/core/services/resilience_mission.dart';

/// Suivi d'une course côté client : carte en direct, état, conducteur,
/// paiement, annulation. Se met à jour par Supabase Realtime.
class RideTrackingScreen extends StatefulWidget {
  const RideTrackingScreen({super.key, required this.rideId});

  final String rideId;

  @override
  State<RideTrackingScreen> createState() => _RideTrackingScreenState();
}

class _RideTrackingScreenState extends State<RideTrackingScreen> {
  static const Distance _distance = Distance();

  /// Item 4 : seuil (en mètres) de fermeture du divertissement pendant
  /// l'approche du conducteur.
  static const double _seuilApprocheMetres = 100;

  /// Devise de la zone de la course (XOF au Bénin). La ville de prise en
  /// charge sera passée ici quand elle sera connue du parcours client.
  Devise get _devise => MontantLocal.deCourse();

  final RideService _service = RideService();
  final RoutingService _routing = RoutingService();
  final MapController _map = MapController();

  RealtimeChannel? _canal;

  // Socle commun : etat reseau affiche a l'ecran et resynchronise la machine
  // a etats des qu'il revient (realtime + rechargement silencieux).
  bool _horsLigne = false;
  StreamSubscription<bool>? _connSub;

  Ride? _ride;
  List<LatLng> _route = const [];
  bool _routeDemandee = false;
  bool _mapPrete = false;
  bool _cadre = false;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  bool _avisPasse = false;

  /// Item 4 : le divertissement se ferme DÉFINITIVEMENT dès que le
  /// conducteur passe sous les 100 m — la vibration ne joue qu'une fois.
  bool _alerteProximite = false;

  @override
  void initState() {
    super.initState();
    _charger();
    // Realtime est la source unique : au changement en base et à chaque
    // (re)souscription (coupure réseau rétablie, reprise d'arrière-plan),
    // l'écran se rafraîchit. Plus de polling périodique en double.
    estHorsLigne().then((v) {
      if (mounted) setState(() => _horsLigne = v);
    });
    // Retour du reseau : la machine a etats cliente se resynchronise
    // immediatement avec celle du conducteur (realtime + rechargement).
    _connSub = horsLigneStream().listen((v) {
      if (!mounted) return;
      setState(() => _horsLigne = v);
      if (!v) _charger(silencieux: true);
    });
    _canal = _service.ecouterCourse(
      widget.rideId,
      () {
        if (mounted) _charger(silencieux: true);
      },
      onAbonne: () {
        if (mounted) _charger(silencieux: true);
      },
    );
  }

  @override
  void dispose() {
    _connSub?.cancel();
    final c = _canal;
    if (c != null) _service.arreter(c);
    _map.dispose();
    super.dispose();
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Widget _sectionAvis() {
    return SectionAvis(
      titre: 'Notez votre conducteur',
      sousTitre:
          'Une note et un commentaire aident les prochains clients '
          '(20 caractères = 5 points bonus).',
      labelCommentaire: 'Commentaire (500 caractères maximum)',
      onEnvoyer: (etoiles, commentaire) async {
        try {
          final pts = await _service.laisserAvis(
            widget.rideId,
            etoiles,
            commentaire,
          );
          unawaited(_charger(silencieux: true));
          return pts;
        } on RideException catch (e) {
          if (mounted) _msg(e.message);
          return -1;
        }
      },
      onPasse: () => setState(() => _avisPasse = true),
    );
  }

  Future<void> _charger({bool silencieux = false}) async {
    if (!silencieux) setState(() => _loading = true);
    // Etat reseau : alimente le bandeau hors ligne (donnees datant du
    // dernier echange reussi).
    final horsLigne = await OutboxService.reseauIndisponible();
    if (mounted && horsLigne != _horsLigne) {
      setState(() => _horsLigne = horsLigne);
    }
    // Offline-first : le cache local peint la course AVANT le réseau,
    // l'interface s'affiche en quelques millisecondes puis se rafraîchit
    // en tâche de fond dès que Supabase répond.
    if (_ride == null) {
      final brutCache = LocalCache.instance.lire(
        RideService.cleCacheCourse(widget.rideId),
      );
      if (brutCache != null) {
        try {
          final r = Ride.fromJson(
            Map<String, dynamic>.from(jsonDecode(brutCache) as Map),
          );
          if (mounted) {
            setState(() {
              _ride = r;
              _loading = false;
              _error = null;
            });
          }
        } catch (_) {}
      }
    }
    try {
      final r = await _service.details(widget.rideId);
      if (!mounted) return;
      setState(() {
        _ride = r;
        _error = null;
      });
      _verifierProximite(r);
      _ajusterCarte();
      if (!_routeDemandee) {
        _routeDemandee = true;
        unawaited(_chargerRoute(r));
      }
    } on RideException catch (e) {
      if (mounted && _ride == null) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _chargerRoute(Ride r) async {
    // Résilience côté client : contact du conducteur/prestataire (nom,
    // téléphone, point exact) et tracé complet en cache disque — appel
    // `tel:` et suivi du trajet possibles même réseau coupé.
    unawaited(
      ResilienceMission.sauverContact(
        r.id,
        nom: r.providerName,
        telephone: r.providerPhone,
        latitude: r.pickup.latitude,
        longitude: r.pickup.longitude,
      ),
    );
    final res = await _routing.getRoute(
      origin: r.pickup,
      destination: r.dropoff,
    );
    if (!mounted) return;
    if (res.isFallback) {
      final cache = ResilienceMission.lireItineraire(r.id);
      if (cache != null) {
        setState(() => _route = cache);
        return;
      }
    } else {
      unawaited(ResilienceMission.sauverItineraire(r.id, res.geometry));
    }
    setState(() => _route = res.geometry);
  }

  void _ajusterCarte() {
    final r = _ride;
    if (!_mapPrete || _cadre || r == null) return;
    _cadre = true;
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: [
          r.pickup,
          r.dropoff,
          if (r.providerPoint != null) r.providerPoint!,
        ],
        padding: const EdgeInsets.all(70),
        maxZoom: 16,
      ),
    );
  }

  Future<void> _appeler(String? phone) async {
    final tel = phone?.replaceAll(RegExp(r'[^\d+]'), '');
    if (tel == null || tel.isEmpty) {
      _msg('Numéro pas encore disponible.');
      return;
    }
    try {
      await launchUrl(Uri(scheme: 'tel', path: tel));
    } catch (_) {
      if (mounted) _msg('Impossible de lancer l\'appel.');
    }
  }

  Future<void> _copier(String texte) async {
    await Clipboard.setData(ClipboardData(text: texte));
    if (!mounted) return;
    _msg('Numéro copié.');
  }

  Future<void> _annuler(Ride r) async {
    final scheme = Theme.of(context).colorScheme;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Annuler la course ?'),
        content: Text(
          r.providerId == null
              ? 'Votre demande sera retirée.'
              : 'Le conducteur sera prévenu.',
          style: const TextStyle(fontSize: 16),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Non, garder'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            child: const Text('Oui, annuler'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _busy = true);
    try {
      await _service.action(r.id, 'cancel', motif: 'Annulée par le client');
      await _charger(silencieux: true);
    } on RideException catch (e) {
      if (mounted) _msg(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  double _metresEntre(LatLng a, LatLng b) =>
      _distance.as(LengthUnit.Meter, a, b);

  /// Divertissement fermé ? Vrai si le verrou de proximité est posé OU si
  /// la distance live est déjà sous le seuil (double garde : le realtime
  /// peut livrer une position serrée avant le passage dans _charger).
  bool _approcheProche(Ride r) {
    if (_alerteProximite) return true;
    final d = _distanceApproche(r);
    return d != null && d <= _seuilApprocheMetres;
  }

  /// Carte de vérification (item 4) : photo, plaque/identifiant, code de
  /// sécurité. Données réelles du parcours client ; plaque manquante →
  /// identifiant court dérivé de l'identifiant du conducteur.
  Widget _carteVerification(Ride r) {
    final plaque = (r.providerPlaque ?? '').trim();
    final id = r.providerId ?? '';
    final identifiant = id.length >= 6
        ? 'ID ${id.substring(0, 6).toUpperCase()}'
        : '';
    return CarteVerificationConducteur(
      nom: r.providerName ?? 'Conducteur',
      photoUrl: (r.providerPhoto ?? '').trim().isEmpty ? null : r.providerPhoto,
      plaque: plaque.isNotEmpty ? plaque : identifiant,
      code: (r.otpCode ?? '').trim().isEmpty ? null : r.otpCode,
      onAppeler: r.providerPhone == null
          ? null
          : () => _appeler(r.providerPhone),
    );
  }

  /// Distance conducteur → point de départ pendant l'approche, ou null
  /// hors phase d'approche (recherche, arrivé, en course…).
  double? _distanceApproche(Ride r) {
    final prov = r.providerPoint;
    if (r.status != RideStatus.accepted || prov == null) return null;
    return _metresEntre(prov, r.pickup);
  }

  /// Item 4 — transition automatique : dès que le conducteur est à moins
  /// de 100 m, fermer le divertissement et vibrer (une seule fois). Le
  /// verrou reste posé jusqu'à la fin de l'écran : pas de clignotement si
  /// la position oscille autour du seuil.
  void _verifierProximite(Ride r) {
    if (_alerteProximite) return;
    final d = _distanceApproche(r);
    if (d == null || d > _seuilApprocheMetres) return;
    _alerteProximite = true;
    unawaited(HapticFeedback.heavyImpact());
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final r = _ride;
    // Écran toujours allumé pendant le suivi de la course (wakelock
    // logiciel + voile tamisé après 10 s d'inactivité) : le client
    // garde la carte sous les yeux sans éteindre l'écran ni vider
    // la batterie. Le thème de l'app n'est pas modifié.
    return EcranSuiviActif(
      child: Scaffold(
        appBar: AppBar(title: const Text('Ma course')),
        body: _loading && r == null
            ? const Center(child: CircularProgressIndicator())
            : _error != null && r == null
            ? Center(
                child: SingleChildScrollView(
                  child: ErrorState(message: _error!, onRetry: _charger),
                ),
              )
            : r == null
            ? const SizedBox.shrink()
            : LayoutBuilder(
                builder: (context, c) {
                  final lateral = c.maxWidth >= 720 || c.maxWidth > c.maxHeight;
                  if (lateral) {
                    return Row(
                      children: [
                        Expanded(child: _carte(r)),
                        SizedBox(
                          width: math.min(c.maxWidth * 0.42, 460.0),
                          child: _panneau(r, lateral: true),
                        ),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      if (_horsLigne) _bandeauHorsLigne(),
                      Expanded(flex: 4, child: _carte(r)),
                      Expanded(flex: 5, child: _panneau(r)),
                    ],
                  );
                },
              ),
      ),
    );
  }

  /// Bandeau fin affiche quand la course rendue vient du cache local
  /// (reseau coupe) : le client sait que les donnees datent du dernier
  /// echange reussi. Theme inchange (couleurs semantiques du theme).
  Widget _bandeauHorsLigne() {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              Icon(
                Icons.cloud_off_rounded,
                size: 16,
                color: scheme.onSecondaryContainer,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Hors ligne — dernières données connues',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _carte(Ride r) {
    final scheme = Theme.of(context).colorScheme;
    final prov = r.providerPoint;
    final versDepart = r.status == RideStatus.accepted && prov != null;

    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: r.pickup,
        initialZoom: 14,
        onMapReady: () {
          _mapPrete = true;
          _ajusterCarte();
        },
      ),
      children: [
        const TuilesMonTotem(),
        PolylineLayer(
          polylines: [
            Polyline(
              points: _route.length >= 2 ? _route : [r.pickup, r.dropoff],
              color: scheme.primary.withValues(alpha: 0.75),
              strokeWidth: 5,
              borderColor: AppColors.surfaceLight,
              borderStrokeWidth: 2,
            ),
            if (versDepart)
              Polyline(
                points: [prov, r.pickup],
                color: scheme.tertiary,
                strokeWidth: 4,
              ),
          ],
        ),
        MarkerLayer(
          markers: [
            Marker(
              point: r.pickup,
              width: 48,
              height: 48,
              alignment: Alignment.topCenter,
              child: Icon(Icons.location_on, size: 44, color: scheme.secondary),
            ),
            Marker(
              point: r.dropoff,
              width: 48,
              height: 48,
              alignment: Alignment.topCenter,
              child: Icon(Icons.location_on, size: 44, color: scheme.error),
            ),
            if (prov != null && r.status.actif)
              Marker(
                point: prov,
                width: 46,
                height: 46,
                child: Container(
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.surfaceLight, width: 3),
                  ),
                  child: Icon(
                    r.kind.icone,
                    color: AppColors.surfaceLight,
                    size: 22,
                  ),
                ),
              ),
          ],
        ),
        const RichAttributionWidget(
          attributions: [TextSourceAttribution('© OpenStreetMap contributors')],
        ),
      ],
    );
  }

  Widget _panneau(Ride r, {bool lateral = false}) {
    final theme = Theme.of(context);

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: lateral
            ? BorderRadius.zero
            : const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Totem.nuit.withValues(alpha: 0.35),
            blurRadius: 20,
            offset: lateral ? const Offset(-4, 0) : const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        left: !lateral,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (BandeauSecuriteNuit.dansLeProtocoleNuit()) ...[
                const BandeauSecuriteNuit(afficherPartage: true),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Icon(
                    r.kind.icone,
                    size: 30,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      r.kind.libelle,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  StatusPill(
                    label: r.status.libelle,
                    color: r.status.couleur,
                    icon: r.status.icone,
                  ),
                ],
              ),
              if (r.status != RideStatus.cancelled) ...[
                const SizedBox(height: 14),
                _Etapes(status: r.status),
              ],
              const SizedBox(height: 12),
              ..._etat(r),
              // Item 4 — pendant l'approche : espace d'apaisement léger
              // (sondages + blagues/devinettes). Dès que le conducteur passe
              // sous les 100 m (ou est arrivé) : fermeture automatique du
              // divertissement, vibration, et carte de vérification seule
              // (photo, plaque/identifiant, code de sécurité).
              if (r.status == RideStatus.requested) ...[
                const SizedBox(height: 12),
                PanneauAttente(position: r.pickup),
              ] else if (r.status == RideStatus.accepted) ...[
                const SizedBox(height: 12),
                if (_approcheProche(r))
                  _carteVerification(r)
                else
                  EspaceApaisement(position: r.pickup),
              ] else if (r.status == RideStatus.arrived) ...[
                const SizedBox(height: 12),
                _carteVerification(r),
              ],
              const SizedBox(height: 12),
              const SectionTitle('Détails'),
              SoftCard(
                child: Column(
                  children: [
                    InfoRow(
                      icon: Icons.trip_origin_rounded,
                      label: 'Départ',
                      value: (r.pickupAddress ?? '').isEmpty
                          ? 'Point choisi sur la carte'
                          : r.pickupAddress!,
                    ),
                    InfoRow(
                      icon: Icons.flag_rounded,
                      label: 'Arrivée',
                      value: (r.dropoffAddress ?? '').isEmpty
                          ? 'Point choisi sur la carte'
                          : r.dropoffAddress!,
                    ),
                    InfoRow(
                      icon: Icons.route_rounded,
                      label: 'Distance',
                      value: r.distanceLibelle,
                    ),
                    InfoRow(
                      icon: Icons.payments_outlined,
                      label: r.status == RideStatus.completed
                          ? 'Prix final'
                          : 'Prix fixe officiel',
                      value: MontantLocal.formater(r.prixFcfa, devise: _devise),
                    ),
                    InfoRow(
                      icon: Icons.account_balance_wallet_outlined,
                      label: 'Paiement',
                      value: r.payment.libelle,
                    ),
                  ],
                ),
              ),
              if (r.status == RideStatus.completed &&
                  !r.reviewed &&
                  !_avisPasse) ...[
                const SizedBox(height: 16),
                _sectionAvis(),
              ],
              const SizedBox(height: 16),
              if (r.status == RideStatus.requested ||
                  r.status == RideStatus.accepted ||
                  r.status == RideStatus.arrived)
                AppButton(
                  label: 'Annuler la course',
                  icon: Icons.close_rounded,
                  variant: AppButtonVariant.secondary,
                  loading: _busy,
                  onPressed: () => _annuler(r),
                ),
              if (r.status.termine)
                AppButton(
                  label: 'Nouvelle course',
                  icon: Icons.add_rounded,
                  onPressed: () => context.pushReplacement('/ride/new'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Bloc principal selon l'état de la course.
  List<Widget> _etat(Ride r) {
    final scheme = Theme.of(context).colorScheme;
    switch (r.status) {
      case RideStatus.requested:
        final minutes = DateTime.now().difference(r.createdAt).inMinutes;
        return [
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Recherche d\'un conducteur depuis '
                  '${minutes < 1 ? 'moins d\'une minute' : '$minutes min'}…',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                const LinearProgressIndicator(minHeight: 6),
                const SizedBox(height: 10),
                Text(
                  'Les conducteurs proches ont été prévenus. Sans réponse '
                  'après 30 minutes, la demande expire. Vous pouvez aussi '
                  'proposer un prix plus élevé en annulant puis en '
                  'redemandant.',
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    color: context.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ];

      case RideStatus.accepted:
      case RideStatus.arrived:
      case RideStatus.inProgress:
        final prov = r.providerPoint;
        String? proximite;
        if (r.status == RideStatus.accepted && prov != null) {
          final m = _metresEntre(prov, r.pickup).round();
          final minutes = math.max(1, (m / 1000 * 1.25 / 25 * 60).ceil());
          proximite = 'À ${formaterDistance(m)} de vous · environ $minutes min';
        } else if (r.status == RideStatus.arrived) {
          proximite = 'Votre conducteur est arrivé au point de départ.';
        }
        return [
          SoftCard(
            child: Row(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: scheme.primary.withValues(alpha: 0.12),
                  child: Icon(r.kind.icone, color: scheme.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.providerName ?? 'Conducteur',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (proximite != null)
                        Text(
                          proximite,
                          style: TextStyle(
                            fontSize: 14.5,
                            color: context.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                if (r.providerPhone != null &&
                    r.status != RideStatus.inProgress)
                  IconButton.filledTonal(
                    iconSize: 26,
                    tooltip: 'Appeler le conducteur',
                    icon: const Icon(Icons.call_rounded),
                    onPressed: () => _appeler(r.providerPhone),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          MoyensPaiementRow(methode: r.payment),
          const SizedBox(height: 12),
          _cartePaiement(r),
        ];

      case RideStatus.completed:
        final change = r.finalFareFcfa != null && r.finalFareFcfa != r.fareFcfa;
        return [
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      color: scheme.secondary,
                      size: 30,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Course terminée',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Montant à régler : ${MontantLocal.formater(r.prixFcfa, devise: _devise)}'
                  '${change ? ' (prix convenu : ${MontantLocal.formater(r.fareFcfa, devise: _devise)})' : ''}',
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _cartePaiement(r),
        ];

      case RideStatus.verifying:
        final minutesRestantes = r.otpExpiresAt
            ?.difference(DateTime.now())
            .inMinutes;
        return [
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.pin_rounded, size: 30),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Fin de course',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Le conducteur a terminé. Montant : '
                  '${MontantLocal.formater(r.prixFcfa, devise: _devise)}. '
                  'Transmettez-lui ce code pour valider la fin de la course :',
                  style: TextStyle(
                    fontSize: 15.5,
                    height: 1.4,
                    color: context.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  ),
                  child: Text(
                    (r.otpCode ?? '').isEmpty
                        ? 'Code indisponible'
                        : (r.otpCode!),
                    style: const TextStyle(
                      fontSize: 32,
                      letterSpacing: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (minutesRestantes != null && minutesRestantes > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Ce code expire dans ${minutesRestantes < 1 ? 1 : minutesRestantes} min. '
                      'La commission du conducteur n\'est débitée qu\'après '
                      'cette validation.',
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.4,
                        color: context.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _cartePaiement(r),
        ];

      case RideStatus.cancelled:
        return [
          SoftCard(
            child: Row(
              children: [
                Icon(Icons.cancel_rounded, color: scheme.error, size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    (r.cancelReason ?? '').isEmpty
                        ? 'Cette course a été annulée.'
                        : r.cancelReason!,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ];
    }
  }

  Widget _cartePaiement(Ride r) {
    final scheme = Theme.of(context).colorScheme;
    final momo = r.providerMomo;
    final montant = MontantLocal.formater(r.prixFcfa, devise: _devise);

    if (!r.payment.mobileMoney) {
      return SoftCard(
        child: Row(
          children: [
            const Icon(Icons.payments_outlined, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Espèces : remettez $montant au conducteur à l\'arrivée.',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (momo == null) {
      return SoftCard(
        child: Text(
          'Paiement ${r.payment.libelle} : le numéro du conducteur s\'affiche '
          'ici dès qu\'il est disponible.',
          style: TextStyle(
            fontSize: 15.5,
            height: 1.4,
            color: context.textSecondary,
          ),
        ),
      );
    }

    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Payez $montant par ${momo.methode.libelle} au conducteur :',
            style: const TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        momo.numero,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if ((momo.titulaire ?? '').isNotEmpty)
                        Text(
                          'Au nom de ${momo.titulaire}',
                          style: const TextStyle(fontSize: 14.5),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  iconSize: 26,
                  tooltip: 'Copier le numéro',
                  icon: const Icon(Icons.copy_rounded),
                  onPressed: () => _copier(momo.numero),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Recherche → En route → Arrivé → En course → Terminée.
class _Etapes extends StatelessWidget {
  const _Etapes({required this.status});

  final RideStatus status;

  static const _labels = [
    'Recherche',
    'En route',
    'Arrivé',
    'En course',
    'Terminée',
  ];

  int get _index =>
      // vérification du code OTP = étape finale affichée comme « Terminée ».
      status == RideStatus.verifying
      ? 4
      : EtatMission.depuisCourse(status.value).etapeCourse;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final courant = _index;
    final fini = status == RideStatus.completed;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < _labels.length; i++)
          Expanded(
            child: Column(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < courant || (i == courant && fini)
                        ? scheme.secondary
                        : (i == courant ? scheme.primary : Colors.transparent),
                    border: Border.all(
                      color: i <= courant
                          ? Colors.transparent
                          : scheme.onSurface.withValues(alpha: 0.4),
                      width: 2,
                    ),
                  ),
                  child: i < courant || (i == courant && fini)
                      ? const Icon(
                          Icons.check_rounded,
                          color: AppColors.surfaceLight,
                          size: 20,
                        )
                      : Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: i == courant
                                ? scheme.onPrimary
                                : scheme.onSurface.withValues(alpha: 0.8),
                          ),
                        ),
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _labels[i],
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: i == courant
                          ? FontWeight.w800
                          : FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
