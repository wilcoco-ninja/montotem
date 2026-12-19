import 'dart:developer' as developer;

import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/features/tracking/domain/provider_catalog_model.dart';

class PublicProviderCatalogService {
  SupabaseClient get _sb => Supabase.instance.client;

  Future<ProviderPublicCatalog?> obtenirFiche(
    String providerId, {
    bool propagerErreur = false,
  }) async {
    try {
      final data = await _sb.rpc(
        'provider_public_catalog',
        params: {'p_provider': providerId},
      );
      if (data is! Map) return null;
      return ProviderPublicCatalog.fromJson(Map<String, dynamic>.from(data));
    } catch (error, stackTrace) {
      developer.log(
        'obtenirFiche',
        error: error,
        stackTrace: stackTrace,
        name: 'PublicProviderCatalogService',
      );
      if (propagerErreur) rethrow;
      return null;
    }
  }
}
