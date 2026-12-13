/// Contrat des passerelles de paiement de MonTotem.
///
/// Un [PaymentGateway] encapsule un fournisseur (KKiaPay aujourd'hui,
/// Flutterwave demain) derrière une interface unique. Le résultat d'une
/// collecte est une [PaymentResult] scellée : l'app ne déduit JAMAIS le
/// succès d'un paiement de son seul état local — la confirmation métier
/// (mission payée, intervention payée) reste exclusivement côté serveur.
library;

/// Fournisseurs de paiement supportés par l'application.
enum PaymentProvider { kkiapay, moneroo, flutterwave }

/// Demande de paiement indépendante du fournisseur.
///
/// [amount] est exprimé en FCFA (entier, pas de centimes au Bénin).
class PaymentRequest {
  const PaymentRequest({
    required this.amount,
    required this.phone,
    required this.name,
    this.email,
    this.reference,
    this.idempotencyKey,
    this.reason = 'Paiement MONTOTEM',
    this.countryCode = 'BJ',
  });

  /// Montant en FCFA.
  final int amount;

  /// Téléphone du payeur (format béninois, normalisé par le gateway).
  final String phone;

  /// Nom complet du payeur.
  final String name;

  /// Email du payeur, facultatif.
  final String? email;

  /// Référence serveur de rapprochement, transmise au fournisseur telle quelle.
  final String? reference;

  /// Clé unique de cette tentative, réutilisée uniquement pour ses retries.
  final String? idempotencyKey;

  /// Motif affiché à l'utilisateur.
  final String reason;

  /// Code pays ISO qui gouverne le choix du fournisseur.
  final String countryCode;
}

/// Résultat d'une collecte de paiement, scellée : trois issues possibles.
sealed class PaymentResult {
  const PaymentResult();
}

/// Le fournisseur a signalé un paiement réussi.
///
/// Attention : ce succès est une information du fournisseur, pas la
/// confirmation métier — seule la RPC serveur (`confirm_mission_payment`,
/// `sos_payer_intervention`…) rend le paiement effectif.
class PaymentSuccess extends PaymentResult {
  const PaymentSuccess({
    required this.transactionId,
    required this.amount,
    this.reference,
  });

  /// Identifiant de transaction renvoyé par le fournisseur.
  final String transactionId;

  /// Montant effectivement payé, en FCFA.
  final int amount;

  /// Référence de rapprochement transmise à la demande, si elle existe.
  final String? reference;
}

/// Le fournisseur a signalé un échec (refus, erreur réseau, champ invalide).
class PaymentFailure extends PaymentResult {
  const PaymentFailure(this.message);

  /// Message compréhensible par l'utilisateur, en français.
  final String message;
}

/// L'utilisateur a annulé le paiement (ou fermé l'écran du fournisseur).
class PaymentCancelled extends PaymentResult {
  const PaymentCancelled();
}

/// Contrat commun à toutes les passerelles de paiement.
abstract interface class PaymentGateway {
  /// Fournisseur implémenté par cette passerelle.
  PaymentProvider get provider;

  /// Ouvre le parcours de collecte du fournisseur et retourne son résultat.
  Future<PaymentResult> collect(PaymentRequest request);
}

/// Aiguillage pays → fournisseur → passerelle.
///
/// La sélection suit [providerByCountry] (code ISO, insensible à la casse).
/// Tout pays absent est refusé : aucune passerelle ne doit être déduite par
/// défaut pour un pays non activé.
class PaymentGatewayRegistry {
  PaymentGatewayRegistry({
    required Map<PaymentProvider, PaymentGateway> gateways,
    required Map<String, PaymentProvider> providerByCountry,
  }) : _gateways = Map.unmodifiable(gateways),
       _providerByCountry = Map.unmodifiable(
         providerByCountry.map(
           (code, provider) => MapEntry(code.toUpperCase(), provider),
         ),
       );

  /// Passerelles enregistrées, par fournisseur.
  final Map<PaymentProvider, PaymentGateway> _gateways;

  /// Code pays ISO → fournisseur à utiliser.
  final Map<String, PaymentProvider> _providerByCountry;

  /// Passerelle responsable du paiement dans [countryCode].
  ///
  /// Lève [StateError] si le pays est absent ou si sa passerelle n'est pas
  /// enregistrée : aucune passerelle par défaut n'est utilisée.
  PaymentGateway forCountry(String countryCode) {
    final code = countryCode.trim().toUpperCase();
    final provider = _providerByCountry[code];
    if (provider == null) {
      throw StateError('Paiement non configuré pour le pays « $code ».');
    }
    final gateway = _gateways[provider];
    if (gateway == null) {
      throw StateError(
        'Aucune passerelle de paiement pour le fournisseur '
        '$provider (pays « $countryCode ») : configuration incomplète.',
      );
    }
    return gateway;
  }
}
