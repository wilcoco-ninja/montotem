import 'dart:async';

import 'package:geolocator/geolocator.dart';

class LocationPermissionException implements Exception {
  final String message;
  const LocationPermissionException(this.message);
  @override
  String toString() => message;
}

/// Le GPS ne répond pas dans le délai imparti (12 s) : ciel couvert,
/// intérieur, réseau lent. L'appelant propose alors une position de repli.
class LocationTimeoutException implements Exception {
  const LocationTimeoutException();

  @override
  String toString() =>
      'Le GPS met trop de temps à répondre. Réessayez ou saisissez un repère.';
}

class LocationService {
  /// Durée maximale d'attente d'un fix GPS.
  static const Duration delaiFix = Duration(seconds: 12);

  /// Au-delà de cette précision (en mètres), la position est considérée
  /// imprécise : l'interface doit avertir et proposer un repère local.
  static const double precisionSeuilM = 50;

  Future<Position> getCurrentLocation() async {
    final bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const LocationPermissionException(
        'Les services de localisation sont désactivés.',
      );
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw const LocationPermissionException(
          'Permission de localisation refusée.',
        );
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw const LocationPermissionException(
        'Permission de localisation refusée définitivement. Activez-la dans les paramètres de l\'appareil.',
      );
    }

    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      ).timeout(delaiFix);
    } on TimeoutException {
      throw const LocationTimeoutException();
    }
  }

  Stream<Position> watchPosition() {
    return Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      ),
    );
  }

  double distanceBetween(
    double startLat,
    double startLng,
    double endLat,
    double endLng,
  ) => Geolocator.distanceBetween(startLat, startLng, endLat, endLng);
}
