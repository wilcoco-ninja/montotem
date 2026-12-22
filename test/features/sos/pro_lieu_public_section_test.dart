import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:montotem/features/sos/data/pro_fiche_publique_service.dart';
import 'package:montotem/features/sos/presentation/pro_lieu_public_section.dart';

class _FakeProFichePubliqueService extends ProFichePubliqueService {
  _FakeProFichePubliqueService({this.fiche, this.erreur});

  final ProFichePublique? fiche;
  final Object? erreur;
  int appels = 0;

  @override
  Future<ProFichePublique?> charger(String providerId) async {
    appels++;
    if (erreur != null) throw erreur!;
    return fiche;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('affiche les lieux publics lorsque la fiche existe', (
    tester,
  ) async {
    final service = _FakeProFichePubliqueService(
      fiche: const ProFichePublique(
        providerId: 'provider-test',
        metiers: [],
        interventionsReussies: 0,
        lieux: [
          ProFicheLieu(
            type: 'mobile',
            statut: 'publie',
            verifie: true,
            rayonKm: 12,
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProLieuPublicSection(
            providerId: 'provider-test',
            service: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Se déplace chez vous'), findsOneWidget);
  });

  testWidgets('erreur réseau affiche Réessayer au lieu d’un écran vide', (
    tester,
  ) async {
    final service = _FakeProFichePubliqueService(
      erreur: const ProFichePubliqueException('Connexion impossible'),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProLieuPublicSection(
            providerId: 'provider-test',
            service: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Impossible de charger les lieux et métiers.'),
      findsOneWidget,
    );
    expect(find.text('Réessayer'), findsOneWidget);
  });

  testWidgets('timeout affiche une reprise locale', (tester) async {
    final service = _FakeProFichePubliqueService(
      erreur: TimeoutException('deadline exceeded'),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProLieuPublicSection(
            providerId: 'provider-test',
            service: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Réessayer'), findsOneWidget);
  });
}
