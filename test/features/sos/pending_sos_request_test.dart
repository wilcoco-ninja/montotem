import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/features/sos/data/pending_sos_request.dart';

void main() {
  test('pending SOS requests expire and are consumed once', () {
    var now = DateTime(2026, 12, 9);
    final store = PendingSosRequestStore(
      clock: () => now,
      lifetime: const Duration(minutes: 10),
    );

    store.remember(
      vehicleCode: 'ZEM_MOTO',
      panneCode: 'BATTERIE',
      providerId: 'provider-1',
      latitude: 6.37,
      longitude: 2.39,
      levelCode: 'ATTENTION',
      localLandmark: 'Près du carrefour',
      description: 'La moto ne démarre plus',
    );

    expect(store.pending?.providerId, 'provider-1');
    expect(store.take()?.panneCode, 'BATTERIE');
    expect(store.take(), isNull);

    store.remember(
      vehicleCode: 'ZEM_MOTO',
      panneCode: 'BATTERIE',
      providerId: 'provider-1',
      latitude: 6.37,
      longitude: 2.39,
      levelCode: 'ATTENTION',
      localLandmark: 'Près du carrefour',
      description: 'La moto ne démarre plus',
    );
    now = now.add(const Duration(minutes: 10));

    expect(store.pending, isNull);
    expect(store.take(), isNull);
  });

  test('an invalid provider clears rather than retains the request', () {
    final store = PendingSosRequestStore();
    store.remember(
      vehicleCode: 'ZEM_MOTO',
      panneCode: 'BATTERIE',
      providerId: '',
      latitude: 6.37,
      longitude: 2.39,
      levelCode: 'ATTENTION',
      localLandmark: '',
      description: '',
    );

    expect(store.pending, isNull);
  });
}
