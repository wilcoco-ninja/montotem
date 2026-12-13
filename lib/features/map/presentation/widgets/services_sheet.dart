import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/totem_icons.dart';
import 'package:montotem/features/map/presentation/widgets/service_tile.dart';

class ServicesSheet extends StatelessWidget {
  const ServicesSheet({
    super.key,
    required this.scrollController,
    required this.onZemidjan,
    required this.onKloboto,
    required this.onRepair,
    required this.onSos,
  });

  final ScrollController scrollController;
  final VoidCallback onZemidjan;
  final VoidCallback onKloboto;
  final VoidCallback onRepair;
  final VoidCallback onSos;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.clientSheetCream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      clipBehavior: Clip.antiAlias,
      elevation: 12,
      child: ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.textTertiaryLight.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Nos services',
            style: TextStyle(
              color: AppColors.inkLight,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.6,
            children: [
              ServiceTile(
                title: 'Zémidjan',
                glyph: TotemGlyph.zemidjan,
                color: AppColors.brandYellow,
                onTap: onZemidjan,
              ),
              ServiceTile(
                title: 'Kloboto',
                glyph: TotemGlyph.klobotoPassager,
                color: AppColors.success,
                onTap: onKloboto,
              ),
              ServiceTile(
                title: 'Dépannage Pro',
                glyph: TotemGlyph.depannage,
                color: AppColors.lateriteText,
                onTap: onRepair,
              ),
              ServiceTile(
                title: 'Urgence SOS',
                glyph: TotemGlyph.sos,
                color: AppColors.inkLight,
                onTap: onSos,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
