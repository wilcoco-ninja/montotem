import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/features/admin/presentation/admin_finance_screen.dart';

void main() {
  test('timeout finance exige une vérification avant réessai', () {
    expect(
      messageEcritureFinanceIncertaine(TimeoutException('deadline exceeded')),
      'Résultat incertain : vérifiez l’opération avant de réessayer.',
    );
  });

  test('erreur finance ne dévoile pas le détail serveur', () {
    final message = messageEcritureFinanceIncertaine(
      StateError('postgres detail'),
    );
    expect(
      message,
      'L’opération n’a pas pu être confirmée. Vérifiez avant de réessayer.',
    );
    expect(message, isNot(contains('postgres')));
  });
}
