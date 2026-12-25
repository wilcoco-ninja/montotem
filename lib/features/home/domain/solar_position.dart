import 'dart:math' as math;

/// Position solaire géocentrique approximative pour le rendu du terminateur.
class SolarPosition {
  const SolarPosition._({
    required this.declination,
    required this.subsolarLongitude,
  });

  factory SolarPosition.at(DateTime instant) {
    final utc = instant.toUtc();
    final dayOfYear = utc.difference(DateTime.utc(utc.year)).inDays + 1;
    final hours = utc.hour + utc.minute / 60 + utc.second / 3600;

    return SolarPosition._(
      declination:
          -23.44 *
          _degreesToRadians *
          math.cos(2 * math.pi * (dayOfYear + 10) / 365),
      subsolarLongitude: (12 - hours) * 15 * _degreesToRadians,
    );
  }

  static const double _degreesToRadians = math.pi / 180;

  final double declination;
  final double subsolarLongitude;

  /// Positif côté jour, négatif côté nuit.
  double illumination(double latitudeDegrees, double longitudeDegrees) {
    final latitude = latitudeDegrees * _degreesToRadians;
    final longitude = longitudeDegrees * _degreesToRadians;

    return math.sin(latitude) * math.sin(declination) +
        math.cos(latitude) *
            math.cos(declination) *
            math.cos(longitude - subsolarLongitude);
  }
}
