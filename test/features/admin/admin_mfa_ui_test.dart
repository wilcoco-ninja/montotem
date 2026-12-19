import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:qr_flutter/qr_flutter.dart';

import 'package:montotem/features/admin/data/admin_mfa_service.dart';
import 'package:montotem/features/admin/data/admin_partenaires_service.dart';
import 'package:montotem/features/admin/presentation/admin_mfa_enrolement_screen.dart';
import 'package:montotem/features/admin/presentation/admin_mfa_step_up_dialog.dart';
import 'package:montotem/features/admin/presentation/admin_pieces_screen.dart';

// =============================================================================
// Tests widget — sécurité MFA du poste admin (phase R7-F).
//
// Couverture :
//   - enrôlement TOTP FORCÉ à la première connexion : QR généré localement
//     depuis l'URI otpauth (accord utilisateur : qr_flutter) + secret en
//     texte copiable comme repli ;
//   - re-vérification (step-up) : facteur déjà vérifié → saisie d'un nouveau
//     code, SANS nouveau QR ;
//   - code trop court refusé côté client avec message FR ;
//   - code invalide → message FR générique (aucun détail technique) ;
//   - code correct → confirmation « Compte sécurisé » ;
//   - écran des pièces : kill switch 'admin.mfa.exige' à 0 → JAMAIS bloqué
//     (comportement actuel, non-régression) ;
//   - écran des pièces : kill switch à 1 sans session aal2 → écran BLOQUÉ
//     avec bouton de re-vérification ;
//   - écran des pièces : kill switch à 1 avec aal2 → écran accessible ;
//   - refus serveur « nouvelle vérification de sécurité requise » (ré-auth
//     expirée) → bascule immédiate en mode bloqué.
//
// Aucun réseau : faux services injectés, SupabaseClient factice (jamais
// appelé — toutes les méthodes utilisées sont surchargées).
// =============================================================================

/// Faux service MFA : aucune méthode réelle n'est appelée.
class _FakeMfaService extends AdminMfaService {
  factory _FakeMfaService({bool facteurVerifie = false, bool aal2 = false}) {
    // Client factice hors réseau : le constructeur parent l'exige, mais
    // chaque méthode ci-dessous est surchargée — il ne sert jamais.
    final client = SupabaseClient('http://localhost:54321', 'test-anon-key');
    // La construction du client démarre le ticker d'auto-refresh de gotrue
    // (Timer.periodic 10 s) : sans session réelle il ne sert à rien et il
    // ferait échouer l'invariant « Timer is still pending » de flutter_test.
    client.auth.stopAutoRefresh();
    return _FakeMfaService._(client, facteurVerifie, aal2);
  }

  _FakeMfaService._(SupabaseClient client, this.facteurVerifie, this.aal2)
    : super(client: client);

  final bool facteurVerifie;
  final bool aal2;

  final appels = <String>[];
  final codesProposes = <String>[];

  @override
  Future<bool> aal2Actif() async => aal2;

  @override
  Future<bool> besoinEnrolement() async => !facteurVerifie;

  @override
  Future<String?> facteurVerifieId() async =>
      facteurVerifie ? 'facteur-1' : null;

  @override
  Future<EnrolementTotp> enroller({String? friendlyName}) async {
    appels.add('enroller');
    // Secret de TEST (factice) — URI otpauth standard.
    return const EnrolementTotp(
      factorId: 'facteur-test',
      uri:
          'otpauth://totp/MonTotem:admin%40test.local?secret=ABC234DEF234'
          '&issuer=MonTotem',
      secret: 'ABC234DEF234',
    );
  }

  @override
  Future<void> verifierEnrolement({
    required String factorId,
    required String code,
  }) => _verifier(code);

  @override
  Future<void> reverifier(String code) => _verifier(code);

  Future<void> _verifier(String code) async {
    appels.add('verifier');
    codesProposes.add(code);
    // Convention de test : '000000' simule un code invalide/expiré côté
    // gotrue → le service traduit en message FR générique.
    if (code == '000000') {
      throw AdminMfaException(
        'Code invalide ou expiré — saisissez le code actuel de votre '
        'application d\'authentification.',
      );
    }
  }
}

/// Faux service partenaires pour l'écran des pièces.
class _FakePiecesService extends AdminPartenairesService {
  _FakePiecesService({this.exigeMfa = false, this.erreurFile}) : super();

  final bool exigeMfa;
  final AdminPartenairesException? erreurFile;

  @override
  Future<bool> mfaExige() async => exigeMfa;

  @override
  Future<bool> antivirusActif() async => false;

  @override
  Future<Map<String, dynamic>> chargerContexteCourant() async => const {
    'permissions': ['documents.read', 'documents.review'],
  };

  @override
  String? get currentUserId => '11111111-1111-1111-1111-111111111111';

  @override
  Future<List<EntreeReferentiel>> chargerMetiers() async => const [];

  @override
  Future<List<EntreeReferentiel>> chargerTypesJustificatifs() async => const [];

  @override
  Future<List<PieceAVerifier>> chargerFile({
    String statut = 'a_verifier',
    String? metier,
    String? type,
    int? ancienneteMinJours,
  }) async {
    final erreur = erreurFile;
    if (erreur != null) throw erreur;
    return const [];
  }
}

Future<void> _pumpMfa(
  WidgetTester tester,
  _FakeMfaService mfa, {
  GoRouter? router,
}) async {
  // Défensif : restaure le viewport par défaut si un test précédent l'a élargi.
  tester.view.resetPhysicalSize();
  tester.view.resetDevicePixelRatio();
  await tester.pumpWidget(
    MaterialApp.router(
      routerConfig:
          router ??
          GoRouter(
            initialLocation: '/',
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => AdminMfaEnrolementScreen(mfaService: mfa),
              ),
              GoRoute(
                path: '/admin/dashboard',
                builder: (_, _) => const SizedBox(key: Key('dashboard')),
              ),
            ],
          ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpPieces(
  WidgetTester tester,
  _FakePiecesService service,
  _FakeMfaService mfa,
) async {
  // Console admin de type bureau : viewport large (l'écran réel affiche des
  // filtres côte à côte — le viewport par défaut 800×600 provoque un débordement
  // du dropdown qui n'existe pas sur le poste réel).
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1400, 1000);
  await tester.pumpWidget(
    MaterialApp(
      home: AdminPiecesScreen(service: service, mfaService: mfa),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'enrôlement TOTP forcé à la première connexion : QR local + secret en repli',
    (tester) async {
      final mfa = _FakeMfaService(facteurVerifie: false);
      await _pumpMfa(tester, mfa);

      // L'enrôlement a bien été démarré.
      expect(mfa.appels, contains('enroller'));
      // QR généré localement depuis l'URI otpauth.
      expect(find.byType(QrImageView), findsOneWidget);
      // Secret copiable en repli (accord utilisateur : affichage en texte).
      expect(find.textContaining('ABC234DEF234'), findsOneWidget);
      // Champ de saisie du premier code + bouton d'activation.
      expect(
        find.text('2. Saisissez le premier code à 6 chiffres'),
        findsOneWidget,
      );
      expect(find.text('Activer la double protection'), findsOneWidget);
    },
  );

  testWidgets(
    're-vérification : facteur déjà vérifié → nouveau code, sans nouveau QR',
    (tester) async {
      final mfa = _FakeMfaService(facteurVerifie: true);
      await _pumpMfa(tester, mfa);

      expect(mfa.appels, isNot(contains('enroller')));
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('Nouvelle vérification requise'), findsOneWidget);
      expect(find.text('Vérifier et continuer'), findsOneWidget);
    },
  );

  testWidgets(
    'dialog step-up défilable avec clavier, hauteur réduite et texte agrandi',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 480);
      addTearDown(tester.view.reset);
      final mfa = _FakeMfaService(facteurVerifie: true);

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () =>
                      AdminMfaStepUpDialog.show(context, mfaService: mfa),
                  child: const Text('Ouvrir'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Ouvrir'));
      await tester.pumpAndSettle();

      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.showKeyboard(find.byType(TextField));
      await tester.pumpAndSettle();

      expect(find.byType(AdminMfaStepUpDialog), findsOneWidget);
      expect(find.byType(SingleChildScrollView), findsWidgets);
      expect(find.text('Vérifier'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('code trop court → message FR, aucune vérification envoyée', (
    tester,
  ) async {
    final mfa = _FakeMfaService(facteurVerifie: false);
    await _pumpMfa(tester, mfa);

    await tester.enterText(find.byType(TextField), '123');
    await tester.ensureVisible(find.text('Activer la double protection'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activer la double protection'));
    await tester.pumpAndSettle();

    expect(mfa.appels, isNot(contains('verifier')));
    expect(find.textContaining('code à 6 chiffres'), findsWidgets);
  });

  testWidgets('code invalide → message FR générique, sans détail technique', (
    tester,
  ) async {
    final mfa = _FakeMfaService(facteurVerifie: true);
    await _pumpMfa(tester, mfa);

    await tester.enterText(find.byType(TextField), '000000');
    await tester.ensureVisible(find.text('Vérifier et continuer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vérifier et continuer'));
    await tester.pumpAndSettle();

    expect(mfa.appels, contains('verifier'));
    expect(find.textContaining('Code invalide ou expiré'), findsOneWidget);
    // L'écran reste en place : pas de dialog « Compte sécurisé ».
    expect(find.text('Compte sécurisé'), findsNothing);
  });

  testWidgets('code correct → confirmation « Compte sécurisé »', (
    tester,
  ) async {
    final mfa = _FakeMfaService(facteurVerifie: true);
    await _pumpMfa(tester, mfa);

    await tester.enterText(find.byType(TextField), '123456');
    await tester.ensureVisible(find.text('Vérifier et continuer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vérifier et continuer'));
    await tester.pumpAndSettle();

    expect(mfa.codesProposes, contains('123456'));
    expect(find.text('Compte sécurisé'), findsOneWidget);
  });

  testWidgets(
    'écran des pièces : kill switch à 0 → JAMAIS bloqué (non-régression)',
    (tester) async {
      final service = _FakePiecesService(exigeMfa: false);
      await _pumpPieces(tester, service, _FakeMfaService(aal2: false));

      // La file s'affiche normalement (filtres visibles).
      expect(find.text('À vérifier'), findsOneWidget);
      // Aucun écran de blocage MFA.
      expect(find.text('Vérification de sécurité requise'), findsNothing);
      expect(find.text('Sécuriser mon compte'), findsNothing);
    },
  );

  testWidgets('écran des pièces : kill switch à 1 sans aal2 → écran BLOQUÉ', (
    tester,
  ) async {
    final service = _FakePiecesService(exigeMfa: true);
    await _pumpPieces(tester, service, _FakeMfaService(aal2: false));

    expect(find.text('Vérification de sécurité requise'), findsOneWidget);
    expect(find.text('Sécuriser mon compte'), findsOneWidget);
  });

  testWidgets(
    'écran des pièces : kill switch à 1 avec aal2 → écran accessible',
    (tester) async {
      final service = _FakePiecesService(exigeMfa: true);
      await _pumpPieces(tester, service, _FakeMfaService(aal2: true));

      expect(find.text('À vérifier'), findsOneWidget);
      expect(find.text('Vérification de sécurité requise'), findsNothing);
    },
  );

  testWidgets(
    'refus serveur « nouvelle vérification de sécurité requise » → mode bloqué',
    (tester) async {
      final service = _FakePiecesService(
        exigeMfa: false,
        erreurFile: const AdminPartenairesException(
          'Nouvelle vérification de sécurité requise : confirmez votre '
          'identité (code TOTP) avant d\'ouvrir un document',
        ),
      );
      await _pumpPieces(tester, service, _FakeMfaService(aal2: true));

      // La ré-auth expirée côté serveur bloque l'écran jusqu'à re-vérification.
      expect(find.text('Vérification de sécurité requise'), findsOneWidget);
      expect(find.text('Sécuriser mon compte'), findsOneWidget);
    },
  );
}
