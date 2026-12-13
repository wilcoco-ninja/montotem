import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/core/router/route_continuation.dart';

void main() {
  setUp(RouteContinuation.clearPending);

  test('only the internal SOS assistant destination is accepted', () {
    expect(
      RouteContinuation.validate('/assistant/panne'),
      RouteContinuation.sosAssistant,
    );
    expect(RouteContinuation.validate('https://attacker.example'), isNull);
    expect(RouteContinuation.validate('//attacker.example/'), isNull);
    expect(RouteContinuation.validate('/assistant/panne?next=/login'), isNull);
    expect(RouteContinuation.validate('/assistant/panne/other'), isNull);
  });

  test(
    'the continuation is attached only to authentication/profile routes',
    () {
      final login = Uri.parse(
        RouteContinuation.append('/login', RouteContinuation.sosAssistant),
      );
      expect(login.path, '/login');
      expect(login.queryParameters['next'], RouteContinuation.sosAssistant);
      expect(
        RouteContinuation.append(
          'https://attacker.example',
          RouteContinuation.sosAssistant,
        ),
        'https://attacker.example',
      );
      expect(
        RouteContinuation.append('/login', 'https://attacker.example'),
        '/login',
      );
    },
  );

  test('a pending continuation is consumed exactly once', () {
    RouteContinuation.remember(RouteContinuation.sosAssistant);
    expect(RouteContinuation.takePending(), RouteContinuation.sosAssistant);
    expect(RouteContinuation.takePending(), isNull);
  });

  test('resume requires a live internally remembered destination', () {
    RouteContinuation.append('/login', RouteContinuation.sosAssistant);
    expect(
      RouteContinuation.resume(RouteContinuation.sosAssistant),
      RouteContinuation.sosAssistant,
    );
    expect(RouteContinuation.resume(RouteContinuation.sosAssistant), '/');
  });
}
