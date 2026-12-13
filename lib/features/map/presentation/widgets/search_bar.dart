import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_colors.dart';

class MapSearchBar extends StatelessWidget {
  const MapSearchBar({
    super.key,
    required this.onSearch,
    required this.onVoice,
  });

  final VoidCallback onSearch;
  final VoidCallback onVoice;

  static const String label =
      'Où allez-vous ou de quel service avez-vous besoin ?';

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: AppColors.surfaceLight,
        shape: const StadiumBorder(),
        elevation: 3,
        shadowColor: Colors.black26,
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: onSearch,
                  customBorder: const StadiumBorder(),
                  child: const Padding(
                    padding: EdgeInsets.only(left: 16, right: 4),
                    child: Row(
                      children: [
                        Icon(
                          Icons.search_rounded,
                          size: 23,
                          color: AppColors.inkLight,
                        ),
                        SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textSecondaryLight,
                              fontSize: 13,
                              height: 1.15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Rechercher par la voix',
                onPressed: onVoice,
                icon: const Icon(Icons.mic_rounded),
                color: AppColors.inkLight,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
