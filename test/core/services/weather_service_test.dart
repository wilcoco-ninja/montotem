import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/weather/data/weather_service.dart';

void main() {
  group('conditionFromWmo (codes WMO Open-Meteo)', () {
    test('0 et 1 = ensoleillé', () {
      expect(WeatherService.conditionFromWmo(0), WeatherCondition.sunny);
      expect(WeatherService.conditionFromWmo(1), WeatherCondition.sunny);
    });

    test('2 = partiellement nuageux, 3 = couvert', () {
      expect(WeatherService.conditionFromWmo(2), WeatherCondition.partlyCloudy);
      expect(WeatherService.conditionFromWmo(3), WeatherCondition.cloudy);
    });

    test('45 et 48 = brouillard', () {
      expect(WeatherService.conditionFromWmo(45), WeatherCondition.foggy);
      expect(WeatherService.conditionFromWmo(48), WeatherCondition.foggy);
    });

    test('pluie : 51-67 et 80-82', () {
      for (final code in [51, 53, 61, 65, 67, 80, 82]) {
        expect(
          WeatherService.conditionFromWmo(code),
          WeatherCondition.rainy,
          reason: 'code $code devrait être pluvieux',
        );
      }
    });

    test('neige : 71-77, 85, 86', () {
      for (final code in [71, 73, 77, 85, 86]) {
        expect(
          WeatherService.conditionFromWmo(code),
          WeatherCondition.snowy,
          reason: 'code $code devrait être neigeux',
        );
      }
    });

    test('orage : 95 et plus', () {
      for (final code in [95, 96, 99]) {
        expect(
          WeatherService.conditionFromWmo(code),
          WeatherCondition.stormy,
          reason: 'code $code devrait être orageux',
        );
      }
    });

    test('code inconnu = unknown (jamais de valeur inventée)', () {
      expect(WeatherService.conditionFromWmo(-1), WeatherCondition.unknown);
      expect(WeatherService.conditionFromWmo(40), WeatherCondition.unknown);
    });
  });

  group('parseOpenMeteo', () {
    Map<String, dynamic> courant({
      num temp = 30,
      num code = 0,
      num vent = 10,
      num? direction = 180,
      num jour = 1,
      num ressenti = 32,
      num humidite = 70,
      num pluie = 0,
    }) => {
      'current': {
        'temperature_2m': temp,
        'apparent_temperature': ressenti,
        'relative_humidity_2m': humidite,
        'precipitation': pluie,
        'weather_code': code,
        'wind_speed_10m': vent,
        'wind_direction_10m': direction,
        'is_day': jour,
      },
    };

    test('lit les champs de base', () {
      final d = WeatherService.instance.parseOpenMeteo(courant());
      expect(d.temperature, 30);
      expect(d.feelsLike, 32);
      expect(d.humidity, 70);
      expect(d.windSpeed, 10);
      expect(d.windDirection, 180);
      expect(d.precipitation, 0);
      expect(d.isDay, isTrue);
      expect(d.condition, WeatherCondition.sunny);
      expect(d.iconCode, '0');
      expect(d.description, 'Ciel dégagé');
    });

    test('chaleur à partir de 35 °C → condition hot', () {
      final d = WeatherService.instance.parseOpenMeteo(courant(temp: 36));
      expect(d.condition, WeatherCondition.hot);
      expect(d.isHot, isTrue);
    });

    test('vent à partir de 45 km/h → condition windy', () {
      final d = WeatherService.instance.parseOpenMeteo(courant(vent: 50));
      expect(d.condition, WeatherCondition.windy);
    });

    test('l\'orage reste orageux même s\'il fait très chaud', () {
      final d = WeatherService.instance.parseOpenMeteo(
        courant(temp: 38, code: 95, vent: 50),
      );
      expect(d.condition, WeatherCondition.stormy);
      expect(d.isRaining, isTrue);
    });

    test('la pluie reste pluvieuse même avec beaucoup de vent', () {
      final d = WeatherService.instance.parseOpenMeteo(
        courant(code: 61, vent: 50),
      );
      expect(d.condition, WeatherCondition.rainy);
    });

    test('nuit : is_day = 0', () {
      final d = WeatherService.instance.parseOpenMeteo(courant(jour: 0));
      expect(d.isDay, isFalse);
      expect(d.description, 'Nuit claire');
    });

    test(
      'réponse sans "current" → WeatherUnavailable (aucune donnée inventée)',
      () {
        expect(
          () => WeatherService.instance.parseOpenMeteo(<String, dynamic>{}),
          throwsA(isA<WeatherUnavailable>()),
        );
      },
    );

    test('champs manquants → valeurs par défaut, jamais de plantage', () {
      final d = WeatherService.instance.parseOpenMeteo({
        'current': <String, dynamic>{},
      });
      expect(d.temperature, 0);
      expect(d.condition, WeatherCondition.unknown);
    });
  });

  group('parsePrevisionsOpenMeteo', () {
    String heure(int h) => DateTime.now()
        .add(Duration(hours: h))
        .toIso8601String()
        .substring(0, 16);

    Map<String, dynamic> previsions({
      required List<({int heure, int? code, int? proba})> horaire,
      List<num>? maxDuJour,
    }) => {
      'hourly': {
        'time': [for (final e in horaire) heure(e.heure)],
        'weather_code': [for (final e in horaire) e.code],
        'precipitation_probability': [for (final e in horaire) e.proba],
      },
      if (maxDuJour != null) 'daily': {'temperature_2m_max': maxDuJour},
    };

    test('orage dans les prochaines heures', () {
      final p = WeatherService.instance.parsePrevisionsOpenMeteo(
        previsions(
          horaire: [
            (heure: 1, code: 0, proba: 10),
            (heure: 2, code: 95, proba: 80),
          ],
          maxDuJour: [32],
        ),
      );
      expect(p.orageProche, isTrue);
      expect(p.pluieProche, isTrue);
      expect(p.probaPluie, 80);
      expect(p.jourEnsoleille, isFalse);
      expect(p.alerte, contains('Orage attendu'));
      expect(p.emoji, '⛈️');
    });

    test('pluie probable détectée par code ou probabilité >= 60', () {
      final p1 = WeatherService.instance.parsePrevisionsOpenMeteo(
        previsions(horaire: [(heure: 2, code: 61, proba: 40)]),
      );
      expect(p1.pluieProche, isTrue);
      expect(p1.prochainePluie, isNotNull);

      final p2 = WeatherService.instance.parsePrevisionsOpenMeteo(
        previsions(horaire: [(heure: 3, code: 0, proba: 65)]),
      );
      expect(p2.pluieProche, isTrue);
      expect(p2.probaPluie, 65);
    });

    test('probabilité 40-59 : ni pluie ni soleil franc', () {
      final p = WeatherService.instance.parsePrevisionsOpenMeteo(
        previsions(horaire: [(heure: 2, code: 0, proba: 45)], maxDuJour: [30]),
      );
      expect(p.pluieProche, isFalse);
      expect(p.jourEnsoleille, isFalse);
      expect(p.alerte, isNull);
    });

    test('journée ensoleillée sans pluie', () {
      final p = WeatherService.instance.parsePrevisionsOpenMeteo(
        previsions(
          horaire: [
            (heure: 1, code: 0, proba: 0),
            (heure: 2, code: 0, proba: 5),
          ],
          maxDuJour: [31],
        ),
      );
      expect(p.jourEnsoleille, isTrue);
      expect(p.pluieProche, isFalse);
      expect(p.alerte, contains('Soleil toute la journée'));
      expect(p.emoji, '☀️');
    });

    test('chaleur du jour à partir de 35 °C', () {
      final p = WeatherService.instance.parsePrevisionsOpenMeteo(
        previsions(horaire: [(heure: 1, code: 0, proba: 0)], maxDuJour: [36.4]),
      );
      expect(p.alerte, contains('très chaude'));
      expect(p.emoji, '🥵');
    });

    test('fenêtre de 8 heures seulement : l\'orage à 10 h est ignoré', () {
      final p = WeatherService.instance.parsePrevisionsOpenMeteo(
        previsions(
          horaire: [
            for (var h = 1; h <= 9; h++) (heure: h, code: 0, proba: 0),
            (heure: 10, code: 95, proba: 90),
          ],
          maxDuJour: [30],
        ),
      );
      expect(p.orageProche, isFalse, reason: 'au-delà de 8 heures : ignoré');
      expect(p.pluieProche, isFalse);
    });

    test('fenêtre de 8 heures : l\'orage à 8 h est détecté', () {
      final p = WeatherService.instance.parsePrevisionsOpenMeteo(
        previsions(
          horaire: [
            for (var h = 1; h <= 8; h++)
              (heure: h, code: h == 8 ? 95 : 0, proba: h == 8 ? 90 : 0),
          ],
          maxDuJour: [30],
        ),
      );
      expect(p.orageProche, isTrue);
      expect(p.pluieProche, isTrue);
    });

    test('hourly manquant ou vide → WeatherUnavailable', () {
      expect(
        () => WeatherService.instance.parsePrevisionsOpenMeteo(
          <String, dynamic>{},
        ),
        throwsA(isA<WeatherUnavailable>()),
      );
      expect(
        () => WeatherService.instance.parsePrevisionsOpenMeteo({
          'hourly': <String, dynamic>{},
        }),
        throwsA(isA<WeatherUnavailable>()),
      );
    });
  });

  group('WeatherData', () {
    WeatherData data({
      double temp = 30,
      double vent = 10,
      double? direction = 180,
      WeatherCondition condition = WeatherCondition.sunny,
    }) => WeatherData(
      temperature: temp,
      feelsLike: temp,
      humidity: 60,
      windSpeed: vent,
      windDirection: direction,
      description: 'test',
      condition: condition,
      timestamp: DateTime.now(),
    );

    test('formatage température et vent', () {
      final d = data(temp: 30.4, vent: 12.6);
      expect(d.temperatureString, '30°C');
      expect(d.feelsLikeString, 'Ressenti 30°C');
      expect(d.windSpeedString, '13 km/h');
    });

    test('rose des vents (point cardinal d\'où vient le vent)', () {
      expect(data(direction: 0).windCompass, 'N');
      expect(data(direction: 90).windCompass, 'E');
      expect(data(direction: 180).windCompass, 'S');
      expect(data(direction: 270).windCompass, 'O');
      expect(data(direction: 350).windCompass, 'N');
      expect(data(direction: null).windCompass, isNull);
    });

    test('seuils chaleur et pluie', () {
      expect(data(temp: 34.9).isHot, isFalse);
      expect(data(temp: 35).isHot, isTrue);
      expect(data(condition: WeatherCondition.rainy).isRaining, isTrue);
      expect(data(condition: WeatherCondition.stormy).isRaining, isTrue);
      expect(data(condition: WeatherCondition.sunny).isRaining, isFalse);
    });
  });

  group('kmBetween', () {
    test('même point = 0 km', () {
      expect(WeatherService.kmBetween(6.37, 2.42, 6.37, 2.42), 0);
    });

    test('Cotonou → Porto-Novo ≈ 25-30 km', () {
      final km = WeatherService.kmBetween(6.3654, 2.4183, 6.4969, 2.6046);
      expect(km, greaterThan(20));
      expect(km, lessThan(30));
    });
  });
}
