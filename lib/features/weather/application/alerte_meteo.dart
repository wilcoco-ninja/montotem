import 'package:montotem/features/weather/data/weather_service.dart';

/// Quatre niveaux d'alerte météo, du plus calme au plus urgent.
enum NiveauAlerteMeteo {
  /// Beau temps : rien à signaler, on peut rouler serein.
  beauTemps(1),

  /// Vigilance : chaleur à partir de 35 °C ou vent à partir de 40 km/h.
  vigilance(2),

  /// Pluie : en cours, ou très probable dans les 3 prochaines heures.
  pluie(3),

  /// Orage : en cours ou annoncé — le niveau le plus urgent.
  orage(4);

  const NiveauAlerteMeteo(this.niveau);

  /// 1 (calme) à 4 (urgent) : permet à l'interface de graduer les couleurs.
  final int niveau;

  String get libelle => switch (this) {
    NiveauAlerteMeteo.beauTemps => 'Beau temps',
    NiveauAlerteMeteo.vigilance => 'Vigilance',
    NiveauAlerteMeteo.pluie => 'Pluie',
    NiveauAlerteMeteo.orage => 'Orage',
  };

  String get emoji => switch (this) {
    NiveauAlerteMeteo.beauTemps => '☀️',
    NiveauAlerteMeteo.vigilance => '🥵',
    NiveauAlerteMeteo.pluie => '🌧️',
    NiveauAlerteMeteo.orage => '⛈️',
  };
}

/// Interprétation prête à afficher : un niveau et UN conseil court.
class AlerteMeteo {
  const AlerteMeteo({required this.niveau, required this.conseil});

  final NiveauAlerteMeteo niveau;
  final String conseil;
}

/// Seuils demandés par le cahier des charges.
const double kSeuilChaleurC = 35;
const double kSeuilVentKmh = 40;

/// Interprète des données RÉELLES (Open-Meteo) en alerte à 4 niveaux.
/// N'invente jamais de valeur : si les données manquent, l'appelant doit
/// afficher « Météo indisponible » plutôt que d'appeler cette fonction.
AlerteMeteo interpreterMeteo(WeatherData actuelle, PrevisionMeteo? previsions) {
  final orage =
      actuelle.condition == WeatherCondition.stormy ||
      (previsions?.orageProche ?? false);
  if (orage) {
    return const AlerteMeteo(
      niveau: NiveauAlerteMeteo.orage,
      conseil: 'Orage en approche : abritez-vous, la route attendra.',
    );
  }

  final pluieMaintenant =
      actuelle.condition == WeatherCondition.rainy ||
      actuelle.precipitation > 0;
  final probaPluie3h = previsions?.probaPluie3h ?? 0;
  if (pluieMaintenant || probaPluie3h >= 50) {
    return AlerteMeteo(
      niveau: NiveauAlerteMeteo.pluie,
      conseil: pluieMaintenant
          ? 'Il pleut : chaussée glissante, prévoyez un parapluie.'
          : 'Pluie probable à $probaPluie3h % dans les 3 h : parapluie conseillé.',
    );
  }

  final chaleur = actuelle.temperature >= kSeuilChaleurC;
  final vent = actuelle.windSpeed >= kSeuilVentKmh;
  if (chaleur || vent) {
    return AlerteMeteo(
      niveau: NiveauAlerteMeteo.vigilance,
      conseil: chaleur
          ? 'Très chaud (${actuelle.temperature.round()} °C) : buvez de '
                "l'eau, évitez le plein soleil."
          : 'Vent fort (${actuelle.windSpeed.round()} km/h) : prudence '
                'sur la route.',
    );
  }

  return const AlerteMeteo(
    niveau: NiveauAlerteMeteo.beauTemps,
    conseil: 'Beau temps : parfait pour rouler.',
  );
}
