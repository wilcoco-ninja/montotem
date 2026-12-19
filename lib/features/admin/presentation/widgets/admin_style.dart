import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/console_palette.dart';

/// ═══════════════════════════════════════════════════════════════════════════
/// MISSION CONTROL — design system commun aux écrans admin MONTOTEM
/// ═══════════════════════════════════════════════════════════════════════════
/// Inspiré de l'esthétique console de mission spatiale : fond ardoise très
/// sombre, monospace, rail de statut coloré, panneaux à en-tête, pulse dots.
/// Source unique du style : ne jamais réécrire de couleurs ici.
///
/// CONVENTION : tous les widgets `Mc*` de ce fichier consomment
/// AdminStyle.label(...) avec au maximum : size, color, w, letterSpacing.
/// Toute nouvelle option doit être ajoutée ICI en premier — jamais
/// ajoutée localement dans un écran, sinon l'analyseur casse l'ensemble
/// du design system.
class AdminStyle {
  AdminStyle._();

  // ── Palette ─────────────────────────────────────────────────────────────
  static const bg = ConsolePalette.bg;
  static const surface = ConsolePalette.surface;
  static const panel = ConsolePalette.panel;
  static const line = ConsolePalette.line;
  static const lineSoft = ConsolePalette.lineSoft;
  static const ink = ConsolePalette.ink;
  static const inkDim = ConsolePalette.inkDim;
  static const inkFaint = ConsolePalette.inkFaint;
  // Sous-système « Mission Control » ASSUMÉ : les 2 écrans temps réel
  // (tour de contrôle, finance) restent sombres pour la surveillance
  // prolongée ; les 13 autres écrans admin utilisent SpaceTheme admin
  // (console claire). Toutes les valeurs passent par ConsolePalette
  // (source unique dans core/theme).
  static const live = ConsolePalette.live;
  static const warn = ConsolePalette.warn;
  static const danger = ConsolePalette.danger;
  static const info = ConsolePalette.info;
  static const accent = ConsolePalette.accent;
  static const purple = ConsolePalette.purple;

  // ── Styles de texte ─────────────────────────────────────────────────────
  static const mono = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
    letterSpacing: 0.5,
  );

  static TextStyle label(
    double size, {
    Color color = inkDim,
    FontWeight w = FontWeight.w800,
    double letterSpacing = 1.4,
  }) => mono.copyWith(
    fontSize: size,
    color: color,
    fontWeight: w,
    letterSpacing: letterSpacing,
  );

  // ── Thème à appliquer sur chaque Scaffold admin ─────────────────────────
  static ThemeData theme() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: bg,
      colorScheme: base.colorScheme.copyWith(
        primary: info,
        surface: surface,
        onSurface: ink,
        error: danger,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: bg,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: ink,
          letterSpacing: 2.4,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
      dividerTheme: const DividerThemeData(color: line, thickness: 1, space: 1),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: panel,
        contentTextStyle: TextStyle(color: ink, fontWeight: FontWeight.w700),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// SCAFFOLD racine
// ═══════════════════════════════════════════════════════════════════════════
class McScaffold extends StatelessWidget {
  const McScaffold({
    super.key,
    required this.title,
    required this.body,
    this.actions,
    this.bottom,
    this.leading,
    this.floatingActionButton,
    this.padded = true,
  });

  final String title;
  final Widget body;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final Widget? leading;
  final Widget? floatingActionButton;
  final bool padded;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: AdminStyle.theme(),
      child: Scaffold(
        backgroundColor: AdminStyle.bg,
        appBar: AppBar(
          leading: leading,
          title: Text(title.toUpperCase()),
          actions: actions,
          bottom: bottom,
        ),
        floatingActionButton: floatingActionButton,
        body: padded
            ? Padding(padding: const EdgeInsets.all(16), child: body)
            : body,
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// PANNEAU à en-tête
// ═══════════════════════════════════════════════════════════════════════════
class McPanel extends StatelessWidget {
  const McPanel({
    super.key,
    this.title,
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.borderColor,
  });

  final String? title;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AdminStyle.panel,
        border: Border.all(color: borderColor ?? AdminStyle.line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: AdminStyle.line)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title!,
                      style: AdminStyle.label(10, letterSpacing: 1.6),
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// BADGE (remplace StatusPill)
// ═══════════════════════════════════════════════════════════════════════════
class McBadge extends StatelessWidget {
  const McBadge({super.key, required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        border: Border.all(color: color.withValues(alpha: 0.6)),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        label.toUpperCase(),
        style: AdminStyle.label(9.5, color: color, letterSpacing: 1),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// LIGNE label/valeur
// ═══════════════════════════════════════════════════════════════════════════
class McRow extends StatelessWidget {
  const McRow({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.labelWidth = 110,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final double labelWidth;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: labelWidth,
            child: Text(
              label.toUpperCase(),
              style: AdminStyle.label(9.5, color: AdminStyle.inkFaint),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: AdminStyle.mono.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: valueColor ?? AdminStyle.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// PULSE DOT
// ═══════════════════════════════════════════════════════════════════════════
class McPulseDot extends StatefulWidget {
  const McPulseDot({super.key, required this.color, this.size = 8});
  final Color color;
  final double size;
  @override
  State<McPulseDot> createState() => _McPulseDotState();
}

class _McPulseDotState extends State<McPulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final t = _c.value;
        return Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            color: widget.color,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: widget.color.withValues(alpha: 0.35 + t * 0.35),
                blurRadius: widget.size * (1.2 + t * 1.6),
                spreadRadius: widget.size * 0.3 * t,
              ),
            ],
          ),
        );
      },
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// ERREUR — remplace ErrorState
// ═══════════════════════════════════════════════════════════════════════════
class McErrorPanel extends StatelessWidget {
  const McErrorPanel({
    super.key,
    required this.title,
    required this.message,
    required this.onRetry,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 460),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AdminStyle.panel,
        border: Border.all(color: AdminStyle.danger.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(
                Icons.error_outline_rounded,
                color: AdminStyle.danger,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AdminStyle.label(
                    13,
                    color: AdminStyle.danger,
                    letterSpacing: 1.6,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            message,
            style: const TextStyle(
              fontSize: 13,
              color: AdminStyle.inkDim,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              style: FilledButton.styleFrom(
                backgroundColor: AdminStyle.info,
                foregroundColor: AdminStyle.bg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
                minimumSize: const Size(0, 48),
              ),
              label: Text(
                'RETRY LINK',
                style: AdminStyle.label(
                  12,
                  color: AdminStyle.bg,
                  letterSpacing: 1.6,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class McAccessibleMarker extends StatelessWidget {
  const McAccessibleMarker({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
  });

  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    onTap: onTap,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(width: 48, height: 48, child: Center(child: child)),
    ),
  );
}

// ═══════════════════════════════════════════════════════════════════════════
// EMPTY
// ═══════════════════════════════════════════════════════════════════════════
class McEmpty extends StatelessWidget {
  const McEmpty({super.key, required this.title, required this.message});
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.satellite_alt_rounded,
              size: 44,
              color: AdminStyle.inkFaint.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 14),
            Text(
              title.toUpperCase(),
              style: AdminStyle.label(13, letterSpacing: 2),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: AdminStyle.inkFaint),
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// LOADER
// ═══════════════════════════════════════════════════════════════════════════
class McLoader extends StatelessWidget {
  const McLoader({super.key});
  @override
  Widget build(BuildContext context) => const Center(
    child: SizedBox(
      width: 26,
      height: 26,
      child: CircularProgressIndicator(
        strokeWidth: 2.5,
        color: AdminStyle.info,
      ),
    ),
  );
}

// ═══════════════════════════════════════════════════════════════════════════
// BOUTON action compact
// ═══════════════════════════════════════════════════════════════════════════
class McAction extends StatelessWidget {
  const McAction({
    super.key,
    required this.label,
    required this.color,
    required this.onTap,
    this.icon,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          border: Border.all(color: color.withValues(alpha: 0.55)),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: color),
              const SizedBox(width: 5),
            ],
            Text(
              label.toUpperCase(),
              style: AdminStyle.label(10.5, color: color, letterSpacing: 1.2),
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// SECTION title
// ═══════════════════════════════════════════════════════════════════════════
class McSectionTitle extends StatelessWidget {
  const McSectionTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 10),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 14,
            decoration: BoxDecoration(
              color: AdminStyle.info,
              borderRadius: BorderRadius.circular(1),
              boxShadow: [
                BoxShadow(
                  color: AdminStyle.info.withValues(alpha: 0.6),
                  blurRadius: 8,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            title.toUpperCase(),
            style: AdminStyle.label(
              11,
              color: AdminStyle.ink,
              letterSpacing: 1.8,
            ),
          ),
          if (trailing != null) ...[const Spacer(), trailing!],
        ],
      ),
    );
  }
}
