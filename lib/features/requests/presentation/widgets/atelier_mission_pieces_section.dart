import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/utils/travel_fee.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/requests/data/atelier_mission_read_service.dart';
import 'package:montotem/features/tracking/domain/atelier_models.dart';

class AtelierMissionPiecesSection extends StatefulWidget {
  const AtelierMissionPiecesSection({super.key, required this.missionId});

  final String missionId;

  @override
  State<AtelierMissionPiecesSection> createState() =>
      _AtelierMissionPiecesSectionState();
}

class _AtelierMissionPiecesSectionState
    extends State<AtelierMissionPiecesSection> {
  final AtelierMissionReadService _service = AtelierMissionReadService();
  late Future<AtelierMissionReadData> _data;

  @override
  void initState() {
    super.initState();
    _data = _service.charger(widget.missionId);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<AtelierMissionReadData>(
    future: _data,
    builder: (context, snapshot) {
      final data = snapshot.data;
      if (snapshot.connectionState != ConnectionState.done ||
          data == null ||
          !data.active ||
          data.pieces.isEmpty) {
        return const SizedBox.shrink();
      }

      final total = data.pieces.fold<int>(
        0,
        (sum, piece) => sum + piece.totalFcfa,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle("Pièces de l'intervention"),
          SoftCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: [
                for (var index = 0; index < data.pieces.length; index++) ...[
                  if (index > 0) const Divider(height: 1),
                  _line(data.pieces[index]),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              'Total pièces : ${TravelFee.fcfa(total)}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      );
    },
  );

  Widget _line(AtelierMissionPiece piece) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        const Icon(Icons.build_circle_outlined, size: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            '${piece.nom ?? 'Pièce'} × ${piece.quantite}',
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
          ),
        ),
        Text(
          TravelFee.fcfa(piece.totalFcfa),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );
}
