import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'package:montotem/core/widgets/app_button.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/provider/data/pro_stock_service.dart';

/// Panneau « Utiliser une pièce de mon stock » pendant une intervention
/// (phase R6, point E — derrière le flag `pro.profil_etendu.enabled`).
///
/// - Liste UNIQUEMENT les pièces EN STOCK (les deux états, quantité > 0).
///   Écart signalé : le schéma ne relie pas encore une mission à un code de
///   panne, le filtre « compatibles avec la panne » ne peut donc pas être
///   appliqué — la décision humaine est en attente.
/// - Quantité plafonnée au stock (confirmation avant appel RPC) ; le serveur
///   reste l'autorité (verrou FOR UPDATE, jamais de stock négatif).
/// - Affiche les lignes de facture de la mission (état neuf/occasion +
///   quantité) avec annulation possible avant clôture de la facture.
/// - AUCUN prix (règle de tarification non décidée), AUCUN stock public :
///   ce panneau est réservé à l'écran de suivi du prestataire.
/// - Le panneau s'efface silencieusement si le flag est désactivé.
class StockMissionPanel extends StatefulWidget {
  const StockMissionPanel({super.key, required this.missionId, this.service});

  final String missionId;
  final ProStockService? service;

  @override
  State<StockMissionPanel> createState() => _StockMissionPanelState();
}

class _StockMissionPanelState extends State<StockMissionPanel> {
  ProStockService get _service => widget.service ?? ProStockService();

  ProStockEtat? _etat;
  List<LigneFactureMission> _facture = const [];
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
      final etat = await _service.chargerEtat();
      List<LigneFactureMission> facture = const [];
      if (etat.active) {
        facture = await _service.lignesFactureMission(widget.missionId);
      }
      if (!mounted) return;
      setState(() {
        _etat = etat;
        _active = etat.active;
        _facture = facture;
        _loading = false;
      });
    } on ProStockException {
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  /// Lignes d'étagère avec quantité > 0, groupées pièce × état.
  List<(PieceReferentiel, String, int)> get _enStock {
    final etat = _etat;
    if (etat == null) return const [];
    final out = <(PieceReferentiel, String, int)>[];
    for (final piece in etat.catalogue) {
      for (final ligne in etat.lignes) {
        if (ligne.pieceCode == piece.code && ligne.quantite > 0) {
          out.add((piece, ligne.etat, ligne.quantite));
        }
      }
    }
    out.sort((a, b) => a.$1.libelle.compareTo(b.$1.libelle));
    return out;
  }

  Future<void> _utiliser(
    PieceReferentiel piece,
    String etat,
    int enStock,
  ) async {
    if (_busy) return;
    final controller = TextEditingController(text: '1');
    final q = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Utiliser « ${piece.libelle} »'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'État : ${etat == 'occasion' ? 'Occasion' : 'Neuf'} · '
              'en stock : $enStock',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Quantité utilisée',
                hintText: '1',
              ),
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              final v = int.tryParse(controller.text.trim()) ?? 0;
              Navigator.of(context).pop(v);
            },
            child: const Text('Utiliser'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (q == null || q <= 0) return;
    // Plafond local : le serveur revalide de toute façon (jamais négatif).
    final plafonne = q > enStock;
    if (plafonne) {
      _msg('Stock insuffisant : vous n\'avez que $enStock en étagère.');
      return;
    }
    final confirme = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmer l\'utilisation'),
        content: Text(
          'Déduire $q × « ${piece.libelle} » '
          '(${etat == 'occasion' ? 'Occasion' : 'Neuf'}) de votre stock et '
          'l\'ajouter à la facture de cette mission ?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Non'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Oui, utiliser'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirme != true) return;
    setState(() => _busy = true);
    final res = await _service.utiliserPiece(
      widget.missionId,
      piece.code,
      etat,
      q,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    _msg(res.message);
    if (res.envoye) await _charger();
  }

  Future<void> _annuler(LigneFactureMission ligne) async {
    if (_busy) return;
    final confirme = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Annuler cette utilisation'),
        content: Text(
          'Remettre ${ligne.quantite} × « ${ligne.libelle} » dans votre '
          'stock et retirer la ligne de la facture ?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Non'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Oui, annuler'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirme != true) return;
    setState(() => _busy = true);
    final res = await _service.annulerUtilisation(
      widget.missionId,
      ligne.pieceCode,
      ligne.etat,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    _msg(res.message);
    if (res.envoye) await _charger();
  }

  static String _qteTxt(LigneFactureMission l) => '${l.quantite}';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    // Flag désactivé : le panneau s'efface (comportement actuel conservé).
    if (!_active || _etat == null) return const SizedBox.shrink();

    final enStock = _enStock;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle('Pièces de mon stock'),
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Votre stock reste privé : le client ne voit que les pièces '
                'réellement utilisées sur cette mission, avec leur état '
                '(neuf ou occasion).',
                style: TextStyle(fontSize: 13, color: scheme.onSurface),
              ),
              const SizedBox(height: 8),
              if (enStock.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Aucune pièce en stock pour le moment. '
                    'Ajoutez-en depuis « Mon stock de pièces ».',
                  ),
                )
              else
                ...enStock.map(
                  (item) => _ligneStock(item.$1, item.$2, item.$3),
                ),
              if (_facture.isNotEmpty) ...[
                const Divider(height: 24),
                Text(
                  'Pièces sur la facture de cette mission',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                ..._facture.map(_ligneFacture),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _ligneStock(PieceReferentiel piece, String etat, int enStock) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  piece.libelle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  '${etat == 'occasion' ? 'Occasion' : 'Neuf'} · '
                  'en stock : $enStock',
                  style: TextStyle(fontSize: 12, color: scheme.onSurface),
                ),
              ],
            ),
          ),
          AppButton(
            label: 'Utiliser',
            icon: Icons.build_circle_rounded,
            // Bouton compact dans une Row : expand=true (défaut) donne un
            // SizedBox(width: double.infinity) → contraintes infinies.
            expand: false,
            onPressed: _busy ? null : () => _utiliser(piece, etat, enStock),
          ),
        ],
      ),
    );
  }

  Widget _ligneFacture(LigneFactureMission ligne) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${ligne.quantite} × ${ligne.libelle} '
                  '(${ligne.libelleEtat})',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    decoration: ligne.annule
                        ? TextDecoration.lineThrough
                        : TextDecoration.none,
                  ),
                ),
                Text(
                  ligne.annule ? 'Annulée — remise en stock' : 'Sur la facture',
                  style: TextStyle(fontSize: 12, color: scheme.onSurface),
                ),
              ],
            ),
          ),
          if (!ligne.annule)
            IconButton(
              tooltip: 'Annuler cette utilisation (pièce remise en stock)',
              icon: const Icon(Icons.undo_rounded),
              onPressed: _busy ? null : () => _annuler(ligne),
            ),
        ],
      ),
    );
  }
}
