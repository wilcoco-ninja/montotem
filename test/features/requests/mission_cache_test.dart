import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/core/storage/local_cache.dart';
import 'package:montotem/features/requests/data/mission_service.dart';
import 'package:montotem/features/requests/domain/mission_model.dart';

import '../../helpers/suppression_repertoire.dart';

/// Cache local des missions : l'ecran d'intervention du prestataire doit
/// pouvoir s'hydrater en moins de 500 ms, meme reseau coupe (offline-first).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory repertoire;

  setUpAll(() async {
    repertoire = await Directory.systemTemp.createTemp(
      'montotem_mission_cache',
    );
    await LocalCache.instance.initPourTests(repertoire.path);
  });

  tearDownAll(() async {
    await LocalCache.instance.effacerDonneesUtilisateur();
    await LocalCache.instance.fermer();
    await supprimerRepertoireTolerant(repertoire);
  });

  Map<String, dynamic> missionValide() => <String, dynamic>{
    'id': 'm-1',
    'status': 'accepted',
    'vehicle_type': 'voiture',
    'problem': 'CREVAISON',
    'client_id': '11111111-1111-1111-1111-111111111111',
    'provider_id': '22222222-2222-2222-2222-222222222222',
    'client_lat': 6.37,
    'client_lng': 2.42,
    'client_address': 'Cotonou, Fidjrosse',
    'distance_km': 3.2,
    'travel_fee_fcfa': 500,
    'repair_fee_fcfa': 2000,
    'paid_fcfa': 0,
    'created_at': '2026-01-01T08:00:00Z',
    'client_name': 'Client',
    'provider_name': 'Prestataire',
  };

  group('missionDepuisCache', () {
    test('null quand rien n\'a jamais ete mis en cache', () {
      expect(MissionService().missionDepuisCache('inconnue'), isNull);
    });

    test('relit la derniere mission ecrite (tour complet JSON)', () async {
      final cle = MissionService.cleCacheMission('m-1');
      await LocalCache.instance.ecrire(cle, jsonEncode(missionValide()));

      final m = MissionService().missionDepuisCache('m-1');
      expect(m, isNotNull);
      expect(m!.id, 'm-1');
      expect(m.status, MissionStatus.accepted);
      expect(m.clientPoint.latitude, 6.37);
      expect(m.clientPoint.longitude, 2.42);
      expect(m.travelFeeFcfa, 500);
      expect(m.repairFeeFcfa, 2000);
      expect(m.totalFcfa, 2500);
    });

    test(
      'tolere un JSON corrompu en rendant null (jamais d\'exception)',
      () async {
        await LocalCache.instance.ecrire(
          MissionService.cleCacheMission('m-casse'),
          '{pas-du-json',
        );
        expect(MissionService().missionDepuisCache('m-casse'), isNull);
      },
    );

    test('tolere un JSON valide mais incomplet en rendant null', () async {
      await LocalCache.instance.ecrire(
        MissionService.cleCacheMission('m-tronque'),
        jsonEncode({'id': 'm-tronque'}),
      );
      expect(MissionService().missionDepuisCache('m-tronque'), isNull);
    });

    test('cle de cache stable et prefixee', () {
      expect(MissionService.cleCacheMission('abc'), 'mission_abc');
    });
  });
}
