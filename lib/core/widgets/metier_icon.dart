import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/totem_assets.dart';
import 'package:montotem/core/widgets/totem_asset_image.dart';
import 'package:montotem/core/widgets/totem_icon_plate.dart';

/// Icône d'un métier résolue par le registre central des assets.
class MetierIcon extends StatelessWidget {
  const MetierIcon(
    this.metier, {
    super.key,
    this.code,
    this.specialiteCode,
    this.size = 24,
    this.color,
    this.fallbackIcon = Icons.build_outlined,
    this.assetKey,
  });

  final String metier;
  final String? code;
  final String? specialiteCode;
  final double size;
  final Color? color;
  final IconData fallbackIcon;
  final Key? assetKey;

  @override
  Widget build(BuildContext context) {
    final libelleAffiche = metier.trim();
    final assetPath = TotemAssets.metierPathFor(
      code: code,
      label: libelleAffiche,
      specialiteCode: specialiteCode,
    );
    if (assetPath != null) {
      return TotemIconPlate(
        child: TotemAssetImage(
          key: assetKey,
          assetPath: assetPath,
          width: size,
          height: size,
          semanticLabel: libelleAffiche,
          fallbackIcon: fallbackIcon,
          fallbackColor: color,
        ),
      );
    }

    return Semantics(
      image: true,
      label: libelleAffiche,
      child: TotemIconPlate(
        child: Icon(fallbackIcon, size: size, color: color),
      ),
    );
  }
}
