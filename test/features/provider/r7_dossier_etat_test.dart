import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:montotem/features/provider/data/pro_compte_service.dart';
import 'package:montotem/features/provider/presentation/provider_dossier_etat_screen.dart';

/// État factice réutilisable.
ProCompteEtatCourant _etat(ProCompteEtat code, {bool active = true}) =>
    ProCompteEtatCourant(
      active: active,
      etat: code,
      majLe: DateTime(2026, 11, 8, 10, 30),
    );

/// Faux service : aucun appel réseau — états en mémoire, appels tracés.
class _FakeProCompteService extends ProCompteService {
  _FakeProCompteService({ProCompteEtatCourant? etat, this.delai = 72})
    : etat = etat ?? _etat(ProCompteEtat.inscrit),
      super(
        uidProvider: () => 'uid-test',
        reseauIndisponibleProvider: () async => false,
      );

  ProCompteEtatCourant etat;
  int delai;
  final List<String> appelsConfirmer = [];
  final List<String> appelsSoumettre = [];
  ResultatDossier Function()? resultatConfirmer;
  ResultatDossier Function()? resultatSoumettre;

  @override
  Future<ProCompteEtatCourant> chargerEtat() async => etat;

  @override
  Future<int> delaiTraitementHeures() async => delai;

  @override
  Future<ResultatDossier> confirmerContact(
    String canal, {
    String? clientRequestId,
  }) async {
    appelsConfirmer.add(canal);
    return resultatConfirmer?.call() ??
        ResultatDossier.succes('Contact confirmé.');
  }

  @override
  Future<ResultatDossier> soumettreDossier({String? clientRequestId}) async {
    appelsSoumettre.add(clientRequestId ?? '');
    return resultatSoumettre?.call() ??
        ResultatDossier.succes('Dossier soumis — état : Dossier soumis.');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Écran Mon dossier d\'inscription (R7 A+B)', () {
    testWidgets('étape en cours affichée + délai annoncé (dossier soumis)', (
      tester,
    ) async {
      final service = _FakeProCompteService(
        etat: _etat(ProCompteEtat.dossierSoumis),
        delai: 72,
      );
      await tester.pumpWidget(
        MaterialApp(home: ProviderDossierEtatScreen(service: service)),
      );
      await tester.pumpAndSettle();

      // État principal : pilule « Dossier soumis » + délai de traitement
      // lu dans app_config (72 h par défaut).
      expect(find.text('Dossier soumis'), findsWidgets);
      expect(find.textContaining('~72 heures'), findsOneWidget);
      expect(find.textContaining('en file'), findsOneWidget);

      // AUCUN bouton de soumission à ce stade : aucun état n'est posé par
      // le prestataire au-delà de « dossier soumis ».
      expect(find.text('Soumettre mon dossier'), findsNothing);
      expect(find.text('Recevoir un code par SMS'), findsNothing);
    });

    testWidgets('flag 0 : bandeau d\'information, aucune action possible', (
      tester,
    ) async {
      final service = _FakeProCompteService(
        etat: _etat(ProCompteEtat.contactConfirme, active: false),
      );
      await tester.pumpWidget(
        MaterialApp(home: ProviderDossierEtatScreen(service: service)),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('momentanément indisponible'), findsOneWidget);
      expect(find.text('Soumettre mon dossier'), findsNothing);
      expect(find.textContaining('Votre parcours'), findsNothing);
      expect(service.appelsSoumettre, isEmpty);
    });

    testWidgets('contact confirmé : bouton « Soumettre mon dossier » appelé', (
      tester,
    ) async {
      final service = _FakeProCompteService(
        etat: _etat(ProCompteEtat.contactConfirme),
      );
      // Viewport large : le bouton de soumission est accessible au tap
      // (au viewport 800×600 il reste sous le premier écran de la frise).
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1400, 1600);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(home: ProviderDossierEtatScreen(service: service)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Soumettre mon dossier'), findsOneWidget);
      await tester.tap(find.text('Soumettre mon dossier'));
      await tester.pumpAndSettle();

      expect(service.appelsSoumettre, hasLength(1));
      // SnackBar de confirmation affichée.
      expect(find.textContaining('Dossier soumis'), findsWidgets);
    });

    testWidgets('inscrit : cartes de confirmation du contact (SMS / '
        'WhatsApp / email), aucun bouton de soumission', (tester) async {
      final service = _FakeProCompteService(etat: _etat(ProCompteEtat.inscrit));
      await tester.pumpWidget(
        MaterialApp(home: ProviderDossierEtatScreen(service: service)),
      );
      await tester.pumpAndSettle();

      // Hors session (tests), les contacts de session sont absents : les
      // cartes de confirmation restent affichées mais sans bouton —
      // l'écran n'invente JAMAIS un numéro tiers.
      // Titre exact de la carte (la phrase d'accueil contient aussi
      // « Confirmez votre contact »).
      expect(find.text('Confirmez votre contact'), findsOneWidget);
      expect(find.text('Soumettre mon dossier'), findsNothing);
      expect(service.appelsConfirmer, isEmpty);
      expect(service.appelsSoumettre, isEmpty);
    });

    testWidgets('suspendu : message dédié, aucune action', (tester) async {
      final service = _FakeProCompteService(
        etat: _etat(ProCompteEtat.suspendu),
      );
      await tester.pumpWidget(
        MaterialApp(home: ProviderDossierEtatScreen(service: service)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Suspendu'), findsOneWidget);
      expect(find.textContaining('contactez notre équipe'), findsOneWidget);
      expect(find.text('Soumettre mon dossier'), findsNothing);
      expect(service.appelsSoumettre, isEmpty);
    });
  });
}
