import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_theme.dart';
import 'package:montotem/core/utils/travel_fee.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/atelier/data/atelier_service.dart';
import 'package:montotem/features/atelier/domain/atelier_models.dart';

/// Panneau « Pièces de l'intervention » : côté PRESTATAIRE, il déclare les
/// pièces utilisées depuis son étagère (le serveur déduit le stock
/// automatiquement) et peut corriger avant la fin du travail ; côté CLIENT,
/// il voit uniquement les pièces remplacées et leur prix (lecture seule).
///
/// Le panneau s'efface silencieusement si la fonctionnalité est désactivée
/// (kill switch côté serveur) ou, côté client, s'il n'y a rien à afficher.
class AtelierMissionPiecesPanel extends StatefulWidget {
  const AtelierMissionPiecesPanel({
    super.key,
    required this.missionId,
    required this.modifiable,
  });

  final String missionId;

  /// true = écran prestataire (déclarer / rendre) ; false = écran client
  /// (lecture seule).
  final bool modifiable;

  @override
  State<AtelierMissionPiecesPanel> createState() =>
      _AtelierMissionPiecesPanelState();
}

class _AtelierMissionPiecesPanelState extends State<AtelierMissionPiecesPanel> {
  final AtelierService _service = AtelierService();

  List<AtelierMissionPiece> _consommees = [];
  List<AtelierPieceStock> _etagere = [];
  bool _active = false;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    try {
      final consommees = await _service.piecesMission(widget.missionId);
      List<AtelierPieceStock> etagere = const [];
      bool active = false;
      if (widget.modifiable) {
        final e = await _service.charger();
        etagere = e.pieces;
        active = e.active;
      }
      if (!mounted) return;
      setState(() {
        _consommees = consommees;
        _etagere = etagere;
        _active = active;
        _loading = false;
      });
    } on AtelierException {
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _utiliser(AtelierPieceStock item) async {
    final controller = TextEditingController(text: '1');
    final q = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Utiliser : ${item.piece.nom}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Stock actuel : ${item.quantite} · '
              "${TravelFee.fcfa(item.prixFcfa)} l'unité",
              style: const TextStyle(fontSize: 15),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Quantité utilisée'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(ctx, int.tryParse(controller.text.trim())),
            child: const Text('Utiliser'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (q == null || q <= 0 || !mounted) return;
    setState(() => _busy = true);
    try {
      await _service.utiliserPieceMission(
        missionId: widget.missionId,
        pieceId: item.piece.id,
        quantite: q,
      );
      _msg("Pièce consignée : l'étagère a diminué.");
    } on AtelierException catch (e) {
      _msg(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
      await _charger();
    }
  }

  Future<void> _rendre(AtelierMissionPiece p) async {
    setState(() => _busy = true);
    try {
      await _service.rendrePieceMission(
        missionId: widget.missionId,
        pieceId: p.pieceId,
        quantite: 1,
      );
      _msg("Pièce rendue à l'étagère.");
    } on AtelierException catch (e) {
      _msg(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
      await _charger();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final secondaire = scheme.onSurface.withValues(alpha: 0.65);
    const ambre = AppTheme.warningColor;

    final dispo = _etagere.where((p) => !p.enRupture).toList(growable: false);
    final rien = _consommees.isEmpty && (!widget.modifiable || dispo.isEmpty);
    if (!_active || rien) return const SizedBox.shrink();

    final total = _consommees.fold<int>(0, (t, p) => t + p.totalFcfa);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle("Pièces de l'intervention"),
        if (_consommees.isEmpty)
          Text(
            'Aucune pièce consignée pour le moment.',
            style: TextStyle(fontSize: 14, color: secondaire),
          )
        else ...[
          SoftCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: [
                for (var i = 0; i < _consommees.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _ligneConsommee(_consommees[i]),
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
        if (widget.modifiable && dispo.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            'Déclarer une pièce utilisée — le stock de votre étagère '
            'diminue automatiquement.',
            style: TextStyle(fontSize: 12.5, color: secondaire),
          ),
          const SizedBox(height: 6),
          SoftCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: [
                for (var i = 0; i < dispo.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _ligneDisponible(dispo[i], ambre),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 4),
      ],
    );
  }

  Widget _ligneConsommee(AtelierMissionPiece p) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          const Icon(Icons.build_circle_outlined, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '${p.nom ?? 'Pièce'} × ${p.quantite}',
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            TravelFee.fcfa(p.totalFcfa),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          if (widget.modifiable && !_busy) ...[
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Rendre une unité à mon étagère',
              icon: const Icon(Icons.undo_rounded, size: 20),
              color: scheme.onSurface.withValues(alpha: 0.7),
              onPressed: () => _rendre(p),
            ),
          ],
        ],
      ),
    );
  }

  Widget _ligneDisponible(AtelierPieceStock item, Color ambre) {
    final secondaire = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.6);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.piece.nom,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'En stock : ${item.quantite} · '
                  "${TravelFee.fcfa(item.prixFcfa)} l'unité",
                  style: TextStyle(fontSize: 12, color: secondaire),
                ),
              ],
            ),
          ),
          if (_busy)
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            IconButton(
              tooltip: 'Déclarer une pièce utilisée',
              icon: const Icon(Icons.add_circle_outline_rounded),
              color: ambre,
              onPressed: () => _utiliser(item),
            ),
        ],
      ),
    );
  }
}
