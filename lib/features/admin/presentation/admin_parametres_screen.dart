// lib/features/admin/presentation/admin_parametres_screen.dart
//
// Paramètres opérationnels (contrôle backoffice) : règles du protocole
// nuit et contenus de divertissement léger (mini-sondages communautaires).
//
// - Mode nuit : les heures vivent dans `app_config` (clés
//   `nuit_debut_heure` / `nuit_fin_heure`, migration 20261203000002) et
//   s'écrivent via le RPC admin `admin_set_config` (migration 063, audit
//   trail automatique CONFIG_MODIFIEE). L'application les charge au
//   démarrage et `ModeNuit.regler` les applique à tout le protocole.
// - Sondages : création via `admin_sondage_creer` (désactive l'actif),
//   clôture via `admin_sondage_clore` ; le sondage visible côté client
//   provient du RPC `sondage_actuel` (F-32).
//
// Les blagues et devinettes restent volontairement hors ligne (contenu
// statique embarqué, zéro octet réseau en attente) : elles ne se gèrent
// pas depuis la console — ce choix est documenté dans l'écran.

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/state/machine_etats.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/app_theme.dart';
import 'package:montotem/core/utils/action_guard.dart';
import 'package:montotem/core/utils/app_request_timeout.dart';
import 'package:montotem/core/utils/user_error_message.dart';
import 'package:montotem/core/widgets/app_text_field.dart';
import 'package:montotem/core/widgets/app_ui.dart';

class AdminParametresScreen extends StatefulWidget {
  const AdminParametresScreen({super.key});

  @override
  State<AdminParametresScreen> createState() => _AdminParametresScreenState();
}

class _AdminParametresScreenState extends State<AdminParametresScreen> {
  final SupabaseClient _sb = Supabase.instance.client;
  final ActionGuard _nightSaveGuard = ActionGuard();
  final ActionGuard _pollCreateGuard = ActionGuard();
  final ActionGuard _pollCloseGuard = ActionGuard();

  // Mode nuit : valeurs chargées depuis app_config (défaut 21 – 5).
  int _debut = ModeNuit.debut;
  int _fin = ModeNuit.fin;
  bool _sauvegardeNuit = false;
  bool _chargementNuit = true;
  String? _erreurNuit;

  // Sondage actif (null = aucun).
  String? _sondageQuestion;
  List<String> _sondageOptions = const [];
  String? _sondageId;
  bool _chargementSondage = true;
  String? _erreurSondage;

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

  // — Mode nuit ---------------------------------------------------------------

  Future<void> _chargerNuit() async {
    if (mounted) {
      setState(() {
        _chargementNuit = true;
        _erreurNuit = null;
      });
    }
    try {
      final lignes = await _sb
          .from('app_config')
          .select('key, value_int')
          .inFilter('key', ['nuit_debut_heure', 'nuit_fin_heure'])
          .timeout(appRequestTimeout);
      if (!mounted) return;
      var debut = ModeNuit.debut;
      var fin = ModeNuit.fin;
      for (final l in lignes) {
        final v = (l['value_int'] as num?)?.toInt();
        if (v == null) continue;
        if (l['key'] == 'nuit_debut_heure') debut = v;
        if (l['key'] == 'nuit_fin_heure') fin = v;
      }
      if (mounted) {
        setState(() {
          _debut = debut;
          _fin = fin;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _erreurNuit =
              '${context.tr('adminDefaultsNotLoaded')}\n'
              '${messageErreurUtilisateur(context, error, source: 'AdminParametresNuit')}',
        );
      }
    } finally {
      if (mounted) setState(() => _chargementNuit = false);
    }
  }

  Future<void> _enregistrerNuit() async {
    if (!_nightSaveGuard.tryAcquire()) return;
    setState(() => _sauvegardeNuit = true);
    try {
      await _sb
          .rpc(
            'admin_set_config',
            params: {
              'p_key': 'nuit_debut_heure',
              'p_value_int': _debut,
              'p_note': 'Protocole nuit : heure de début (0-23)',
            },
          )
          .timeout(appRequestTimeout);
      await _sb
          .rpc(
            'admin_set_config',
            params: {
              'p_key': 'nuit_fin_heure',
              'p_value_int': _fin,
              'p_note': 'Protocole nuit : heure de fin (0-23)',
            },
          )
          .timeout(appRequestTimeout);
      ModeNuit.regler(_debut, _fin);
      if (!mounted) return;
      _msg(
        'Mode nuit enregistré ($_debut h – $_fin h). '
        'Appliqué aux applications au prochain démarrage.',
      );
    } catch (error) {
      if (mounted) {
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'AdminParametresNuit',
            ecriture: true,
          ),
        );
      }
    } finally {
      _nightSaveGuard.release();
      if (mounted) setState(() => _sauvegardeNuit = false);
    }
  }

  // — Sondages ----------------------------------------------------------------

  Future<void> _chargerSondage() async {
    if (mounted) {
      setState(() {
        _chargementSondage = true;
        _erreurSondage = null;
      });
    }
    try {
      final lignes = await _sb
          .from('fun_sondage')
          .select('id, question, actif, options:fun_sondage_option(libelle)')
          .order('created_at', ascending: false)
          .limit(1)
          .timeout(appRequestTimeout);
      if (!mounted) return;
      if (lignes.isEmpty) {
        setState(() {
          _sondageQuestion = null;
          _sondageOptions = const [];
          _sondageId = null;
          _chargementSondage = false;
          _erreurSondage = null;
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
        _erreurSondage = null;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _chargementSondage = false;
          _erreurSondage = messageErreurUtilisateur(
            context,
            error,
            source: 'AdminParametresSondage',
          );
        });
      }
    }
  }

  Future<void> _creerSondage() async {
    final q = _question.text.trim();
    final opts = _options
        .map((c) => c.text.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (q.length < 6) {
      _msg('La question doit faire au moins 6 caractères.');
      return;
    }
    if (opts.length < 2) {
      _msg('Renseignez au moins deux options.');
      return;
    }
    if (!_pollCreateGuard.tryAcquire()) return;
    setState(() => _creationSondage = true);
    try {
      await _sb
          .rpc(
            'admin_sondage_creer',
            params: {'p_question': q, 'p_options': opts},
          )
          .timeout(appRequestTimeout);
      _question.clear();
      for (final c in _options) {
        c.clear();
      }
      if (!mounted) return;
      _msg('Sondage publié : il s\'affiche chez les utilisateurs connectés.');
      await _chargerSondage();
    } catch (error) {
      if (mounted) {
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'AdminParametresSondage',
            ecriture: true,
          ),
        );
      }
    } finally {
      _pollCreateGuard.release();
      if (mounted) setState(() => _creationSondage = false);
    }
  }

  Future<void> _cloreSondage() async {
    final id = _sondageId;
    if (id == null || !_pollCloseGuard.tryAcquire()) return;
    try {
      await _sb
          .rpc('admin_sondage_clore', params: {'p_id': id})
          .timeout(appRequestTimeout);
      if (!mounted) return;
      _msg('Sondage clôturé.');
      await _chargerSondage();
    } catch (error) {
      if (mounted) {
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'AdminParametresCloture',
            ecriture: true,
          ),
        );
      }
    } finally {
      _pollCloseGuard.release();
    }
  }

  // — UI ----------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Paramètres opérationnels')),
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
                    'Blagues et devinettes sont embarquées dans l\'application '
                    'et fonctionnent hors ligne : elles ne se modifient pas '
                    'ici. Chaque changement de paramètre est consigné dans le '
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
          const Row(
            children: [
              Icon(Icons.dark_mode_rounded, color: AppTheme.primaryColor),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Protocole nuit',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_chargementNuit)
            const Center(child: CircularProgressIndicator())
          else if (_erreurNuit != null)
            ErrorState(message: _erreurNuit!, onRetry: _chargerNuit)
          else ...[
            Text(
              'actuel : $_debut h – $_fin h',
              style: TextStyle(
                fontSize: 13,
                color: context.textSecondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Fenêtre active (elle couvre normalement minuit) : pendant ces '
              'heures, la position peut être partagée en direct, le SOS '
              'démarre d\'un geste et seuls les dépanneurs vérifiés sont '
              'proposés.',
              style: TextStyle(fontSize: 14, color: context.textSecondary),
            ),
            const SizedBox(height: 14),
            _selecteurHeure('Heure de début', _debut, (v) => _debut = v),
            const SizedBox(height: 10),
            _selecteurHeure('Heure de fin', _fin, (v) => _fin = v),
            const SizedBox(height: 14),
            AppButton(
              label: 'Enregistrer les règles du mode nuit',
              icon: Icons.save_outlined,
              loading: _sauvegardeNuit,
              onPressed: _enregistrerNuit,
            ),
          ],
        ],
      ),
    );
  }

  Widget _selecteurHeure(String libelle, int valeur, ValueChanged<int> onPick) {
    return Row(
      children: [
        Expanded(child: Text(libelle, style: const TextStyle(fontSize: 15))),
        IconButton(
          tooltip: 'Une heure plus tôt',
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
          else if (_erreurSondage != null)
            ErrorState(message: _erreurSondage!, onRetry: _chargerSondage)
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
              label: 'Clôturer ce sondage',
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
            label: 'Question (6 à 200 caractères)',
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
