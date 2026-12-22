import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/features/auth/data/location_service.dart';
import 'package:montotem/features/requests/data/mission_service.dart';
import 'package:montotem/features/requests/presentation/nouvelle_demande_screen.dart';

void main() {
  test('timeout de soumission demande une vérification avant réessai', () {
    final message = messageEchecSoumissionMission(
      TimeoutException('deadline exceeded'),
    );

    expect(
      message,
      'Résultat incertain : vérifiez si la demande existe avant de réessayer.',
    );
  });

  test(
    'erreur mission affiche son message français sans valeur serveur brute',
    () {
      const message = 'Hors ligne : votre demande est enregistrée.';
      expect(
        messageEchecSoumissionMission(const MissionException(message)),
        message,
      );
    },
  );

  test('permission localisation reste un message utilisateur clair', () {
    const error = LocationPermissionException('Activez la localisation.');
    expect(messageEchecSoumissionMission(error), 'Activez la localisation.');
  });

  test('exception inconnue affiche une reprise réseau générique', () {
    expect(
      messageEchecSoumissionMission(StateError('postgres detail')),
      'Impossible d’envoyer la demande. Vérifiez votre réseau puis réessayez.',
    );
  });
}
