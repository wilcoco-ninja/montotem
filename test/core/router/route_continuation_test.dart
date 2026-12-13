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
    'ride continuations accept only allowed kinds and bounded coordinates',
    () {
      const ride =
          '/ride/new?kind=tricycle_passenger&departLat=6.4&departLon=2.4'
          '&arriveeLat=6.5&arriveeLon=2.5';
      expect(
        RouteContinuation.validate(ride),
        '/ride/new?kind=tricycle_passenger&departLat=6.4&departLon=2.4'
        '&arriveeLat=6.5&arriveeLon=2.5',
      );
      expect(
        RouteContinuation.validate('/ride/new?kind=zemidjan'),
        '/ride/new?kind=zemidjan',
      );
      expect(
        RouteContinuation.validate(
          '/ride/new?kind=zemidjan&departLat=6.4&departLon=2.4',
        ),
        isNotNull,
      );
      expect(
        RouteContinuation.validate(
          '/ride/new?kind=zemidjan&arriveeLat=6.5&arriveeLon=2.5',
        ),
        isNotNull,
      );
      expect(RouteContinuation.validate('/ride/new?kind=admin'), isNull);
      expect(
        RouteContinuation.validate('/ride/new?kind=zemidjan&next=https://evil'),
        isNull,
      );
      expect(
        RouteContinuation.validate('/ride/new?kind=zemidjan&departLat=6.4'),
        isNull,
      );
      expect(
        RouteContinuation.validate(
          '/ride/new?kind=zemidjan&departLat=91&departLon=2.4',
        ),
        isNull,
      );
      expect(
        RouteContinuation.validate(
          '/ride/new?kind=zemidjan&arriveeLat=6.5&arriveeLon=181',
        ),
        isNull,
      );
      expect(
        RouteContinuation.validate(
          '/ride/new?kind=zemidjan&departLat=NaN&departLon=2.4',
        ),
        isNull,
      );
      expect(
        RouteContinuation.validate(
          '/ride/new?kind=zemidjan&kind=tricycle_fret',
        ),
        isNull,
      );
    },
  );

  test('ride requests are carried only to approved auth routes', () {
    final destination = RouteContinuation.rideRequest(
      kind: 'zemidjan',
      departLat: 6.4,
      departLon: 2.4,
      arriveeLat: 6.5,
      arriveeLon: 2.5,
    );
    final signup = Uri.parse(
      RouteContinuation.append('/register/client/email', destination),
    );
    expect(signup.path, '/register/client/email');
    expect(signup.queryParameters['next'], destination);
    expect(
      RouteContinuation.append('/admin/login', destination),
      '/admin/login',
    );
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

    final ride = RouteContinuation.rideRequest(
      kind: 'tricycle_fret',
      departLat: 6.4,
      departLon: 2.4,
      arriveeLat: 6.5,
      arriveeLon: 2.5,
    );
    RouteContinuation.append('/register/client', ride);
    expect(RouteContinuation.resume(ride), ride);
  });
}
