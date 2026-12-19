import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'les fichiers Dart de lib ne contiennent pas de texte mojibaké',
    () async {
      final libDirectory = Directory('lib');
      expect(libDirectory.existsSync(), isTrue);

      final marker = RegExp(r'(?:Ã.|Â.|â€.|â‰ˆ)');
      final findings = <String>[];
      await for (final entity in libDirectory.list(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final source = await entity.readAsString();
        final match = marker.firstMatch(source);
        if (match != null) {
          findings.add('${entity.path}: ${match.group(0)}');
        }
      }

      expect(findings, isEmpty, reason: findings.join('\n'));
    },
  );
}
