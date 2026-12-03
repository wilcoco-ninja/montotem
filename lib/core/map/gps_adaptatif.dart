import 'dart:async';
import 'dart:developer' as developer;

import 'package:geolocator/geolocator.dart';

/// GPS adaptatif : haute précision quand ça roule, économie à l'arrêt.
///
/// Un zémidjan qui roule a besoin d'une position fraîche, environ chaque
/// seconde ; arrêté à un feu ou en attente de client, la précision maximale
/// ne sert à rien et vide la batterie. Ce service bascule seul entre deux
/// réglages :
///  - en mouvement (vitesse ≥ [seuilMouvement] m/s) : précision haute,
///    `distanceFilter` [filtreRapide] m (mise à jour ≈ chaque seconde) ;
///  - à l'arrêt (vitesse < [seuilArret] m/s pendant [dureeArret]) : précision
///    moyenne, `distanceFilter` [filtreArret] m, et un « battement de cœur »
///    [coeurArret] qui rejoue la dernière position pour garder l'écran vivant.
///
/// Le passage en économie est volontairement lent (hystérésis de
/// [dureeArret]) pour éviter les oscillations aux arrêts courts ; la reprise
/// en haute précision est immédiate dès qu'une vitesse notable est mesurée.
///
/// Aucune dépendance Flutter : utilisable aussi dans l'isolat du service au
/// premier plan ([SuiviPremierPlan]).
class GpsAdaptatif {
  GpsAdaptatif({
    this.seuilMouvement = 2.0,
    this.seuilArret = 0.4,
    this.dureeArret = const Duration(seconds: 20),
    this.filtreRapide = 5,
    this.filtreArret = 25,
    this.coeurArret = const Duration(seconds: 8),
  });

  /// Vitesse (m/s) au-delà de laquelle on considère que ça roule.
  final double seuilMouvement;

  /// Vitesse (m/s) en dessous de laquelle on considère qu'on est à l'arrêt.
  final double seuilArret;

  /// Durée d'arrêt continu avant de basculer en économie d'énergie.
  final Duration dureeArret;

  /// DistanceFilter en mouvement (m) — ≈ 1 mise à jour par seconde.
  final int filtreRapide;

  /// DistanceFilter à l'arrêt (m) — quelques mises à jour par minute.
  final int filtreArret;

  /// Période du battement de cœur à l'arrêt (5 à 10 s recommandé).
  final Duration coeurArret;

  StreamSubscription<Position>? _abonnement;
  StreamController<Position>? _sortie;
  Timer? _coeur;
  Timer? _minuteurArret;
  Position? _derniere;
  DateTime _derniereDate = DateTime.fromMillisecondsSinceEpoch(0);
  bool _eco = false;

  /// Vitesse en m/s : celle du capteur si elle est plausible, sinon
  /// distance / durée entre deux positions (web, GPS sans vitesse Doppler).
  static double vitesseEffective({
    required double vitesseCapteur,
    required double distanceMetres,
    required Duration duree,
  }) {
    if (!vitesseCapteur.isNaN &&
        vitesseCapteur > 0.05 &&
        vitesseCapteur < 70) {
      return vitesseCapteur;
    }
    if (duree.inMilliseconds <= 0) return 0;
    return distanceMetres * 1000 / duree.inMilliseconds;
  }

  /// Le mode économie d'énergie est-il actif ?
  bool get economieActive => _eco;

  /// Dernière position connue (rejouée par le battement de cœur).
  Position? get derniere => _derniere;

  /// Flux de positions adaptatif. Un service à la fois : appelez [arreter]
  /// avant de redémarrer sur une autre écran ou mission.
  Stream<Position> demarrer() {
    arreter();
    _sortie = StreamController<Position>.broadcast();
    _ecouter();
    return _sortie!.stream;
  }

  /// Stoppe le flux et tous les minuteurs.
  Future<void> arreter() async {
    await _abonnement?.cancel();
    _abonnement = null;
    _coeur?.cancel();
    _coeur = null;
    _minuteurArret?.cancel();
    _minuteurArret = null;
    await _sortie?.close();
    _sortie = null;
    _eco = false;
    _derniere = null;
  }

  /// (Re)lance l'écoute GPS avec les réglages du mode courant.
  void _ecouter() {
    _abonnement?.cancel();
    final LocationSettings reglages = _eco
        ? LocationSettings(
            accuracy: LocationAccuracy.medium,
            distanceFilter: filtreArret,
          )
        : LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: filtreRapide,
          );
    try {
      _abonnement = Geolocator.getPositionStream(
        locationSettings: reglages,
      ).listen(
        _surPosition,
        onError: (Object e) {
          developer.log('Flux GPS', error: e, name: 'GpsAdaptatif');
        },
      );
    } catch (e) {
      developer.log('GPS indisponible', error: e, name: 'GpsAdaptatif');
    }
    _coeur?.cancel();
    _coeur = _eco
        ? Timer.periodic(coeurArret, (_) => _battement())
        : null;
  }

  void _surPosition(Position p) {
    final precedente = _derniere;
    final avant = _derniereDate;
    _derniere = p;
    _derniereDate = DateTime.now();
    _sortie?.add(p);

    final vitesse = vitesseEffective(
      vitesseCapteur: p.speed,
      distanceMetres: precedente == null
          ? 0
          : Geolocator.distanceBetween(
              precedente.latitude,
              precedente.longitude,
              p.latitude,
              p.longitude,
            ),
      duree: _derniereDate.difference(avant),
    );

    if (!_eco) {
      if (vitesse >= seuilMouvement) {
        // Ça roule : on annule tout compte à rebours vers l'éco.
        _minuteurArret?.cancel();
        _minuteurArret = null;
      } else if (vitesse < seuilArret) {
        // Arrêté : on programme la bascule en économie (hystérésis).
        _minuteurArret ??= Timer(dureeArret, _passerEnEco);
      }
    } else if (vitesse >= seuilMouvement) {
      // Reprise de la route : retour immédiat en haute précision.
      _minuteurArret?.cancel();
      _minuteurArret = null;
      _eco = false;
      _ecouter();
    }
  }

  void _passerEnEco() {
    _minuteurArret = null;
    if (_eco || _sortie == null) return;
    _eco = true;
    developer.log('GPS : passage en économie (arrêt)', name: 'GpsAdaptatif');
    _ecouter();
  }

  /// Rejoue la dernière position pour garder l'affichage à jour pendant
  /// les périodes d'arrêt (le GPS ne parle presque plus).
  void _battement() {
    final p = _derniere;
    if (p != null && _sortie != null) _sortie!.add(p);
  }
}
