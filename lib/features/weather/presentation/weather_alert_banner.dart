import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/features/weather/application/alerte_meteo.dart';
import 'package:montotem/features/weather/application/weather_provider.dart';

/// Bandeau d'alerte météo du client, adossé à [WeatherProvider] (Open-Meteo
/// réel, un seul timer pour toute l'app). Interprétation à QUATRE niveaux —
/// beau temps, vigilance (chaleur ≥ 35 °C ou vent ≥ 40 km/h), pluie, orage —
/// avec un conseil court à chaque fois. N'invente jamais : sans réseau, le
/// bandeau reste silencieux, aucune donnée fabriquée.
class WeatherAlertBanner extends StatefulWidget {
  const WeatherAlertBanner({super.key, required this.position});

  final LatLng position;

  @override
  State<WeatherAlertBanner> createState() => _WeatherAlertBannerState();
}

class _WeatherAlertBannerState extends State<WeatherAlertBanner> {
  bool _ferme = false;

  @override
  void initState() {
    super.initState();
    context.read<WeatherProvider>().surveiller(
      widget.position.latitude,
      widget.position.longitude,
    );
  }

  @override
  void didUpdateWidget(covariant WeatherAlertBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.position != widget.position) {
      context.read<WeatherProvider>().surveiller(
        widget.position.latitude,
        widget.position.longitude,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final alerte = context.watch<WeatherProvider>().alerte;
    if (_ferme || alerte == null) return const SizedBox.shrink();

    final n = alerte.niveau;
    final (fond, bord, texte) = switch (n) {
      NiveauAlerteMeteo.orage => (
        AppColors.emergency.withValues(alpha: 0.14),
        AppColors.emergency.withValues(alpha: 0.6),
        AppColors.emergencyStrong,
      ),
      NiveauAlerteMeteo.pluie => (
        AppColors.amber.withValues(alpha: 0.18),
        AppColors.amber.withValues(alpha: 0.6),
        AppColors.amberText,
      ),
      NiveauAlerteMeteo.vigilance => (
        AppColors.amber.withValues(alpha: 0.12),
        AppColors.amber.withValues(alpha: 0.45),
        AppColors.amberText,
      ),
      _ => (
        Theme.of(context).colorScheme.primary.withValues(alpha: 0.10),
        Theme.of(context).colorScheme.primary.withValues(alpha: 0.25),
        Theme.of(context).colorScheme.onSurface,
      ),
    };

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      switchInCurve: Curves.easeOutCubic,
      child: Card(
        key: const ValueKey<String>('alerte-meteo'),
        elevation: 0,
        margin: EdgeInsets.zero,
        color: fond,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: bord),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Row(
            children: [
              Text(alerte.niveau.emoji, style: const TextStyle(fontSize: 24)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${alerte.niveau.libelle} — ${alerte.conseil}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Masquer',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () => setState(() => _ferme = true),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
