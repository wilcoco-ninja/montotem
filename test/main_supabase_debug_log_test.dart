import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/main.dart';

void main() {
  test('le message de diagnostic ne contient que l’hôte Supabase', () {
    final message = supabaseDebugHostMessage(
      'https://project-id.supabase.co/rest/v1?opaque=value',
    );

    expect(message, '[Supabase] hôte = project-id.supabase.co');
    expect(message, isNot(contains('https://')));
    expect(message, isNot(contains('opaque=value')));
  });
}
