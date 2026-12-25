import 'package:material_ui/material_ui.dart';

import 'totem_palette.dart';

/// Pictogrammes fonctionnels MonTotem dessinés en code.
enum TotemGlyph { depannage, panne, sos, batterie, horsLigne }

class TotemIcon extends StatefulWidget {
  const TotemIcon(
    this.glyph, {
    super.key,
    this.size = 28,
    this.color,
    this.accent,
    this.level = 1.0,
    this.semanticLabel,
  });

  final TotemGlyph glyph;
  final double size;

  /// Couleur du trait (par défaut : couleur d'icône du thème).
  final Color? color;

  /// Couleur d'accent (casque, remplissage, onde SOS…).
  final Color? accent;

  /// Niveau de charge de 0 à 1 (pour [TotemGlyph.batterie]).
  final double level;
  final String? semanticLabel;

  @override
  State<TotemIcon> createState() => _TotemIconState();
}

class _TotemIconState extends State<TotemIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(TotemIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPulse();
  }

  void _syncPulse() {
    // Le phare SOS ne pulse que si les animations sont autorisées
    // (désactivées en mode éco-batterie et dans les réglages d'accessibilité).
    final animer =
        widget.glyph == TotemGlyph.sos &&
        !MediaQuery.disableAnimationsOf(context);
    if (animer && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!animer && _pulse.isAnimating) {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color =
        widget.color ??
        IconTheme.of(context).color ??
        Theme.of(context).colorScheme.onSurface;
    final accent =
        widget.accent ??
        (widget.glyph == TotemGlyph.sos ? Totem.urgence : Totem.safran);

    return Semantics(
      image: true,
      label: widget.semanticLabel,
      excludeSemantics: widget.semanticLabel != null,
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _TotemPainter(
          glyph: widget.glyph,
          color: color,
          accent: accent,
          level: widget.level.clamp(0.0, 1.0).toDouble(),
          pulse: _pulse,
        ),
      ),
    );
  }
}

class _TotemPainter extends CustomPainter {
  _TotemPainter({
    required this.glyph,
    required this.color,
    required this.accent,
    required this.level,
    required this.pulse,
  }) : super(repaint: pulse);

  final TotemGlyph glyph;
  final Color color;
  final Color accent;
  final double level;
  final Animation<double> pulse;

  Paint _trait(Color c, [double w = 3]) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// Aplat plein. [halo] > 0 ajoute un flou (MaskFilter.blur) : effet de
  /// lueur réservé aux éléments importants (SOS, casque du Zémidjan).
  Paint _plein(Color c, [double halo = 0]) => Paint()
    ..color = c
    ..style = PaintingStyle.fill
    ..maskFilter = halo > 0
        ? const MaskFilter.blur(BlurStyle.normal, 4.0)
        : null;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48);

    switch (glyph) {
      case TotemGlyph.depannage:
        // Clé à molette : mâchoire ouverte vers le haut à droite
        final tete = Rect.fromCircle(center: const Offset(32, 16), radius: 8);
        canvas.drawArc(tete, -0.285, 6.283 - 1.1, false, _trait(color, 4));
        canvas.drawLine(
          const Offset(26, 22),
          const Offset(10, 38),
          _trait(color, 5.5),
        );
        canvas.drawCircle(const Offset(9, 39), 2.6, _plein(accent));
        // Petite étincelle d'intervention
        canvas.drawLine(
          const Offset(38, 36),
          const Offset(44, 36),
          _trait(accent, 3),
        );
        canvas.drawLine(
          const Offset(41, 33),
          const Offset(41, 39),
          _trait(accent, 3),
        );
        break;

      case TotemGlyph.panne:
        final tri = Path()
          ..moveTo(24, 6)
          ..lineTo(44, 40)
          ..lineTo(4, 40)
          ..close();
        canvas.drawPath(tri, _trait(color, 3.2));
        canvas.drawLine(
          const Offset(24, 18),
          const Offset(24, 29),
          _trait(accent, 4),
        );
        canvas.drawCircle(const Offset(24, 34.5), 2.3, _plein(accent));
        break;

      case TotemGlyph.sos:
        // Phare : deux ondes qui s'élargissent autour d'un cœur plein
        const c = Offset(24, 24);
        final t = pulse.value;
        for (var i = 0; i < 2; i++) {
          final p = (t + i * 0.5) % 1.0;
          canvas.drawCircle(
            c,
            9 + p * 14,
            _trait(accent.withValues(alpha: (1 - p) * 0.6), 2.6),
          );
        }
        canvas.drawCircle(c, 9.6, _plein(accent.withValues(alpha: 0.5), 5.0));
        canvas.drawCircle(c, 9, _plein(accent));
        canvas.drawCircle(c, 3.4, _plein(Colors.white));
        break;

      case TotemGlyph.batterie:
        final corps = RRect.fromRectAndRadius(
          const Rect.fromLTWH(4, 14, 35, 21),
          const Radius.circular(4.5),
        );
        canvas.drawRRect(corps, _trait(color, 3));
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(40.5, 20.5, 4, 8),
            const Radius.circular(1.6),
          ),
          _plein(color),
        );
        final w = 29 * level;
        if (w > 0.5) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(7.5, 17.5, w, 14),
              const Radius.circular(2),
            ),
            _plein(level <= 0.2 ? Totem.urgenceClair : accent),
          );
        }
        break;

      case TotemGlyph.horsLigne:
        for (var i = 0; i < 4; i++) {
          final x = 9.0 + i * 10;
          final h = 8.0 + i * 7;
          canvas.drawLine(Offset(x, 39), Offset(x, 39 - h), _trait(color, 4.4));
        }
        canvas.drawLine(
          const Offset(5, 7),
          const Offset(43, 43),
          _trait(accent, 3.6),
        );
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TotemPainter old) =>
      old.glyph != glyph ||
      old.color != color ||
      old.accent != accent ||
      old.level != level;
}
