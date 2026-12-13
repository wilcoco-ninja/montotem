import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/features/requests/domain/mission_invoice.dart';

class MissionInvoiceService {
  SupabaseClient get _sb => Supabase.instance.client;

  Future<List<LigneFactureMission>> lignesFactureMission(
    String missionId,
  ) async {
    final rows = await _sb.rpc(
      'mission_pieces_facture',
      params: {'p_mission_id': missionId},
    );
    return (rows as List)
        .whereType<Map<String, dynamic>>()
        .map(
          (row) => LigneFactureMission.fromJson(Map<String, dynamic>.from(row)),
        )
        .toList(growable: false);
  }
}
