import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/auth/data/quick_auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _LoopbackHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..findProxy = (uri) =>
            uri.host == '127.0.0.1' ? 'DIRECT' : 'PROXY 127.0.0.1:1';
}

Future<T> _avecHttpLocal<T>(Future<T> Function() action) =>
    HttpOverrides.runWithHttpOverrides(action, _LoopbackHttpOverrides());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HttpServer server;
  late Completer<Map<String, dynamic>> requeteRpc;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      if (request.uri.path == '/rest/v1/rpc/register_profile') {
        if (!requeteRpc.isCompleted) {
          requeteRpc.complete(jsonDecode(body) as Map<String, dynamic>);
        }
        request.response.statusCode = HttpStatus.noContent;
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    await _avecHttpLocal(
      () => Supabase.initialize(
        url: 'http://127.0.0.1:${server.port}',
        publishableKey: 'test-publishable-key',
      ),
    );
  });

  setUp(() {
    requeteRpc = Completer<Map<String, dynamic>>();
  });

  tearDownAll(() async {
    await server.close(force: true);
  });

  test(
    'registerProvider transmet le libellé p_metier sans transformation',
    () async {
      const libelle = 'Électricien auto & moto';

      await _avecHttpLocal(
        () => QuickAuthService().registerProvider(
          firstName: 'Ada',
          lastName: 'Test',
          businessName: 'Atelier test',
          metier: libelle,
          ville: 'Cotonou',
          ifu: '',
          photoProfilUrl: 'https://example.invalid/profil.png',
          photoCniUrl: 'https://example.invalid/cni.png',
          latitude: 6.3703,
          longitude: 2.3912,
        ),
      );

      final payload = await requeteRpc.future.timeout(
        const Duration(seconds: 5),
      );
      expect(payload['p_metier'], libelle);
    },
  );
}
