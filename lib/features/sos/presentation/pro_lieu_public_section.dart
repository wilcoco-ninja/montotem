import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/sos/data/pro_fiche_publique_service.dart';

/// Section « Lieu de travail » de la fiche publique d'un prestataire, côté
/// CLIENT (phase R6, point F — affichage uniquement, flag-gated : la section
/// s'efface silencieusement tant que le flag serveur est désactivé).
///
/// Affiche « Se déplace chez vous » et/ou « Atelier à [repère local] » —
/// les deux façons de travailler se valent, aucune mention ne suggère qu'un
/// local serait obligatoire. JAMAIS d'adresse exacte, JAMAIS de position
/// temps réel, JAMAIS de stock ni de pièce ici.
class ProLieuPublicSection extends StatefulWidget {
  const ProLieuPublicSection({
    super.key,
    required this.providerId,
    this.service,
  });

  final String providerId;
  final ProFichePubliqueService? service;

  @override
  State<ProLieuPublicSection> createState() => _ProLieuPublicSectionState();
}

class _ProLieuPublicSectionState extends State<ProLieuPublicSection> {
  late final ProFichePubliqueService _service =
      widget.service ?? ProFichePubliqueService();
  ProFichePublique? _fiche;
  bool _charge = false;
  bool _erreur = false;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    if (mounted) {
      setState(() {
        _charge = false;
        _erreur = false;
      });
    }
    try {
      final fiche = await _service
          .charger(widget.providerId)
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      setState(() {
        _fiche = fiche;
        _charge = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _fiche = null;
        _charge = true;
        _erreur = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_charge) {
      return const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_erreur) {
      final scheme = Theme.of(context).colorScheme;
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Impossible de charger les lieux et métiers.',
                style: TextStyle(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: _charger,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Réessayer'),
              ),
            ],
          ),
        ),
      );
    }
    if (!_charge || _fiche == null) return const SizedBox.shrink();
    final fiche = _fiche!;
    final lignesLieu = fiche.lignesLieu;
    if (lignesLieu.isEmpty) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final ligne in lignesLieu)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                children: [
                  Icon(
                    ligne.startsWith('Se déplace')
                        ? Icons.directions_rounded
                        : Icons.storefront_rounded,
                    size: 16,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      ligne,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (fiche.metiers.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final m in fiche.metiers)
                    Chip(
                      label: Text(
                        m.libelle,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
