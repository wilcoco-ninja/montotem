import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

/// Ligne de consentement affichée à l'inscription : case à cocher + lien vers
/// la politique de confidentialité (route publique /confidentialite).
///
/// Le compte n'est créé que si la case est cochée : le consentement est
/// libre, spécifique, éclairé et univoque (loi n° 2017-20, code du numérique,
/// Bénin — APDP).
class ConsentementRow extends StatelessWidget {
  const ConsentementRow({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurface.withValues(alpha: 0.75);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Checkbox(value: value, onChanged: onChanged),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text.rich(
              TextSpan(
                style: TextStyle(fontSize: 14, height: 1.4, color: muted),
                children: [
                  const TextSpan(text: "J'ai lu et j'accepte la "),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.baseline,
                    baseline: TextBaseline.alphabetic,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => context.push('/confidentialite'),
                      child: const Text(
                        'politique de confidentialité',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const TextSpan(
                    text:
                        ' de MonTotem et je consens au traitement de mes '
                        'données pour utiliser le service.',
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
