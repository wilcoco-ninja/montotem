import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_colors.dart';

enum AppButtonVariant { primary, secondary, danger, text }

/// Bouton unifié MONTOTEM : icône, état de chargement, variantes.
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.variant = AppButtonVariant.primary,
    this.expand = true,
    this.semanticsLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final AppButtonVariant variant;
  final bool expand;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final VoidCallback? action = loading ? null : onPressed;
    final scheme = Theme.of(context).colorScheme;

    final Color spinnerColor = switch (variant) {
      AppButtonVariant.primary => scheme.onPrimary,
      AppButtonVariant.danger => AppColors.surfaceLight,
      _ => scheme.primary,
    };

    final Widget child = loading
        ? SizedBox(
            height: 22,
            width: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.6,
              color: spinnerColor,
            ),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 22),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );

    final Widget button = switch (variant) {
      // Primary « futur » : dégradé de la couleur primaire de l'espace vers
      // son accent, ombre néon (glow) de la couleur du bouton. Le fond du
      // FilledButton devient transparent pour laisser voir le dégradé ;
      // Material 3 génère ses reflets de survol normalement.
      AppButtonVariant.primary => _PrimaryNeon(
        action: action,
        scheme: scheme,
        child: child,
      ),
      AppButtonVariant.secondary => OutlinedButton(
        onPressed: action,
        child: child,
      ),
      AppButtonVariant.text => TextButton(onPressed: action, child: child),
      // ✅ Contraste AAA dans les 3 espaces (clair/sombre) :
      //    on utilise scheme.error qui suit le thème de l'espace.
      AppButtonVariant.danger => FilledButton(
        onPressed: action,
        style: FilledButton.styleFrom(
          backgroundColor: context.readable(scheme.error),
          foregroundColor: AppColors.surfaceLight,
          disabledBackgroundColor: scheme.error.withValues(alpha: 0.3),
        ),
        child: child,
      ),
    };

    final Widget sized = expand
        ? SizedBox(width: double.infinity, child: button)
        : button;

    if (semanticsLabel == null) return sized;
    return Semantics(
      button: true,
      enabled: action != null,
      onTap: action,
      label: semanticsLabel,
      excludeSemantics: true,
      child: sized,
    );
  }
}

/// Bouton primaire en dégradé + ombre néon. Désactivé : retour au rendu
/// du thème (aplat atténué), pas de glow trompeur sur une action morte.
class _PrimaryNeon extends StatelessWidget {
  const _PrimaryNeon({
    required this.action,
    required this.scheme,
    required this.child,
  });

  final VoidCallback? action;
  final ColorScheme scheme;
  final Widget child;

  static BorderRadius _rayon(OutlinedBorder? shape) {
    if (shape is StadiumBorder) return BorderRadius.circular(999);
    if (shape is RoundedRectangleBorder) {
      return shape.borderRadius.resolve(TextDirection.ltr);
    }
    return BorderRadius.circular(16);
  }

  @override
  Widget build(BuildContext context) {
    if (action == null) return FilledButton(onPressed: null, child: child);

    final shape = Theme.of(
      context,
    ).filledButtonTheme.style?.shape?.resolve(const {});
    final rayon = _rayon(shape);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: rayon,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [scheme.primary, scheme.tertiary],
        ),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: 0.45),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: FilledButton(
        onPressed: action,
        style: FilledButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: scheme.onPrimary,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        child: child,
      ),
    );
  }
}
