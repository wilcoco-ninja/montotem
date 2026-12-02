import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import 'package:montotem/features/weather/application/alerte_meteo.dart';
import 'package:montotem/features/weather/data/weather_service.dart';

/// Provider dédié météo : source unique de vérité pour tous les écrans.
///
/// Interroge Open-Meteo (gratuit, sans clé) pour la position du client,
/// se rafraîchit toutes les 10 minutes ou si le client se déplace de plus
/// de 3 km. UN SEUL timer pour toute l'application, libéré à la fermeture
/// du provider. Aucune donnée inventée : en cas d'échec réseau,
/// [indisponible] vaut vrai et l'interface affiche « Météo indisponible ».
class WeatherProvider extends ChangeNotifier {
  WeatherProvider({WeatherService? service})
    : _meteo = service ?? WeatherService.instance;

  final WeatherService _meteo;

  static const Duration _delaiRafraichissement = Duration(minutes: 10);
  static const double _deplacementKm = 3;

  Timer? _timer;
  LatLng? _surveillee;
  LatLng? _chargePour;
  WeatherData? _actuelle;
  PrevisionMeteo? _previsions;
  bool _chargement = false;
  bool _echec = false;
  bool _vivante = true;

  /// Dernière météo RÉELLE connue, ou null si rien n'est disponible.
  WeatherData? get actuelle => _actuelle;

  /// Dernières prévisions réelles connues, ou null.
  PrevisionMeteo? get previsions => _previsions;

  bool get chargement => _chargement;

  /// Vrai si aucune donnée réelle n'est disponible (hors ligne, service
  /// injoignable) : afficher « Météo indisponible », jamais une invention.
  bool get indisponible => _echec && _actuelle == null;

  /// Interprétation à 4 niveaux + conseil court, ou null sans donnée réelle.
  AlerteMeteo? get alerte {
    final w = _actuelle;
    if (w == null) return null;
    return interpreterMeteo(w, _previsions);
  }

  /// Les écrans qui connaissent la position du client la déclarent ici.
  /// Le provider décide seul de (re)charger : premier appel, déplacement de
  /// plus de 3 km, ou tick du timer (10 minutes).
  void surveiller(double latitude, double longitude) {
    final pos = LatLng(latitude, longitude);
    _surveillee = pos;
    _timer ??= Timer.periodic(_delaiRafraichissement, (_) => rafraichir());
    final chargee = _chargePour;
    final deplace =
        chargee == null ||
        WeatherService.kmBetween(
              chargee.latitude,
              chargee.longitude,
              pos.latitude,
              pos.longitude,
            ) >
            _deplacementKm;
    // Différé hors phase de build : surveiller() est appelé depuis
    // initState (WeatherAlertBanner) pendant le layout de la sliver list ;
    // charger() notifie ses auditeurs de façon synchrone avant son premier
    // await, ce qui déclencherait « setState() or markNeedsBuild() called
    // during build » et une tempête d'exceptions à chaque frame.
    if (deplace) scheduleMicrotask(charger);
  }

  /// Recharge immédiatement (bouton réessayer, tick du timer).
  Future<void> rafraichir({bool force = true}) => charger(force: force);

  Future<void> charger({bool force = false}) async {
    final pos = _surveillee;
    if (pos == null) return;
    _chargement = true;
    notifyListeners();
    final w = await _meteo.tryGetWeather(
      latitude: pos.latitude,
      longitude: pos.longitude,
      forceRefresh: force,
    );
    final p = await _meteo.tryGetPrevisions(
      latitude: pos.latitude,
      longitude: pos.longitude,
    );
    if (!_vivante) return;
    _chargement = false;
    // Même en échec on mémorise la position demandée : les tentatives
    // suivantes passent par le timer, on ne martèle pas le réseau.
    _chargePour = pos;
    if (w != null) {
      _actuelle = w;
      _echec = false;
    } else if (_actuelle == null) {
      _echec = true;
    }
    if (p != null) _previsions = p;
    notifyListeners();
  }

  @override
  void dispose() {
    _vivante = false;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
