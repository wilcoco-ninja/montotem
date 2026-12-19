// lib/features/admin/presentation/admin_parametres_screen.dart
//
// ParamÃ¨tres opÃ©rationnels (contrÃ´le backoffice) : rÃ¨gles du protocole
// nuit et contenus de divertissement lÃ©ger (mini-sondages communautaires).
//
// - Mode nuit : les heures vivent dans `app_config` (clÃ©s
//   `nuit_debut_heure` / `nuit_fin_heure`, migration 20261203000002) et
//   s'Ã©crivent via le RPC admin `admin_set_config` (migration 063, audit
//   trail automatique CONFIG_MODIFIEE). L'application les charge au
//   dÃ©marrage et `ModeNuit.regler` les applique Ã  tout le protocole.
// - Sondages : crÃ©ation via `admin_sondage_creer` (dÃ©sactive l'actif),
//   clÃ´ture via `admin_sondage_clore` ; le sondage visible cÃ´tÃ© client
//   provient du RPC `sondage_actuel` (F-32).
//
// Les blagues et devinettes restent volontairement hors ligne (contenu
// statique embarquÃ©, zÃ©ro octet rÃ©seau en attente) : elles ne se gÃ¨rent
// pas depuis la console â€” ce choix est documentÃ© dans l'Ã©cran.

import 'dart:developer' as developer;

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/state/machine_etats.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/app_theme.dart';
import 'package:montotem/core/widgets/app_text_field.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/admin/data/admin_request_timeout.dart';

class AdminParametresScreen extends StatefulWidget {
  const AdminParametresScreen({super.key});

  @override
  State<AdminParametresScreen> createState() => _AdminParametresScreenState();
}

class _AdminParametresScreenState extends State<AdminParametresScreen> {
  final SupabaseClient _sb = Supabase.instance.client;

  // Mode nuit : valeurs chargÃ©es depuis app_config (dÃ©faut 21 â€“ 5).
  int _debut = ModeNuit.debut;
  int _fin = ModeNuit.fin;
  bool _sauvegardeNuit = false;

  // Sondage actif (null = aucun).
  String? _sondageQuestion;
  List<String> _sondageOptions = const [];
  String? _sondageId;
  bool _chargementSondage = true;

  final TextEditingController _question = TextEditingController();
  final List<TextEditingController> _options = [
    TextEditingController(),
    TextEditingController(),
    TextEditingController(),
  ];
  bool _creationSondage = false;

  @override
  void initState() {
    super.initState();
    _chargerNuit();
    _chargerSondage();
  }

  @override
  void dispose() {
    _question.dispose();
    for (final c in _options) {
      c.dispose();
    }
    super.dispose();
  }

  void _msg(String m) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(m),
      duration: const Duration(seconds: 4),
      behavior: SnackBarBehavior.floating,
    ),
  );

  // â€” Mode nuit ---------------------------------------------------------------

  Future<void> _chargerNuit() async {
    try {
      final lignes = await _sb
          .from('app_config')
          .select('key, value_int')
          .inFilter('key', ['nuit_debut_heure', 'nuit_fin_heure'])
          .timeout(adminRequestTimeout);
      if (!mounted) return;
      for (final l in lignes) {
        final v = (l['value_int'] as num?)?.toInt();
        if (v == null) continue;
        if (l['key'] == 'nuit_debut_heure') _debut = v;
        if (l['key'] == 'nuit_fin_heure') _fin = v;
      }
      if (mounted) setState(() {});
    } catch (e, stackTrace) {
      // Silencieux : les dÃ©fauts s'affichent.
      developer.log(
        'Lecture des paramÃ¨tres du protocole nuit impossible',
        error: e,
        stackTrace: stackTrace,
        name: 'AdminParametresScreen',
      );
    }
  }

  Future<void> _enregistrerNuit() async {
    setState(() => _sauvegardeNuit = true);
    try {
      await _sb
          .rpc(
            'admin_set_config',
            params: {
              'p_key': 'nuit_debut_heure',
              'p_value_int': _debut,
              'p_note': 'Protocole nuit : heure de dÃ©but (0-23)',
            },
          )
          .timeout(adminRequestTimeout);
      await _sb
          .rpc(
            'admin_set_config',
            params: {
              'p_key': 'nuit_fin_heure',
              'p_value_int': _fin,
              'p_note': 'Protocole nuit : heure de fin (0-23)',
            },
          )
          .timeout(adminRequestTimeout);
      ModeNuit.regler(_debut, _fin);
      if (!mounted) return;
      _msg(
        'Mode nuit enregistrÃ© ($_debut h â€“ $_fin h). '
        'AppliquÃ© aux applications au prochain dÃ©marrage.',
      );
    } catch (e) {
      if (mounted) _msg('Enregistrement impossible : $e');
    } finally {
      if (mounted) setState(() => _sauvegardeNuit = false);
    }
  }

  // â€” Sondages ----------------------------------------------------------------

  Future<void> _chargerSondage() async {
    setState(() => _chargementSondage = true);
    try {
      final lignes = await _sb
          .from('fun_sondage')
          .select('id, question, actif, options:fun_sondage_option(libelle)')
          .order('created_at', ascending: false)
          .limit(1)
          .timeout(adminRequestTimeout);
      if (!mounted) return;
      if (lignes.isEmpty) {
        setState(() {
          _sondageQuestion = null;
          _sondageOptions = const [];
          _sondageId = null;
          _chargementSondage = false;
        });
        return;
      }
      final l = Map<String, dynamic>.from(lignes.first);
      final opts = (l['options'] as List? ?? const [])
          .map((o) => '${Map<String, dynamic>.from(o as Map)['libelle'] ?? ''}')
          .where((s) => s.isNotEmpty)
          .toList();
      setState(() {
        _sondageQuestion = (l['question'] as String?) ?? '';
        _sondageOptions = opts;
        _sondageId = l['id'] == null ? null : '${l['id']}';
        _chargementSondage = false;
      });
    } catch (e, stackTrace) {
      if (mounted) setState(() => _chargementSondage = false);
      developer.log(
        'Lecture du sondage admin impossible',
        error: e,
        stackTrace: stackTrace,
        name: 'AdminParametresScreen',
      );
    }
  }

  Future<void> _creerSondage() async {
    final q = _question.text.trim();
    final opts = _options
        .map((c) => c.text.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (q.length < 6) {
      _msg('La question doit faire au moins 6 caractÃ¨res.');
      return;
    }
    if (opts.length < 2) {
      _msg('Renseignez au moins deux options.');
      return;
    }
    setState(() => _creationSondage = true);
    try {
      await _sb
          .rpc(
            'admin_sondage_creer',
            params: {'p_question': q, 'p_options': opts},
          )
          .timeout(adminRequestTimeout);
      _question.clear();
      for (final c in _options) {
        c.clear();
      }
      if (!mounted) return;
      _msg('Sondage publiÃ© : il s\'affiche chez les utilisateurs connectÃ©s.');
      await _chargerSondage();
    } catch (e) {
      if (mounted) _msg('Publication impossible : $e');
    } finally {
      if (mounted) setState(() => _creationSondage = false);
    }
  }

  Future<void> _cloreSondage() async {
    final id = _sondageId;
    if (id == null) return;
    try {
      await _sb
          .rpc('admin_sondage_clore', params: {'p_id': id})
          .timeout(adminRequestTimeout);
      if (!mounted) return;
      _msg('Sondage clÃ´turÃ©.');
      await _chargerSondage();
    } catch (e) {
      if (mounted) _msg('ClÃ´ture impossible : $e');
    }
  }

  // â€” UI ----------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ParamÃ¨tres opÃ©rationnels')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _carteNuit(),
          const SizedBox(height: 16),
          _carteSondage(),
          const SizedBox(height: 16),
          SoftCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 20,
                  color: context.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Blagues et devinettes sont embarquÃ©es dans l\'application '
                    'et fonctionnent hors ligne : elles ne se modifient pas '
                    'ici. Chaque changement de paramÃ¨tre est consignÃ© dans le '
                    'journal d\'audit (admin_audit_log).',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: context.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _carteNuit() {
    return SoftCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.dark_mode_rounded, color: AppTheme.primaryColor),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Protocole nuit',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                'actuel : ${ModeNuit.debut} h â€“ ${ModeNuit.fin} h',
                style: TextStyle(
                  fontSize: 13,
                  color: context.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'FenÃªtre active (elle couvre normalement minuit) : pendant ces '
            'heures, la position peut Ãªtre partagÃ©e en direct, le SOS '
            'dÃ©marre d\'un geste et seuls les dÃ©panneurs vÃ©rifiÃ©s sont '
            'proposÃ©s.',
            style: TextStyle(fontSize: 14, color: context.textSecondary),
          ),
          const SizedBox(height: 14),
          _selecteurHeure('Heure de dÃ©but', _debut, (v) => _debut = v),
          const SizedBox(height: 10),
          _selecteurHeure('Heure de fin', _fin, (v) => _fin = v),
          const SizedBox(height: 14),
          AppButton(
            label: 'Enregistrer les rÃ¨gles du mode nuit',
            icon: Icons.save_outlined,
            loading: _sauvegardeNuit,
            onPressed: _enregistrerNuit,
          ),
        ],
      ),
    );
  }

  Widget _selecteurHeure(String libelle, int valeur, ValueChanged<int> onPick) {
    return Row(
      children: [
        Expanded(child: Text(libelle, style: const TextStyle(fontSize: 15))),
        IconButton(
          tooltip: 'Une heure plus tÃ´t',
          icon: const Icon(Icons.remove_circle_outline_rounded),
          onPressed: valeur <= 0
              ? null
              : () => setState(() => onPick(valeur - 1)),
        ),
        Text(
          '$valeur h',
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        IconButton(
          tooltip: 'Une heure plus tard',
          icon: const Icon(Icons.add_circle_outline_rounded),
          onPressed: valeur >= 23
              ? null
              : () => setState(() => onPick(valeur + 1)),
        ),
      ],
    );
  }

  Widget _carteSondage() {
    return SoftCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.poll_rounded, color: AppTheme.primaryColor),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Mini-sondage communautaire',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_chargementSondage)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_sondageQuestion == null)
            Text(
              'Aucun sondage pour le moment.',
              style: TextStyle(fontSize: 14, color: context.textSecondary),
            )
          else ...[
            Text(
              _sondageQuestion!,
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final o in _sondageOptions)
                  StatusPill(
                    label: o,
                    color: context.textSecondary,
                    icon: Icons.radio_button_checked_rounded,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            AppButton(
              label: 'ClÃ´turer ce sondage',
              icon: Icons.lock_outline_rounded,
              variant: AppButtonVariant.secondary,
              onPressed: _cloreSondage,
            ),
          ],
          const Divider(height: 28),
          const Text(
            'Publier un nouveau sondage',
            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          AppTextField(
            label: 'Question (6 Ã  200 caractÃ¨res)',
            icon: Icons.help_outline_rounded,
            controller: _question,
            maxLength: 200,
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < _options.length; i++) ...[
            AppTextField(
              label: 'Option ${i + 1}',
              icon: Icons.check_box_outline_blank_rounded,
              controller: _options[i],
              maxLength: 80,
            ),
            const SizedBox(height: 8),
          ],
          AppButton(
            label: 'Publier le sondage',
            icon: Icons.campaign_rounded,
            loading: _creationSondage,
            onPressed: _creerSondage,
          ),
        ],
      ),
    );
  }
}
