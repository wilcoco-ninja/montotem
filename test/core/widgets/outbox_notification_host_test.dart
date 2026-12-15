import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/offline/outbox_service.dart';
import 'package:montotem/core/widgets/outbox_notification_host.dart';

import '../../helpers/suppression_repertoire.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory repertoire;

  setUpAll(() async {
    repertoire = await Directory.systemTemp.createTemp(
      'montotem_outbox_notice_test',
    );
    OutboxService.instance.definirFournisseurComptePourTests(() => 'user-1');
    await OutboxService.instance.initPourTests(repertoire.path);
  });

  setUp(() async {
    OutboxService.instance.definirFournisseurComptePourTests(() => 'user-1');
    await OutboxService.instance.effacerDonneesUtilisateur();
  });

  tearDownAll(() async {
    await OutboxService.instance.effacerDonneesUtilisateur();
    await OutboxService.instance.fermer();
    await supprimerRepertoireTolerant(repertoire);
  });

  testWidgets('affiche le refus définitif reçu au rejeu', (tester) async {
    OutboxService.instance.enregistrerHandler('test_refus_notice', (_) async {
      return false;
    });
    await tester.pumpWidget(
      const MaterialApp(
        home: OutboxNotificationHost(
          child: Scaffold(body: Text('Écran principal')),
        ),
      ),
    );

    await tester.runAsync(() async {
      await OutboxService.instance.enregistrer(
        kind: 'test_refus_notice',
        clientRequestId: 'refus-notice',
        payload: const {},
      );
      await OutboxService.instance.traiter();
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.textContaining('refusé'), findsOneWidget);
    expect(find.text('Réessayer'), findsNothing);
  });

  testWidgets('propose la relance manuelle après les échecs réseau', (
    tester,
  ) async {
    var appels = 0;
    OutboxService.instance.enregistrerHandler('test_retry_notice', (_) async {
      appels++;
      throw Exception('SocketException');
    });
    await tester.pumpWidget(
      const MaterialApp(
        home: OutboxNotificationHost(
          child: Scaffold(body: Text('Écran principal')),
        ),
      ),
    );

    await tester.runAsync(() async {
      await OutboxService.instance.enregistrer(
        kind: 'test_retry_notice',
        clientRequestId: 'retry-notice',
        payload: const {},
      );
      final boite = Hive.box<String>('montotem_outbox');
      final entree = Map<String, dynamic>.from(
        jsonDecode(boite.get('user-1::retry-notice')!) as Map,
      )..['essais'] = 5;
      await boite.put('user-1::retry-notice', jsonEncode(entree));
      await OutboxService.instance.traiter();
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Réessayer'), findsOneWidget);
    expect(appels, 1);
  });
}
