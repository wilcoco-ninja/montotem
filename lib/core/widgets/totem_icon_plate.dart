import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/totem_palette.dart';

class TotemIconPlate extends StatelessWidget {
  const TotemIconPlate({
    super.key,
    required this.child,
    this.padding = 8,
    this.borderRadius = 12,
  });

  final Widget child;
  final double padding;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Totem.iconPlate,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Padding(padding: EdgeInsets.all(padding), child: child),
    );
  }
}
