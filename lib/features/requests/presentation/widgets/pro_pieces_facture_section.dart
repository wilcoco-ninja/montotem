import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/features/provider/data/pro_stock_service.dart';

/// Section « Pièces fournies par le prestataire » de la FACTURE, côté CLIENT
/// (phase R6, point F — affichage uniquement, derrière le flag
/// `pro.profil_etendu.enabled`) : lignes de pièces avec état neuf/occasion
/// et quantité, via la RPC `mission_pieces_facture` (le client de la mission
/// y a droit, lecture dérivée).
///
/// AUCUN stock visible (le stock du pro est PRIVÉ), AUCUN prix tant que la
/// règle de tarification n'est pas décidée. La section s'efface silencieusement
/// si le flag est désactivé ou en cas d'erreur.
class ProPiecesFactureSection extends StatefulWidget {
  const ProPiecesFactureSection({super.key, required this.missionId});

  final String missionId;

  @override
  State<ProPiecesFactureSection> createState() =>
      _ProPiecesFactureSectionState();
}

class _ProPiecesFactureSectionState extends State<ProPiecesFactureSection> {
  late final ProStockService _service;
  List<LigneFactureMission> _lignes = const [];
  bool _active = false;
  bool _charge = false;

  @override
  void initState() {
    super.initState();
    _service = ProStockService(
      uidProvider: () => Supabase.instance.client.auth.currentUser?.id,
    );
    _charger();
  }

  Future<void> _charger() async {
    try {
      // Flag d'affichage : lecture lecture-seule (le serveur reste l'autorité,
      // la RPC mission_pieces_facture revalide de son côté).
      final flag = await Supabase.instance.client
          .from('app_config')
          .select('value_int')
          .eq('key', 'pro.profil_etendu.enabled')
          .limit(1);
      final active =
          ((flag as List)
                      .whereType<Map<String, dynamic>>()
                      .firstOrNull?['value_int']
                  as num?)
              ?.toInt() ==
          1;
      if (active) {
        _lignes = await _service.lignesFactureMission(widget.missionId);
      }
      if (!mounted) return;
      setState(() {
        _active = active;
        _charge = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _active = false;
        _charge = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_charge || !_active || _lignes.isEmpty) {
      return const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Pièces fournies par le prestataire',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          for (final l in _lignes)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(
                    Icons.build_circle_outlined,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${l.quantite} × ${l.libelle} (${l.libelleEtat})',
                      style: TextStyle(
                        decoration: l.annule
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                  ),
                  if (l.annule)
                    Text(
                      'annulée',
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: scheme.outline),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
