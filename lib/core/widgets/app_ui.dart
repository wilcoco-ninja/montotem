import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/utils/travel_fee.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/widgets/app_button.dart';

export 'package:montotem/core/widgets/app_button.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Helpers de thème
// ─────────────────────────────────────────────────────────────────────────────

/// Radius courant de l'espace (6 admin, 10 provider, 18 client par défaut).
double _themeRadius(BuildContext context) {
  final shape = Theme.of(context).cardTheme.shape;
  if (shape is RoundedRectangleBorder) {
    return shape.borderRadius.resolve(TextDirection.ltr).topLeft.x;
  }
  return 12.0;
}

// ─────────────────────────────────────────────────────────────────────────────
// Layout
// ─────────────────────────────────────────────────────────────────────────────

class ContentWidth extends StatelessWidget {
  const ContentWidth({super.key, required this.child, this.maxWidth = 640});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleMedium
        ?.copyWith(fontWeight: FontWeight.w800);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 24, 2, 10),
      child: Row(
        children: [
          Expanded(
            child: Semantics(header: true, child: Text(text, style: style)),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Card
// ─────────────────────────────────────────────────────────────────────────────

/// Surface en verre dépoli (glassmorphism) : ClipRRect + BackdropFilter,
/// fond translucide et bordure lumineuse — « le futur n'est pas plat ».
///
/// Le verre est thémé : en mode sombre on devine nettement ce qui passe
/// derrière ; en mode jour la surface reste voilée mais lisible (le
/// contraste AAA du contenu est garanti par le thème de l'espace).
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(16),
    this.radius = 24,
    this.blur = 10,
    this.showGlow = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  /// Rayon des coins (24 par défaut : look futuriste Bento).
  final double radius;

  /// Intensité du flou d'arrière-plan (sigma). 0 = pas de BackdropFilter.
  final double blur;

  /// Lueur colorée (glow) sous la carte.
  final bool showGlow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sombre = theme.brightness == Brightness.dark;

    // Verre dépoli : blanc translucide sur fond riche la nuit, surface
    // voilée le jour (le blanc pur à 8 % serait invisible sur sable clair).
    final rempli = sombre
        ? AppColors.verre
        : scheme.surface.withValues(alpha: 0.72);
    final bord = sombre
        ? AppColors.verreBord
        : scheme.outline.withValues(alpha: 0.22);

    final content = Padding(padding: padding, child: child);

    Widget verre = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: blur > 0
          ? BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: _face(rempli, bord, content),
            )
          : _face(rempli, bord, content),
    );

    if (showGlow) {
      verre = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [
            BoxShadow(
              color: scheme.primary.withValues(alpha: sombre ? 0.30 : 0.14),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: verre,
      );
    }
    return verre;
  }

  Widget _face(Color rempli, Color bord, Widget content) {
    return Material(
      color: rempli,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: bord),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? content
          : InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: content,
              ),
            ),
    );
  }
}

/// Carte douce : l'API historique de MonTotem, désormais rendue en verre
/// dépoli via [GlassCard] (radius dérivé du thème de l'espace). Un
/// [color] opaque fourni court-circuite le verre (aplats de marque).
class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.showShadow = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    // Aplat opaque demandé : Material plein, pas de flou inutile derrière.
    if (color != null) {
      final content = Padding(padding: padding, child: child);
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(_themeRadius(context)),
          boxShadow: showShadow
              ? [
                  BoxShadow(
                    color: color!.withValues(alpha: 0.30),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: color,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(_themeRadius(context)),
          ),
          child: onTap == null
              ? content
              : InkWell(
                  onTap: onTap,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: content,
                  ),
                ),
        ),
      );
    }
    return GlassCard(
      onTap: onTap,
      padding: padding,
      radius: _themeRadius(context),
      showGlow: showShadow,
      child: child,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Pill
// ─────────────────────────────────────────────────────────────────────────────

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.dense = false,
  });

  final String label;
  final Color color;
  final IconData? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final fg = context.readable(color);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 8 : 10,
        vertical: dense ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: dense ? 13 : 15, color: fg),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                // Terrain : statut lisible d'un coup d'œil, en plein
                // soleil comme de nuit (AAA garanti par [readable]).
                fontSize: dense ? 12 : 13,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.2,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// États
// ─────────────────────────────────────────────────────────────────────────────

class _StateView extends StatelessWidget {
  const _StateView({
    required this.icon,
    required this.tint,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final Color tint;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 40, color: context.readable(tint)),
            ),
            const SizedBox(height: 20),
            Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (message != null && message!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.45,
                  color: context.textSecondary,
                ),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: AppButton(label: actionLabel!, onPressed: onAction),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return _StateView(
      icon: icon,
      tint: Theme.of(context).colorScheme.primary,
      title: title,
      message: message,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }
}

class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return _StateView(
      icon: Icons.cloud_off_outlined,
      tint: Theme.of(context).colorScheme.error,
      title: context.tr('errorGenericTitle'),
      message: message,
      actionLabel: onRetry == null ? null : context.tr('retry'),
      onAction: onRetry,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Skeleton
// ─────────────────────────────────────────────────────────────────────────────

class SkeletonBox extends StatefulWidget {
  const SkeletonBox({super.key, this.height = 16, this.width, this.radius});

  final double height;
  final double? width;
  final double? radius;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = scheme.surfaceContainerHighest.withValues(alpha: 0.6);
    final highlight = scheme.surfaceContainerHighest.withValues(alpha: 0.2);
    final r = widget.radius ?? _themeRadius(context);

    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          return Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(r),
              gradient: LinearGradient(
                begin: Alignment(-1.0 + 2 * _c.value, 0),
                end: Alignment(1.0 + 2 * _c.value, 0),
                colors: [base, highlight, base],
                stops: const [0.0, 0.5, 1.0],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Liste skeleton prête à l'emploi : remplace TOUS les spinners de liste.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 6, this.itemHeight = 84});

  final int count;
  final double itemHeight;

  @override
  Widget build(BuildContext context) {
    // Scrollable : évite tout RenderFlex overflow quand la hauteur de
    // l'écran est plus courte que la liste fantôme (web, petits téléphones).
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          children: [
            for (var i = 0; i < count; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SkeletonBox(height: itemHeight, width: double.infinity),
              ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Pulse live
// ─────────────────────────────────────────────────────────────────────────────

class PulseDot extends StatefulWidget {
  const PulseDot({super.key, this.color, this.size = 8, this.animate = true});

  final Color? color;
  final double size;
  final bool animate;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? AppColors.success;
    if (!widget.animate) return _dot(color, 1.0);
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final t = _c.value;
        final scale = 1 + (t * 3.2);
        final opacity = (1 - t).clamp(0.0, 1.0);
        return SizedBox(
          width: widget.size * 4.4,
          height: widget.size * 4.4,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Transform.scale(
                scale: scale,
                child: Container(
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: opacity * 0.5),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              _dot(color, 1.0),
            ],
          ),
        );
      },
    );
  }

  Widget _dot(Color color, double opacity) => Container(
    width: widget.size,
    height: widget.size,
    decoration: BoxDecoration(
      color: color.withValues(alpha: opacity),
      shape: BoxShape.circle,
      // Lueur (glow) du point central : effet sonar.
      boxShadow: [
        BoxShadow(
          color: color.withValues(alpha: 0.65),
          blurRadius: widget.size * 1.6,
          spreadRadius: 1,
        ),
      ],
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Avatar
// ─────────────────────────────────────────────────────────────────────────────

class AvatarInline extends StatelessWidget {
  const AvatarInline({
    super.key,
    required this.initials,
    required this.color,
    this.size = 32,
    this.borderColor,
  });

  final String initials;
  final Color color;
  final double size;
  final Color? borderColor;

  factory AvatarInline.fromName(String name, {Color? color, double size = 32}) {
    final clean = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final ini = clean.isEmpty
        ? '?'
        : clean.length == 1
        ? clean.first.substring(0, 1)
        : '${clean.first[0]}${clean.last[0]}';
    return AvatarInline(
      initials: ini,
      color: color ?? AppColors.navy,
      size: size,
    );
  }

  @override
  Widget build(BuildContext context) {
    final fg = context.readable(color);
    final border = borderColor ?? Theme.of(context).colorScheme.surface;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        shape: BoxShape.circle,
        border: Border.all(color: border, width: 2),
      ),
      child: Text(
        initials.length > 2
            ? initials.substring(0, 2).toUpperCase()
            : initials.toUpperCase(),
        style: TextStyle(
          fontSize: size * 0.38,
          fontWeight: FontWeight.w900,
          color: fg,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Money
// ─────────────────────────────────────────────────────────────────────────────

class MoneyText extends StatelessWidget {
  const MoneyText(
    this.amountFcfa, {
    super.key,
    this.style,
    this.sign = '',
    this.color,
  });

  final int amountFcfa;
  final TextStyle? style;
  final String sign;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final base =
        style ?? const TextStyle(fontSize: 20, fontWeight: FontWeight.w800);
    return Text(
      '$sign${TravelFee.fcfa(amountFcfa)}',
      style: base.copyWith(
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Rail
// ─────────────────────────────────────────────────────────────────────────────

class StatusRail extends StatelessWidget {
  const StatusRail({super.key, required this.color, this.width = 4});

  final Color color;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(width: width, color: context.readable(color));
  }
}

/// Wrapper : ajoute une StatusRail verticale à gauche d'un contenu.
class RailedRow extends StatelessWidget {
  const RailedRow({
    super.key,
    required this.railColor,
    required this.child,
    this.railWidth = 4,
    this.gap = 12,
  });

  final Color railColor;
  final Widget child;
  final double railWidth;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StatusRail(color: railColor, width: railWidth),
          SizedBox(width: gap),
          Expanded(child: child),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// KpiHero
// ─────────────────────────────────────────────────────────────────────────────

class KpiHero extends StatelessWidget {
  const KpiHero({
    super.key,
    required this.label,
    required this.value,
    this.delta,
    this.deltaPositive = true,
    this.icon,
    this.onTap,
    this.dense = false,
  });

  final String label;
  final String value;
  final String? delta;
  final bool deltaPositive;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SoftCard(
      onTap: onTap,
      padding: EdgeInsets.all(dense ? 12 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: dense ? 16 : 20, color: context.textSecondary),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.textSecondary,
                  ),
                ),
              ),
              if (delta != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color:
                        (deltaPositive
                                ? AppColors.success
                                : AppColors.emergency)
                            .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    delta!,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: context.readable(
                        deltaPositive ? AppColors.success : AppColors.emergency,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            child: Text(
              value,
              key: ValueKey(value),
              style: TextStyle(
                fontSize: dense ? 22 : 34,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
                color: theme.colorScheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Divers
// ─────────────────────────────────────────────────────────────────────────────

IconData iconePourMetier(String metier) {
  final m = metier.toLowerCase();
  if (m.contains('vulcanis') || m.contains('pneu')) {
    return Icons.tire_repair_rounded;
  }
  if (m.contains('électric') || m.contains('electric')) {
    return Icons.electrical_services_outlined;
  }
  if (m.contains('essence') || m.contains('station')) {
    return Icons.local_gas_station_outlined;
  }
  if (m.contains('garage')) return Icons.garage_outlined;
  return Icons.build_outlined;
}

class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final r = _themeRadius(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(r),
            ),
            child: Icon(icon, size: 22, color: primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: context.textSecondary,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class QuickTile extends StatelessWidget {
  const QuickTile({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.badge,
    this.height,
    this.width,
    this.large = false,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final String? badge;

  /// Hauteur imposée : pour les grilles Bento asymétriques (une grande
  /// carte pour le choix principal, de plus petites pour les options).
  final double? height;

  /// Largeur imposée (même usage Bento, en Row).
  final double? width;

  /// Carte principale du Bento : icône et libellé agrandis.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final r = _themeRadius(context);
    final tile = SoftCard(
      onTap: onTap,
      padding: EdgeInsets.symmetric(
        horizontal: large ? 18 : 12,
        vertical: large ? 24 : 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Badge(
            isLabelVisible: badge != null,
            label: badge == null ? null : Text(badge!),
            child: Container(
              width: large ? 64 : 52,
              height: large ? 64 : 52,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(r),
              ),
              child: Icon(
                icon,
                size: large ? 34 : 28,
                color: context.readable(color),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: large ? 18 : 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
    if (height == null && width == null) return tile;
    return SizedBox(height: height, width: width, child: tile);
  }
}

class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    this.hint,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final r = _themeRadius(context);
    return SoftCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(r),
            ),
            child: Icon(icon, size: 28, color: context.readable(color)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 14, color: context.textSecondary),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (hint != null)
                  Text(
                    hint!,
                    style: TextStyle(
                      fontSize: 13,
                      color: context.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
