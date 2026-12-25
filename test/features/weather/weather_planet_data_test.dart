import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/weather/data/weather_service.dart';

void main() {
  test('parseOpenMeteo expose le fuseau et la couverture nuageuse réelle', () {
    final data = WeatherService.instance.parseOpenMeteo({
      'timezone': 'Africa/Porto-Novo',
      'utc_offset_seconds': 3600,
      'current': {
        'temperature_2m': 29,
        'apparent_temperature': 31,
        'relative_humidity_2m': 76,
        'precipitation': 0,
        'weather_code': 2,
        'wind_speed_10m': 12,
        'wind_direction_10m': 180,
        'is_day': 1,
        'cloud_cover': 42,
      },
    });

    expect(data.timezone, 'Africa/Porto-Novo');
    expect(data.utcOffsetSeconds, 3600);
    expect(data.cloudCoverPercent, 42);
  });

  test('métadonnées météo absentes restent inconnues, jamais inventées', () {
    final data = WeatherService.instance.parseOpenMeteo({
      'current': <String, dynamic>{},
    });

    expect(data.timezone, isNull);
    expect(data.utcOffsetSeconds, isNull);
    expect(data.cloudCoverPercent, isNull);
  });

  test('couverture nuageuse hors plage est bornée à 0–100', () {
    final data = WeatherService.instance.parseOpenMeteo({
      'current': <String, dynamic>{'cloud_cover': 130},
    });

    expect(data.cloudCoverPercent, 100);
  });
}
