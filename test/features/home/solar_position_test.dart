import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/home/domain/solar_position.dart';

void main() {
  test('le point sous-solaire suit l’heure UTC', () {
    final midday = SolarPosition.at(DateTime.utc(2026, 3, 20, 12));
    final midnight = SolarPosition.at(DateTime.utc(2026, 3, 20));
    final evening = SolarPosition.at(DateTime.utc(2026, 3, 20, 18));

    expect(midday.subsolarLongitude, closeTo(0, 1e-10));
    expect(midnight.subsolarLongitude, closeTo(math.pi, 1e-10));
    expect(evening.subsolarLongitude, closeTo(-1.57079632679, 1e-10));
  });

  test('la déclinaison atteint les latitudes des solstices', () {
    final juneSolstice = SolarPosition.at(DateTime.utc(2026, 6, 21, 12));
    final decemberSolstice = SolarPosition.at(DateTime.utc(2026, 12, 21, 12));

    expect(juneSolstice.declination * 180 / math.pi, closeTo(23.44, 0.1));
    expect(decemberSolstice.declination * 180 / math.pi, closeTo(-23.44, 0.1));
  });

  test('le point sous-solaire est éclairé et son antipode est nocturne', () {
    final sun = SolarPosition.at(DateTime.utc(2026, 6, 21, 12));
    final latitude = sun.declination * 180 / 3.141592653589793;
    final longitude = sun.subsolarLongitude * 180 / 3.141592653589793;

    expect(sun.illumination(latitude, longitude), greaterThan(0.99));
    expect(sun.illumination(-latitude, longitude + 180), lessThan(-0.99));
  });
}
