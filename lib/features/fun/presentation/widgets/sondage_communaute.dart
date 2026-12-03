// lib/features/fun/presentation/widgets/sondage_communaute.dart
//
// Mini-sondage communautaire (item 4, espace d'apaisement pendant
// l'attente) : UNE question, des gros boutons de réponse, compteurs en
// pourcentage, vote modifiable en un tap. Léger : un seul appel réseau au
// montage, aucun timer, aucune animation lourde. Si le sondage est
// indisponible (F-32 non exécuté, hors-ligne, visiteur), le widget se
// MASQUE : le panneau d'attente (blagues/devinettes) reste seul à l'écran.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/features/fun/data/sondage_service.dart';
import 'package:montotem/features/fun/domain/sondage.dart';

class SondageCommunaute extends StatefulWidget {
  const SondageCommunaute({super.key, this.service});

  /// Injectable pour les tests ; par défaut le service Supabase réel.
  final SondageService? service;

  @override
  State<SondageCommunaute> createState() => _SondageCommunauteState();
}

class _SondageCommunauteState extends State<SondageCommunaute> {
  late final SondageService _service;
  Sondage? _sondage;
  bool _charge = false;
  String? _envoiEnCours;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? SondageService();
    unawaited(_charger());
  }

  Future<void> _charger() async {
    final s = await _service.sondageActuel();
    if (!mounted) return;
    setState(() {
      _sondage = s;
      _charge = true;
    });
  }

  Future<void> _voter(OptionSondage option) async {
    final s = _sondage;
    if (s == null || _envoiEnCours != null) return;
    setState(() => _envoiEnCours = option.id);
    final maj = await _service.voter(s.id, option.id);
    if (!mounted) return;
    setState(() {
      // Échec d'envoi : on garde le sondage affiché tel quel.
      if (maj != null) _sondage = maj;
      _envoiEnCours = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = _sondage;

    if (!_charge) {
      return const SizedBox(
        height: 36,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    // Pas de sondage actif (ou F-32 non exécuté) : le module se masque.
    if (s == null) return const SizedBox.shrink();

    final total = s.totalVoix;

    return Card(
      elevation: 0,
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.85),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.poll_rounded, size: 20, color: scheme.tertiary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Sondage de la communauté',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (s.monVote != null)
                  Icon(
                    Icons.check_circle_rounded,
                    size: 18,
                    color: scheme.secondary,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              s.question,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            for (final option in s.options) ...[
              _option(context, s, option, total),
              const SizedBox(height: 8),
            ],
            Text(
              s.monVote == null
                  ? 'Un seul tap pour voter — vous pouvez changer d\u2019avis.'
                  : 'Merci ! Votre vote est compté, vous pouvez le changer.',
              style: TextStyle(fontSize: 12.5, color: context.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _option(
    BuildContext context,
    Sondage s,
    OptionSondage option,
    int total,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final choisi = s.monVote == option.id;
    final enCours = _envoiEnCours == option.id;
    final part = total > 0 ? (option.voix / total).clamp(0.0, 1.0) : 0.0;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: enCours ? null : () => unawaited(_voter(option)),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: choisi
              ? scheme.secondary.withValues(alpha: 0.12)
              : scheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: choisi ? scheme.secondary : scheme.outlineVariant,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  choisi
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked,
                  size: 20,
                  color: choisi ? scheme.secondary : scheme.outline,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    option.libelle,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: choisi ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
                if (enCours)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Text(
                    total > 0 ? '${(part * 100).round()} %' : '',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: context.textSecondary,
                    ),
                  ),
              ],
            ),
            if (total > 0) ...[
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: part,
                  minHeight: 4,
                  backgroundColor: scheme.outlineVariant.withValues(alpha: 0.4),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
