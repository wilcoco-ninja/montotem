import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/features/fun/domain/rire_data.dart';
import 'package:montotem/features/weather/application/alerte_meteo.dart';
import 'package:montotem/features/weather/data/weather_service.dart';

WeatherData _meteo({
  double temperature = 28,
  double vent = 12,
  WeatherCondition condition = WeatherCondition.sunny,
}) {
  return WeatherData(
    temperature: temperature,
    feelsLike: temperature,
    humidity: 60,
    windSpeed: vent,
    description: 'test',
    condition: condition,
    timestamp: DateTime(2026, 11, 20),
  );
}

void main() {
  group('interpreterMeteo — quatre niveaux', () {
    test('beau temps : niveau 1', () {
      final a = interpreterMeteo(_meteo(), null);
      expect(a.niveau, NiveauAlerteMeteo.beauTemps);
      expect(a.niveau.niveau, 1);
    });

    test('orage en cours : niveau 4', () {
      final a = interpreterMeteo(
        _meteo(condition: WeatherCondition.stormy),
        null,
      );
      expect(a.niveau, NiveauAlerteMeteo.orage);
      expect(a.niveau.niveau, 4);
    });

    test('orage annoncé par les prévisions : niveau 4', () {
      final a = interpreterMeteo(
        _meteo(),
        const PrevisionMeteo(
          orageProche: true,
          prochainePluie: null,
          probaPluie: 80,
          probaPluie3h: 70,
          jourEnsoleille: false,
          temperatureMax: 30,
        ),
      );
      expect(a.niveau, NiveauAlerteMeteo.orage);
    });

    test('pluie en cours : niveau 3', () {
      final a = interpreterMeteo(
        _meteo(condition: WeatherCondition.rainy),
        null,
      );
      expect(a.niveau, NiveauAlerteMeteo.pluie);
    });

    test('pluie très probable dans les 3 h (≥ 50 %) : niveau 3', () {
      final a = interpreterMeteo(
        _meteo(),
        const PrevisionMeteo(
          orageProche: false,
          prochainePluie: null,
          probaPluie: 60,
          probaPluie3h: 65,
          jourEnsoleille: false,
          temperatureMax: 30,
        ),
      );
      expect(a.niveau, NiveauAlerteMeteo.pluie);
    });

    test('chaleur à partir de 35 °C : vigilance (niveau 2)', () {
      final a = interpreterMeteo(_meteo(temperature: 35), null);
      expect(a.niveau, NiveauAlerteMeteo.vigilance);
      expect(a.niveau.niveau, 2);
    });

    test('vent à partir de 40 km/h : vigilance (niveau 2)', () {
      final a = interpreterMeteo(_meteo(vent: 41), null);
      expect(a.niveau, NiveauAlerteMeteo.vigilance);
    });

    test('l’orage prime sur la chaleur', () {
      final a = interpreterMeteo(
        _meteo(temperature: 38, condition: WeatherCondition.stormy),
        null,
      );
      expect(a.niveau, NiveauAlerteMeteo.orage);
    });
  });

  group('tirerItem — panneau d’attente', () {
    test('le catalogue local compte au moins 100 éléments', () {
      expect(kItemsRire.length, greaterThanOrEqualTo(100));
    });

    test('ne renvoie jamais deux fois le même élément de suite', () {
      var precedent = tirerItem();
      for (var i = 0; i < 200; i++) {
        final suivant = tirerItem(dernierId: precedent.id);
        expect(suivant.id, isNot(precedent.id));
        precedent = suivant;
      }
    });

    test('privilégie les éléments non vus', () {
      final vus = kItemsRire.map((i) => i.id).toSet()
        ..remove('d001')
        ..remove('d002');
      final vus2 = Set<String>.of(vus)..remove('b001');
      for (var i = 0; i < 50; i++) {
        final item = tirerItem(dernierId: 'd001', vus: vus2);
        expect(item.id, isNot('d001'));
        expect({'d002', 'b001'}, contains(item.id));
      }
    });

    test('fonctionne même quand tout a été vu (hors-ligne)', () {
      final toutVu = kItemsRire.map((i) => i.id).toSet();
      final item = tirerItem(dernierId: 'b001', vus: toutVu);
      expect(item.id, isNot('b001'));
    });
  });
}
