import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/offline/outbox_service.dart';
import 'package:montotem/core/widgets/bandeau_hors_ligne.dart';

import '../../helpers/suppression_repertoire.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory repertoire;

  setUpAll(() async {
    repertoire = await Directory.systemTemp.createTemp('montotem_bandeau_test');
    OutboxService.instance.definirFournisseurComptePourTests(() => 'user-1');
    await OutboxService.instance.initPourTests(repertoire.path);
  });

  tearDownAll(() async {
    await OutboxService.instance.effacerDonneesUtilisateur();
    await OutboxService.instance.fermer();
    await supprimerRepertoireTolerant(repertoire);
  });

  testWidgets('aucune action en attente : le bandeau reste invisible', (
    tester,
  ) async {
    // I/O reel (Hive) : toujours via runAsync dans un testWidgets.
    await tester.runAsync(
      () => OutboxService.instance.effacerDonneesUtilisateur(),
    );
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: BandeauHorsLigne())),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byIcon(Icons.cloud_sync_rounded), findsNothing);
    expect(find.textContaining('en attente'), findsNothing);
  });

  testWidgets('des actions en attente : bandeau visible et rassurant', (
    tester,
  ) async {
    await tester.runAsync(
      () => OutboxService.instance.effacerDonneesUtilisateur(),
    );
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: BandeauHorsLigne())),
    );
    await tester.pump();
    await tester.pump();

    await tester.runAsync(
      () => OutboxService.instance.enregistrer(
        kind: 'test',
        clientRequestId: 'req-1',
        payload: {'a': 1},
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byIcon(Icons.cloud_sync_rounded), findsOneWidget);
    expect(find.textContaining('en attente'), findsOneWidget);
    expect(find.textContaining('retour du réseau'), findsOneWidget);
  });
}
