// lib/core/widgets/glissiere_confirmation.dart
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Bouton à glisser (« slide to confirm ») : la validation sécurisée des
/// commandes MonTotem. Un geste délibéré remplace le simple tap — aucun
/// départ accidentel. Le tarif et le délai estimés sont affichés juste
/// au-dessus par l'écran appelant.
class GlissiereConfirmation extends StatefulWidget {
  const GlissiereConfirmation({
    super.key,
    required this.onConfirm,
    this.libelle = 'Glisser pour confirmer',
    this.chargee = false,
    this.couleur,
  });

  /// Appelé quand le glissement atteint le bout de la piste.
  final VoidCallback onConfirm;

  /// Texte d'invite affiché au centre de la piste.
  final String libelle;

  /// Vrai pendant l'envoi : la poignée affiche un spinner et ignore le geste.
  final bool chargee;

  /// Couleur de la piste et de la poignée (défaut : primaire du thème).
  final Color? couleur;

  @override
  State<GlissiereConfirmation> createState() => _GlissiereConfirmationState();
}

class _GlissiereConfirmationState extends State<GlissiereConfirmation>
    with SingleTickerProviderStateMixin {
  static const double _hauteur = 58;
  static const double _poignee = 48;

  /// Animation de retour élastique quand le glissement est trop court.
  late final AnimationController _retour = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );

  double _progres = 0;

  @override
  void initState() {
    super.initState();
    _retour.addListener(() {
      if (mounted) setState(() => _progres = _retour.value);
    });
  }

  @override
  void dispose() {
    _retour.dispose();
    super.dispose();
  }

  void _glisser(DragUpdateDetails details, double course) {
    if (widget.chargee || course <= 0) return;
    _retour.stop();
    setState(() {
      _progres = (_progres + details.delta.dx / course).clamp(0.0, 1.0);
    });
  }

  void _relacher(DragEndDetails _) {
    if (widget.chargee) return;
    if (_progres >= 0.95) {
      unawaited(HapticFeedback.mediumImpact());
      widget.onConfirm();
      if (mounted) setState(() => _progres = 0);
      return;
    }
    // Glissement trop court : retour élastique au point de départ.
    _retour.value = _progres;
    _retour.animateBack(0, curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final couleur = widget.couleur ?? scheme.primary;
    return Semantics(
      button: true,
      label: widget.libelle,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, contraintes) {
          // Course utile de la poignée : largeur - poignée - marges (4 + 4).
          final course = math.max(1.0, contraintes.maxWidth - _poignee - 8);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: (d) => _glisser(d, course),
            onHorizontalDragEnd: _relacher,
            child: Container(
              height: _hauteur,
              decoration: BoxDecoration(
                color: couleur.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: couleur.withValues(alpha: 0.35)),
              ),
              child: Stack(
                children: [
                  // Remplissage qui suit la poignée.
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: _poignee + 4 + course * _progres,
                    child: Container(
                      decoration: BoxDecoration(
                        color: couleur.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  // Invite centrale, estompée à mesure qu'on glisse.
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Center(
                        child: Opacity(
                          opacity: 1 - (_progres * 0.75),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.lock_rounded,
                                size: 16,
                                color: couleur,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  widget.libelle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                    color: couleur,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Poignée.
                  Positioned(
                    left: 4 + course * _progres,
                    top: (_hauteur - _poignee) / 2,
                    child: Container(
                      width: _poignee,
                      height: _poignee,
                      decoration: BoxDecoration(
                        color: couleur,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.2),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Center(
                        child: widget.chargee
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: scheme.onPrimary,
                                ),
                              )
                            : Icon(
                                Icons.arrow_forward_rounded,
                                size: 24,
                                color: scheme.onPrimary,
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
