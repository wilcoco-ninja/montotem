import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/admin/data/admin_partenaires_service.dart';

/// Consultation LECTURE SEULE du stock de pièces d'un prestataire (phase R6,
/// point G — RPC `admin_lire_stock_pro`, migration 20261108000016).
///
/// CHAQUE ouverture est auditée côté serveur (admin_audit_log, y compris un
/// prestataire inconnu). L'admin CONSULTE : il ne modifie jamais le stock —
/// aucun bouton d'écriture ici. Le stock reste PRIVÉ : cette console admin
/// est le seul endroit (avec les RPC) où il est visible.
class AdminStockProScreen extends StatefulWidget {
  const AdminStockProScreen({
    super.key,
    required this.providerId,
    this.nom,
    this.service,
  });

  final String providerId;
  final String? nom;
  final AdminPartenairesService? service;

  @override
  State<AdminStockProScreen> createState() => _AdminStockProScreenState();
}

class _AdminStockProScreenState extends State<AdminStockProScreen> {
  late final AdminPartenairesService _service =
      widget.service ?? AdminPartenairesService();

  StockProAdmin? _stock;
  bool _chargement = true;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    if (!mounted) return;
    setState(() {
      _chargement = true;
      _erreur = null;
    });
    if (widget.providerId.trim().isEmpty) {
      if (mounted) {
        setState(() {
          _erreur = 'Identifiant de prestataire manquant.';
          _chargement = false;
        });
      }
      return;
    }
    try {
      final stock = await _service.lireStockPro(widget.providerId);
      if (!mounted) return;
      setState(() {
        _stock = stock;
        _chargement = false;
      });
    } on AdminPartenairesException catch (e) {
      if (!mounted) return;
      setState(() {
        _erreur = e.message;
        _chargement = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _erreur = 'Consultation impossible. Vérifiez votre réseau.';
        _chargement = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final titre = (widget.nom != null && widget.nom!.isNotEmpty)
        ? 'Stock — ${widget.nom}'
        : 'Stock du prestataire';
    return Scaffold(
      appBar: AppBar(title: Text(titre)),
      body: _chargement
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _erreur != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _erreur!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.error),
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _charger,
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Icon(
                          Icons.visibility_outlined,
                          size: 16,
                          color: scheme.outline,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Lecture seule — cette consultation est '
                            'enregistrée dans le journal d\'audit.',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.outline,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_stock != null && !_stock!.existe)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Prestataire inconnu.'),
                    )
                  else ...[
                    Text(
                      'Étagère',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (_stock == null || _stock!.etagere.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('Étagère vide.'),
                      )
                    else
                      SoftCard(
                        child: Column(
                          children: [
                            for (final ligne in _stock!.etagere)
                              _ligneEtagere(ligne),
                          ],
                        ),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      'Derniers mouvements (50)',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (_stock == null || _stock!.mouvements.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('Aucun mouvement.'),
                      )
                    else
                      SoftCard(
                        child: Column(
                          children: [
                            for (final m in _stock!.mouvements)
                              _ligneMouvement(m),
                          ],
                        ),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      'Lignes de facture non annulées',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (_stock == null || _stock!.factureLignes.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('Aucune ligne.'),
                      )
                    else
                      SoftCard(
                        child: Column(
                          children: [
                            for (final l in _stock!.factureLignes)
                              _ligneFacture(l),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
    );
  }

  String _etat(String etat) => etat == 'occasion' ? 'Occasion' : 'Neuf';

  Widget _ligneEtagere(Map<String, dynamic> ligne) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${ligne['libelle'] ?? ligne['piece_code']} '
              '· ${_etat('${ligne['etat'] ?? 'neuf'}')}',
            ),
          ),
          Text(
            '× ${ligne['quantite'] ?? 0}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }

  Widget _ligneMouvement(Map<String, dynamic> m) {
    final delta = (m['delta'] as num?)?.toInt() ?? 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${m['piece_code']} · ${m['motif']} '
              '· ${_etat('${m['etat'] ?? 'neuf'}')}',
            ),
          ),
          Text(
            '${delta > 0 ? '+' : ''}$delta',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }

  Widget _ligneFacture(Map<String, dynamic> l) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${l['quantite'] ?? 0} × ${l['piece_code']} '
              '· ${_etat('${l['etat'] ?? 'neuf'}')} · ${l['source']}',
            ),
          ),
        ],
      ),
    );
  }
}
