import 'package:intl/intl.dart' show DateFormat;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/widgets/app_button.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/admin/data/admin_partenaires_service.dart';

/// Poste « Responsable Partenaires » — propositions de référentiel (R5.3).
///
/// Un prestataire propose un métier, une compétence, un diplôme ou un type de
/// véhicule absent de la liste (R3) ; l'admin tranche ici :
/// - ACCEPTER : l'entrée est créée dans le référentiel par une RPC auditée
///   (admin_accepter_proposition) — le code est dérivé du libellé côté serveur ;
/// - REFUSER : motif obligatoire (admin_traiter_proposition, R2) ;
/// - FUSIONNER : le libellé proposé devient un alias d'une entrée existante
///   (admin_fusionner_proposition) — jamais de doublon créé.
/// Chaque décision est auditées côté serveur (admin_audit_log).
class AdminPropositionsScreen extends StatefulWidget {
  const AdminPropositionsScreen({super.key, this.service});

  /// Injection pour les tests — production : [AdminPartenairesService()].
  final AdminPartenairesService? service;

  @override
  State<AdminPropositionsScreen> createState() =>
      _AdminPropositionsScreenState();
}

class _AdminPropositionsScreenState extends State<AdminPropositionsScreen> {
  late final AdminPartenairesService _service =
      widget.service ?? AdminPartenairesService();

  final DateFormat _dateFormat = DateFormat('dd/MM/yyyy à HH:mm');

  final bool _traiteesAussi = false;

  List<PropositionReferentiel> _propositions = const [];
  bool _chargement = true;
  bool _actionEnCours = false;
  String? _erreur;

  /// Actualisation automatique (plus aucun bouton Actualiser).
  Timer? _rafraichissement;

  @override
  void initState() {
    super.initState();
    _charger();
    _rafraichissement = Timer.periodic(
      const Duration(seconds: 60),
      (_) => unawaited(_charger(silencieux: true)),
    );
  }

  @override
  void dispose() {
    _rafraichissement?.cancel();
    super.dispose();
  }

  Future<void> _charger({bool silencieux = false}) async {
    if (!mounted) return;
    setState(() {
      if (!silencieux) _chargement = true;
      _erreur = null;
    });
    try {
      final props = await _service.chargerPropositions(
        enAttenteSeulement: !_traiteesAussi,
      );
      if (!mounted) return;
      setState(() {
        _propositions = props;
        _chargement = false;
      });
    } on AdminPartenairesException catch (e) {
      if (!mounted) return;
      setState(() {
        _erreur = e.message;
        _chargement = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _erreur = 'Connexion impossible. Vérifiez votre réseau et réessayez.';
        _chargement = false;
      });
    }
  }

  void _afficherMessage(String message, {bool erreur = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: erreur ? AppColors.emergencyStrong : null,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Accepter — création dans le référentiel (RPC auditée).
  // ---------------------------------------------------------------------------
  Future<void> _accepter(PropositionReferentiel prop) async {
    final confirme = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Accepter cette proposition ?'),
        content: Text(
          '« ${prop.libelle} » sera ajoutée au référentiel comme '
          '${prop.typeLibelle.toLowerCase()}, avec un code dérivé du libellé. '
          'Cette action est enregistrée dans le journal d\u2019audit.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Accepter et créer'),
          ),
        ],
      ),
    );

    if (confirme != true || !mounted) return;
    setState(() => _actionEnCours = true);
    try {
      final cree = await _service.accepterProposition(prop.id);
      _afficherMessage('Créé dans le référentiel : $cree');
      await _charger(silencieux: true);
    } on AdminPartenairesException catch (e) {
      _afficherMessage(e.message, erreur: true);
    } catch (_) {
      _afficherMessage(
        'Connexion impossible. Vérifiez votre réseau et réessayez.',
        erreur: true,
      );
    } finally {
      if (mounted) setState(() => _actionEnCours = false);
    }
  }

  // ---------------------------------------------------------------------------
  // Refuser — motif OBLIGATOIRE (contrôlé côté serveur ET côté client).
  // ---------------------------------------------------------------------------
  Future<void> _refuser(PropositionReferentiel prop) async {
    final motif = await showDialog<String>(
      context: context,
      builder: (context) => const _DialogueRefus(),
    );

    if (motif == null || motif.trim().isEmpty || !mounted) return;
    setState(() => _actionEnCours = true);
    try {
      await _service.refuserProposition(prop.id, motif.trim());
      _afficherMessage('Proposition refusée (motif enregistré).');
      await _charger(silencieux: true);
    } on AdminPartenairesException catch (e) {
      _afficherMessage(e.message, erreur: true);
    } catch (_) {
      _afficherMessage(
        'Connexion impossible. Vérifiez votre réseau et réessayez.',
        erreur: true,
      );
    } finally {
      if (mounted) setState(() => _actionEnCours = false);
    }
  }

  // ---------------------------------------------------------------------------
  // Fusionner avec un alias — cible choisie parmi le référentiel EXISTANT.
  // ---------------------------------------------------------------------------
  Future<void> _fusionner(PropositionReferentiel prop) async {
    List<EntreeReferentiel> cibles;
    try {
      cibles = await _service.chargerCiblesFusion(prop.type);
    } on AdminPartenairesException catch (e) {
      _afficherMessage(e.message, erreur: true);
      return;
    } catch (_) {
      _afficherMessage(
        'Connexion impossible. Vérifiez votre réseau et réessayez.',
        erreur: true,
      );
      return;
    }

    if (!mounted) return;
    if (cibles.isEmpty) {
      _afficherMessage(
        'Aucune entrée existante de ce type : acceptez la proposition ou '
        'ajoutez d\u2019abord une entrée dans le référentiel.',
        erreur: true,
      );
      return;
    }

    final cible = await showDialog<EntreeReferentiel>(
      context: context,
      builder: (context) => _DialogueFusion(cibles: cibles),
    );

    if (cible == null || !mounted) return;
    setState(() => _actionEnCours = true);
    try {
      final fusion = await _service.fusionnerProposition(prop.id, cible.code);
      _afficherMessage('Proposition fusionnée avec : $fusion');
      await _charger(silencieux: true);
    } on AdminPartenairesException catch (e) {
      _afficherMessage(e.message, erreur: true);
    } catch (_) {
      _afficherMessage(
        'Connexion impossible. Vérifiez votre réseau et réessayez.',
        erreur: true,
      );
    } finally {
      if (mounted) setState(() => _actionEnCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Propositions de référentiel'),
        actions: const [],
      ),
      body: ContentWidth(
        maxWidth: 900,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('En attente')),
                  ButtonSegment(
                    value: true,
                    label: Text('Toutes (avec traitées)'),
                  ),
                ],
                selected: {_traiteesAussi},
                showSelectedIcon: false,
                onSelectionChanged: (_) => _charger(),
              ),
            ),
            Expanded(child: _buildCorps()),
          ],
        ),
      ),
    );
  }

  Widget _buildCorps() {
    if (_chargement) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_erreur != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _erreur!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.emergencyStrong),
            ),
            const SizedBox(height: 12),
            AppButton(
              label: 'Réessayer',
              icon: Icons.refresh_rounded,
              variant: AppButtonVariant.secondary,
              onPressed: () => _charger(),
            ),
          ],
        ),
      );
    }
    if (_propositions.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Aucune proposition.\n'
            'Les prestataires peuvent proposer un métier, une compétence, '
            'un diplôme ou un type de véhicule absent de la liste depuis '
            'leur espace.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _charger(silencieux: true),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: _propositions.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, i) {
          final prop = _propositions[i];
          return _CarteProposition(
            proposition: prop,
            dateFormat: _dateFormat,
            actionEnCours: _actionEnCours,
            onAccepter: () => _accepter(prop),
            onRefuser: () => _refuser(prop),
            onFusionner: () => _fusionner(prop),
          );
        },
      ),
    );
  }
}

// =============================================================================
// Carte d'une proposition
// =============================================================================
class _CarteProposition extends StatelessWidget {
  const _CarteProposition({
    required this.proposition,
    required this.dateFormat,
    required this.actionEnCours,
    required this.onAccepter,
    required this.onRefuser,
    required this.onFusionner,
  });

  final PropositionReferentiel proposition;
  final DateFormat dateFormat;
  final bool actionEnCours;
  final VoidCallback onAccepter;
  final VoidCallback onRefuser;
  final VoidCallback onFusionner;

  IconData get _icone => switch (proposition.type) {
    'metier' => Icons.handyman_rounded,
    'competence' => Icons.verified_rounded,
    'diplome' => Icons.workspace_premium_rounded,
    'vehicule' => Icons.local_shipping_rounded,
    'outil' => Icons.build_rounded,
    _ => Icons.help_outline_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final traitee = proposition.statut != 'en_attente';

    return SoftCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(_icone, size: 20, color: AppColors.navy),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    proposition.libelle,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                _Etiquette(proposition: proposition),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              proposition.typeLibelle,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            if (proposition.description.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(proposition.description),
            ],
            const SizedBox(height: 8),
            Text(
              'Proposée le ${dateFormat.format(proposition.creeLe)}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            if (proposition.fusionDans != null) ...[
              const SizedBox(height: 4),
              Text(
                'Fusionnée dans : ${proposition.fusionDans}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (!traitee) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  AppButton(
                    label: 'Accepter (créer)',
                    icon: Icons.check_circle_outline_rounded,
                    variant: AppButtonVariant.primary,
                    expand: false,
                    loading: actionEnCours,
                    onPressed: actionEnCours ? null : onAccepter,
                  ),
                  AppButton(
                    label: 'Fusionner avec un alias',
                    icon: Icons.merge_rounded,
                    variant: AppButtonVariant.secondary,
                    expand: false,
                    loading: actionEnCours,
                    onPressed: actionEnCours ? null : onFusionner,
                  ),
                  AppButton(
                    label: 'Refuser',
                    icon: Icons.cancel_outlined,
                    variant: AppButtonVariant.text,
                    expand: false,
                    loading: actionEnCours,
                    onPressed: actionEnCours ? null : onRefuser,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Etiquette extends StatelessWidget {
  const _Etiquette({required this.proposition});

  final PropositionReferentiel proposition;

  /// Étiquette d'état — fond teinté léger, texte de contraste AAA défini
  /// dans [AppColors]. Le rouge reste réservé au refus (état sensible).
  @override
  Widget build(BuildContext context) {
    final (Color fond, Color texte) = switch (proposition.statut) {
      'en_attente' => (
        AppColors.amber.withValues(alpha: 0.16),
        AppColors.amberText,
      ),
      'acceptee' => (
        AppColors.success.withValues(alpha: 0.16),
        AppColors.successText,
      ),
      'refusee' => (
        AppColors.emergency.withValues(alpha: 0.14),
        AppColors.emergencyStrong,
      ),
      'fusionnee' => (
        AppColors.navy.withValues(alpha: 0.12),
        AppColors.navySoft,
      ),
      _ => (
        Theme.of(context).colorScheme.outline.withValues(alpha: 0.14),
        Theme.of(context).colorScheme.onSurface,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        proposition.statutLibelle,
        style: TextStyle(
          color: texte,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

// =============================================================================
// Dialogue de refus — motif OBLIGATOIRE (bouton inactif tant que vide)
// =============================================================================
class _DialogueRefus extends StatefulWidget {
  const _DialogueRefus();

  @override
  State<_DialogueRefus> createState() => _DialogueRefusState();
}

class _DialogueRefusState extends State<_DialogueRefus> {
  final _controleur = TextEditingController();

  @override
  void dispose() {
    _controleur.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Refuser la proposition'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Le motif sera enregistré dans le journal d\u2019audit. '
            'Il doit être précis pour le prestataire.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controleur,
            autofocus: true,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Motif du refus (obligatoire)',
              hintText: 'Ex. : doublon avec un métier existant',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: _controleur.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, _controleur.text),
          child: const Text('Refuser'),
        ),
      ],
    );
  }
}

// =============================================================================
// Dialogue de fusion — choix de la cible parmi le référentiel existant
// =============================================================================
class _DialogueFusion extends StatefulWidget {
  const _DialogueFusion({required this.cibles});

  final List<EntreeReferentiel> cibles;

  @override
  State<_DialogueFusion> createState() => _DialogueFusionState();
}

class _DialogueFusionState extends State<_DialogueFusion> {
  EntreeReferentiel? _cible;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Fusionner avec un alias'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Le libellé proposé ne crée PAS de nouvelle entrée : il est tracé '
            'comme alias de l\u2019entrée existante choisie ci-dessous '
            '(journal d\u2019audit).',
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<EntreeReferentiel>(
            initialValue: _cible,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Entrée existante',
              border: OutlineInputBorder(),
            ),
            items: widget.cibles
                .map(
                  (e) => DropdownMenuItem(
                    value: e,
                    child: Text('${e.libelle} (${e.code})'),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _cible = v),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: _cible == null
              ? null
              : () => Navigator.pop(context, _cible),
          child: const Text('Fusionner'),
        ),
      ],
    );
  }
}
