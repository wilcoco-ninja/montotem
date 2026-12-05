import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/offline/outbox_service.dart';
import 'package:montotem/core/widgets/bandeau_hors_ligne.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory repertoire;

  setUpAll(() async {
    repertoire = await Directory.systemTemp.createTemp('montotem_bandeau_test');
    await OutboxService.instance.initPourTests(repertoire.path);
  });

  tearDownAll(() async {
    await OutboxService.instance.effacerDonneesUtilisateur();
    if (repertoire.existsSync()) await repertoire.delete(recursive: true);
  });

  testWidgets('aucune action en attente : le bandeau reste invisible', (
    tester,
  ) async {
    await OutboxService.instance.effacerDonneesUtilisateur();
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: BandeauHorsLigne())),
    );
    // Pumps finis (jamais pumpAndSettle : les services résilients
    // peuvent replanifier des frames en continu).
    await tester.pump();
    await tester.pump();
    expect(find.byIcon(Icons.cloud_sync_rounded), findsNothing);
  });

  testWidgets('des actions en attente : bandeau visible et rassurant', (
    tester,
  ) async {
    await OutboxService.instance.effacerDonneesUtilisateur();
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: BandeauHorsLigne())),
    );
    await tester.pump();
    await tester.pump();

    await OutboxService.instance.enregistrer(
      kind: 'test',
      clientRequestId: 'req-1',
      payload: {'a': 1},
    );
    await tester.pump();
    await tester.pump();
    expect(find.byIcon(Icons.cloud_sync_rounded), findsOneWidget);
    expect(find.textContaining('en attente'), findsOneWidget);
    expect(find.textContaining('retour du réseau'), findsOneWidget);
  });
}
