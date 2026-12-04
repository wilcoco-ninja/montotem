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
    this.precisionMax = 30.0,
    this.sautMaxArret = 20.0,
  });

  /// Précision horizontale maximale acceptée (m) : au-delà, la position est
  /// du bruit (sauf si aucun bon point récent n'existe — on affiche quand
  /// même plutôt qu'une carte figée).
  final double precisionMax;

  /// Déplacement maximal (m) considéré comme du bruit quand le véhicule est
  /// à l'arrêt : en dessous, le repère ne bouge PAS (anti micro-sauts sur le
  /// bas-côté ou les pistes en terre).
  final double sautMaxArret;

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

  /// Dernier point JUGÉ fiable (après filtre anti-saut) : c'est lui qui est
  /// diffusé aux écrans et rejoué par le battement de cœur.
  Position? _derniereAffichee;
  DateTime _derniereDate = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _derniereDateAffichee = DateTime.fromMillisecondsSinceEpoch(0);
  bool _eco = false;

  /// Vitesse en m/s : celle du capteur si elle est plausible, sinon
  /// distance / durée entre deux positions (web, GPS sans vitesse Doppler).
  static double vitesseEffective({
    required double vitesseCapteur,
    required double distanceMetres,
    required Duration duree,
  }) {
    if (!vitesseCapteur.isNaN && vitesseCapteur > 0.05 && vitesseCapteur < 70) {
      return vitesseCapteur;
    }
    if (duree.inMilliseconds <= 0) return 0;
    return distanceMetres * 1000 / duree.inMilliseconds;
  }

  /// Le mode économie d'énergie est-il actif ?
  bool get economieActive => _eco;

  /// Dernière position fiable connue (rejouée par le battement de cœur).
  Position? get derniere => _derniereAffichee ?? _derniere;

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
    _derniereAffichee = null;
    _derniereDateAffichee = DateTime.fromMillisecondsSinceEpoch(0);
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
      _abonnement = Geolocator.getPositionStream(locationSettings: reglages)
          .listen(
            _surPosition,
            onError: (Object e) {
              developer.log('Flux GPS', error: e, name: 'GpsAdaptatif');
            },
          );
    } catch (e) {
      developer.log('GPS indisponible', error: e, name: 'GpsAdaptatif');
    }
    _coeur?.cancel();
    _coeur = _eco ? Timer.periodic(coeurArret, (_) => _battement()) : null;
  }

  void _surPosition(Position p) {
    final precedente = _derniere;
    final avant = _derniereDate;
    final maintenant = DateTime.now();
    final affichee = _derniereAffichee;

    _derniere = p;
    _derniereDate = maintenant;

    // ---- Filtre anti-saut (affichage uniquement) ---------------------------
    // L'état interne (vitesse, hystérésis éco) avance TOUJOURS ; seule la
    // position diffusée aux écrans est filtrée. La lecture locale reste
    // fluide (1-2 s) : c'est le réseau, pas le GPS, qui est espacé en 3G.
    var aAfficher = p;
    if (affichee != null) {
      final distanceAffichee = Geolocator.distanceBetween(
        affichee.latitude,
        affichee.longitude,
        p.latitude,
        p.longitude,
      );
      final vitesseBrute = vitesseEffective(
        vitesseCapteur: p.speed,
        distanceMetres: distanceAffichee,
        duree: maintenant.difference(_derniereDateAffichee),
      );
      final fixRecent =
          maintenant.difference(_derniereDateAffichee) <
          const Duration(seconds: 15);

      if (vitesseBrute < seuilArret && distanceAffichee < sautMaxArret) {
        // Micro-sauts à l'arrêt (bruit GPS sur le bas-côté, pistes en
        // terre) : le repère reste exactement où il est.
        aAfficher = affichee;
      } else if (p.accuracy > precisionMax && fixRecent) {
        // Précision inutilisable alors qu'un bon point date de moins de
        // 15 s : on garde le dernier point fiable.
        aAfficher = affichee;
      }
    }
    if (aAfficher != affichee) {
      _derniereAffichee = p;
      _derniereDateAffichee = maintenant;
    }
    _sortie?.add(aAfficher);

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
    final p = _derniereAffichee ?? _derniere;
    if (p != null && _sortie != null) _sortie!.add(p);
  }
}
