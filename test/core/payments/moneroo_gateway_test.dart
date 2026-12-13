import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/core/payments/moneroo_gateway.dart';
import 'package:montotem/core/payments/moneroo_paiements_api.dart';
import 'package:montotem/core/payments/payment_gateway.dart';

const PaymentRequest _demande = PaymentRequest(
  amount: 2000,
  phone: '',
  name: '',
);

final IntentionMoneroo _intention = (
  reference: 'MTM-TESTTESTTESTTESTTEST',
  checkoutUrl: Uri.parse('https://pay.example/checkout'),
);

MonerooGateway _passerelle({
  Future<IntentionMoneroo> Function(int montantFcfa, String idempotencyKey)?
  initier,
  Future<bool> Function(Uri url)? ouvrir,
  Future<StatutPaiementMoneroo> Function(String reference)? lireStatut,
  int tentativesMax = 3,
}) => MonerooGateway(
  initier:
      initier ?? ((int montantFcfa, String idempotencyKey) async => _intention),
  ouvrir: ouvrir ?? ((Uri url) async => true),
  lireStatut:
      lireStatut ?? ((String reference) async => StatutPaiementMoneroo.reussi),
  delaiEntreSondages: Duration.zero,
  tentativesMax: tentativesMax,
);

void main() {
  group('MonerooGateway — collecte avec sondage serveur', () {
    test('statut reussi → PaymentSuccess avec la référence MONTOTEM', () async {
      final List<int> montantsRecus = <int>[];
      final List<String> clesRecues = <String>[];
      final result = await _passerelle(
        initier: (int montantFcfa, String idempotencyKey) async {
          montantsRecus.add(montantFcfa);
          clesRecues.add(idempotencyKey);
          return _intention;
        },
      ).collect(_demande);

      expect(result, isA<PaymentSuccess>());
      final PaymentSuccess succes = result as PaymentSuccess;
      expect(succes.transactionId, _intention.reference);
      expect(succes.amount, 2000);
      expect(montantsRecus, <int>[2000]);
      expect(clesRecues.single, startsWith('moneroo-'));
      expect(clesRecues.single.length, 40);
    });

    test('réutilise la clé explicitement fournie pour la tentative', () async {
      String? cleRecue;
      final result =
          await _passerelle(
            initier: (int montantFcfa, String idempotencyKey) async {
              cleRecue = idempotencyKey;
              return _intention;
            },
          ).collect(
            const PaymentRequest(
              amount: 2000,
              phone: '',
              name: '',
              idempotencyKey: 'moneroo-client-attempt-01',
            ),
          );

      expect(result, isA<PaymentSuccess>());
      expect(cleRecue, 'moneroo-client-attempt-01');
    });

    test(
      'deux notifications success pour la même référence restent uniques',
      () async {
        final cles = <String>[];
        var lectures = 0;
        final passerelle = _passerelle(
          initier: (int montantFcfa, String idempotencyKey) async {
            cles.add(idempotencyKey);
            return _intention;
          },
          lireStatut: (String reference) async {
            lectures++;
            expect(reference, _intention.reference);
            return StatutPaiementMoneroo.reussi;
          },
        );

        const requete = PaymentRequest(
          amount: 2000,
          phone: '',
          name: '',
          idempotencyKey: 'moneroo-duplicate-webhook-001',
        );
        final premier = await passerelle.collect(requete);
        final duplicate = await passerelle.collect(requete);

        expect(premier, isA<PaymentSuccess>());
        expect(duplicate, isA<PaymentSuccess>());
        expect(cles, [
          'moneroo-duplicate-webhook-001',
          'moneroo-duplicate-webhook-001',
        ]);
        expect(lectures, 2);
      },
    );

    test('statut echoue → PaymentFailure avec message clair', () async {
      final result = await _passerelle(
        lireStatut: (String reference) async => StatutPaiementMoneroo.echoue,
      ).collect(_demande);

      expect(result, isA<PaymentFailure>());
      expect(
        (result as PaymentFailure).message,
        'Paiement refusé ou annulé sur la page de paiement.',
      );
    });

    test('délai dépassé → PaymentFailure (crédit différé possible)', () async {
      final result = await _passerelle(
        lireStatut: (String reference) async => StatutPaiementMoneroo.enAttente,
        tentativesMax: 1,
      ).collect(_demande);

      expect(result, isA<PaymentFailure>());
      expect(
        (result as PaymentFailure).message,
        'Délai dépassé. Si le paiement aboutit, votre wallet sera crédité '
        'automatiquement.',
      );
    });

    test('ouverture du checkout impossible → PaymentFailure', () async {
      final result = await _passerelle(ouvrir: (Uri url) async => false)
          .collect(_demande);

      expect(result, isA<PaymentFailure>());
      expect(
        (result as PaymentFailure).message,
        "Impossible d'ouvrir la page de paiement.",
      );
    });

    test(
      'MonerooException à l’initiation → PaymentFailure même message',
      () async {
        final result = await _passerelle(
          initier: (int montantFcfa, String idempotencyKey) async =>
              throw const MonerooException(
                'Le paiement en ligne est momentanément désactivé.',
              ),
        ).collect(_demande);

        expect(result, isA<PaymentFailure>());
        expect(
          (result as PaymentFailure).message,
          'Le paiement en ligne est momentanément désactivé.',
        );
      },
    );

    test('erreur réseau passagère → le sondage suivant décide', () async {
      var appels = 0;
      final result = await _passerelle(
        lireStatut: (String reference) async {
          appels += 1;
          if (appels == 1) {
            throw const MonerooException('Réseau indisponible');
          }
          return StatutPaiementMoneroo.reussi;
        },
      ).collect(_demande);

      expect(appels, 2);
      expect(result, isA<PaymentSuccess>());
    });

    test('l’ouverture du checkout reçoit l’URL de l’intention', () async {
      Uri? urlRecue;
      await _passerelle(
        ouvrir: (Uri url) async {
          urlRecue = url;
          return true;
        },
      ).collect(_demande);

      expect(urlRecue, _intention.checkoutUrl);
    });

    test('le provider déclaré est moneroo', () {
      expect(_passerelle().provider, PaymentProvider.moneroo);
    });
  });
}
