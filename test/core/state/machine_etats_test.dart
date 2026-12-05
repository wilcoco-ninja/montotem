import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/core/state/machine_etats.dart';

void main() {
  group('EtatMission.depuisCourse', () {
    test('les statuts de course sont couverts (cycle paiement inclus)', () {
      expect(EtatMission.depuisCourse('requested'), EtatMission.recherche);
      expect(EtatMission.depuisCourse('accepted'), EtatMission.enRoute);
      expect(EtatMission.depuisCourse('arrived'), EtatMission.arrive);
      expect(EtatMission.depuisCourse('en_route_pickup'), EtatMission.arrive);
      expect(EtatMission.depuisCourse('in_progress'), EtatMission.enCours);
      expect(EtatMission.depuisCourse('verifying'), EtatMission.enCours);
      expect(EtatMission.depuisCourse('awaiting_payment'), EtatMission.enCours);
      expect(EtatMission.depuisCourse('disputed'), EtatMission.enCours);
      expect(EtatMission.depuisCourse('completed'), EtatMission.termine);
      expect(EtatMission.depuisCourse('cancelled'), EtatMission.idle);
    });

    test('valeur inconnue : repli sur la recherche, jamais de plantage', () {
      expect(EtatMission.depuisCourse('statut_inconnu'), EtatMission.recherche);
    });
  });

  group('EtatMission.depuisMission', () {
    test('les 7 statuts de mission sont couverts', () {
      expect(EtatMission.depuisMission('pending'), EtatMission.recherche);
      expect(EtatMission.depuisMission('accepted'), EtatMission.enRoute);
      expect(EtatMission.depuisMission('arrived'), EtatMission.arrive);
      expect(EtatMission.depuisMission('working'), EtatMission.enCours);
      expect(EtatMission.depuisMission('completed'), EtatMission.termine);
      expect(EtatMission.depuisMission('cancelled'), EtatMission.idle);
      expect(EtatMission.depuisMission('refused'), EtatMission.idle);
    });

    test('valeur inconnue : repli sur la recherche, jamais de plantage', () {
      expect(EtatMission.depuisMission('autre'), EtatMission.recherche);
    });
  });

  group('Steppers clients en miroir', () {
    test(
      'etapeCourse suit Recherche > En route > Arrivé > En course > Fin',
      () {
        expect(EtatMission.recherche.etapeCourse, 0);
        expect(EtatMission.enRoute.etapeCourse, 1);
        expect(EtatMission.arrive.etapeCourse, 2);
        expect(EtatMission.enCours.etapeCourse, 3);
        expect(EtatMission.termine.etapeCourse, 4);
        expect(EtatMission.idle.etapeCourse, -1);
        expect(EtatMission.qualification.etapeCourse, -1);
      },
    );

    test('etapeMission suit Demande > En route > Arrivé > Travail > Fin', () {
      expect(EtatMission.recherche.etapeMission, 0);
      expect(EtatMission.enRoute.etapeMission, 1);
      expect(EtatMission.arrive.etapeMission, 2);
      expect(EtatMission.enCours.etapeMission, 3);
      expect(EtatMission.termine.etapeMission, 4);
    });

    test('le suivi est actif exactement pour les états terrain', () {
      for (final e in EtatMission.values) {
        final attendu =
            e == EtatMission.recherche ||
            e == EtatMission.enRoute ||
            e == EtatMission.arrive ||
            e == EtatMission.enCours ||
            e == EtatMission.alerteSos;
        expect(e.actif, attendu, reason: e.name);
      }
    });
  });

  group('MachineEtats.transitionValide', () {
    test('le parcours nominal est autorisé', () {
      expect(
        MachineEtats.transitionValide(
          EtatMission.idle,
          EtatMission.qualification,
        ),
        isTrue,
      );
      expect(
        MachineEtats.transitionValide(
          EtatMission.qualification,
          EtatMission.recherche,
        ),
        isTrue,
      );
      expect(
        MachineEtats.transitionValide(
          EtatMission.recherche,
          EtatMission.enRoute,
        ),
        isTrue,
      );
      expect(
        MachineEtats.transitionValide(EtatMission.enRoute, EtatMission.arrive),
        isTrue,
      );
      expect(
        MachineEtats.transitionValide(EtatMission.arrive, EtatMission.enCours),
        isTrue,
      );
      expect(
        MachineEtats.transitionValide(EtatMission.enCours, EtatMission.termine),
        isTrue,
      );
      expect(
        MachineEtats.transitionValide(EtatMission.termine, EtatMission.idle),
        isTrue,
      );
    });

    test('SOS se déclenche depuis tout état actif et s\'efface', () {
      for (final e in EtatMission.values) {
        if (e == EtatMission.termine) continue;
        expect(
          MachineEtats.transitionValide(e, EtatMission.alerteSos),
          isTrue,
          reason: 'SOS depuis ${e.name}',
        );
      }
      expect(
        MachineEtats.transitionValide(
          EtatMission.alerteSos,
          EtatMission.enCours,
        ),
        isTrue,
      );
    });

    test('les sauts illogiques sont refusés', () {
      expect(
        MachineEtats.transitionValide(EtatMission.idle, EtatMission.termine),
        isFalse,
      );
      expect(
        MachineEtats.transitionValide(
          EtatMission.recherche,
          EtatMission.enCours,
        ),
        isFalse,
      );
      expect(
        MachineEtats.transitionValide(EtatMission.termine, EtatMission.enRoute),
        isFalse,
      );
      // Rester sur place est toujours valide (événement realtime dupliqué).
      expect(
        MachineEtats.transitionValide(EtatMission.enCours, EtatMission.enCours),
        isTrue,
      );
    });
  });

  group('ModeNuit', () {
    test('protocole nuit 21 h – 5 h', () {
      expect(ModeNuit.actif(DateTime(2026, 12, 3, 20, 59)), isFalse);
      expect(ModeNuit.actif(DateTime(2026, 12, 3, 21)), isTrue);
      expect(ModeNuit.actif(DateTime(2026, 12, 3, 23, 30)), isTrue);
      expect(ModeNuit.actif(DateTime(2026, 12, 3, 4, 59)), isTrue);
      expect(ModeNuit.actif(DateTime(2026, 12, 3, 5)), isFalse);
      expect(ModeNuit.actif(DateTime(2026, 12, 3, 12)), isFalse);
    });
  });
}
