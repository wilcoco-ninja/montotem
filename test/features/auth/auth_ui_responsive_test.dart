import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/features/auth/data/auth_service.dart';
import 'package:montotem/features/auth/data/door_service.dart';
import 'package:montotem/features/auth/data/quick_auth_service.dart';
import 'package:montotem/features/auth/presentation/client_auth_screen.dart';
import 'package:montotem/features/auth/presentation/client_email_signup_screen.dart';
import 'package:montotem/features/map/presentation/widgets/auth_gate_sheet.dart';

class _FailingQuickAuthService extends QuickAuthService {
  @override
  bool get isAuthenticated => false;

  @override
  Future<void> signInWithProvider(OAuthProvider provider) async {
    throw QuickAuthException(
      'La connexion sociale est indisponible. Réessayez ou utilisez e-mail.',
    );
  }
}

class _HangingDoorService extends DoorService {
  final Completer<String> completer = Completer<String>();

  @override
  Future<String> signInClientWithEmail({
    required String email,
    required String password,
    String? destination,
  }) {
    return completer.future;
  }
}

class _HangingAuthService extends AuthService {
  final Completer<SignUpSansTelephone> completer =
      Completer<SignUpSansTelephone>();

  @override
  Future<SignUpSansTelephone> inscrireSansTelephone({
    required String email,
    required String password,
  }) {
    return completer.future;
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-publishable-key',
    );
  });

  final widths = [360.0, 390.0, 768.0, 1440.0];
  final modes = [Brightness.light, Brightness.dark];
  final scales = [1.0, 1.3];

  for (final width in widths) {
    for (final mode in modes) {
      for (final scale in scales) {
        testWidgets(
          'AuthGateSheet ${width.toInt()} dp ${mode.name} textScale $scale',
          (tester) async {
            await _pumpAuth(
              tester,
              width: width,
              brightness: mode,
              textScale: scale,
              child: const Scaffold(
                body: AuthGateSheet(action: GatedAction.course),
              ),
            );

            expect(tester.takeException(), isNull);
            expect(find.text('Pour commander votre course'), findsOneWidget);
            expect(find.text('Continuer avec mon numéro'), findsOneWidget);
            expect(find.text('Connexion avec mot de passe'), findsOneWidget);
            expect(find.text('Continuer à explorer'), findsOneWidget);
          },
        );

        testWidgets(
          'ClientAuthScreen ${width.toInt()} dp ${mode.name} textScale $scale',
          (tester) async {
            await _pumpAuth(
              tester,
              width: width,
              brightness: mode,
              textScale: scale,
              child: const Scaffold(body: ClientAuthScreen()),
            );

            expect(tester.takeException(), isNull);
            expect(find.text('E-mail'), findsWidgets);

            await tester.tap(find.text('E-mail').last);
            await tester.pump();
            await tester.enterText(
              find.byType(TextFormField).at(0),
              'adresse-invalide',
            );
            await tester.enterText(find.byType(TextFormField).at(1), 'court');
            await tester.ensureVisible(find.text('Se connecter'));
            await tester.tap(find.text('Se connecter'));
            await tester.pump();

            expect(tester.takeException(), isNull);
          },
        );

        testWidgets(
          'ClientEmailSignupScreen ${width.toInt()} dp ${mode.name} textScale $scale',
          (tester) async {
            await _pumpAuth(
              tester,
              width: width,
              brightness: mode,
              textScale: scale,
              child: const Scaffold(body: ClientEmailSignupScreen()),
            );

            expect(tester.takeException(), isNull);
            expect(find.text('Créez votre compte'), findsOneWidget);

            await tester.enterText(
              find.byType(TextFormField).at(0),
              'adresse-invalide',
            );
            await tester.enterText(find.byType(TextFormField).at(1), 'court');
            await tester.enterText(find.byType(TextFormField).at(2), 'court');
            await tester.ensureVisible(find.text('Créer mon compte'));
            await tester.tap(find.text('Créer mon compte'));
            await tester.pump();

            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  testWidgets('auth téléphone béninois invalide affiche une erreur', (
    tester,
  ) async {
    await _pumpAuth(
      tester,
      width: 360,
      brightness: Brightness.light,
      textScale: 1,
      child: const Scaffold(body: ClientAuthScreen()),
    );

    await tester.enterText(find.byType(TextFormField).first, '123');
    await tester.ensureVisible(find.text('Recevoir mon code par SMS'));
    await tester.tap(find.text('Recevoir mon code par SMS'));
    await tester.pump();

    expect(find.textContaining('Numéro invalide'), findsOneWidget);
  });

  testWidgets('fournisseur social en échec reste utilisable', (tester) async {
    await _pumpAuth(
      tester,
      width: 390,
      brightness: Brightness.dark,
      textScale: 1.3,
      child: Scaffold(
        body: ClientAuthScreen(quickAuthService: _FailingQuickAuthService()),
      ),
    );

    await tester.ensureVisible(find.text('Continuer avec Google'));
    await tester.tap(find.text('Continuer avec Google'));
    await tester.pump();
    await tester.pump();

    expect(
      find.textContaining('connexion sociale est indisponible'),
      findsOneWidget,
    );
    expect(find.text('Continuer avec Facebook'), findsOneWidget);
  });

  testWidgets('connexion e-mail désactive l’action pendant l’envoi', (
    tester,
  ) async {
    final door = _HangingDoorService();
    await _pumpAuth(
      tester,
      width: 390,
      brightness: Brightness.light,
      textScale: 1,
      child: Scaffold(body: ClientAuthScreen(doorService: door)),
    );

    await tester.tap(find.text('E-mail').last);
    await tester.pump();
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'client@montotem.bj',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'Motdepasse1');
    await tester.ensureVisible(find.text('Se connecter'));
    await tester.tap(find.text('Se connecter'));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsWidgets);
    door.completer.completeError(
      const DoorException('Connexion de test interrompue.'),
    );
    await tester.pump();
  });

  testWidgets('inscription e-mail désactive l’action pendant l’envoi', (
    tester,
  ) async {
    final auth = _HangingAuthService();
    await _pumpAuth(
      tester,
      width: 360,
      brightness: Brightness.dark,
      textScale: 1.3,
      child: Scaffold(body: ClientEmailSignupScreen(authService: auth)),
    );

    await tester.enterText(
      find.byType(TextFormField).at(0),
      'client@montotem.bj',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'Motdepasse1');
    await tester.enterText(find.byType(TextFormField).at(2), 'Motdepasse1');
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.ensureVisible(find.text('Créer mon compte'));
    await tester.tap(find.text('Créer mon compte'));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsWidgets);
    auth.completer.completeError(
      const ApiException('Inscription de test interrompue.'),
    );
    await tester.pump();
  });
}

Future<void> _pumpAuth(
  WidgetTester tester, {
  required double width,
  required Brightness brightness,
  required double textScale,
  required Widget child,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 844);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(useMaterial3: true, brightness: brightness),
      builder: (context, appChild) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: appChild!,
      ),
      home: child,
    ),
  );
  await tester.pump();
}
