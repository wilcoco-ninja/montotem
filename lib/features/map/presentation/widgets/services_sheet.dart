import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/totem_icons.dart';
import 'package:montotem/features/map/presentation/widgets/service_tile.dart';

class ServicesSheet extends StatelessWidget {
  const ServicesSheet({
    super.key,
    required this.scrollController,
    required this.departureLabel,
    required this.destinationLabel,
    required this.selectedKind,
    required this.isListening,
    required this.onDepartureTap,
    required this.onDestinationTap,
    required this.onVoice,
    required this.onSearch,
    required this.onZemidjan,
    required this.onKloboto,
    required this.onRepair,
  });

  final ScrollController scrollController;
  final String departureLabel;
  final String destinationLabel;
  final String selectedKind;
  final bool isListening;
  final VoidCallback onDepartureTap;
  final VoidCallback onDestinationTap;
  final VoidCallback onVoice;
  final VoidCallback onSearch;
  final VoidCallback onZemidjan;
  final VoidCallback onKloboto;
  final VoidCallback onRepair;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: AppColors.clientSheetCream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      clipBehavior: Clip.antiAlias,
      elevation: 12,
      child: ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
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
          const SizedBox(height: 12),
          const Text(
            'Où allez-vous ?',
            style: TextStyle(
              color: AppColors.inkLight,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          Material(
            color: AppColors.surfaceLight,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                _LocationChoice(
                  key: const Key('ride_departure_field'),
                  icon: Icons.my_location_rounded,
                  label: 'Départ',
                  value: departureLabel,
                  onTap: onDepartureTap,
                ),
                Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: scheme.outlineVariant,
                ),
                Row(
                  children: [
                    Expanded(
                      child: _LocationChoice(
                        key: const Key('ride_destination_field'),
                        icon: Icons.location_on_outlined,
                        label: 'Destination',
                        value: destinationLabel,
                        onTap: onDestinationTap,
                      ),
                    ),
                    IconButton(
                      key: const Key('destination_voice_button'),
                      tooltip: isListening
                          ? 'Arrêter la commande vocale'
                          : 'Dicter la destination',
                      onPressed: onVoice,
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      icon: Icon(
                        isListening ? Icons.stop_rounded : Icons.mic_rounded,
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  child: SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: FilledButton.icon(
                      key: const Key('ride_search_button'),
                      onPressed: onSearch,
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.primary,
                        foregroundColor: scheme.onPrimary,
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.search_rounded),
                      label: const Text(
                        'Rechercher',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Services',
            style: TextStyle(
              color: AppColors.inkLight,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ServiceTile(
                  key: const Key('service_zemidjan'),
                  title: 'Zémidjan',
                  glyph: TotemGlyph.zemidjan,
                  color: AppColors.brandYellow,
                  selected: selectedKind == 'zemidjan',
                  onTap: onZemidjan,
                ),
                const SizedBox(width: 8),
                ServiceTile(
                  key: const Key('service_kloboto'),
                  title: 'Kloboto',
                  glyph: TotemGlyph.klobotoPassager,
                  color: AppColors.success,
                  selected: selectedKind == 'tricycle_passenger',
                  onTap: onKloboto,
                ),
                const SizedBox(width: 8),
                ServiceTile(
                  key: const Key('service_repair'),
                  title: 'Dépannage Pro',
                  glyph: TotemGlyph.depannage,
                  color: AppColors.lateriteText,
                  onTap: onRepair,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LocationChoice extends StatelessWidget {
  const _LocationChoice({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$label : $value',
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Icon(icon, size: 22, color: AppColors.inkLight),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: const TextStyle(
                          color: AppColors.textSecondaryLight,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.inkLight,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
