import 'package:supabase_flutter/supabase_flutter.dart';

/// Statut d'un paiement Moneroo tel que lu côté serveur (table
/// `moneroo_payments`, mise à jour uniquement par le webhook vérifié).
enum StatutPaiementMoneroo { enAttente, reussi, echoue }

/// Erreur d'initialisation d'un paiement Moneroo, avec un message
/// compréhensible par l'utilisateur, en français.
class MonerooException implements Exception {
  const MonerooException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Résultat d'une initiation : référence MONTOTEM (MTM-…) et URL de checkout
/// à ouvrir dans le navigateur du payeur.
typedef IntentionMoneroo = ({String reference, Uri checkoutUrl});

/// Accès serveur aux paiements Moneroo.
///
/// Le prix n'est JAMAIS pris du client : la RPC `initier_recharge_moneroo`
/// relit le kill switch (`app_config.moneroo_recharge_active`) et les bornes
/// de montant côté base. Le wallet n'est crédité que par le webhook vérifié
/// (signature HMAC-SHA256 + revérification de la transaction auprès de l'API
/// Moneroo), jamais par l'application.
class MonerooPaiementsApi {
  const MonerooPaiementsApi();

  SupabaseClient get _sb => Supabase.instance.client;

  /// Crée le paiement côté serveur et renvoie l'intention (référence + URL).
  Future<IntentionMoneroo> initierRecharge({
    required int montantFcfa,
    required String idempotencyKey,
  }) async {
    Object? data;
    try {
      final res = await _sb.functions.invoke(
        'moneroo-initiate-recharge',
        body: {'amount': montantFcfa, 'idempotency_key': idempotencyKey},
      );
      data = res.data;
    } on FunctionException catch (e) {
      throw MonerooException(_messageStatut(e.status));
    } catch (_) {
      throw const MonerooException(
        'Impossible de créer le paiement. Vérifiez votre connexion.',
      );
    }

    final Map<String, dynamic>? map = data is Map
        ? Map<String, dynamic>.from(data)
        : null;
    final String? reference = map?['reference'] as String?;
    final Uri? url = Uri.tryParse(map?['checkout_url'] as String? ?? '');
    if (reference == null ||
        reference.isEmpty ||
        url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty) {
      throw const MonerooException('Réponse de paiement invalide. Réessayez.');
    }
    return (reference: reference, checkoutUrl: url);
  }

  /// Interroge le statut serveur d'un paiement (RLS : seules ses propres
  /// recharges sont visibles). Les erreurs réseau se traduisent par
  /// [StatutPaiementMoneroo.enAttente] : le sondage suivant décidera.
  Future<StatutPaiementMoneroo> statutRecharge(String reference) async {
    final Map<String, dynamic>? row = await _sb
        .from('moneroo_payments')
        .select('status')
        .eq('reference', reference)
        .maybeSingle();
    return switch (row?['status'] as String?) {
      'succeeded' => StatutPaiementMoneroo.reussi,
      'failed' || 'cancelled' => StatutPaiementMoneroo.echoue,
      _ => StatutPaiementMoneroo.enAttente,
    };
  }

  String _messageStatut(int? status) {
    if (status == 401) return 'Session expirée. Reconnectez-vous.';
    if (status == 403) {
      return 'Le paiement en ligne est momentanément désactivé.';
    }
    if (status == 409) {
      return 'Une recharge est déjà en cours de vérification. '
          'Vérifiez votre wallet avant de réessayer.';
    }
    if (status == 400) {
      return 'Le montant doit être compris entre 500 et 1 000 000 FCFA.';
    }
    if (status == 502) {
      return 'Service de paiement momentanément indisponible. Réessayez.';
    }
    return 'Impossible de créer le paiement. Vérifiez votre connexion.';
  }
}
