import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:montotem/core/offline/outbox_service.dart';
import 'package:montotem/core/storage/hive_securisee.dart';

import '../../helpers/suppression_repertoire.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory repertoire;
  late HiveAesCipher chiffrementTest;

  setUpAll(() async {
    repertoire = await Directory.systemTemp.createTemp('montotem_outbox_test');
    OutboxService.instance.definirFournisseurComptePourTests(() => 'user-1');
    chiffrementTest = HiveSecurisee.chiffrementPourTests();
    await OutboxService.instance.initPourTests(
      repertoire.path,
      chiffrement: chiffrementTest,
    );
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

  group('nouvelleReference', () {
    test('références uniques, préfixées et idempotentes dans le temps', () {
      final a = OutboxService.nouvelleReference('ride');
      final b = OutboxService.nouvelleReference('ride');
      expect(a, isNot(b));
      expect(a, startsWith('ride-'));
      expect(b, startsWith('ride-'));
    });
  });

  group('enregistrer / traiter', () {
    test('handler true : la tâche est consommée une seule fois', () async {
      final recues = <Map<String, dynamic>>[];
      OutboxService.instance.enregistrerHandler('test_ok', (payload) async {
        recues.add(payload);
        return true;
      });

      await OutboxService.instance.enregistrer(
        kind: 'test_ok',
        clientRequestId: 'req-ok-1',
        payload: {'montant': 500},
      );
      expect(OutboxService.instance.nombreEnAttente(), 1);

      final consommees = await OutboxService.instance.traiter();
      expect(consommees, 1);
      expect(recues, [
        {'montant': 500},
      ]);
      expect(OutboxService.instance.nombreEnAttente(), 0);

      final encore = await OutboxService.instance.traiter();
      expect(encore, 0, reason: 'la tâche consommée ne doit pas repartir');
      expect(recues.length, 1, reason: 'une seule exécution (idempotence)');
    });

    test('refus définitif : l’utilisateur reçoit une notification', () async {
      OutboxService.instance.enregistrerHandler('test_refus', (_) async {
        return false;
      });

      await OutboxService.instance.enregistrer(
        kind: 'test_refus',
        clientRequestId: 'req-refus-1',
        payload: {'err': 'COURSE_EN_COURS'},
      );
      expect(OutboxService.instance.nombreEnAttente(), 1);

      final consommees = await OutboxService.instance.traiter();
      expect(consommees, 0);
      expect(OutboxService.instance.nombreEnAttente(), 0);
      final notifications = OutboxService.instance.notificationsNonLues();
      expect(notifications.single.retryable, isFalse);
      expect(notifications.single.message, contains('refusé'));
    });

    test(
      'coupure en pleine conversation (exception) : conservée et retardée',
      () async {
        OutboxService.instance.enregistrerHandler('test_reseau', (_) async {
          throw Exception('SocketException');
        });

        await OutboxService.instance.enregistrer(
          kind: 'test_reseau',
          clientRequestId: 'req-reseau-1',
          payload: {'a': 1},
        );
        expect(OutboxService.instance.nombreEnAttente(), 1);

        final consommees = await OutboxService.instance.traiter();
        expect(consommees, 0);
        expect(OutboxService.instance.nombreEnAttente(), 1);

        final deuxieme = await OutboxService.instance.traiter();
        expect(
          deuxieme,
          0,
          reason: 'délai exponentiel : pas de rejeu immédiat',
        );
        expect(OutboxService.instance.nombreEnAttente(), 1);
      },
    );

    test('une entrée sans compte n’est jamais rejouée', () async {
      var appels = 0;
      OutboxService.instance.enregistrerHandler('test_sans_compte', (_) async {
        appels++;
        return true;
      });
      await Hive.box<String>('montotem_outbox').put(
        'legacy',
        jsonEncode({
          'kind': 'test_sans_compte',
          'req': 'req-legacy',
          'p': <String, dynamic>{},
          'essais': 0,
          'dernier': 0,
        }),
      );

      expect(await OutboxService.instance.traiter(), 0);
      expect(appels, 0);
      expect(Hive.box<String>('montotem_outbox').containsKey('legacy'), isTrue);
    });

    test(
      'les entrées ne sont rejouées que par leur compte propriétaire',
      () async {
        var appels = 0;
        OutboxService.instance.enregistrerHandler('test_compte', (_) async {
          appels++;
          return true;
        });
        await OutboxService.instance.enregistrer(
          kind: 'test_compte',
          clientRequestId: 'req-user-1',
          payload: {'x': 1},
        );

        OutboxService.instance.definirFournisseurComptePourTests(
          () => 'user-2',
        );
        expect(await OutboxService.instance.traiter(), 0);
        expect(appels, 0);
        expect(OutboxService.instance.nombreEnAttente(), 0);

        OutboxService.instance.definirFournisseurComptePourTests(
          () => 'user-1',
        );
        expect(await OutboxService.instance.traiter(), 1);
        expect(appels, 1);
      },
    );

    test('un enregistrement sans compte retourne une erreur visible', () async {
      OutboxService.instance.definirFournisseurComptePourTests(() => null);

      await expectLater(
        OutboxService.instance.enregistrer(
          kind: 'test_sans_compte',
          clientRequestId: 'req-sans-compte',
          payload: const {},
        ),
        throwsA(isA<OutboxException>()),
      );
      expect(OutboxService.instance.nombreEnAttente(), 0);
    });

    test(
      'après six erreurs réseau, un nouvel essai manuel est possible',
      () async {
        var appels = 0;
        OutboxService.instance.enregistrerHandler('test_reessai', (_) async {
          appels++;
          if (appels == 1) throw Exception('SocketException');
          return true;
        });
        await OutboxService.instance.enregistrer(
          kind: 'test_reessai',
          clientRequestId: 'req-reessai',
          payload: const {},
        );
        final boite = Hive.box<String>('montotem_outbox');
        final entree = Map<String, dynamic>.from(
          jsonDecode(boite.get('user-1::req-reessai')!) as Map,
        )..['essais'] = 5;
        await boite.put('user-1::req-reessai', jsonEncode(entree));

        await OutboxService.instance.traiter();
        expect(OutboxService.instance.nombreEchecsManuels(), 1);
        expect(
          OutboxService.instance.notificationsNonLues().single.retryable,
          isTrue,
        );

        await OutboxService.instance.reessayerManuellement('req-reessai');
        expect(appels, 2);
        expect(OutboxService.instance.nombreEnAttente(), 0);
      },
    );

    test('même clientRequestId : écrasement sans doublon', () async {
      OutboxService.instance.enregistrerHandler('test_doublon', (_) async {
        return true;
      });

      await OutboxService.instance.enregistrer(
        kind: 'test_doublon',
        clientRequestId: 'req-doublon-1',
        payload: {'version': 1},
      );
      await OutboxService.instance.enregistrer(
        kind: 'test_doublon',
        clientRequestId: 'req-doublon-1',
        payload: {'version': 2},
      );
      expect(OutboxService.instance.nombreEnAttente(), 1);

      final consommees = await OutboxService.instance.traiter();
      expect(consommees, 1);
      expect(OutboxService.instance.nombreEnAttente(), 0);
    });

    test(
      'sans handler enregistré pour ce kind : la tâche reste en file',
      () async {
        await OutboxService.instance.enregistrer(
          kind: 'test_sans_handler',
          clientRequestId: 'req-sans-handler-1',
          payload: {'x': 1},
        );
        expect(OutboxService.instance.nombreEnAttente(), 1);

        final consommees = await OutboxService.instance.traiter();
        expect(consommees, 0);
        expect(OutboxService.instance.nombreEnAttente(), 1);

        await OutboxService.instance.effacerDonneesUtilisateur();
        expect(OutboxService.instance.nombreEnAttente(), 0);
      },
    );

    test('le payload circule intact (JSON sérialisable)', () async {
      Map<String, dynamic>? vu;
      OutboxService.instance.enregistrerHandler('test_payload', (
        payload,
      ) async {
        vu = payload;
        return true;
      });

      final payload = {
        'client_request_id': 'req-p-1',
        'depart': {'lat': 6.37, 'lng': 2.42},
        'prix_envoye_par_le_client': null,
      };
      await OutboxService.instance.enregistrer(
        kind: 'test_payload',
        clientRequestId: 'req-p-1',
        payload: payload,
      );
      await OutboxService.instance.traiter();

      expect(vu, isNotNull);
      expect(vu!['depart'], {'lat': 6.37, 'lng': 2.42});
      expect(jsonEncode(vu), isNotNull);
    });

    test('remboursement hors ligne sans clé persistante est rejeté', () async {
      var appels = 0;
      OutboxService.instance.enregistrerHandler('refund_mission', (_) async {
        appels++;
        return true;
      });

      await expectLater(
        OutboxService.instance.enregistrer(
          kind: 'refund_mission',
          clientRequestId: '',
          payload: {'mission_id': 'mission-1'},
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
        ),
        throwsA(isA<OutboxException>()),
      );

      expect(OutboxService.instance.nombreEnAttente(), 0);
      await OutboxService.instance.traiter();
      expect(appels, 0);
    });

    test(
      'remboursement hors ligne avec clé et échéance est rejoué une fois',
      () async {
        var appels = 0;
        OutboxService.instance.enregistrerHandler('payout_refund', (_) async {
          appels++;
          return true;
        });

        await OutboxService.instance.enregistrer(
          kind: 'payout_refund',
          clientRequestId: 'refund_mission_123',
          payload: {'mission_id': '123'},
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
        );

        expect(OutboxService.instance.nombreEnAttente(), 1);
        expect(await OutboxService.instance.traiter(), 1);
        expect(appels, 1);
        expect(OutboxService.instance.nombreEnAttente(), 0);
      },
    );

    test('une erreur d’ouverture préserve la boîte existante', () async {
      final service = OutboxService.instance;
      final boite = Hive.box<String>('montotem_outbox');
      await boite.put('sentinel', 'entrée à préserver');
      final fichiersAvant = await repertoire
          .list()
          .where((entity) => entity is File)
          .cast<File>()
          .toList();
      expect(fichiersAvant, isNotEmpty);
      final fichierHive = fichiersAvant.singleWhere(
        (fichier) => fichier.path.endsWith('.hive'),
      );
      final contenuAvant = await fichierHive.readAsBytes();
      await service.fermer();

      await expectLater(
        service.initPourTests(
          repertoire.path,
          ouvrir: () async => throw StateError('erreur d’ouverture simulée'),
        ),
        throwsA(isA<StateError>()),
      );
      expect(service.pret, isFalse);
      expect(await fichierHive.exists(), isTrue);
      expect(await fichierHive.readAsBytes(), contenuAvant);

      await service.initPourTests(
        repertoire.path,
        chiffrement: chiffrementTest,
      );
      expect(
        Hive.box<String>('montotem_outbox').get('sentinel'),
        'entrée à préserver',
      );
    });
  });
}
