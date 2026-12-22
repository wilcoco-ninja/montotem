import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/totem_assets.dart';
import 'package:montotem/core/theme/totem_icons.dart';
import 'package:montotem/core/widgets/metier_icon.dart';

class MetierOrTransportIcon extends StatelessWidget {
  const MetierOrTransportIcon(
    this.metier, {
    super.key,
    this.code,
    this.specialiteCode,
    this.size = 24,
    this.color,
    this.fallbackIcon = Icons.build_outlined,
    required this.transportFallbackIcon,
    this.transportGlyph,
    this.assetKey,
  });

  final String metier;
  final String? code;
  final String? specialiteCode;
  final double size;
  final Color? color;
  final IconData fallbackIcon;
  final IconData transportFallbackIcon;
  final TotemGlyph? transportGlyph;
  final Key? assetKey;

  @override
  Widget build(BuildContext context) {
    if (TotemAssets.transportAssetFor(code: code, label: metier) != null) {
      final glyph = transportGlyph;
      if (glyph != null) {
        return TotemIcon(
          glyph,
          key: assetKey,
          size: size,
          color: color,
          semanticLabel: metier,
        );
      }
      return Semantics(
        image: true,
        label: metier,
        child: Icon(transportFallbackIcon, size: size, color: color),
      );
    }

    return MetierIcon(
      metier,
      code: code,
      specialiteCode: specialiteCode,
      size: size,
      color: color,
      fallbackIcon: fallbackIcon,
      assetKey: assetKey,
    );
  }
}
