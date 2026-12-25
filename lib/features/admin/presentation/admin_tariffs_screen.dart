import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/widgets/app_text_field.dart';
import 'package:montotem/core/widgets/metier_icon.dart';
import 'package:montotem/core/widgets/transport_asset_image.dart';
import 'package:montotem/core/utils/user_error_message.dart';
import 'package:montotem/core/utils/action_guard.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/admin/data/admin_request_timeout.dart';

/// Poste de travail admin « Tarifs & prix ».
///
/// Tous les tarifs kilométriques de l'application sont modifiables ici :
///   - Courses : base + FCFA/km pour Zémidjan, Cloboto, Kloboto ;
///   - Dépannage : déplacement express (véhicule de travail) et remorquage.
///
/// Les valeurs vivent dans `app_config` ; le serveur les utilise pour
/// recalculer le prix minimum des courses (create_ride) et les devis SOS
/// (sos_match_providers). L'écriture est réservée au super_admin (RLS).
class AdminTariffsScreen extends StatefulWidget {
  const AdminTariffsScreen({super.key});

  @override
  State<AdminTariffsScreen> createState() => _AdminTariffsScreenState();
}

class _TarifField {
  _TarifField(this.key, this.label, this.helper, this.icon);

  final String key;
  final String label;
  final String helper;
  final Widget icon;
  final TextEditingController controller = TextEditingController();
}

class _AdminTariffsScreenState extends State<AdminTariffsScreen> {
  SupabaseClient get _sb => Supabase.instance.client;

  late final List<_TarifField> _champs = [
    // Courses — transport.
    _TarifField(
      'ride_zemidjan_base_fcfa',
      'Zémidjan — départ (FCFA)',
      'Prix de départ de la course',
      const TransportAssetImage(
        code: 'ZEM_MOTO',
        semanticLabel: 'Zémidjan',
        size: 22,
        fallbackIcon: Icons.two_wheeler_rounded,
      ),
    ),
    _TarifField(
      'ride_zemidjan_per_km_fcfa',
      'Zémidjan — par km (FCFA/km)',
      'Officiel : 150 FCFA/km',
      const Icon(Icons.speed_rounded, size: 22),
    ),
    _TarifField(
      'ride_cloboto_base_fcfa',
      'Cloboto — départ (FCFA)',
      'Prix de départ de la course',
      const TransportAssetImage(
        code: 'CLOBOTO_PAX',
        semanticLabel: 'Cloboto',
        size: 22,
        fallbackIcon: Icons.electric_rickshaw_rounded,
      ),
    ),
    _TarifField(
      'ride_cloboto_per_km_fcfa',
      'Cloboto — par km (FCFA/km)',
      'Officiel : 200 FCFA/km',
      const Icon(Icons.speed_rounded, size: 22),
    ),
    _TarifField(
      'ride_kloboto_base_fcfa',
      'Kloboto — départ (FCFA)',
      'Prix de départ de la course',
      const TransportAssetImage(
        code: 'KLOBOTO_FRET',
        semanticLabel: 'Kloboto',
        size: 22,
        fallbackIcon: Icons.local_shipping_rounded,
      ),
    ),
    _TarifField(
      'ride_kloboto_per_km_fcfa',
      'Kloboto — par km (FCFA/km)',
      'Officiel : 300 FCFA/km',
      const Icon(Icons.speed_rounded, size: 22),
    ),
    // Déplacement des prestataires (selon le type d'atelier).
    _TarifField(
      'deplacement_atelier_fcfa_km',
      'Atelier / technicien ambulant — par km (FCFA/km)',
      'Mécanicien, vulcanisateur, électricien avec véhicule de travail : '
          '100 FCFA/km',
      const SizedBox(
        width: 48,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            MetierIcon('Mécanicien', size: 14),
            MetierIcon('Vulcanisateur pneu', size: 14),
            MetierIcon('Électricien auto & moto', size: 14),
          ],
        ),
      ),
    ),
    _TarifField(
      'deplacement_garage_fcfa_km',
      'Service garage — par km (FCFA/km)',
      'Déplacement du service garage : 150 FCFA/km',
      const MetierIcon('Service garage', size: 22),
    ),
    _TarifField(
      'deplacement_station_fcfa_km',
      'Station essence / carburant — par km (FCFA/km)',
      'Livraison de carburant : 100 FCFA/km',
      const MetierIcon("Station d'essence", size: 22),
    ),
    // SOS express & remorquage.
    _TarifField(
      'sos_deplacement_express_fcfa_km',
      'Déplacement express SOS — par km (FCFA/km)',
      'Prestataire express SOS : 100 FCFA/km',
      const Icon(Icons.sos_rounded, size: 22),
    ),
    _TarifField(
      'sos_remorquage_fcfa_km',
      'Remorquage — par km (FCFA/km)',
      'Dépanneuse pour voitures et véhicules bloqués : 400 FCFA/km',
      const MetierIcon('Dépanneuse / Remorquage', size: 22),
    ),
  ];

  bool _chargement = true;
  bool _enregistrement = false;
  String? _erreur;
  final ActionGuard _saveGuard = ActionGuard();

  @override
  void initState() {
    super.initState();
    _charger();
  }

  @override
  void dispose() {
    for (final c in _champs) {
      c.controller.dispose();
    }
    super.dispose();
  }

  Future<void> _charger() async {
    setState(() {
      _chargement = true;
      _erreur = null;
    });
    try {
      final rows = await _sb
          .from('app_config')
          .select('key, value_int')
          .inFilter('key', _champs.map((c) => c.key).toList(growable: false))
          .timeout(adminRequestTimeout);
      final valeurs = <String, int>{};
      for (final row in (rows as List)) {
        final k = '${row['key']}';
        final v = (row['value_int'] as num?)?.toInt();
        if (v != null) valeurs[k] = v;
      }
      if (!mounted) return;
      setState(() {
        for (final c in _champs) {
          final v = valeurs[c.key];
          c.controller.text = v == null ? '' : '$v';
        }
        _chargement = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _erreur = messageErreurUtilisateur(
          context,
          error,
          source: 'AdminTariffs',
        );
        _chargement = false;
      });
    }
  }

  Future<void> _enregistrer() async {
    if (!_saveGuard.tryAcquire()) return;
    setState(() {
      _enregistrement = true;
      _erreur = null;
    });
    try {
      final cles = <MapEntry<String, int>>[];
      for (final c in _champs) {
        final v = int.tryParse(c.controller.text.trim());
        if (v == null || v < 0 || v > 1000000) continue;
        cles.add(MapEntry(c.key, v));
      }
      for (final cle in cles) {
        await _sb
            .rpc(
              'admin_set_config',
              params: {
                'p_key': cle.key,
                'p_value_int': cle.value,
                'p_note': null,
              },
            )
            .timeout(adminRequestTimeout);
      }
      if (!mounted) return;
      setState(() => _enregistrement = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tarifs enregistrés. Appliqués immédiatement.'),
        ),
      );
    } on PostgrestException catch (error) {
      if (!mounted) return;
      setState(() => _enregistrement = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.message.contains('row-level security') ||
                    error.message.contains('permission')
                ? 'Enregistrement refusé : seul le super_admin peut modifier '
                      'les tarifs.'
                : messageErreurUtilisateur(
                    context,
                    error,
                    source: 'AdminTariffsWrite',
                    ecriture: true,
                  ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _enregistrement = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            messageErreurUtilisateur(
              context,
              error,
              source: 'AdminTariffsWrite',
              ecriture: true,
            ),
          ),
        ),
      );
    } finally {
      _saveGuard.release();
      if (mounted) setState(() => _enregistrement = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Tarifs & prix')),
      body: _chargement
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(16),
              child: ContentWidth(
                maxWidth: 640,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_erreur != null) ...[
                      Text(
                        _erreur!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    const SectionTitle('Courses (transport)'),
                    for (final c in _champs.sublist(0, 6))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: AppTextField(
                          label: c.label,
                          helper: c.helper,
                          leadingWidget: c.icon,
                          controller: c.controller,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                    const SectionTitle('Déplacement des prestataires'),
                    Text(
                      'Le client paie toujours le déplacement du '
                      'prestataire. Le tarif au kilomètre dépend du type '
                      'd\'atelier.',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final c in _champs.sublist(6, 9))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: AppTextField(
                          label: c.label,
                          helper: c.helper,
                          leadingWidget: c.icon,
                          controller: c.controller,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                    const SectionTitle('SOS express & remorquage'),
                    for (final c in _champs.sublist(9))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: AppTextField(
                          label: c.label,
                          helper: c.helper,
                          leadingWidget: c.icon,
                          controller: c.controller,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                    Text(
                      'Le serveur recalcule le prix minimum de chaque course '
                      '(départ + FCFA/km × distance) et les devis de '
                      'dépannage avec ces valeurs. Les changements sont '
                      'immédiats, sans recompiler l\'application.',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),
                    AppButton(
                      label: 'Enregistrer les tarifs',
                      icon: Icons.save_outlined,
                      loading: _enregistrement,
                      onPressed: _enregistrer,
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
