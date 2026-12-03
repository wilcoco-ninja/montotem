// lib/features/map/presentation/widgets/feuille_qcm.dart
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';

/// Un choix du QCM instantané : une grosse tuile pleine largeur.
class ChoixQcm {
  const ChoixQcm({
    required this.icone,
    required this.couleur,
    required this.titre,
    required this.sousTitre,
    required this.onTap,
  });

  /// Pictogramme (TotemIcon ou Icon) affiché dans la pastille teintée.
  final Widget icone;
  final Color couleur;
  final String titre;
  final String sousTitre;
  final VoidCallback onTap;
}

/// QCM instantané (tiroir bas de l'accueil) : de gros boutons de choix
/// multiples pour qualifier une demande en 2 clics maximum, sans jamais
/// ouvrir le clavier. Thème Totem : pastille teintée, carte surface,
/// libellés AAA.
class FeuilleQcm extends StatelessWidget {
  const FeuilleQcm({
    super.key,
    required this.titre,
    this.sousTitre,
    required this.choix,
  });

  final String titre;
  final String? sousTitre;
  final List<ChoixQcm> choix;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  titre,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (sousTitre != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    sousTitre!,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.4,
                      color: context.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                for (final c in choix) ...[
                  _TuileQcm(choix: c),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TuileQcm extends StatelessWidget {
  const _TuileQcm({required this.choix});

  final ChoixQcm choix;

  @override
  Widget build(BuildContext context) {
    final c = choix;
    final bord = Theme.of(context).dividerColor.withValues(alpha: 0.4);
    return Semantics(
      button: true,
      label: '${c.titre}. ${c.sousTitre}',
      excludeSemantics: true,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: c.onTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: bord),
            ),
            child: Row(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: c.couleur.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: Center(child: c.icone),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.titre,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        c.sousTitre,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.3,
                          color: context.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
