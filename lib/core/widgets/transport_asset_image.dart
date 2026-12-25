import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/totem_assets.dart';
import 'package:montotem/core/utils/app_logger.dart';
import 'package:montotem/core/widgets/totem_asset_image.dart';
import 'package:montotem/core/widgets/totem_icon_plate.dart';

class TransportAssetImage extends StatelessWidget {
  const TransportAssetImage({
    super.key,
    this.code,
    this.label,
    required this.semanticLabel,
    this.size = 24,
    this.color,
    this.fallbackIcon = Icons.directions_transit_rounded,
    this.assetKey,
    this.platePadding = 8,
  });

  final String? code;
  final String? label;
  final String semanticLabel;
  final double size;
  final Color? color;
  final IconData fallbackIcon;
  final Key? assetKey;
  final double platePadding;

  @override
  Widget build(BuildContext context) {
    final asset = TotemAssets.transportAssetFor(code: code, label: label);
    if (asset == null) {
      AppLog.erreur(
        'TransportAssetImage',
        code == null
            ? 'Correspondance transport introuvable.'
            : 'Code transport inconnu.',
      );
      return Semantics(
        image: true,
        label: semanticLabel,
        child: ExcludeSemantics(
          child: TotemIconPlate(
            padding: platePadding,
            child: Icon(fallbackIcon, size: size, color: color),
          ),
        ),
      );
    }

    return TotemIconPlate(
      padding: platePadding,
      child: TotemAssetImage(
        key: assetKey,
        assetPath: asset.path,
        width: size,
        height: size,
        semanticLabel: semanticLabel,
        fallbackIcon: fallbackIcon,
        fallbackColor: color,
      ),
    );
  }
}

class TransportAssetGroupIcon extends StatelessWidget {
  const TransportAssetGroupIcon({
    super.key,
    required this.semanticLabel,
    this.size = 20,
  });

  final String semanticLabel;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: semanticLabel,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (code, label) in const [
              ('ZEM_MOTO', 'Zémidjan'),
              ('CLOBOTO_PAX', 'Cloboto'),
              ('KLOBOTO_FRET', 'Kloboto'),
            ])
              TransportAssetImage(
                code: code,
                semanticLabel: label,
                size: size,
                platePadding: 0,
              ),
          ],
        ),
      ),
    );
  }
}
