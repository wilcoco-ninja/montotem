import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/features/weather/application/weather_provider.dart';
import 'package:montotem/features/weather/data/weather_service.dart';

/// Météo réelle (Open-Meteo) pour la position du client, en pastille
/// repliable. Adossée à [WeatherProvider] : un seul timer pour toute
/// l'app (10 minutes, plus rechargement si déplacement > 3 km). Jamais de
/// valeur inventée : sans réseau ni donnée récente, la pastille affiche
/// « Météo indisponible » et un bouton pour réessayer.
class LiveWeatherChip extends StatefulWidget {
  const LiveWeatherChip({super.key, required this.position});

  final LatLng position;

  @override
  State<LiveWeatherChip> createState() => _LiveWeatherChipState();
}

class _LiveWeatherChipState extends State<LiveWeatherChip> {
  bool _open = false;

  @override
  void initState() {
    super.initState();
    context.read<WeatherProvider>().surveiller(
      widget.position.latitude,
      widget.position.longitude,
    );
  }

  @override
  void didUpdateWidget(LiveWeatherChip old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      context.read<WeatherProvider>().surveiller(
        widget.position.latitude,
        widget.position.longitude,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meteo = context.watch<WeatherProvider>();
    final w = meteo.actuelle;

    return Material(
      color: theme.colorScheme.surface.withValues(alpha: 0.96),
      elevation: 3,
      shadowColor: AppColors.navy.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: w == null
            ? () => context.read<WeatherProvider>().rafraichir()
            : () => setState(() => _open = !_open),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 180),
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: w == null ? _empty(meteo) : _content(w, meteo, theme),
          ),
        ),
      ),
    );
  }

  Widget _empty(WeatherProvider meteo) {
    final theme = Theme.of(context);
    if (meteo.chargement) {
      return const SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.cloud_off_rounded, size: 18),
        const SizedBox(width: 6),
        const Text('Météo indisponible', style: TextStyle(fontSize: 12)),
        const SizedBox(width: 4),
        Icon(Icons.refresh_rounded, size: 16, color: theme.colorScheme.primary),
      ],
    );
  }

  Widget _content(WeatherData w, WeatherProvider meteo, ThemeData theme) {
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.65);

    final head = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(w.conditionEmoji, style: const TextStyle(fontSize: 22)),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              w.temperatureString,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                height: 1.1,
              ),
            ),
            Text(w.description, style: TextStyle(fontSize: 11, color: muted)),
          ],
        ),
        const SizedBox(width: 6),
        if (meteo.chargement)
          const SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 1.6),
          )
        else
          Icon(
            _open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
            size: 18,
            color: muted,
          ),
      ],
    );

    if (!_open) return head;

    final wind = w.windCompass;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        head,
        const SizedBox(height: 8),
        _line(
          Icons.thermostat_rounded,
          'Ressenti ${w.feelsLike.round()}°C',
          AppColors.amber,
        ),
        _line(
          Icons.water_drop_outlined,
          'Humidité ${w.humidity} %',
          AppColors.navy,
        ),
        _line(
          Icons.air_rounded,
          'Vent ${w.windSpeedString}${wind == null ? '' : ' (du $wind)'}',
          AppColors.success,
        ),
        _line(
          Icons.umbrella_rounded,
          'Pluie (3 h) : ${meteo.previsions?.probaPluie3h ?? 0} %',
          AppColors.navy,
        ),
        if (w.isRaining || w.condition == WeatherCondition.stormy)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Chaussée glissante : prudence.',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }

  Widget _line(IconData icon, String text, Color color) => Padding(
    padding: const EdgeInsets.only(top: 3),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 6),
        Text(text, style: const TextStyle(fontSize: 12)),
      ],
    ),
  );
}
