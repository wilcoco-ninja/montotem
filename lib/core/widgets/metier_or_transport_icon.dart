import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/totem_assets.dart';
import 'package:montotem/core/widgets/metier_icon.dart';
import 'package:montotem/core/widgets/transport_asset_image.dart';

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
    this.assetKey,
  });

  final String metier;
  final String? code;
  final String? specialiteCode;
  final double size;
  final Color? color;
  final IconData fallbackIcon;
  final IconData transportFallbackIcon;
  final Key? assetKey;

  @override
  Widget build(BuildContext context) {
    if (TotemAssets.transportAssetFor(code: code, label: metier) != null) {
      return TransportAssetImage(
        code: code,
        label: metier.trim(),
        semanticLabel: metier.trim(),
        size: size,
        color: color,
        fallbackIcon: transportFallbackIcon,
        assetKey: assetKey,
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
