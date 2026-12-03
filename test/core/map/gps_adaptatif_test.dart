import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/core/map/gps_adaptatif.dart';

void main() {
  group('GpsAdaptatif.vitesseEffective', () {
    test('utilise la vitesse du capteur quand elle est plausible', () {
      final v = GpsAdaptatif.vitesseEffective(
        vitesseCapteur: 11.5,
        distanceMetres: 1,
        duree: const Duration(seconds: 1),
      );
      expect(v, 11.5);
    });

    test('replie distance / durée quand le capteur ne donne rien (web)', () {
      final v = GpsAdaptatif.vitesseEffective(
        vitesseCapteur: 0,
        distanceMetres: 30,
        duree: const Duration(seconds: 10),
      );
      expect(v, closeTo(3.0, 0.001));
    });

    test('replie avec un capteur NaN', () {
      final v = GpsAdaptatif.vitesseEffective(
        vitesseCapteur: double.nan,
        distanceMetres: 12,
        duree: const Duration(milliseconds: 4000),
      );
      expect(v, closeTo(3.0, 0.001));
    });

    test('durée nulle : vitesse nulle, jamais de division par zéro', () {
      final v = GpsAdaptatif.vitesseEffective(
        vitesseCapteur: 0,
        distanceMetres: 30,
        duree: Duration.zero,
      );
      expect(v, 0);
    });

    test(
      'les réglages par défaut couvrent 1 s en mouvement et 5-10 s à l\'arrêt',
      () {
        final gps = GpsAdaptatif();
        // Haute précision, filtre fin : position fraîche ≈ chaque seconde.
        expect(gps.filtreRapide, lessThanOrEqualTo(10));
        // À l'arrêt : battement dans la fourchette 5-10 s demandée.
        expect(gps.coeurArret.inSeconds, greaterThanOrEqualTo(5));
        expect(gps.coeurArret.inSeconds, lessThanOrEqualTo(10));
        // Hystérésis : on ne bascule pas en éco avant ~20 s d'arrêt.
        expect(gps.dureeArret.inSeconds, greaterThanOrEqualTo(15));
        expect(gps.seuilMouvement, greaterThan(gps.seuilArret));
      },
    );
  });
}
