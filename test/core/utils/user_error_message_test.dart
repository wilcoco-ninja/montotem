import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/utils/user_error_message.dart';

void main() {
  testWidgets('timeouts use safe messages appropriate to the operation', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (value) {
            context = value;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(
      messageErreurUtilisateur(
        context,
        TimeoutException('private backend detail'),
        source: 'Test',
      ),
      'Connexion trop lente, réessaie.',
    );
    expect(
      messageErreurUtilisateur(
        context,
        TimeoutException('private backend detail'),
        source: 'Test',
        ecriture: true,
      ),
      'Résultat incertain : vérifie si l’opération a abouti avant de réessayer.',
    );
  });

  testWidgets('network, expired session, denial and unknown errors are mapped', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (value) {
            context = value;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(
      messageErreurUtilisateur(
        context,
        Exception('SocketException: failed host lookup'),
        source: 'Test',
      ),
      'Connexion impossible. Vérifie ton réseau puis réessaie.',
    );
    expect(
      messageErreurUtilisateur(
        context,
        Exception('JWT expired'),
        source: 'Test',
      ),
      'Ta session a expiré. Reconnecte-toi puis réessaie.',
    );
    expect(
      messageErreurUtilisateur(
        context,
        Exception('42501 permission denied'),
        source: 'Test',
      ),
      'Accès refusé : ton compte n’est pas autorisé à effectuer cette action.',
    );
    expect(
      messageErreurUtilisateur(
        context,
        Exception('private backend detail'),
        source: 'Test',
      ),
      'Une erreur inattendue est survenue. Réessaie.',
    );
  });
}
