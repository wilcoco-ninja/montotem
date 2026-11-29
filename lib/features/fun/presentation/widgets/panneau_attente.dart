import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/features/fun/domain/rire_data.dart';
import 'package:montotem/features/weather/application/weather_provider.dart';

/// Clé de mémorisation locale des éléments déjà montrés (hors-ligne).
const String _cleVus = 'fun_attente_vus';

/// Nombre maximal d'identifiants conservés : au-delà, on purge les plus
/// anciens pour ne pas gonfler le stockage local.
const int _maxVus = 200;

/// Panneau d'attente du client : météo réelle à côté de l'ETA (sans la
/// masquer) + blagues et devinettes GRATUITES, tous publics, références
/// locales (zémidjan, cloboto, panne, route). Catalogue 100 % local :
/// fonctionne hors-ligne. Boutons « Voir la réponse » et « Suivante » ;
/// jamais deux fois le même élément de suite. Extension ultérieure
/// possible par table Supabase sans changer l'interface.
class PanneauAttente extends StatefulWidget {
  const PanneauAttente({super.key, this.position});

  /// Position du client (départ de la course, point de la mission) : sert
  /// à la météo. Null : le panneau reste utilisable, la météo affiche
  /// alors « Météo indisponible » tant qu'aucune position n'est connue.
  final LatLng? position;

  @override
  State<PanneauAttente> createState() => _PanneauAttenteState();
}

class _PanneauAttenteState extends State<PanneauAttente> {
  ItemRire? _item;
  String? _dernierId;
  bool _revele = false;
  final List<String> _vus = <String>[];
  bool _charge = false;

  @override
  void initState() {
    super.initState();
    _declarerPosition();
    _demarrer();
  }

  @override
  void didUpdateWidget(covariant PanneauAttente oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.position != widget.position) _declarerPosition();
  }

  void _declarerPosition() {
    final pos = widget.position;
    if (pos == null) return;
    context.read<WeatherProvider>().surveiller(pos.latitude, pos.longitude);
  }

  Future<void> _demarrer() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _vus
        ..clear()
        ..addAll(prefs.getStringList(_cleVus) ?? <String>[]);
      _suivant();
      _charge = true;
    });
  }

  Future<void> _memoriserVus(List<String> vus) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_cleVus, vus);
  }

  /// Passe à l'élément suivant : jamais le même deux fois de suite,
  /// priorité aux éléments non encore vus (catalogue local, hors-ligne).
  void _suivant() {
    final item = tirerItem(dernierId: _dernierId, vus: _vus.toSet());
    _item = item;
    _dernierId = item.id;
    _revele = false;
    _vus.add(item.id);
    while (_vus.length > _maxVus) {
      _vus.removeAt(0);
    }
    unawaited(_memoriserVus(_vus));
  }

  void _elementSuivant() {
    setState(_suivant);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final item = _item;

    return Card(
      elevation: 0,
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.85),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _bandeauMeteo(context),
            const SizedBox(height: 12),
            if (!_charge || item == null)
              const SizedBox(
                height: 40,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else ...[
              Row(
                children: [
                  const Text('🎭', style: TextStyle(fontSize: 20)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${item.etiquette} · ${item.categorie}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                item.avant,
                style: const TextStyle(fontSize: 15, height: 1.35),
              ),
              if (_revele) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.gold.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.type == RireType.devinette
                            ? 'La réponse :'
                            : 'La chute :',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.reponse,
                        style: const TextStyle(fontSize: 14, height: 1.3),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _revele
                          ? null
                          : () => setState(() => _revele = true),
                      child: const Text('Voir la réponse'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _elementSuivant,
                      child: const Text('Suivante'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Ligne météo : données RÉELLES uniquement. En échec réseau :
  /// « Météo indisponible », jamais de valeur inventée.
  Widget _bandeauMeteo(BuildContext context) {
    final meteo = context.watch<WeatherProvider>();
    final w = meteo.actuelle;
    final alerte = meteo.alerte;
    final muted = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.65);

    if (w == null) {
      return Row(
        children: [
          const Icon(Icons.cloud_off_rounded, size: 18),
          const SizedBox(width: 8),
          Text(
            meteo.chargement ? 'Météo…' : 'Météo indisponible',
            style: TextStyle(fontSize: 13, color: muted),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(w.conditionEmoji, style: const TextStyle(fontSize: 20)),
            const SizedBox(width: 8),
            Text(
              '${w.temperatureString} · ${w.description}',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            const SizedBox(width: 8),
            Text(
              'Vent ${w.windSpeedString}',
              style: TextStyle(fontSize: 12.5, color: muted),
            ),
          ],
        ),
        if (alerte != null && alerte.niveau.niveau >= 2) ...[
          const SizedBox(height: 4),
          Text(
            '${alerte.niveau.emoji} ${alerte.conseil}',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.amberText,
            ),
          ),
        ],
      ],
    );
  }
}
