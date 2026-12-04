import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:latlong2/latlong.dart';

import 'package:montotem/core/map/carte_config.dart';

/// Résultat d'un calcul d'itinéraire
class RouteResult {
  final int index; // Index de la route (0 = principale, 1+ = alternatives)
  final double distanceMeters;
  final double durationSeconds;
  final List<LatLng> geometry;
  final String summary;

  /// true = ligne droite (OSRM indisponible) : distance sous-estimée.
  final bool isFallback;

  RouteResult({
    this.index = 0,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.geometry,
    required this.summary,
    this.isFallback = false,
  });

  /// Distance en kilomètres
  double get distanceKm => distanceMeters / 1000;

  /// Durée en minutes
  double get durationMinutes => durationSeconds / 60;

  /// Temps estimé à pied (~5 km/h - comme Google Maps)
  Duration get walkingTime {
    final hours = distanceKm / 5;
    return Duration(hours: hours.floor(), minutes: ((hours % 1) * 60).round());
  }

  /// Temps estimé à moto (~40 km/h - comme Google Maps pour deux-roues)
  Duration get motorcycleTime {
    final hours = distanceKm / 40;
    return Duration(hours: hours.floor(), minutes: ((hours % 1) * 60).round());
  }

  /// Temps estimé en voiture (~50 km/h - comme Google Maps en ville)
  Duration get carTime {
    final hours = distanceKm / 50;
    return Duration(hours: hours.floor(), minutes: ((hours % 1) * 60).round());
  }

  /// Formatage du temps (ex: "12 min")
  static String formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    if (hours > 0) {
      return '${hours}h ${minutes}min';
    }
    return '${minutes}min';
  }

  /// Formatage de la durée pour affichage court
  String get formattedDuration {
    final minutes = durationMinutes.round();
    if (minutes < 60) return '$minutes min';
    final hours = (minutes / 60).floor();
    final remainingMinutes = minutes % 60;
    if (remainingMinutes == 0) return '${hours}h';
    return '${hours}h ${remainingMinutes}min';
  }

  /// Copie avec de nouveaux paramètres potentiels
  RouteResult copyWith({int? index, bool? isFallback}) {
    return RouteResult(
      index: index ?? this.index,
      distanceMeters: distanceMeters,
      durationSeconds: durationSeconds,
      geometry: geometry,
      summary: summary,
      isFallback: isFallback ?? this.isFallback,
    );
  }
}

/// Service de calcul d'itinéraires utilisant OSRM (Open Source Routing Machine)
/// API gratuite, pas de clé requise
class RoutingService {
  static const String _baseUrl = CarteConfig.osrmBaseUrl;

  /// Client unique, timeouts courts taillés pour la 3G : un itinéraire qui
  /// tarde n'est plus un itinéraire — le fallback ligne droite prend le
  /// relais et l'écran ne se fige jamais.
  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 4),
      receiveTimeout: const Duration(seconds: 8),
      sendTimeout: const Duration(seconds: 4),
    ),
  );

  /// Mini-cache mémoire : évite de redemander deux fois le même itinéraire
  /// à quelques secondes d'intervalle (deux écrans, GPS qui bavarde).
  /// Clé = profil + coordonnées arrondies à 3 décimales (~110 m).
  static final Map<String, (DateTime, List<RouteResult>)> _cacheMemoire = {};
  static const Duration _cacheTtl = Duration(seconds: 30);
  static const int _cacheTailleMax = 16;

  /// Calcule un itinéraire entre deux points
  ///
  /// [origin] Point de départ
  /// [destination] Point d'arrivée
  /// [profile] Profil de transport: 'driving', 'walking', 'cycling'
  /// [alternatives] Nombre maximum d'itinéraires alternatifs à retourner (0 = aucun)
  ///
  /// Retourne une liste de RouteResult (le premier est le meilleur)
  Future<List<RouteResult>> getRoutes({
    required LatLng origin,
    required LatLng destination,
    String profile = 'driving',
    int alternatives = 2, // Demande jusqu'à 2 alternatives
  }) async {
    final cleCache =
        '$profile|${origin.latitude.toStringAsFixed(3)},'
        '${origin.longitude.toStringAsFixed(3)}|'
        '${destination.latitude.toStringAsFixed(3)},'
        '${destination.longitude.toStringAsFixed(3)}';
    final entreCache = _cacheMemoire[cleCache];
    if (entreCache != null &&
        DateTime.now().difference(entreCache.$1) < _cacheTtl) {
      return entreCache.$2;
    }

    try {
      // Construction de l'URL OSRM avec alternatives
      // OSRM retourne naturellement plusieurs routes si disponibles
      final url = Uri.parse(
        '$_baseUrl/$profile/${origin.longitude},${origin.latitude};${destination.longitude},${destination.latitude}?overview=full&geometries=geojson&alternatives=${alternatives > 0 ? 'true' : 'false'}',
      );

      final response = await _dio.getUri<Map<String, dynamic>>(url);
      final data = response.data;
      if (data == null) {
        throw Exception('Réponse OSRM vide');
      }

      final routes = data['routes'];
      if (data['code'] != 'Ok' || routes is! List || routes.isEmpty) {
        throw Exception('Aucun itinéraire trouvé');
      }

      final results = <RouteResult>[];

      for (var i = 0; i < routes.length; i++) {
        final route = routes[i];
        final geometry = route['geometry'];

        // Conversion GeoJSON → Liste de LatLng
        final coordinates = geometry['coordinates'] as List;
        final points = coordinates.map((coord) {
          return LatLng(coord[1] as double, coord[0] as double);
        }).toList();

        final distance = route['distance'] as double;
        results.add(
          RouteResult(
            index: i,
            distanceMeters: distance,
            durationSeconds: route['duration'] as double,
            geometry: points,
            summary: '${(distance / 1000).toStringAsFixed(1)} km',
            isFallback: false, // Par défaut, ce n'est pas un fallback
          ),
        );
      }

      // Trier par durée (le plus rapide en premier)
      results.sort((a, b) => a.durationSeconds.compareTo(b.durationSeconds));

      // Réattribuer les index après tri
      for (var i = 0; i < results.length; i++) {
        results[i] = results[i].copyWith(index: i);
      }

      if (_cacheMemoire.length >= _cacheTailleMax) {
        _cacheMemoire.remove(_cacheMemoire.keys.first);
      }
      _cacheMemoire[cleCache] = (DateTime.now(), results);

      return results;
    } catch (e) {
      // En cas d'erreur, retourne un itinéraire simplifié (ligne droite)
      return [_createDirectRoute(origin, destination)];
    }
  }

  /// Calcule un itinéraire (retourne uniquement le meilleur)
  /// Méthode conservée pour compatibilité
  Future<RouteResult> getRoute({
    required LatLng origin,
    required LatLng destination,
    String profile = 'driving',
  }) async {
    final routes = await getRoutes(
      origin: origin,
      destination: destination,
      profile: profile,
      alternatives: 0,
    );
    return routes.first;
  }

  /// Crée un itinéraire direct (ligne droite) en cas d'erreur OSRM
  RouteResult _createDirectRoute(LatLng origin, LatLng destination) {
    // Calcul de la distance à vol d'oiseau (formule de Haversine)
    final distance = _haversineDistance(origin, destination);

    // Durée estimée en voiture (50 km/h)
    final durationHours = distance / 50;
    final durationSeconds = durationHours * 3600;

    return RouteResult(
      index: 0,
      distanceMeters: distance * 1000,
      durationSeconds: durationSeconds,
      geometry: [origin, destination],
      summary: '${distance.toStringAsFixed(1)} km (à vol d\'oiseau)',
      isFallback: true,
    );
  }

  /// Calcule la distance entre deux points (formule de Haversine)
  double _haversineDistance(LatLng point1, LatLng point2) {
    const double earthRadius = 6371; // km

    final lat1 = point1.latitude * (math.pi / 180);
    final lat2 = point2.latitude * (math.pi / 180);
    final deltaLat = (point2.latitude - point1.latitude) * (math.pi / 180);
    final deltaLon = (point2.longitude - point1.longitude) * (math.pi / 180);

    final a =
        math.sin(deltaLat / 2) * math.sin(deltaLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(deltaLon / 2) *
            math.sin(deltaLon / 2);

    final c = 2 * math.asin(math.sqrt(a));

    return earthRadius * c;
  }

  /// Calcule la distance à vol d'oiseau entre deux points
  double calculateDistance(LatLng point1, LatLng point2) {
    return _haversineDistance(point1, point2);
  }

  /// Écart minimal (en mètres) entre un point et une polyligne : sert à ne
  /// redemander un itinéraire à OSRM QUE quand le conducteur s'en écarte
  /// vraiment (économie de données en 3G, ~150 m recommandé).
  static double deviationFromRouteMeters(LatLng point, List<LatLng> route) {
    if (route.isEmpty) return double.infinity;
    if (route.length == 1) {
      return _instance._haversineDistance(point, route.first) * 1000;
    }
    var meilleur = double.infinity;
    for (var i = 0; i < route.length - 1; i++) {
      final d = _distancePointSegmentMetres(point, route[i], route[i + 1]);
      if (d < meilleur) meilleur = d;
    }
    return meilleur;
  }

  static final RoutingService _instance = RoutingService();

  /// Distance point → segment [a,b] en mètres (projection orthogonale).
  static double _distancePointSegmentMetres(LatLng p, LatLng a, LatLng b) {
    // Passage en coordonnées locales métriques autour de `a`.
    const rTerre = 6371000.0;
    final latRef = a.latitude * math.pi / 180;
    double mx(double lat, double lon) =>
        lon * math.pi / 180 * rTerre * math.cos(latRef);
    double my(double lat) => lat * math.pi / 180 * rTerre;

    final px = mx(p.latitude, p.longitude);
    final py = my(p.latitude);
    final ax = mx(a.latitude, a.longitude);
    final ay = my(a.latitude);
    final bx = mx(b.latitude, b.longitude);
    final by = my(b.latitude);

    final dx = bx - ax;
    final dy = by - ay;
    final longueur2 = dx * dx + dy * dy;
    if (longueur2 == 0) {
      final ex = px - ax;
      final ey = py - ay;
      return math.sqrt(ex * ex + ey * ey);
    }
    var t = ((px - ax) * dx + (py - ay) * dy) / longueur2;
    t = t.clamp(0.0, 1.0);
    final ex = px - (ax + t * dx);
    final ey = py - (ay + t * dy);
    return math.sqrt(ex * ex + ey * ey);
  }
}
