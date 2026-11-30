import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/core/payments/moneroo_gateway.dart';
import 'package:montotem/core/payments/moneroo_paiements_api.dart';
import 'package:montotem/core/payments/payment_gateway.dart';

class _GatewayFactice implements PaymentGateway {
  const _GatewayFactice(this._provider);

  final PaymentProvider _provider;

  @override
  PaymentProvider get provider => _provider;

  @override
  Future<PaymentResult> collect(PaymentRequest request) async {
    return const PaymentSuccess(transactionId: 'test', amount: 0);
  }
}

Future<IntentionMoneroo> _initierFactice(int montantFcfa) async => (
  reference: 'MTM-TESTTESTTESTTESTTEST',
  checkoutUrl: Uri.parse('https://pay.example/checkout'),
);

Future<bool> _ouvrirFactice(Uri url) async => true;

Future<StatutPaiementMoneroo> _statutFactice(String reference) async =>
    StatutPaiementMoneroo.enAttente;

const MonerooGateway _monerooFactice = MonerooGateway(
  initier: _initierFactice,
  ouvrir: _ouvrirFactice,
  lireStatut: _statutFactice,
);

PaymentGatewayRegistry _registre({
  required Map<PaymentProvider, PaymentGateway> gateways,
  required Map<String, PaymentProvider> providerByCountry,
  required PaymentProvider fallback,
}) => PaymentGatewayRegistry(
  gateways: gateways,
  providerByCountry: providerByCountry,
  fallback: fallback,
);

void main() {
  group('PaymentGatewayRegistry — aiguillage pays → passerelle', () {
    test('le pays BJ retourne le gateway Moneroo', () {
      final registry = _registre(
        gateways: {
          PaymentProvider.moneroo: _monerooFactice,
          PaymentProvider.kkiapay: const _GatewayFactice(
            PaymentProvider.kkiapay,
          ),
        },
        providerByCountry: {'BJ': PaymentProvider.moneroo},
        fallback: PaymentProvider.moneroo,
      );

      expect(registry.forCountry('BJ'), same(_monerooFactice));
      expect(registry.forCountry('bj').provider, PaymentProvider.moneroo);
    });

    test('un pays inconnu retourne le fallback', () {
      const flutterwave = _GatewayFactice(PaymentProvider.flutterwave);
      final registry = _registre(
        gateways: {
          PaymentProvider.moneroo: _monerooFactice,
          PaymentProvider.flutterwave: flutterwave,
        },
        providerByCountry: {'BJ': PaymentProvider.moneroo},
        fallback: PaymentProvider.flutterwave,
      );

      expect(registry.forCountry('FR'), same(flutterwave));
      expect(registry.forCountry('CI'), same(flutterwave));
    });

    test('un fallback absent de gateways lève StateError', () {
      final registry = _registre(
        gateways: {PaymentProvider.moneroo: _monerooFactice},
        providerByCountry: {'BJ': PaymentProvider.moneroo},
        fallback: PaymentProvider.flutterwave,
      );

      expect(() => registry.forCountry('FR'), throwsStateError);
    });
  });
}
