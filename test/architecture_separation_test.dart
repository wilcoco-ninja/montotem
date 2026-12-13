import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/router/route_guard.dart';
import 'package:montotem/core/router/route_table.dart';
import 'package:montotem/core/router/routes/admin_routes.dart';
import 'package:montotem/core/router/routes/client_routes.dart';
import 'package:montotem/core/router/routes/shared_routes.dart';
import 'package:montotem/core/router/routes/urgence_routes.dart';

final String _root = _normalise(Directory.current.path);
final RegExp _importDirective = RegExp(
  r'^\s*import\s+([^;]*);',
  multiLine: true,
  dotAll: true,
);
final RegExp _quotedUri = RegExp(r'''['"]([^'"]+)['"]''');

String _normalise(String path) {
  final parts = <String>[];
  for (final part in path.replaceAll('\\', '/').split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (parts.isNotEmpty && parts.last != '..') {
        parts.removeLast();
      } else {
        parts.add(part);
      }
    } else {
      parts.add(part);
    }
  }
  return parts.join('/');
}

File _repoFile(String relativePath) => File(
  '${Directory.current.path}${Platform.pathSeparator}'
  '${relativePath.replaceAll('/', Platform.pathSeparator)}',
);

List<String> _importUris(String relativePath) {
  final source = _repoFile(relativePath).readAsStringSync();
  return [
    for (final directive in _importDirective.allMatches(source))
      for (final uri in _quotedUri.allMatches(directive.group(1)!))
        uri.group(1)!,
  ];
}

String? _resolveProjectImport(String importer, String uri) {
  if (uri.startsWith('dart:')) return null;
  if (uri.startsWith('package:')) {
    const prefix = 'package:montotem/';
    if (!uri.startsWith(prefix)) return null;
    return _normalise('lib/${uri.substring(prefix.length)}');
  }
  final importerDirectory = importer.substring(0, importer.lastIndexOf('/'));
  return _normalise('$importerDirectory/$uri');
}

Set<String> _transitiveImports(String entryPoint) {
  final visited = <String>{};
  final pending = <String>[entryPoint];
  while (pending.isNotEmpty) {
    final importer = pending.removeLast();
    if (!visited.add(importer)) continue;
    final file = _repoFile(importer);
    if (!file.existsSync()) {
      throw StateError('Imported source does not exist: $importer');
    }
    for (final uri in _importUris(importer)) {
      final resolved = _resolveProjectImport(importer, uri);
      if (resolved == null) continue;
      final absolute = _normalise(
        '${Directory.current.path.replaceAll('\\', '/')}/$resolved',
      );
      if (!absolute.startsWith('$_root/')) continue;
      final relative = absolute.substring(_root.length + 1);
      if (_repoFile(relative).existsSync()) pending.add(relative);
    }
  }
  return visited;
}

List<String> _featureImports(String routeFile) => [
  for (final uri in _importUris(routeFile))
    if (uri.startsWith('package:montotem/features/'))
      'lib/${uri.substring('package:montotem/'.length)}',
];

bool _allowedImport(String path, List<String> prefixes) =>
    prefixes.any(path.startsWith);

Future<void> _expectNotFound(
  WidgetTester tester, {
  required AppFlavor flavor,
  required List<RouteBase> routes,
  required String location,
}) async {
  final router = GoRouter(
    initialLocation: location,
    routes: routes,
    redirect: (_, state) {
      final path = state.uri.path;
      if (path != '/' && !RouteTable.containsPath(routes, path)) return null;
      return RouteGuard.decide(
        location: path,
        flavor: flavor,
        auth: const AuthSnapshot.visiteur(),
      );
    },
    errorBuilder: (_, state) =>
        Scaffold(body: Text('Page introuvable: ${state.uri.path}')),
  );
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
  expect(find.text('Page introuvable: $location'), findsOneWidget);
  router.dispose();
}

void main() {
  test('le bootstrap commun n’importe aucun module feature', () {
    final featureImports = _featureImports('lib/main.dart');
    expect(featureImports, isEmpty, reason: featureImports.join('\n'));
  });

  test('les entrypoints ne chargent pas les modules exclusifs des autres apps', () {
    const forbiddenByFlavor = {
      AppFlavor.client: [
        'lib/features/admin/',
        'lib/features/driver/',
        'lib/features/provider/',
        'lib/features/atelier/',
        'lib/features/onboarding/presentation/provider_onboarding_screen.dart',
        'lib/features/wallet/presentation/',
      ],
      AppFlavor.driver: [
        'lib/features/admin/',
        'lib/features/map/',
        'lib/features/home/',
        'lib/features/fun/',
        'lib/features/payment/',
        'lib/features/provider/presentation/',
        'lib/features/provider/data/pro_documents_service.dart',
        'lib/features/provider/data/pro_stock_service.dart',
        'lib/features/provider/data/pro_compte_service.dart',
        'lib/features/atelier/',
        'lib/features/wallet/presentation/',
      ],
      AppFlavor.pro: [
        'lib/features/admin/',
        'lib/features/driver/',
        'lib/features/map/',
        'lib/features/home/',
        'lib/features/fun/',
        'lib/features/payment/',
        'lib/features/transport/',
      ],
      AppFlavor.admin: [
        'lib/features/driver/presentation/',
        'lib/features/map/presentation/',
        'lib/features/home/presentation/',
        'lib/features/fun/presentation/',
        'lib/features/payment/presentation/',
        'lib/features/provider/presentation/',
        'lib/features/atelier/',
        'lib/features/transport/',
        'lib/features/requests/presentation/',
        'lib/features/rides/presentation/',
        'lib/features/sos/presentation/',
        'lib/features/emergency/presentation/',
      ],
    };
    const entryPoints = {
      AppFlavor.client: 'lib/main_client.dart',
      AppFlavor.driver: 'lib/main_driver.dart',
      AppFlavor.pro: 'lib/main_pro.dart',
      AppFlavor.admin: 'lib/main_admin.dart',
    };

    for (final entry in entryPoints.entries) {
      final imports = _transitiveImports(entry.value);
      final violations =
          imports
              .where(
                (path) => forbiddenByFlavor[entry.key]!.any(path.startsWith),
              )
              .toList()
            ..sort();
      expect(
        violations,
        isEmpty,
        reason:
            '${entry.key.name} importe des modules hors flavor:\n'
            '${violations.join('\n')}',
      );
    }
  });

  test(
    'chaque route flavor importe uniquement ses écrans et partages déclarés',
    () {
      const allowedByRoute = {
        'lib/core/router/routes/client_routes.dart': [
          'lib/features/auth/presentation/client_',
          'lib/features/auth/presentation/quick_name_screen.dart',
          'lib/features/fun/',
          'lib/features/home/presentation/',
          'lib/features/map/presentation/',
          'lib/features/payment/presentation/',
          'lib/features/requests/presentation/',
          'lib/features/rides/domain/',
          'lib/features/rides/presentation/',
          'lib/features/sos/presentation/assistant_panne_screen.dart',
          'lib/features/tracking/domain/',
        ],
        'lib/core/router/routes/pro_routes.dart': [
          'lib/features/auth/presentation/pro_login_screen.dart',
          'lib/features/atelier/',
          'lib/features/onboarding/',
          'lib/features/provider/',
          'lib/features/rides/presentation/provider_ride_screen.dart',
          'lib/features/rides/presentation/provider_rides_screen.dart',
          'lib/features/sos/presentation/provider_',
          'lib/features/wallet/',
        ],
        'lib/core/router/routes/driver_routes.dart': [
          'lib/features/auth/presentation/pro_login_screen.dart',
          'lib/features/driver/',
          'lib/features/rides/presentation/provider_ride_screen.dart',
          'lib/features/transport/',
        ],
        'lib/core/router/routes/admin_routes.dart': ['lib/features/admin/'],
      };

      for (final entry in allowedByRoute.entries) {
        final foreignImports = _featureImports(
          entry.key,
        ).where((path) => !_allowedImport(path, entry.value)).toList()..sort();
        expect(
          foreignImports,
          isEmpty,
          reason:
              '${entry.key} importe des écrans non déclarés:\n'
              '${foreignImports.join('\n')}',
        );
      }
    },
  );

  testWidgets('le client affiche introuvable pour /admin/login', (
    tester,
  ) async {
    await _expectNotFound(
      tester,
      flavor: AppFlavor.client,
      routes: [...sharedRoutes, ...urgenceRoutes, ...clientRoutes],
      location: '/admin/login',
    );
  });

  testWidgets('admin affiche introuvable pour /home', (tester) async {
    await _expectNotFound(
      tester,
      flavor: AppFlavor.admin,
      routes: [...sharedRoutes, ...adminRoutes],
      location: '/home',
    );
  });
}
