import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class TotemAssetImage extends StatelessWidget {
  const TotemAssetImage({
    super.key,
    required this.assetPath,
    required this.width,
    required this.height,
    required this.semanticLabel,
    required this.fallbackIcon,
    this.fit = BoxFit.contain,
  }) : assert(width > 0),
       assert(height > 0),
       assert(semanticLabel != '');

  final String assetPath;
  final double width;
  final double height;
  final String semanticLabel;
  final IconData fallbackIcon;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = math.max(1, (width * pixelRatio).round());

    return Semantics(
      image: true,
      label: semanticLabel,
      child: ExcludeSemantics(
        child: Image.asset(
          assetPath,
          width: width,
          height: height,
          fit: fit,
          cacheWidth: cacheWidth,
          gaplessPlayback: true,
          excludeFromSemantics: true,
          errorBuilder: (context, error, stackTrace) =>
              Icon(fallbackIcon, size: math.min(width, height)),
        ),
      ),
    );
  }
}
