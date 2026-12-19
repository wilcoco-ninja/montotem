import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/power/power_mode_controller.dart';

class BandeauEtatReseau extends StatelessWidget {
  const BandeauEtatReseau({
    super.key,
    this.estHorsLigne,
    this.onSmsPosition,
    this.onOuvrirKit,
  });

  final bool? estHorsLigne;
  final VoidCallback? onSmsPosition;
  final VoidCallback? onOuvrirKit;

  @override
  Widget build(BuildContext context) {
    final horsLigne =
        estHorsLigne ??
        context.select<PowerModeController, bool>((controller) {
          return controller.horsLigne;
        });
    if (!horsLigne) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Material(
        color: scheme.errorContainer,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Row(
              children: [
                Icon(
                  Icons.wifi_off_rounded,
                  size: 20,
                  color: scheme.onErrorContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.tr('offline'),
                    style: TextStyle(
                      color: scheme.onErrorContainer,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (onSmsPosition != null)
                  _NetworkAction(
                    tooltip: 'SMS position',
                    icon: Icons.sms_rounded,
                    onPressed: onSmsPosition!,
                  ),
                if (onOuvrirKit != null)
                  _NetworkAction(
                    tooltip: 'Kit',
                    icon: Icons.health_and_safety_rounded,
                    onPressed: onOuvrirKit!,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NetworkAction extends StatelessWidget {
  const _NetworkAction({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    icon: Icon(icon),
  );
}
