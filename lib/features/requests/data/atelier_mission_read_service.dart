import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/features/tracking/domain/atelier_models.dart';

class AtelierMissionReadData {
  const AtelierMissionReadData({required this.active, required this.pieces});

  final bool active;
  final List<AtelierMissionPiece> pieces;
}

class AtelierMissionReadService {
  SupabaseClient get _sb => Supabase.instance.client;

  Future<AtelierMissionReadData> charger(String missionId) async {
    final results = await Future.wait([
      _sb
          .from('app_config')
          .select('value_int')
          .eq('key', 'atelier_etagere_active')
          .limit(1),
      _sb
          .from('atelier_mission_pieces')
          .select('mission_id, piece_id, quantite, prix_unitaire_fcfa')
          .eq('mission_id', missionId)
          .order('created_at'),
    ]);

    final active =
        ((results[0] as List)
                    .whereType<Map<String, dynamic>>()
                    .firstOrNull?['value_int']
                as num?)
            ?.toInt() ==
        1;
    final lines = (results[1] as List)
        .whereType<Map<String, dynamic>>()
        .map(
          (row) => AtelierMissionPiece.fromJson(Map<String, dynamic>.from(row)),
        )
        .toList(growable: false);
    if (lines.isEmpty) {
      return AtelierMissionReadData(active: active, pieces: lines);
    }

    final names = await _sb
        .from('atelier_pieces')
        .select('id, nom')
        .inFilter('id', lines.map((line) => line.pieceId).toList());
    final namesById = <String, String>{
      for (final row in names.whereType<Map<String, dynamic>>())
        row['id'] as String: row['nom'] as String,
    };
    final namedLines = lines
        .map(
          (line) => AtelierMissionPiece(
            missionId: line.missionId,
            pieceId: line.pieceId,
            quantite: line.quantite,
            prixUnitaireFcfa: line.prixUnitaireFcfa,
            nom: namesById[line.pieceId],
          ),
        )
        .toList(growable: false);
    return AtelierMissionReadData(active: active, pieces: namedLines);
  }
}
