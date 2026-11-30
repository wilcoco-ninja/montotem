import 'package:montotem/core/config/api_config.dart';
import 'package:montotem/core/payments/payment_gateway.dart';
import 'package:montotem/core/router/app_router.dart';
import 'package:montotem/features/payment/data/payment_service.dart'
    hide PaymentResult;

/// Passerelle KKiaPay : enveloppe le flux existant de [PaymentService]
/// (même SDK `kkiapay_flutter_sdk`, même validation, mêmes clés lues dans
/// `assets/.env` — jamais en dur) et convertit son résultat en
/// [PaymentResult] scellée.
///
/// La confirmation métier reste exclusivement côté serveur
/// (`confirm_mission_payment`, `sos_payer_intervention`) : un
/// [PaymentSuccess] ici ne marque JAMAIS une mission comme payée.
class KkiapayGateway implements PaymentGateway {
  KkiapayGateway({PaymentService? service})
    : _service = service ?? PaymentService();

  final PaymentService _service;

  /// Messages d'annulation émis par le flux existant : l'utilisateur a fermé
  /// le widget KKiaPay ou abandonné avant le callback de succès.
  static const List<String> _messagesAnnulation = <String>[
    'Paiement annulé par l\'utilisateur',
    'Paiement interrompu ou annulé.',
  ];

  @override
  PaymentProvider get provider => PaymentProvider.kkiapay;

  @override
  Future<PaymentResult> collect(PaymentRequest request) async {
    final context = AppRouter.navigatorKey.currentContext;
    if (context == null || !context.mounted) {
      return const PaymentFailure(
        'Écran de paiement indisponible. Réessayez depuis l’application.',
      );
    }

    final resultat = await _service.payer(
      context: context,
      amount: request.amount,
      phone: request.phone,
      name: request.name,
      apiKey: ApiConfig.kkiapayPublicKey,
      email: request.email,
      reference: request.reference,
      reason: request.reason,
    );

    if (resultat.success) {
      return PaymentSuccess(
        transactionId: resultat.transactionId ?? '',
        amount: resultat.amount ?? request.amount,
        reference: resultat.reference ?? request.reference,
      );
    }
    final message = resultat.errorMessage ?? '';
    if (_messagesAnnulation.any(message.contains)) {
      return const PaymentCancelled();
    }
    return PaymentFailure(
      message.isEmpty ? 'Paiement échoué. Réessayez.' : message,
    );
  }
}
