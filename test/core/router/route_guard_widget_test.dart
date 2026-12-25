import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';

import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/router/route_guard.dart';
import 'package:montotem/features/home/presentation/client_home_screen.dart';

/// Écrans marqueurs : chaque route affiche son nom, ce qui permet d'assertion
/// sur l'écran réellement affiché après application des redirections.
class _Ecran extends StatelessWidget {
  const _Ecran(this.nom);

  final String nom;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(child: Text(nom, textDirection: TextDirection.ltr)),
  );
}

GoRouter _routeur({
  required AppFlavor flavor,
  required AuthSnapshot auth,
  bool accueilClient = false,
}) => GoRouter(
  initialLocation: '/',
  redirect: (context, state) => RouteGuard.decide(
    location: state.matchedLocation,
    flavor: flavor,
    auth: auth,
    isWeb: false,
  ),
  routes: [
    GoRoute(
      path: '/',
      builder: (context, _) => accueilClient
          ? ClientHomeScreen(onStart: () => context.push('/assistant'))
          : const _Ecran('carte'),
    ),
    GoRoute(
      path: '/assistant',
      builder: (_, _) => const _Ecran('MapHomeScreen'),
    ),
    GoRoute(path: '/login', builder: (_, _) => const _Ecran('connexion')),
    GoRoute(
      path: '/register/client',
      builder: (_, _) => const _Ecran('inscription-client'),
    ),
    GoRoute(
      path: '/register/provider',
      redirect: (_, _) => '/register/provider/depannage',
    ),
    GoRoute(
      path: '/register/provider/depannage',
      builder: (_, _) => const _Ecran('inscription-provider'),
    ),
    GoRoute(
      path: '/register/driver',
      builder: (_, _) => const _Ecran('inscription-driver'),
    ),
    GoRoute(path: '/home', redirect: (_, _) => '/'),
    GoRoute(
      path: '/ride/new',
      builder: (_, _) => const _Ecran('course-client'),
    ),
    GoRoute(
      path: '/assistant/course',
      builder: (_, _) => const _Ecran('assistant-course'),
    ),
    GoRoute(
      path: '/assistant/panne',
      builder: (_, _) => const _Ecran('assistant-panne'),
    ),
    GoRoute(
      path: '/driver/login',
      builder: (_, _) => const _Ecran('connexion-driver'),
    ),
    GoRoute(
      path: '/driver/home',
      builder: (_, _) => const _Ecran('espace-driver'),
    ),
    GoRoute(
      path: '/pro/login',
      builder: (_, _) => const _Ecran('connexion-pro'),
    ),
    GoRoute(
      path: '/provider/home',
      builder: (_, _) => const _Ecran('espace-prestataire'),
    ),
    GoRoute(
      path: '/admin/login',
      builder: (_, _) => const _Ecran('connexion-admin'),
    ),
    GoRoute(
      path: '/admin/dashboard',
      builder: (_, _) => const _Ecran('console-admin'),
    ),
  ],
);

Future<void> _pomper(
  WidgetTester tester, {
  required String url,
  required AppFlavor flavor,
  required AuthSnapshot auth,
}) async {
  final router = _routeur(flavor: flavor, auth: auth);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  router.go(url);
  await tester.pumpAndSettle();
}

void main() {
  const visiteur = AuthSnapshot.visiteur();
  const client = AuthSnapshot.utilisateur(
    role: 'client',
    inscriptionComplete: true,
  );
  const provider = AuthSnapshot.utilisateur(
    role: 'provider',
    inscriptionComplete: true,
  );
  const admin = AuthSnapshot.utilisateur(
    role: 'admin',
    inscriptionComplete: true,
    isAdmin: true,
  );

  testWidgets('Non connecté forçant /ride/new → connexion client', (
    tester,
  ) async {
    await _pomper(
      tester,
      url: '/ride/new',
      flavor: AppFlavor.client,
      auth: visiteur,
    );
    expect(find.text('connexion'), findsOneWidget);
  });

  testWidgets('visiteur : /assistant affiche la carte MapHomeScreen', (
    tester,
  ) async {
    await _pomper(
      tester,
      url: '/assistant',
      flavor: AppFlavor.client,
      auth: visiteur,
    );
    expect(find.text('MapHomeScreen'), findsOneWidget);
  });

  testWidgets('client connecté : /assistant affiche la carte MapHomeScreen', (
    tester,
  ) async {
    await _pomper(
      tester,
      url: '/assistant',
      flavor: AppFlavor.client,
      auth: client,
    );
    expect(find.text('MapHomeScreen'), findsOneWidget);
  });

  testWidgets('l’accueil client et son bouton ouvrent /assistant', (
    tester,
  ) async {
    final router = _routeur(
      flavor: AppFlavor.client,
      auth: visiteur,
      accueilClient: true,
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      AppLocalizationsScope(
        locale: const Locale('fr'),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();

    expect(find.byType(ClientHomeScreen), findsOneWidget);
    await tester.tap(find.byKey(const Key('client_start_assistant')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('MapHomeScreen'), findsOneWidget);
  });

  testWidgets('un visiteur reste sur / sans construire FlutterMap', (
    tester,
  ) async {
    final router = _routeur(
      flavor: AppFlavor.client,
      auth: visiteur,
      accueilClient: true,
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      AppLocalizationsScope(
        locale: const Locale('fr'),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();

    expect(router.routeInformationProvider.value.uri.path, '/');
    expect(find.byType(ClientHomeScreen), findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('visiteur : /assistant/course reste protégée', (tester) async {
    await _pomper(
      tester,
      url: '/assistant/course',
      flavor: AppFlavor.client,
      auth: visiteur,
    );
    expect(find.text('connexion'), findsOneWidget);
  });

  testWidgets('visiteur : /assistant/panne garde son accès SOS explicite', (
    tester,
  ) async {
    await _pomper(
      tester,
      url: '/assistant/panne',
      flavor: AppFlavor.client,
      auth: visiteur,
    );
    expect(find.text('assistant-panne'), findsOneWidget);
  });

  testWidgets('App client : porte admin étrangère → carte', (tester) async {
    await _pomper(
      tester,
      url: '/admin/login',
      flavor: AppFlavor.client,
      auth: visiteur,
    );
    expect(find.text('carte'), findsOneWidget);
  });

  testWidgets('Non connecté forçant /driver/home → carte client', (
    tester,
  ) async {
    await _pomper(
      tester,
      url: '/driver/home',
      flavor: AppFlavor.client,
      auth: visiteur,
    );
    expect(find.text('carte'), findsOneWidget);
  });

  testWidgets('Non connecté forçant /provider/home → carte client', (
    tester,
  ) async {
    await _pomper(
      tester,
      url: '/provider/home',
      flavor: AppFlavor.client,
      auth: visiteur,
    );
    expect(find.text('carte'), findsOneWidget);
  });

  testWidgets('Non connecté forçant /admin/dashboard → carte client', (
    tester,
  ) async {
    await _pomper(
      tester,
      url: '/admin/dashboard',
      flavor: AppFlavor.client,
      auth: visiteur,
    );
    expect(find.text('carte'), findsOneWidget);
  });

  testWidgets('Client forçant /driver/home → refoulé chez lui', (tester) async {
    await _pomper(
      tester,
      url: '/driver/home',
      flavor: AppFlavor.client,
      auth: client,
    );
    expect(find.text('carte'), findsOneWidget);
  });

  testWidgets('Client forçant /admin/dashboard → refoulé chez lui', (
    tester,
  ) async {
    await _pomper(
      tester,
      url: '/admin/dashboard',
      flavor: AppFlavor.client,
      auth: client,
    );
    expect(find.text('carte'), findsOneWidget);
  });

  testWidgets('Prestataire forçant /ride/new → porte Pro', (tester) async {
    await _pomper(
      tester,
      url: '/ride/new',
      flavor: AppFlavor.client,
      auth: provider,
    );
    expect(find.text('connexion-pro'), findsOneWidget);
  });

  testWidgets('Admin mobile forçant /ride/new → carte publique', (
    tester,
  ) async {
    await _pomper(
      tester,
      url: '/ride/new',
      flavor: AppFlavor.client,
      auth: admin,
    );
    expect(find.text('carte'), findsOneWidget);
  });

  testWidgets('App Driver : client connecté forçant / → porte driver', (
    tester,
  ) async {
    await _pomper(tester, url: '/', flavor: AppFlavor.driver, auth: client);
    expect(find.text('connexion-driver'), findsOneWidget);
  });

  testWidgets('App Driver : prestataire complet → son espace', (tester) async {
    await _pomper(tester, url: '/', flavor: AppFlavor.driver, auth: provider);
    expect(find.text('espace-driver'), findsOneWidget);
  });

  testWidgets('App Pro : le deep link Driver revient à la porte Pro', (
    tester,
  ) async {
    await _pomper(
      tester,
      url: '/driver/home',
      flavor: AppFlavor.pro,
      auth: provider,
    );
    expect(find.text('connexion-pro'), findsOneWidget);
  });

  testWidgets('App client : un admin ne peut pas ouvrir la console web', (
    tester,
  ) async {
    await _pomper(
      tester,
      url: '/admin/dashboard',
      flavor: AppFlavor.client,
      auth: admin,
    );
    expect(find.text('carte'), findsOneWidget);
  });

  testWidgets(
    'App Pro : prestataire incomplet → inscription driver/prestataire',
    (tester) async {
      await _pomper(
        tester,
        url: '/',
        flavor: AppFlavor.pro,
        auth: const AuthSnapshot.utilisateur(
          role: 'provider',
          inscriptionComplete: false,
        ),
      );
      expect(find.text('inscription-provider'), findsOneWidget);
    },
  );

  testWidgets('App Pro : visiteur → porte Pro', (tester) async {
    await _pomper(tester, url: '/', flavor: AppFlavor.pro, auth: visiteur);
    expect(find.text('connexion-pro'), findsOneWidget);
  });

  testWidgets('App client : client incomplet → inscription client', (
    tester,
  ) async {
    await _pomper(
      tester,
      url: '/',
      flavor: AppFlavor.client,
      auth: const AuthSnapshot.utilisateur(
        role: 'client',
        inscriptionComplete: false,
      ),
    );
    expect(find.text('inscription-client'), findsOneWidget);
  });

  testWidgets('Client autorisé sur /ride/new → écran course', (tester) async {
    await _pomper(
      tester,
      url: '/ride/new',
      flavor: AppFlavor.client,
      auth: client,
    );
    expect(find.text('course-client'), findsOneWidget);
  });
}
