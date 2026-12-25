import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:montotem/core/offline/outbox_rpc_policy.dart';
import 'package:montotem/core/offline/outbox_service.dart';

import '../../helpers/suppression_repertoire.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory repertoire;
  final outbox = OutboxService.instance;

  setUpAll(() async {
    repertoire = await Directory.systemTemp.createTemp(
      'montotem_outbox_uncertain_test',
    );
    outbox.definirFournisseurComptePourTests(() => 'user-1');
    await outbox.initPourTests(repertoire.path);
  });

  setUp(() async {
    outbox
      ..definirFournisseurComptePourTests(() => 'user-1')
      ..definirTimeoutHandlerPourTests(const Duration(seconds: 15));
    await outbox.effacerDonneesUtilisateur();
  });

  tearDownAll(() async {
    await outbox.effacerDonneesUtilisateur();
    await outbox.fermer();
    await supprimerRepertoireTolerant(repertoire);
  });

  test(
    'persiste la tentative avant l’appel et bloque le rejeu incertain',
    () async {
      final boite = Hive.box<String>('montotem_outbox');
      var appels = 0;
      var marqueurAvantRpc = false;
      outbox.enregistrerHandler('create_mission', (_) async {
        appels++;
        final entree = Map<String, dynamic>.from(
          jsonDecode(boite.get('user-1::mission-1')!) as Map,
        );
        marqueurAvantRpc = entree['etat'] == 'tentative_en_cours';
        throw TimeoutException('deadline');
      });

      await outbox.enregistrer(
        kind: 'create_mission',
        clientRequestId: 'mission-1',
        payload: const {},
      );

      await outbox.traiter();
      final entreeApresTimeout = Map<String, dynamic>.from(
        jsonDecode(boite.get('user-1::mission-1')!) as Map,
      );
      expect(marqueurAvantRpc, isTrue);
      expect(entreeApresTimeout['etat'], 'a_verifier');
      expect(outbox.nombreAverifier(), 1);
      expect(
        outbox.notificationsNonLues().single.messageKey,
        'outboxNeedsVerification',
      );

      await outbox.traiter();
      expect(appels, 1);
      expect(outbox.nombreEnAttente(), 1);
    },
  );

  test(
    'récupère un marqueur tentative_en_cours après fermeture de l’app',
    () async {
      final boite = Hive.box<String>('montotem_outbox');
      var appels = 0;
      outbox.enregistrerHandler('create_ride', (_) async {
        appels++;
        return true;
      });

      await outbox.enregistrer(
        kind: 'create_ride',
        clientRequestId: 'ride-crash',
        payload: const {},
      );
      final entree = Map<String, dynamic>.from(
        jsonDecode(boite.get('user-1::ride-crash')!) as Map,
      )..['etat'] = 'tentative_en_cours';
      await boite.put('user-1::ride-crash', jsonEncode(entree));

      await outbox.traiter();

      final recuperee = Map<String, dynamic>.from(
        jsonDecode(boite.get('user-1::ride-crash')!) as Map,
      );
      expect(appels, 0);
      expect(recuperee['etat'], 'a_verifier');
      expect(outbox.nombreAverifier(), 1);
    },
  );

  test('une entrée jamais envoyée est envoyée normalement', () async {
    final boite = Hive.box<String>('montotem_outbox');
    var appels = 0;
    var marqueurAvantRpc = false;
    outbox.enregistrerHandler('mission_message', (_) async {
      appels++;
      final entree = Map<String, dynamic>.from(
        jsonDecode(boite.get('user-1::message-1')!) as Map,
      );
      marqueurAvantRpc = entree['etat'] == 'tentative_en_cours';
      return true;
    });

    await outbox.enregistrer(
      kind: 'mission_message',
      clientRequestId: 'message-1',
      payload: const {},
    );

    expect(await outbox.traiter(), 1);
    expect(appels, 1);
    expect(marqueurAvantRpc, isTrue);
    expect(outbox.nombreEnAttente(), 0);
  });

  test(
    'timeout global borne le handler et préserve une opération sûre',
    () async {
      outbox.definirTimeoutHandlerPourTests(const Duration(milliseconds: 20));
      outbox.enregistrerHandler('safe_retry', (_) => Completer<bool>().future);
      await outbox.enregistrer(
        kind: 'safe_retry',
        clientRequestId: 'safe-1',
        payload: const {},
      );

      final chronometre = Stopwatch()..start();
      await outbox.traiter();
      chronometre.stop();

      expect(chronometre.elapsed, lessThan(const Duration(seconds: 2)));
      expect(outbox.nombreEnAttente(), 1);
      final entree = Map<String, dynamic>.from(
        jsonDecode(Hive.box<String>('montotem_outbox').get('user-1::safe-1')!)
            as Map,
      );
      expect(entree['essais'], 1);
    },
  );

  test('session et signature sont conservées et visibles', () async {
    for (final (requestId, code, etat, key) in [
      ('session-1', '28000', 'attente_session', 'outboxSessionRequired'),
      (
        'signature-1',
        'PGRST202',
        'attente_signature',
        'outboxSignatureUnavailable',
      ),
    ]) {
      outbox.enregistrerHandler('blocked_$requestId', (_) async {
        throw OutboxRpcFailure(
          rpc: 'create_ride',
          code: code,
          message: 'erreur test',
        );
      });
      await outbox.enregistrer(
        kind: 'blocked_$requestId',
        clientRequestId: requestId,
        payload: const {},
      );
      await outbox.traiter();

      final raw = Hive.box<String>('montotem_outbox').get('user-1::$requestId');
      final entree = Map<String, dynamic>.from(jsonDecode(raw!) as Map);
      expect(entree['etat'], etat);
      expect(outbox.notificationsNonLues().last.messageKey, key);
    }

    expect(outbox.nombreEnAttenteSession(), 1);
    expect(outbox.nombreErreursSignature(), 1);
  });

  test('AVIS déjà donné est consommé sans notification de refus', () async {
    outbox.enregistrerHandler('review', (_) async {
      throw const OutboxRpcFailure(
        rpc: 'submit_review',
        code: 'P0001',
        message: 'AVIS_DEJA_DONNE',
      );
    });
    await outbox.enregistrer(
      kind: 'review',
      clientRequestId: 'review-1',
      payload: const {},
    );

    expect(await outbox.traiter(), 1);
    expect(outbox.nombreEnAttente(), 0);
    expect(outbox.notificationsNonLues(), isEmpty);
  });

  test(
    'un refus identifié est supprimé mais un refus inconnu est conservé',
    () async {
      outbox.enregistrerHandler('create_ride', (_) async {
        throw const OutboxRpcFailure(
          rpc: 'create_ride',
          code: 'P0001',
          message: 'COURSE_EN_COURS',
        );
      });
      await outbox.enregistrer(
        kind: 'create_ride',
        clientRequestId: 'refusal-known',
        payload: const {},
      );
      await outbox.traiter();
      expect(outbox.nombreEnAttente(), 0);
      expect(outbox.notificationsNonLues(), hasLength(1));

      outbox.enregistrerHandler('create_ride', (_) async {
        throw const OutboxRpcFailure(
          rpc: 'create_ride',
          code: 'P0001',
          message: 'refus inconnu',
        );
      });
      await outbox.enregistrer(
        kind: 'create_ride',
        clientRequestId: 'refusal-unknown',
        payload: const {},
      );
      await outbox.traiter();
      expect(outbox.nombreEnAttente(), 1);
    },
  );

  test('préserve les erreurs réseau, PGRST, SQLSTATE et inconnues', () async {
    const codes = <String>[
      'PGRST000',
      'PGRST001',
      'PGRST002',
      'PGRST003',
      '08006',
      '40001',
      '53000',
      'ZZ999',
    ];

    for (final (index, code) in codes.indexed) {
      final requestId = 'preserve-$index';
      outbox.enregistrerHandler('create_mission', (_) async {
        throw OutboxRpcFailure(
          rpc: 'create_mission',
          code: code,
          message: 'erreur test',
        );
      });
      await outbox.enregistrer(
        kind: 'create_mission',
        clientRequestId: requestId,
        payload: const {},
      );

      await outbox.traiter();

      final raw = Hive.box<String>('montotem_outbox').get('user-1::$requestId');
      expect(raw, isNotNull, reason: 'entrée $code conservée');
    }

    expect(outbox.nombreEnAttente(), codes.length);
  });
}
