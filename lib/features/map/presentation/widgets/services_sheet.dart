import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/totem_icons.dart';
import 'package:montotem/core/theme/totem_palette.dart';
import 'package:montotem/core/widgets/transport_asset_image.dart';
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
    required this.onCloboto,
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
  final VoidCallback onCloboto;
  final VoidCallback onKloboto;
  final VoidCallback onRepair;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return Material(
      color: isDark ? scheme.surface : Totem.sable,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      elevation: 4,
      shadowColor: Totem.nuit.withValues(alpha: 0.18),
      child: ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        children: [
          Center(
            child: Container(
              width: 40,
              height: 5,
              decoration: BoxDecoration(
                color: AppColors.textTertiaryLight.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Que souhaitez-vous faire ?',
            style: TextStyle(
              color: isDark ? scheme.onSurface : AppColors.inkLight,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _IntentCard(
                  key: const Key('intent_move'),
                  icon: const TransportAssetImage(
                    label: 'Zémidjan',
                    semanticLabel: 'Zémidjan',
                    size: 30,
                    color: Totem.onSafran,
                    fallbackIcon: Icons.directions_transit_rounded,
                  ),
                  title: 'ME DÉPLACER',
                  subtitle: 'Zémidjan, Cloboto ou Kloboto',
                  background: Totem.safran,
                  foreground: Totem.onSafran,
                  onTap: onZemidjan,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _IntentCard(
                  key: const Key('intent_repair'),
                  icon: const TotemIcon(
                    TotemGlyph.depannage,
                    size: 30,
                    color: Totem.onLateriteSombre,
                    accent: Totem.onLateriteSombre,
                  ),
                  title: 'DÉPANNER',
                  subtitle: 'Diagnostic, assistance ou SOS',
                  background: Totem.lateriteSombre,
                  foreground: Totem.onLateriteSombre,
                  subtitleOpacity: 1,
                  onTap: onRepair,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Où allez-vous ?',
            style: TextStyle(
              color: isDark ? scheme.onSurface : AppColors.inkLight,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Material(
            key: const Key('ride_location_fields'),
            color: isDark
                ? scheme.surfaceContainerHighest
                : AppColors.surfaceLight,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: scheme.primary),
            ),
            clipBehavior: Clip.antiAlias,
            elevation: 1,
            shadowColor: Totem.nuit.withValues(alpha: 0.10),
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
                  key: const Key('ride_location_divider'),
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: scheme.primary,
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
          Text(
            'Services',
            style: TextStyle(
              color: isDark ? scheme.onSurface : AppColors.inkLight,
              fontSize: 15,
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
                  icon: const TransportAssetImage(
                    code: 'ZEM_MOTO',
                    semanticLabel: 'Zémidjan',
                    size: 26,
                  ),
                  color: AppColors.brandYellow,
                  selected: selectedKind == 'zemidjan',
                  onTap: onZemidjan,
                ),
                const SizedBox(width: 8),
                ServiceTile(
                  key: const Key('service_cloboto'),
                  title: 'Cloboto',
                  icon: const TransportAssetImage(
                    code: 'CLOBOTO_PAX',
                    semanticLabel: 'Cloboto',
                    size: 26,
                  ),
                  color: AppColors.success,
                  selected: selectedKind == 'tricycle_passenger',
                  onTap: onCloboto,
                ),
                const SizedBox(width: 8),
                ServiceTile(
                  key: const Key('service_kloboto_fret'),
                  title: 'Kloboto',
                  icon: const TransportAssetImage(
                    code: 'KLOBOTO_FRET',
                    semanticLabel: 'Kloboto',
                    size: 26,
                  ),
                  color: Totem.palmeFonce,
                  selected: selectedKind == 'tricycle_fret',
                  onTap: onKloboto,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _IntentCard extends StatelessWidget {
  const _IntentCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.background,
    required this.foreground,
    this.subtitleOpacity = 0.92,
    required this.onTap,
  });

  final Widget icon;
  final String title;
  final String subtitle;
  final Color background;
  final Color foreground;
  final double subtitleOpacity;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      button: true,
      label: '$title. $subtitle',
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        elevation: 2,
        shadowColor: Totem.nuit.withValues(alpha: 0.14),
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 82),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: isDark
                          ? Totem.nuit.withValues(alpha: 0.30)
                          : Colors.white.withValues(alpha: 0.74),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: icon,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: foreground,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.2,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: foreground.withValues(
                              alpha: subtitleOpacity,
                            ),
                            fontSize: 12,
                            height: 1.1,
                            fontWeight: FontWeight.w700,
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
                Icon(
                  icon,
                  size: 22,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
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
