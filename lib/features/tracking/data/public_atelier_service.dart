import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/features/tracking/domain/atelier_models.dart';

class PublicAtelierService {
  SupabaseClient get _sb => Supabase.instance.client;

  Future<AtelierEtagerePublique> charger(String providerId) async {
    final res = await Future.wait([
      _sb
          .from('atelier_pieces')
          .select('id, categorie_id, nom, types_vehicule, proprietaire_id')
          .order('nom'),
      _sb
          .from('atelier_stock')
          .select('piece_id, quantite, prix_fcfa, manquante')
          .eq('provider_id', providerId),
      _sb
          .from('station_carburants')
          .select('type_carburant, litres_max, prix_litre_fcfa')
          .eq('provider_id', providerId)
          .order('type_carburant'),
      _sb
          .from('app_config')
          .select('key, value_int')
          .eq('key', 'atelier_etagere_active'),
    ]);

    final pieces = (res[0] as List)
        .whereType<Map<String, dynamic>>()
        .map((row) => AtelierPiece.fromJson(Map<String, dynamic>.from(row)))
        .toList(growable: false);
    final stock = (res[1] as List)
        .whereType<Map<String, dynamic>>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
    final carburants = (res[2] as List)
        .whereType<Map<String, dynamic>>()
        .map((row) => StationCarburant.fromJson(Map<String, dynamic>.from(row)))
        .toList(growable: false);
    final active = (res[3] as List).whereType<Map<String, dynamic>>().any(
      (row) => (row['value_int'] as num?)?.toInt() == 1,
    );

    return AtelierEtagerePublique.fusionner(
      pieces: pieces,
      stockParPiece: stock,
      carburants: carburants,
      active: active,
    );
  }
}
