import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_colors.dart';

class ServiceTile extends StatelessWidget {
  const ServiceTile({
    super.key,
    required this.title,
    required this.icon,
    required this.color,
    required this.onTap,
    this.selected = false,
  });

  final String title;
  final Widget icon;
  final Color color;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final shape = StadiumBorder(
      side: BorderSide(
        color: selected
            ? color
            : AppColors.textTertiaryLight.withValues(alpha: 0.32),
        width: selected ? 2 : 1,
      ),
    );
    return Semantics(
      button: true,
      label: title,
      selected: selected,
      excludeSemantics: true,
      child: Material(
        color: AppColors.surfaceLight,
        shape: shape,
        elevation: selected ? 2 : 1,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: shape,
          child: SizedBox(
            height: 52,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  icon,
                  const SizedBox(width: 8),
                  MediaQuery.withClampedTextScaling(
                    minScaleFactor: 1,
                    maxScaleFactor: 1.3,
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.inkLight,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
