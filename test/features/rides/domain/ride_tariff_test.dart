import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/rides/domain/ride_tariff.dart';

void main() {
  group('RideTariff.estimer', () {
    const zemidjan = RideTariff(baseFcfa: 300, kmFcfa: 150);

    test('base + kilomètres (5 km zémidjan = 300 + 5 × 150)', () {
      expect(zemidjan.estimer(5000), 1050);
    });

    test('course très courte : pas de prix sous le minimum', () {
      const tarif = RideTariff(baseFcfa: 300, kmFcfa: 150, minFcfa: 100);
      expect(tarif.estimer(0), 300, reason: 'base seule, au-dessus du min');
      expect(
        const RideTariff(baseFcfa: 0, kmFcfa: 0, minFcfa: 100).estimer(0),
        100,
      );
    });

    test('les minutes comptent quand minuteFcfa > 0', () {
      const tarif = RideTariff(baseFcfa: 300, kmFcfa: 150, minuteFcfa: 10);
      expect(tarif.estimer(0, durationSeconds: 600), 300 + 10 * 10);
      expect(
        zemidjan.estimer(0, durationSeconds: 600),
        300,
        reason: 'minuteFcfa = 0 : la durée est ignorée',
      );
    });

    test('surge plafonné au max autorisé (40 % par défaut)', () {
      expect(zemidjan.estimer(5000, surgeMultiplier: 1.2), 1260);
      expect(
        zemidjan.estimer(5000, surgeMultiplier: 3.0),
        1050 * 1.4,
        reason: '3.0 est ramené à 1.40',
      );
    });

    test('pas de surge en dessous de 1.0', () {
      expect(zemidjan.estimer(5000, surgeMultiplier: 0.5), 1050);
    });

    test('plafond dur de 500 000 FCFA', () {
      const tarif = RideTariff(baseFcfa: 499000, kmFcfa: 1000, minFcfa: 100);
      expect(tarif.estimer(100000), 500000);
    });
  });

  group('RideTariff.fromJson', () {
    test('lit les clés de app_config', () {
      final t = RideTariff.fromJson({
        'base_fcfa': 500,
        'km_fcfa': 200,
        'minute_fcfa': 25,
        'min_fcfa': 150,
        'max_surge_pct': 50,
      });
      expect(t.baseFcfa, 500);
      expect(t.kmFcfa, 200);
      expect(t.minuteFcfa, 25);
      expect(t.minFcfa, 150);
      expect(t.maxSurgePct, 50);
    });

    test('valeurs par défaut sûres si la config manque', () {
      final t = RideTariff.fromJson(<String, dynamic>{});
      expect(t.baseFcfa, 300);
      expect(t.kmFcfa, 150);
      expect(t.minuteFcfa, 0);
      expect(t.minFcfa, 100);
      expect(t.maxSurgePct, 40);
    });
  });

  group('RideTariffs', () {
    test('3 services, ordre croissant des bases', () {
      const t = RideTariffs();
      expect(t.zemidjan.baseFcfa, lessThan(t.cloboto.baseFcfa));
      expect(t.cloboto.baseFcfa, lessThan(t.kloboto.baseFcfa));
    });

    test('pour() mappe les codes véhicule vers le bon tarif', () {
      const t = RideTariffs();
      expect(t.pour('zemidjan'), same(t.zemidjan));
      expect(t.pour('ZEM_MOTO'), same(t.zemidjan));
      expect(t.pour('CLOBOTO_PAX'), same(t.cloboto));
      expect(t.pour('tricycle_passenger'), same(t.cloboto));
      expect(t.pour('KLOBOTO_FRET'), same(t.kloboto));
      expect(t.pour('tricycle_fret'), same(t.kloboto));
      expect(
        t.pour('inconnu'),
        same(t.zemidjan),
        reason:
            'code non reconnu : tarif zémidjan par défaut (le prix '
            'officiel reste recalculé côté serveur)',
      );
    });

    test(
      'fromRows lit la grille app_config et ignore les lignes invalides',
      () {
        final t = RideTariffs.fromRows([
          {'key': 'ride_zemidjan_base_fcfa', 'value_int': 400},
          {'key': 'ride_zemidjan_per_km_fcfa', 'value_int': 175},
          {'key': 'ride_cloboto_base_fcfa', 'value_int': 600},
          {'key': 'ride_kloboto_per_km_fcfa', 'value_int': 350},
          'ligne_invalide',
          {'key': 'inconnue', 'value_int': 999},
          {'key': 'ride_cloboto_per_km_fcfa'},
        ]);
        expect(t.zemidjan.baseFcfa, 400);
        expect(t.zemidjan.kmFcfa, 175);
        expect(t.cloboto.baseFcfa, 600);
        expect(
          t.cloboto.kmFcfa,
          200,
          reason: 'valeur manquante : défaut conservé',
        );
        expect(t.kloboto.baseFcfa, 700, reason: 'défaut conservé');
        expect(t.kloboto.kmFcfa, 350);
      },
    );

    test('toRows / fromRows : aller-retour sans perte', () {
      const t = RideTariffs(
        zemidjan: RideTariff(baseFcfa: 350, kmFcfa: 160),
        cloboto: RideTariff(baseFcfa: 550, kmFcfa: 210),
        kloboto: RideTariff(baseFcfa: 750, kmFcfa: 310),
      );
      final r = RideTariffs.fromRows(t.toRows());
      expect(r.zemidjan.baseFcfa, 350);
      expect(r.zemidjan.kmFcfa, 160);
      expect(r.cloboto.baseFcfa, 550);
      expect(r.cloboto.kmFcfa, 210);
      expect(r.kloboto.baseFcfa, 750);
      expect(r.kloboto.kmFcfa, 310);
    });
  });
}
