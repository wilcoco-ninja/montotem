import 'package:supabase_flutter/supabase_flutter.dart';

enum RequestContactType {
  mission('mission'),
  course('course'),
  sos('sos');

  const RequestContactType(this.code);

  final String code;
}

class RequestContactException implements Exception {
  const RequestContactException(this.message);

  final String message;

  @override
  String toString() => message;
}

class RequestContactService {
  RequestContactService({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<String?> obtenirTelephone({
    required RequestContactType type,
    required String requestId,
  }) async {
    try {
      final result = await _client.rpc(
        'request_contact_phone',
        params: {'p_type': type.code, 'p_id': requestId},
      );
      if (result is! Map) {
        throw const RequestContactException(
          'Réponse de contact invalide. Réessayez.',
        );
      }
      final phone = Map<String, dynamic>.from(result)['contact_phone'];
      if (phone != null && phone is! String) {
        throw const RequestContactException(
          'Réponse de contact invalide. Réessayez.',
        );
      }
      return phone as String?;
    } on PostgrestException catch (error) {
      if (error.code == '42501') {
        throw const RequestContactException(
          'Le contact n’est pas disponible pour cette demande.',
        );
      }
      throw const RequestContactException(
        'Impossible d’obtenir le numéro. Vérifiez votre connexion et réessayez.',
      );
    }
  }
}
