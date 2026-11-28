import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/features/sos/domain/sos_cycle.dart';

void main() {
  group('SosStatut.fromCode', () {
    test('codes actuels', () {
      expect(SosStatut.fromCode('ENVOYEE'), SosStatut.envoyee);
      expect(SosStatut.fromCode('ACCEPTEE'), SosStatut.acceptee);
      expect(SosStatut.fromCode('EN_COURS'), SosStatut.enCours);
      expect(SosStatut.fromCode('TERMINEE'), SosStatut.terminee);
      expect(SosStatut.fromCode('PAYEE'), SosStatut.payee);
      expect(SosStatut.fromCode('NOTEE'), SosStatut.notee);
      expect(SosStatut.fromCode('ANNULEE'), SosStatut.annulee);
    });

    test('codes hérités : ENVOYE et ATTACHEE', () {
      expect(SosStatut.fromCode('ENVOYE'), SosStatut.envoyee);
      expect(SosStatut.fromCode('ATTACHEE'), SosStatut.acceptee);
    });

    test('null ou inconnu → demande envoyée', () {
      expect(SosStatut.fromCode(null), SosStatut.envoyee);
      expect(SosStatut.fromCode('NIMPORTEQUOI'), SosStatut.envoyee);
    });
  });

  group('SosCycle.progression', () {
    test('frise du cycle', () {
      expect(SosCycle.progression(SosStatut.envoyee), 0);
      expect(SosCycle.progression(SosStatut.acceptee), 1);
      expect(SosCycle.progression(SosStatut.enCours), 2);
      expect(SosCycle.progression(SosStatut.terminee), 3);
      expect(SosCycle.progression(SosStatut.payee), 4);
      expect(SosCycle.progression(SosStatut.notee), 5);
    });

    test('annulée : hors cycle', () {
      expect(SosCycle.progression(SosStatut.annulee), -1);
      expect(SosCycle.estCloture(SosStatut.annulee), isTrue);
      expect(SosCycle.estCloture(SosStatut.notee), isTrue);
      expect(SosCycle.estCloture(SosStatut.payee), isFalse);
    });
  });

  group('SosCycle.actions — côté client', () {
    test('terminee → payer uniquement', () {
      expect(
        SosCycle.actions(statut: SosStatut.terminee, estPrestataire: false),
        [SosAction.payer],
      );
    });

    test('payee → noter uniquement', () {
      expect(
        SosCycle.actions(statut: SosStatut.payee, estPrestataire: false),
        [SosAction.noter],
      );
    });

    test('le client ne démarre ni ne termine le dépannage', () {
      for (final statut in SosStatut.values) {
        final actions = SosCycle.actions(
          statut: statut,
          estPrestataire: false,
        );
        expect(
          actions.any(
            (a) => a == SosAction.accepter ||
                a == SosAction.refuser ||
                a == SosAction.demarrer ||
                a == SosAction.terminer,
          ),
          isFalse,
          reason: '$statut',
        );
      }
    });

    test('cycle clos : aucune action', () {
      expect(
        SosCycle.actions(statut: SosStatut.notee, estPrestataire: false),
        isEmpty,
      );
      expect(
        SosCycle.actions(statut: SosStatut.annulee, estPrestataire: true),
        isEmpty,
      );
    });
  });

  group('SosCycle.actions — côté prestataire', () {
    test('envoyee → accepter ou refuser', () {
      expect(
        SosCycle.actions(statut: SosStatut.envoyee, estPrestataire: true),
        [SosAction.accepter, SosAction.refuser],
      );
    });

    test('acceptee → demarrer', () {
      expect(
        SosCycle.actions(statut: SosStatut.acceptee, estPrestataire: true),
        [SosAction.demarrer],
      );
    });

    test('enCours → terminer', () {
      expect(
        SosCycle.actions(statut: SosStatut.enCours, estPrestataire: true),
        [SosAction.terminer],
      );
    });

    test('le prestataire ne paie ni ne note', () {
      for (final statut in SosStatut.values) {
        final actions = SosCycle.actions(
          statut: statut,
          estPrestataire: true,
        );
        expect(
          actions.any(
            (a) => a == SosAction.payer || a == SosAction.noter,
          ),
          isFalse,
          reason: '$statut',
        );
      }
    });

    test('le prestataire ne peut pas re-accepter une demande déjà acceptée',
        () {
      expect(
        SosCycle.actions(statut: SosStatut.acceptee, estPrestataire: false),
        isEmpty,
      );
    });
  });

  group('SosMethodePaiement', () {
    test('codes acceptés par la RPC sos_payer_intervention', () {
      expect(
        SosMethodePaiement.values.map((m) => m.code).toSet(),
        {'cash', 'mtn', 'moov', 'celtiis'},
      );
    });
  });
}
