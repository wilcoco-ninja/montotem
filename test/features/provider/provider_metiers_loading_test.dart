import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:montotem/features/provider/data/pro_documents_service.dart';
import 'package:montotem/features/provider/presentation/provider_metiers_screen.dart';

class _FakeMetiersService extends ProDocumentsService {
  _FakeMetiersService({this.resultat, this.erreur})
    : super(uidProvider: () => 'uid-test');

  final ProEtatComplet? resultat;
  final Object? erreur;

  @override
  Future<ProEtatComplet> chargerEtat() async {
    if (erreur != null) throw erreur!;
    return resultat ?? ProEtatComplet.vide;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('affiche les dix métiers du référentiel staging fictif', (
    tester,
  ) async {
    const metiers = <MetierDisponible>[
      MetierDisponible(code: 'zemidjan', libelle: 'Zémidjan'),
      MetierDisponible(
        code: 'tricycle_passenger',
        libelle: 'Tricycle Passagers',
      ),
      MetierDisponible(code: 'tricycle_fret', libelle: 'Tricycle Fret'),
      MetierDisponible(code: 'mecanicien', libelle: 'Mécanicien'),
      MetierDisponible(code: 'vulcanisateur', libelle: 'Vulcanisateur pneu'),
      MetierDisponible(code: 'electricien', libelle: 'Électricien auto & moto'),
      MetierDisponible(code: 'garage', libelle: 'Service garage'),
      MetierDisponible(code: 'station', libelle: 'Vendeur de carburant'),
      MetierDisponible(code: 'remorquage', libelle: 'Dépanneuse / Remorquage'),
      MetierDisponible(code: 'lavage', libelle: 'Lavage auto & moto'),
    ];
    const resultat = ProEtatComplet(
      active: true,
      metiers: [],
      competences: [],
      documents: [],
      typesJustificatifs: [],
      metiersDisponibles: metiers,
      competencesDisponibles: [],
    );
    final fake = _FakeMetiersService(resultat: resultat);

    await tester.pumpWidget(
      MaterialApp(home: ProviderMetiersScreen(service: fake)),
    );
    await tester.pumpAndSettle();

    for (final metier in metiers) {
      expect(find.text(metier.libelle), findsOneWidget);
    }
  });

  testWidgets('toutes les sections métiers se chargent avec succès', (
    tester,
  ) async {
    final service = _FakeMetiersService(
      resultat: const ProEtatComplet(
        active: true,
        metiers: [
          ProMetierEtat(
            code: 'mecanicien',
            libelle: 'Mécanicien',
            statut: 'valide',
          ),
        ],
        competences: [],
        documents: [],
        typesJustificatifs: [],
        metiersDisponibles: [
          MetierDisponible(code: 'zemidjan', libelle: 'Zémidjan'),
        ],
        competencesDisponibles: [],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: ProviderMetiersScreen(service: service)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mécanicien'), findsOneWidget);
    expect(find.text('Zémidjan'), findsOneWidget);
  });

  testWidgets('référentiel métier vide affiche un état explicite', (
    tester,
  ) async {
    final service = _FakeMetiersService(
      resultat: const ProEtatComplet(
        active: true,
        metiers: [],
        competences: [],
        documents: [],
        typesJustificatifs: [],
        metiersDisponibles: [],
        competencesDisponibles: [],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: ProviderMetiersScreen(service: service)),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Aucun métier disponible pour le moment.'),
      findsOneWidget,
    );
  });

  testWidgets('une table métier en erreur affiche une reprise locale', (
    tester,
  ) async {
    final service = _FakeMetiersService(
      resultat: const ProEtatComplet(
        active: true,
        metiers: [],
        competences: [],
        documents: [],
        typesJustificatifs: [],
        metiersDisponibles: [],
        competencesDisponibles: [],
        erreurReferentielMetiers:
            'Impossible de charger la liste officielle des métiers.',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: ProviderMetiersScreen(service: service)),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('La liste des métiers n’est pas disponible.'),
      findsOneWidget,
    );
    expect(find.text('Réessayer'), findsWidgets);
  });

  testWidgets(
    'timeout affiche une erreur avec reprise, jamais une liste vide',
    (tester) async {
      final service = _FakeMetiersService(
        erreur: TimeoutException('deadline exceeded'),
      );

      await tester.pumpWidget(
        MaterialApp(home: ProviderMetiersScreen(service: service)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Réessayer'), findsOneWidget);
    },
  );
}
