import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/home/domain/solar_lunar_service.dart';

void main() {
  test(
    'rend la lune lors d’une nuit dégagée quand elle est au-dessus horizon',
    () {
      final telemetry = const SolarLunarService().calculate(
        latitude: 6.3703,
        longitude: 2.3912,
        instant: DateTime.utc(2025, 1, 13, 20),
        utcOffset: const Duration(hours: 1),
        clearSkyConfirmed: true,
        cloudCoverPercent: 0,
      );

      expect(telemetry.solarElevationDegrees, lessThan(-0.833));
      expect(telemetry.lunarElevationDegrees, greaterThan(1));
      expect(telemetry.moonVisible, isTrue);
    },
  );
}
