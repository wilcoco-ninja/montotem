import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/offline/outbox_service.dart';
import 'package:montotem/core/widgets/bandeau_hors_ligne.dart';

import '../../helpers/suppression_repertoire.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory repertoire;
  final outbox = OutboxService.instance;

  setUpAll(() async {
    repertoire = await Directory.systemTemp.createTemp(
      'montotem_outbox_pending_status_test',
    );
    outbox.definirFournisseurComptePourTests(() => 'user-1');
    await outbox.initPourTests(repertoire.path);
  });

  setUp(() async {
    outbox.definirFournisseurComptePourTests(() => 'user-1');
    await outbox.effacerDonneesUtilisateur();
  });

  tearDownAll(() async {
    await outbox.effacerDonneesUtilisateur();
    await outbox.fermer();
    await supprimerRepertoireTolerant(repertoire);
  });

  testWidgets('affiche durablement une action dont le résultat est incertain', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await outbox.enregistrer(
        kind: 'create_ride',
        clientRequestId: 'ride-check',
        payload: const {},
      );
      final boite = Hive.box<String>('montotem_outbox');
      final entree = Map<String, dynamic>.from(
        jsonDecode(boite.get('user-1::ride-check')!) as Map,
      )..['etat'] = 'a_verifier';
      await boite.put('user-1::ride-check', jsonEncode(entree));
    });

    await tester.pumpWidget(
      const AppLocalizationsScope(
        locale: Locale('fr'),
        child: MaterialApp(home: Scaffold(body: BandeauHorsLigne())),
      ),
    );

    expect(find.textContaining('vérifie l’état'), findsOneWidget);
    expect(
      find.textContaining('Certaines actions nécessitent votre attention.'),
      findsOneWidget,
    );
    expect(
      find.textContaining('partiront automatiquement dès le retour du réseau'),
      findsNothing,
    );
    expect(find.text('Réessayer'), findsNothing);
  });
}
