import 'package:flutter_test/flutter_test.dart';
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
    test('le pays BJ retourne le gateway KKiaPay', () {
      const kkiapay = _GatewayFactice(PaymentProvider.kkiapay);
      final registry = _registre(
        gateways: {PaymentProvider.kkiapay: kkiapay},
        providerByCountry: {'BJ': PaymentProvider.kkiapay},
        fallback: PaymentProvider.kkiapay,
      );

      expect(registry.forCountry('BJ'), same(kkiapay));
      expect(registry.forCountry('bj').provider, PaymentProvider.kkiapay);
    });

    test('un pays inconnu retourne le fallback', () {
      const kkiapay = _GatewayFactice(PaymentProvider.kkiapay);
      const flutterwave = _GatewayFactice(PaymentProvider.flutterwave);
      final registry = _registre(
        gateways: {
          PaymentProvider.kkiapay: kkiapay,
          PaymentProvider.flutterwave: flutterwave,
        },
        providerByCountry: {'BJ': PaymentProvider.kkiapay},
        fallback: PaymentProvider.flutterwave,
      );

      expect(registry.forCountry('FR'), same(flutterwave));
      expect(registry.forCountry('CI'), same(flutterwave));
    });

    test('un fallback absent de gateways lève StateError', () {
      final registry = _registre(
        gateways: {
          PaymentProvider.kkiapay: const _GatewayFactice(
            PaymentProvider.kkiapay,
          ),
        },
        providerByCountry: {'BJ': PaymentProvider.kkiapay},
        fallback: PaymentProvider.flutterwave,
      );

      expect(() => registry.forCountry('FR'), throwsStateError);
    });
  });
}
