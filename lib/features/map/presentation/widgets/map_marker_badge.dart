import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/totem_icons.dart';

class MapMarkerBadge extends StatelessWidget {
  const MapMarkerBadge({
    super.key,
    required this.glyph,
    required this.background,
  });

  final TotemGlyph glyph;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    width: 44,
    height: 44,
    decoration: BoxDecoration(
      color: background,
      shape: BoxShape.circle,
      border: Border.all(color: AppColors.surfaceLight, width: 3),
      boxShadow: const [
        BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 3)),
      ],
    ),
    child: Center(
      child: TotemIcon(
        glyph,
        size: 24,
        color: AppColors.inkLight,
        accent: AppColors.inkLight,
      ),
    ),
  );
}
