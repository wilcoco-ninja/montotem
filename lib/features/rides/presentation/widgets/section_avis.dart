import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/widgets/app_button.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/widgets/app_text_field.dart';
import 'package:montotem/core/widgets/app_ui.dart';

/// Section de notation en fin de parcours (course ou mission) : cinq étoiles,
/// commentaire optionnel (500 caractères maximum), boutons « Envoyer mon
/// avis » et « Passer ». Le client note librement ou passe.
///
/// [onEnvoyer] reçoit (étoiles, commentaire) et renvoie les points gagnés ;
/// renvoyer une valeur négative (ou lever) signifie l'échec de l'envoi —
/// le formulaire reste affiché et les messages d'erreur restent à la charge
/// de l'appelant. Après un envoi réussi, la section affiche une confirmation
/// et se remplace par elle.
class SectionAvis extends StatefulWidget {
  const SectionAvis({
    super.key,
    required this.titre,
    required this.sousTitre,
    required this.labelCommentaire,
    required this.onEnvoyer,
    required this.onPasse,
  });

  final String titre;
  final String sousTitre;
  final String labelCommentaire;
  final Future<int> Function(int etoiles, String? commentaire) onEnvoyer;
  final VoidCallback onPasse;

  @override
  State<SectionAvis> createState() => _SectionAvisState();
}

class _SectionAvisState extends State<SectionAvis> {
  int _etoiles = 5;
  final TextEditingController _commentaire = TextEditingController();
  bool _envoi = false;
  int? _points;

  @override
  void dispose() {
    _commentaire.dispose();
    super.dispose();
  }

  Future<void> _envoyer() async {
    setState(() => _envoi = true);
    try {
      final pts = await widget.onEnvoyer(
        _etoiles,
        _commentaire.text.trim().isEmpty ? null : _commentaire.text.trim(),
      );
      if (!mounted) return;
      if (pts >= 0) setState(() => _points = pts);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final points = _points;
    if (points != null) {
      return Center(
        child: StatusPill(
          label: "Merci ! +$points points d'étoiles",
          color: Theme.of(context).colorScheme.secondary,
          icon: Icons.stars_rounded,
        ),
      );
    }

    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.titre,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            widget.sousTitre,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurface
                  .withValues(alpha: 0.7),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(5, (i) {
              final v = i + 1;
              return IconButton(
                iconSize: 44,
                tooltip: '$v étoile${v > 1 ? 's' : ''}',
                icon: Icon(
                  v <= _etoiles
                      ? Icons.star_rounded
                      : Icons.star_border_rounded,
                  color: AppColors.gold,
                ),
                onPressed: () => setState(() => _etoiles = v),
              );
            }),
          ),
          AppTextField(
            label: widget.labelCommentaire,
            icon: Icons.chat_bubble_outline_rounded,
            controller: _commentaire,
            maxLines: 3,
            maxLength: 500,
          ),
          const SizedBox(height: 12),
          AppButton(
            label: 'Envoyer mon avis',
            icon: Icons.send_rounded,
            loading: _envoi,
            onPressed: _envoyer,
          ),
          AppButton(
            label: 'Passer',
            variant: AppButtonVariant.text,
            onPressed: widget.onPasse,
          ),
        ],
      ),
    );
  }
}
