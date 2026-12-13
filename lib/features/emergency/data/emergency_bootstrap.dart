import 'dart:async';
import 'dart:developer' as developer;

import 'package:montotem/features/emergency/data/emergency_numbers_repository.dart';
import 'package:montotem/features/emergency/data/emergency_places_repository.dart';

Future<void> initialiserDonneesUrgence() async {
  final numeros = EmergencyNumbersRepository.instance;
  try {
    await numeros.init().timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        numeros.utiliserValeursLocalesParDefaut();
        developer.log(
          'Délai initialisation numéros d’urgence dépassé; '
          'valeurs locales conservées',
          name: 'EmergencyBootstrap',
        );
      },
    );
    unawaited(EmergencyPlacesRepository.instance.charger());
  } catch (error, stackTrace) {
    numeros.utiliserValeursLocalesParDefaut();
    developer.log(
      'Erreur chargement données urgence',
      error: error,
      stackTrace: stackTrace,
      name: 'EmergencyBootstrap',
    );
  }
}
