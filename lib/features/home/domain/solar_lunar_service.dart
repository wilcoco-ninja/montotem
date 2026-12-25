import 'dart:math' as math;

class PlanetTelemetry {
  const PlanetTelemetry({
    required this.solarElevationDegrees,
    required this.solarAzimuthDegrees,
    required this.solarTimeMinutes,
    required this.sunriseLocalMinutes,
    required this.solarNoonLocalMinutes,
    required this.sunsetLocalMinutes,
    required this.lunarElevationDegrees,
    required this.lunarAzimuthDegrees,
    required this.lunarPhase,
    required this.lunarIllumination,
    required this.moonVisible,
  });

  final double solarElevationDegrees;
  final double solarAzimuthDegrees;
  final double solarTimeMinutes;
  final int? sunriseLocalMinutes;
  final int solarNoonLocalMinutes;
  final int? sunsetLocalMinutes;
  final double lunarElevationDegrees;
  final double lunarAzimuthDegrees;
  final double lunarPhase;
  final double lunarIllumination;
  final bool moonVisible;
}

class SolarLunarService {
  const SolarLunarService();

  static const double _degreesToRadians = math.pi / 180;
  static const double _radiansToDegrees = 180 / math.pi;
  static const double _earthRadiusKm = 6378.137;
  static const double _synodicMonthDays = 29.530588853;
  static const double _newMoonJ2000 = 2451550.1;
  static const double _sunsetAltitudeDegrees = -0.833;
  static const double _moonVisibleAltitudeDegrees = 1.0;
  static const double _minimumVisibleIllumination = 0.015;
  static const int _maximumVisibleCloudCoverPercent = 20;

  PlanetTelemetry calculate({
    required double latitude,
    required double longitude,
    required DateTime instant,
    required Duration utcOffset,
    required bool clearSkyConfirmed,
    required int? cloudCoverPercent,
  }) {
    if (!latitude.isFinite || latitude < -90 || latitude > 90) {
      throw ArgumentError.value(latitude, 'latitude', 'Must be in [-90, 90]');
    }
    if (!longitude.isFinite || longitude < -180 || longitude > 180) {
      throw ArgumentError.value(
        longitude,
        'longitude',
        'Must be in [-180, 180]',
      );
    }
    if (cloudCoverPercent != null &&
        (cloudCoverPercent < 0 || cloudCoverPercent > 100)) {
      throw ArgumentError.value(
        cloudCoverPercent,
        'cloudCoverPercent',
        'Must be in [0, 100]',
      );
    }

    final utc = instant.toUtc();
    final julianDay = utc.microsecondsSinceEpoch / 86400000000 + 2440587.5;
    final centuries = (julianDay - 2451545.0) / 36525;
    final sun = _sunCoordinates(centuries);
    final greenwichSiderealDegrees = _greenwichSiderealDegrees(
      julianDay,
      centuries,
    );
    final latitudeRadians = latitude * _degreesToRadians;
    final longitudeRadians = longitude * _degreesToRadians;
    final localSiderealRadians = _normalizeRadians(
      greenwichSiderealDegrees * _degreesToRadians + longitudeRadians,
    );
    final sunHourAngle = _wrapRadians(
      localSiderealRadians - sun.rightAscensionRadians,
    );
    final sunHorizontal = _equatorialToHorizontal(
      latitudeRadians,
      sun.declinationRadians,
      sunHourAngle,
    );

    final moon = _moonCoordinates(centuries);
    final moonHorizontal = _topocentricMoonHorizontal(
      latitudeRadians: latitudeRadians,
      localSiderealRadians: localSiderealRadians,
      coordinates: moon,
    );
    final lunarPhase = _positiveModulo(
      (julianDay - _newMoonJ2000) / _synodicMonthDays,
      1,
    );
    final elongationCosine =
        (math.sin(sun.declinationRadians) * math.sin(moon.declinationRadians) +
                math.cos(sun.declinationRadians) *
                    math.cos(moon.declinationRadians) *
                    math.cos(
                      moon.rightAscensionRadians - sun.rightAscensionRadians,
                    ))
            .clamp(-1.0, 1.0);
    final lunarIllumination = (1 - elongationCosine) / 2;
    final localOffsetMinutes = utcOffset.inSeconds / 60;
    final solarNoonUtcMinutes = 720 - 4 * longitude - sun.equationOfTimeMinutes;
    final solarNoonLocalMinutes = _roundedMinutesOfDay(
      solarNoonUtcMinutes + localOffsetMinutes,
    );
    final utcMinuteOfDay =
        utc.hour * 60 + utc.minute + utc.second / 60 + utc.millisecond / 60000;
    final solarTimeMinutes = _minutesOfDay(
      utcMinuteOfDay +
          localOffsetMinutes +
          4 * longitude +
          sun.equationOfTimeMinutes,
    );
    final hourAngleAtSunrise = _sunriseHourAngle(
      latitudeRadians: latitudeRadians,
      declinationRadians: sun.declinationRadians,
    );
    final sunrise = hourAngleAtSunrise == null
        ? null
        : _roundedMinutesOfDay(
            solarNoonUtcMinutes + localOffsetMinutes - hourAngleAtSunrise * 4,
          );
    final sunset = hourAngleAtSunrise == null
        ? null
        : _roundedMinutesOfDay(
            solarNoonUtcMinutes + localOffsetMinutes + hourAngleAtSunrise * 4,
          );
    final clearWeather =
        clearSkyConfirmed &&
        cloudCoverPercent != null &&
        cloudCoverPercent <= _maximumVisibleCloudCoverPercent;
    final moonVisible =
        sunHorizontal.elevationDegrees <= _sunsetAltitudeDegrees &&
        moonHorizontal.elevationDegrees > _moonVisibleAltitudeDegrees &&
        lunarIllumination >= _minimumVisibleIllumination &&
        clearWeather;

    return PlanetTelemetry(
      solarElevationDegrees: sunHorizontal.elevationDegrees,
      solarAzimuthDegrees: sunHorizontal.azimuthDegrees,
      solarTimeMinutes: solarTimeMinutes,
      sunriseLocalMinutes: sunrise,
      solarNoonLocalMinutes: solarNoonLocalMinutes,
      sunsetLocalMinutes: sunset,
      lunarElevationDegrees: moonHorizontal.elevationDegrees,
      lunarAzimuthDegrees: moonHorizontal.azimuthDegrees,
      lunarPhase: lunarPhase,
      lunarIllumination: lunarIllumination,
      moonVisible: moonVisible,
    );
  }

  static _EquatorialCoordinates _sunCoordinates(double centuries) {
    final meanLongitude = _normalizeDegrees(
      280.46646 + centuries * (36000.76983 + centuries * 0.0003032),
    );
    final meanAnomaly =
        (357.52911 + centuries * (35999.05029 - 0.0001537 * centuries)) *
        _degreesToRadians;
    final eccentricity =
        0.016708634 - centuries * (0.000042037 + 0.0000001267 * centuries);
    final equationOfCenter =
        math.sin(meanAnomaly) *
            (1.914602 - centuries * (0.004817 + 0.000014 * centuries)) +
        math.sin(2 * meanAnomaly) * (0.019993 - 0.000101 * centuries) +
        math.sin(3 * meanAnomaly) * 0.000289;
    final trueLongitude = meanLongitude + equationOfCenter;
    final omega = (125.04 - 1934.136 * centuries) * _degreesToRadians;
    final apparentLongitude =
        (trueLongitude - 0.00569 - 0.00478 * math.sin(omega)) *
        _degreesToRadians;
    final obliquityDegrees =
        23 +
        (26 +
                (21.448 -
                        centuries *
                            (46.815 +
                                centuries * (0.00059 - centuries * 0.001813))) /
                    60) /
            60 +
        0.00256 * math.cos(omega);
    final obliquity = obliquityDegrees * _degreesToRadians;
    final rightAscension = _normalizeRadians(
      math.atan2(
        math.cos(obliquity) * math.sin(apparentLongitude),
        math.cos(apparentLongitude),
      ),
    );
    final declination = math.asin(
      (math.sin(obliquity) * math.sin(apparentLongitude)).clamp(-1.0, 1.0),
    );
    final y = math.pow(math.tan(obliquity / 2), 2).toDouble();
    final equationOfTimeRadians =
        y * math.sin(2 * meanLongitude * _degreesToRadians) -
        2 * eccentricity * math.sin(meanAnomaly) +
        4 *
            eccentricity *
            y *
            math.sin(meanAnomaly) *
            math.cos(2 * meanLongitude * _degreesToRadians) -
        0.5 * y * y * math.sin(4 * meanLongitude * _degreesToRadians) -
        1.25 * eccentricity * eccentricity * math.sin(2 * meanAnomaly);

    return _EquatorialCoordinates(
      rightAscensionRadians: rightAscension,
      declinationRadians: declination,
      equationOfTimeMinutes: equationOfTimeRadians * _radiansToDegrees * 4,
    );
  }

  static _EquatorialCoordinates _moonCoordinates(double centuries) {
    final meanLongitude = 218.3164477 + 481267.88123421 * centuries;
    final meanElongation = 297.8501921 + 445267.1114034 * centuries;
    final sunAnomaly = 357.5291092 + 35999.0502909 * centuries;
    final moonAnomaly = 134.9633964 + 477198.8675055 * centuries;
    final argumentLatitude = 93.2720950 + 483202.0175233 * centuries;
    final elongation = _normalizeDegrees(meanElongation) * _degreesToRadians;
    final moonMeanAnomaly = _normalizeDegrees(moonAnomaly) * _degreesToRadians;
    final sunMeanAnomaly = _normalizeDegrees(sunAnomaly) * _degreesToRadians;
    final latitudeArgument =
        _normalizeDegrees(argumentLatitude) * _degreesToRadians;
    final longitude = _normalizeRadians(
      _normalizeDegrees(meanLongitude) * _degreesToRadians +
          6.289 * _degreesToRadians * math.sin(moonMeanAnomaly) +
          1.274 *
              _degreesToRadians *
              math.sin(2 * elongation - moonMeanAnomaly) +
          0.658 * _degreesToRadians * math.sin(2 * elongation) +
          0.214 * _degreesToRadians * math.sin(2 * moonMeanAnomaly) -
          0.186 * _degreesToRadians * math.sin(sunMeanAnomaly) -
          0.114 * _degreesToRadians * math.sin(2 * latitudeArgument) +
          0.059 *
              _degreesToRadians *
              math.sin(2 * elongation - 2 * moonMeanAnomaly) +
          0.057 *
              _degreesToRadians *
              math.sin(2 * elongation - sunMeanAnomaly - moonMeanAnomaly) +
          0.053 *
              _degreesToRadians *
              math.sin(2 * elongation + moonMeanAnomaly),
    );
    final eclipticLatitude =
        (5.128 * math.sin(latitudeArgument) +
            0.280 * math.sin(moonMeanAnomaly + latitudeArgument) +
            0.277 * math.sin(moonMeanAnomaly - latitudeArgument) +
            0.173 * math.sin(2 * elongation - latitudeArgument) +
            0.055 *
                math.sin(2 * elongation + latitudeArgument - moonMeanAnomaly) +
            0.046 *
                math.sin(2 * elongation - latitudeArgument - moonMeanAnomaly) +
            0.033 * math.sin(2 * elongation + latitudeArgument) +
            0.017 * math.sin(2 * moonMeanAnomaly + latitudeArgument)) *
        _degreesToRadians;
    final obliquity = (23.439291 - 0.0130042 * centuries) * _degreesToRadians;
    final rightAscension = _normalizeRadians(
      math.atan2(
        math.sin(longitude) * math.cos(obliquity) -
            math.tan(eclipticLatitude) * math.sin(obliquity),
        math.cos(longitude),
      ),
    );
    final declination = math.asin(
      (math.sin(eclipticLatitude) * math.cos(obliquity) +
              math.cos(eclipticLatitude) *
                  math.sin(obliquity) *
                  math.sin(longitude))
          .clamp(-1.0, 1.0),
    );
    final distanceKm =
        385000.56 -
        20905.355 * math.cos(moonMeanAnomaly) -
        3699.111 * math.cos(2 * elongation - moonMeanAnomaly) -
        2955.968 * math.cos(2 * elongation) -
        569.925 * math.cos(2 * moonMeanAnomaly);

    return _EquatorialCoordinates(
      rightAscensionRadians: rightAscension,
      declinationRadians: declination,
      distanceKm: distanceKm,
    );
  }

  static _HorizontalCoordinates _equatorialToHorizontal(
    double latitudeRadians,
    double declinationRadians,
    double hourAngleRadians,
  ) {
    final sinElevation =
        math.sin(latitudeRadians) * math.sin(declinationRadians) +
        math.cos(latitudeRadians) *
            math.cos(declinationRadians) *
            math.cos(hourAngleRadians);
    final elevation = math.asin(sinElevation.clamp(-1.0, 1.0));
    final azimuth = _normalizeRadians(
      math.atan2(
            math.sin(hourAngleRadians),
            math.cos(hourAngleRadians) * math.sin(latitudeRadians) -
                math.tan(declinationRadians) * math.cos(latitudeRadians),
          ) +
          math.pi,
    );
    return _HorizontalCoordinates(
      elevationDegrees: elevation * _radiansToDegrees,
      azimuthDegrees: azimuth * _radiansToDegrees,
    );
  }

  static _HorizontalCoordinates _topocentricMoonHorizontal({
    required double latitudeRadians,
    required double localSiderealRadians,
    required _EquatorialCoordinates coordinates,
  }) {
    final cosDeclination = math.cos(coordinates.declinationRadians);
    final moonX =
        coordinates.distanceKm *
        cosDeclination *
        math.cos(coordinates.rightAscensionRadians);
    final moonY =
        coordinates.distanceKm *
        cosDeclination *
        math.sin(coordinates.rightAscensionRadians);
    final moonZ =
        coordinates.distanceKm * math.sin(coordinates.declinationRadians);
    final cosLatitude = math.cos(latitudeRadians);
    final sinLatitude = math.sin(latitudeRadians);
    final cosSidereal = math.cos(localSiderealRadians);
    final sinSidereal = math.sin(localSiderealRadians);
    final observerX = _earthRadiusKm * cosLatitude * cosSidereal;
    final observerY = _earthRadiusKm * cosLatitude * sinSidereal;
    final observerZ = _earthRadiusKm * sinLatitude;
    final topocentricX = moonX - observerX;
    final topocentricY = moonY - observerY;
    final topocentricZ = moonZ - observerZ;
    final east = -sinSidereal * topocentricX + cosSidereal * topocentricY;
    final north =
        -sinLatitude * cosSidereal * topocentricX -
        sinLatitude * sinSidereal * topocentricY +
        cosLatitude * topocentricZ;
    final up =
        cosLatitude * cosSidereal * topocentricX +
        cosLatitude * sinSidereal * topocentricY +
        sinLatitude * topocentricZ;
    final elevation = math.atan2(up, math.sqrt(east * east + north * north));
    final azimuth = _normalizeRadians(math.atan2(east, north));
    return _HorizontalCoordinates(
      elevationDegrees: elevation * _radiansToDegrees,
      azimuthDegrees: azimuth * _radiansToDegrees,
    );
  }

  static double? _sunriseHourAngle({
    required double latitudeRadians,
    required double declinationRadians,
  }) {
    final denominator =
        math.cos(latitudeRadians) * math.cos(declinationRadians);
    if (denominator.abs() < 1e-12) return null;
    final cosineHourAngle =
        (math.sin(_sunsetAltitudeDegrees * _degreesToRadians) -
            math.sin(latitudeRadians) * math.sin(declinationRadians)) /
        denominator;
    if (cosineHourAngle < -1 || cosineHourAngle > 1) return null;
    return math.acos(cosineHourAngle) * _radiansToDegrees;
  }

  static double _greenwichSiderealDegrees(double julianDay, double centuries) =>
      _normalizeDegrees(
        280.46061837 +
            360.98564736629 * (julianDay - 2451545) +
            0.000387933 * centuries * centuries -
            centuries * centuries * centuries / 38710000,
      );

  static double _minutesOfDay(double minutes) => _positiveModulo(minutes, 1440);

  static int _roundedMinutesOfDay(double minutes) =>
      _minutesOfDay(minutes).round() % 1440;

  static double _normalizeDegrees(double degrees) =>
      _positiveModulo(degrees, 360);

  static double _normalizeRadians(double radians) =>
      _positiveModulo(radians, 2 * math.pi);

  static double _wrapRadians(double radians) {
    final value = _positiveModulo(radians + math.pi, 2 * math.pi) - math.pi;
    return value == -math.pi ? math.pi : value;
  }

  static double _positiveModulo(double value, double modulus) =>
      (value % modulus + modulus) % modulus;
}

class _EquatorialCoordinates {
  const _EquatorialCoordinates({
    required this.rightAscensionRadians,
    required this.declinationRadians,
    this.equationOfTimeMinutes = 0,
    this.distanceKm = double.infinity,
  });

  final double rightAscensionRadians;
  final double declinationRadians;
  final double equationOfTimeMinutes;
  final double distanceKm;
}

class _HorizontalCoordinates {
  const _HorizontalCoordinates({
    required this.elevationDegrees,
    required this.azimuthDegrees,
  });

  final double elevationDegrees;
  final double azimuthDegrees;
}
