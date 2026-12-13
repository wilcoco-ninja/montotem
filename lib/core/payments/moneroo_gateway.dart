import 'dart:async';
import 'dart:math';

import 'package:url_launcher/url_launcher.dart';

import 'package:montotem/core/payments/moneroo_paiements_api.dart';
import 'package:montotem/core/payments/payment_gateway.dart';

/// Crée un paiement Moneroo et renvoie la référence + l'URL de checkout.
typedef InitiateurMoneroo = Future<IntentionMoneroo> Function(
  int montantFcfa,
  String idempotencyKey,
);

/// Ouvre l'URL de checkout (navigateur externe / onglet personnalisé).
typedef OuvreurUrl = Future<bool> Function(Uri url);

/// Lit le statut serveur d'un paiement par sa référence MONTOTEM.
typedef LecteurStatutMoneroo = Future<StatutPaiementMoneroo> Function(
  String reference,
);

/// Passerelle Moneroo : le serveur crée le paiement (prix relu côté base,
/// kill switch serveur), l'app ouvre l'URL de checkout puis sonde le statut
/// jusqu'à la confirmation par le webhook vérifié. L'app ne décide jamais
/// seule du succès : c'est la table `moneroo_payments`, alimentée par la
/// revérification API, qui fait foi.
///
/// Le téléphone et le nom de la [PaymentRequest] sont ignorés : le serveur
/// relit le profil du compte connecté (source de vérité).
class MonerooGateway implements PaymentGateway {
  const MonerooGateway({
    required this.initier,
    required this.ouvrir,
    required this.lireStatut,
    this.delaiEntreSondages = const Duration(seconds: 5),
    this.tentativesMax = 36,
  });

  /// Câblage réel : Edge Function d'initiation + navigateur + statut serveur.
  factory MonerooGateway.creerDefaut() {
    const MonerooPaiementsApi api = MonerooPaiementsApi();
    return MonerooGateway(
      initier: (int montantFcfa, String idempotencyKey) => api.initierRecharge(
        montantFcfa: montantFcfa,
        idempotencyKey: idempotencyKey,
      ),
      ouvrir: (Uri url) => launchUrl(url, mode: LaunchMode.externalApplication),
      lireStatut: api.statutRecharge,
    );
  }

  final InitiateurMoneroo initier;
  final OuvreurUrl ouvrir;
  final LecteurStatutMoneroo lireStatut;

  /// Tempo du sondage : 5 s × 36 tentatives ≈ 3 minutes.
  final Duration delaiEntreSondages;
  final int tentativesMax;

  @override
  PaymentProvider get provider => PaymentProvider.moneroo;

  @override
  Future<PaymentResult> collect(PaymentRequest request) async {
    final IntentionMoneroo intention;
    try {
      intention = await initier(
        request.amount,
        request.idempotencyKey ?? _nouvelleCleIdempotence(),
      );
    } on MonerooException catch (e) {
      return PaymentFailure(e.message);
    }

    final bool ouverte = await ouvrir(intention.checkoutUrl);
    if (!ouverte) {
      return const PaymentFailure("Impossible d'ouvrir la page de paiement.");
    }

    for (var i = 0; i < tentativesMax; i++) {
      await Future<void>.delayed(delaiEntreSondages);
      final StatutPaiementMoneroo statut;
      try {
        statut = await lireStatut(intention.reference);
      } catch (_) {
        continue;
      }
      switch (statut) {
        case StatutPaiementMoneroo.reussi:
          return PaymentSuccess(
            transactionId: intention.reference,
            amount: request.amount,
            reference: request.reference,
          );
        case StatutPaiementMoneroo.echoue:
          return const PaymentFailure(
            'Paiement refusé ou annulé sur la page de paiement.',
          );
        case StatutPaiementMoneroo.enAttente:
          break;
      }
    }
    return const PaymentFailure(
      'Délai dépassé. Si le paiement aboutit, votre wallet sera crédité '
      'automatiquement.',
    );
  }

  static String _nouvelleCleIdempotence() {
    final random = Random.secure();
    final suffix = List<int>.generate(
      16,
      (_) => random.nextInt(256),
    ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    return 'moneroo-$suffix';
  }
}
