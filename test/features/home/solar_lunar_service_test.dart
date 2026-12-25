import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/home/domain/solar_lunar_service.dart';

void main() {
  const service = SolarLunarService();
  const beninOffset = Duration(hours: 1);

  PlanetTelemetry at({
    required DateTime instant,
    bool clear = true,
    int? clouds = 0,
    double latitude = 6.3703,
    double longitude = 2.3912,
  }) => service.calculate(
    latitude: latitude,
    longitude: longitude,
    instant: instant,
    utcOffset: beninOffset,
    clearSkyConfirmed: clear,
    cloudCoverPercent: clouds,
  );

  test('calcule les événements solaires dans l’ordre au Bénin', () {
    final telemetry = at(instant: DateTime.utc(2024, 3, 20, 12));

    expect(telemetry.sunriseLocalMinutes, isNotNull);
    expect(telemetry.sunsetLocalMinutes, isNotNull);
    expect(telemetry.solarNoonLocalMinutes, inInclusiveRange(760, 780));
    expect(
      telemetry.sunriseLocalMinutes!,
      lessThan(telemetry.solarNoonLocalMinutes),
    );
    expect(
      telemetry.solarNoonLocalMinutes,
      lessThan(telemetry.sunsetLocalMinutes!),
    );
    expect(telemetry.solarElevationDegrees, greaterThan(75));
  });

  test('un soleil au-dessus de l’horizon interdit la lune', () {
    final telemetry = at(instant: DateTime.utc(2024, 3, 20, 12));

    expect(telemetry.solarElevationDegrees, greaterThan(0));
    expect(telemetry.moonVisible, isFalse);
  });

  test('une nuit nuageuse masque la lune', () {
    final telemetry = at(instant: DateTime.utc(2025, 1, 13, 20), clouds: 80);

    expect(telemetry.solarElevationDegrees, lessThan(-0.833));
    expect(telemetry.moonVisible, isFalse);
  });

  test('la nouvelle lune n’est pas rendue', () {
    final telemetry = at(instant: DateTime.utc(2024, 4, 8, 20));

    expect(telemetry.lunarIllumination, lessThan(0.02));
    expect(telemetry.moonVisible, isFalse);
  });

  test('refuse les coordonnées GPS invalides', () {
    expect(
      () => at(instant: DateTime.utc(2024), latitude: 91),
      throwsArgumentError,
    );
    expect(
      () => at(instant: DateTime.utc(2024), longitude: 181),
      throwsArgumentError,
    );
  });
}
