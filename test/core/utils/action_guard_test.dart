import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/core/utils/action_guard.dart';

void main() {
  test(
    'a second tap cannot start an operation while the first is active',
    () async {
      final guard = ActionGuard();
      final operationGate = Completer<void>();
      var operationCount = 0;

      Future<void> handler() async {
        if (!guard.tryAcquire()) return;
        try {
          operationCount++;
          await operationGate.future;
        } finally {
          guard.release();
        }
      }

      final firstTap = handler();
      final secondTap = handler();
      expect(operationCount, 1);

      operationGate.complete();
      await Future.wait([firstTap, secondTap]);
      expect(operationCount, 1);
      expect(guard.tryAcquire(), isTrue);
      guard.release();
    },
  );
}
