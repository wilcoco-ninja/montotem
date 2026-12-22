import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/features/transport/presentation/transport_register_screen.dart';

void main() {
  test('timeout transport exige une vérification avant réessai', () {
    final message = messageEchecInscriptionTransport(
      TimeoutException('deadline exceeded'),
    );

    expect(
      message,
      'Résultat incertain : vérifiez votre dossier avant de réessayer.',
    );
  });

  test('erreur transport reste française et sans détail serveur', () {
    expect(
      messageEchecInscriptionTransport(StateError('postgres detail')),
      'L’inscription n’a pas pu être confirmée. Vérifiez votre réseau puis réessayez.',
    );
  });
}
