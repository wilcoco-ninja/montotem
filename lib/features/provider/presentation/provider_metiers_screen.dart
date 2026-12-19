import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/provider/data/pro_documents_service.dart';

import 'provider_proposition_form.dart';

/// Ã‰cran Â« Mes mÃ©tiers et compÃ©tences Â» (phase R3).
///
/// Chaque Ã©lÃ©ment porte son Ã©tat : dÃ©clarÃ© (en vÃ©rification), vÃ©rifiÃ©,
/// refusÃ© (avec le motif), expirÃ© â€” et le bouton Â« Demander un test
/// pratique Â» par mÃ©tier. Les Ã©critures passent par les RPC sÃ©curisÃ©s ;
/// le serveur reste la seule autoritÃ© (flag `pro.documents.enabled`).
class ProviderMetiersScreen extends StatefulWidget {
  const ProviderMetiersScreen({super.key, this.service});

  /// InjectÃ© pour les tests (dÃ©faut : le vrai service Supabase).
  final ProDocumentsService? service;

  @override
  State<ProviderMetiersScreen> createState() => _ProviderMetiersScreenState();
}

class _ProviderMetiersScreenState extends State<ProviderMetiersScreen> {
  late final ProDocumentsService _service =
      widget.service ?? ProDocumentsService();

  ProEtatComplet _etat = ProEtatComplet.vide;
  bool _loading = true;
  bool _busy = false;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _charger() async {
    setState(() {
      _loading = true;
      _erreur = null;
    });
    try {
      final etat = await _service.chargerEtat();
      if (!mounted) return;
      setState(() => _etat = etat);
    } on ProDocumentsException catch (e) {
      if (mounted) setState(() => _erreur = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _declarerMetier(MetierDisponible m) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _service.declarerMetier(m.code);
      await _charger();
      if (mounted) {
        _msg(
          'MÃ©tier Â« ${m.libelle} Â» dÃ©clarÃ© : il sera vÃ©rifiÃ© '
          'par notre Ã©quipe.',
        );
      }
    } on ProDocumentsException catch (e) {
      if (mounted) _msg(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _demanderTest(ProMetierEtat m) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _service.demanderTestPratique(m.code);
      if (mounted) {
        _msg('Demande de test pratique envoyÃ©e pour Â« ${m.libelle} Â».');
      }
    } on ProDocumentsException catch (e) {
      if (mounted) _msg(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _declarerCompetence(CompetenceDisponible c) async {
    if (_busy) return;
    final niveau = await _choisirNiveau(c.libelle);
    if (niveau == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await _service.declarerCompetence(c.code, niveau, null);
      await _charger();
      if (mounted) _msg('CompÃ©tence Â« ${c.libelle} Â» dÃ©clarÃ©e.');
    } on ProDocumentsException catch (e) {
      if (mounted) _msg(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Niveau de maÃ®trise dÃ©clarÃ© (1 = bases, 2 = confirmÃ©, 3 = expert).
  Future<int?> _choisirNiveau(String libelle) => showModalBottomSheet<int>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Votre niveau pour cette compÃ©tence',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          ListTile(
            title: Text('Niveau 1 â€” bases (pour Â« $libelle Â»)'),
            subtitle: const Text('Je sais faire les gestes essentiels.'),
            onTap: () => Navigator.pop(context, 1),
          ),
          ListTile(
            title: const Text('Niveau 2 â€” confirmÃ©'),
            subtitle: const Text('Je travaille seul, sans supervision.'),
            onTap: () => Navigator.pop(context, 2),
          ),
          ListTile(
            title: const Text('Niveau 3 â€” expert'),
            subtitle: const Text('Travaux sensibles (habilitation exigÃ©e).'),
            onTap: () => Navigator.pop(context, 3),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurface.withValues(alpha: 0.8);

    return Scaffold(
      appBar: AppBar(title: const Text('Mes mÃ©tiers et compÃ©tences')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _charger,
              child: ContentWidth(
                maxWidth: 720,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    if (_erreur != null) ...[
                      Text(_erreur!, style: const TextStyle(fontSize: 16)),
                      const SizedBox(height: 16),
                    ],
                    if (!_etat.active && _erreur == null)
                      Card(
                        margin: const EdgeInsets.only(bottom: 16),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              // Non critique : le rouge reste rÃ©servÃ© au SOS.
                              Icon(
                                Icons.schedule_rounded,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'La vÃ©rification des mÃ©tiers et documents '
                                  'est en cours de dÃ©ploiement. Vous pouvez '
                                  'dÃ©jÃ  dÃ©clarer vos mÃ©tiers et compÃ©tences.',
                                  style: TextStyle(
                                    fontSize: 15,
                                    height: 1.4,
                                    color: muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    // Point 5 : le savoir-faire reconnu, sans diplÃ´me obligatoire.
                    Text(
                      'Formé chez un maître artisan ? Titulaire d\'un CQM, '
                      'd\'un CQP, d\'un DTM ou d\'un CAP ? Votre savoir-faire '
                      'compte et il sera reconnu. Déclarez vos métiers et vos '
                      'compétences : notre équipe les vérifie avec vous. '
                      'Aucun diplôme n\'est obligatoire — l\'expérience et le '
                      'test pratique sont aussi des preuves.',
                      style: TextStyle(fontSize: 16, height: 1.5, color: muted),
                    ),
                    const SizedBox(height: 20),

                    // Mes mÃ©tiers.
                    SectionTitle('Mes mÃ©tiers (${_etat.metiers.length})'),
                    if (_etat.metiers.isEmpty)
                      Text(
                        'Aucun mÃ©tier dÃ©clarÃ© pour le moment.',
                        style: TextStyle(fontSize: 16, color: muted),
                      )
                    else
                      ..._etat.metiers.map(_carteMetier),

                    // MÃ©tiers du rÃ©fÃ©rentiel encore Ã  dÃ©clarer.
                    if (_etat.metiersDisponibles.isNotEmpty) ...[
                      const SectionTitle('DÃ©clarer un mÃ©tier'),
                      Text(
                        'Choisissez dans la liste officielle : votre dÃ©claration '
                        'sera vÃ©rifiÃ©e par notre Ã©quipe.',
                        style: TextStyle(fontSize: 15, color: muted),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _etat.metiersDisponibles
                            .map(
                              (m) => ActionChip(
                                avatar: const Icon(Icons.add, size: 18),
                                label: Text(m.libelle),
                                onPressed: _busy
                                    ? null
                                    : () => _declarerMetier(m),
                              ),
                            )
                            .toList(),
                      ),
                    ],

                    // Mes compÃ©tences.
                    SectionTitle(
                      'Mes compÃ©tences (${_etat.competences.length})',
                    ),
                    if (_etat.competences.isEmpty)
                      Text(
                        'Aucune compÃ©tence dÃ©clarÃ©e pour le moment.',
                        style: TextStyle(fontSize: 16, color: muted),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _etat.competences
                            .map((c) => _chipCompetence(c))
                            .toList(),
                      ),

                    // CompÃ©tences du rÃ©fÃ©rentiel encore Ã  dÃ©clarer.
                    if (_etat.competencesDisponibles.isNotEmpty) ...[
                      const SectionTitle('Ajouter une compÃ©tence'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _etat.competencesDisponibles
                            .map(
                              (c) => ActionChip(
                                avatar: const Icon(Icons.add, size: 18),
                                label: Text(c.libelle),
                                onPressed: _busy
                                    ? null
                                    : () => _declarerCompetence(c),
                              ),
                            )
                            .toList(),
                      ),
                    ],

                    // Mes justificatifs.
                    SectionTitle(
                      'Mes justificatifs (${_etat.documents.length})',
                    ),
                    if (_etat.documents.isEmpty)
                      Text(
                        'Aucun justificatif envoyÃ©. Un diplÃ´me n\'est jamais '
                        'obligatoire : il prouve votre savoir-faire plus vite.',
                        style: TextStyle(fontSize: 15, color: muted),
                      )
                    else
                      ..._etat.documents.map(_carteDocument),
                    const SizedBox(height: 12),
                    AppButton(
                      label: 'Ajouter un justificatif',
                      icon: Icons.upload_file_outlined,
                      loading: _busy,
                      onPressed: () => context.push('/provider/justificatif'),
                    ),

                    // Point 3 : proposer un Ã©lÃ©ment absent de la liste.
                    const SizedBox(height: 12),
                    AppButton(
                      label:
                          'Proposer un métier, une compétence ou un diplôme '
                          'absent de la liste',
                      icon: Icons.lightbulb_outline_rounded,
                      variant: AppButtonVariant.secondary,
                      loading: _busy,
                      onPressed: () => montrerFormulaireProposition(
                        context,
                        service: _service,
                        onEnvoye: _charger,
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  /// Carte d'un mÃ©tier dÃ©clarÃ© : Ã©tat + bouton Â« Demander un test pratique Â».
  Widget _carteMetier(ProMetierEtat m) {
    final scheme = Theme.of(context).colorScheme;
    final couleurEtat = switch (m.statut) {
      'valide' => AppColors.success,
      'refuse' => AppColors.emergencyStrong,
      _ => scheme.onSurface.withValues(alpha: 0.75),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    m.libelle,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Chip(
                  label: Text(
                    m.libelleEtat,
                    style: TextStyle(fontSize: 13, color: couleurEtat),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 8),
            AppButton(
              label: 'Demander un test pratique',
              icon: Icons.assignment_turned_in_outlined,
              variant: AppButtonVariant.secondary,
              loading: _busy,
              onPressed: () => _demanderTest(m),
            ),
          ],
        ),
      ),
    );
  }

  /// Chip d'une compÃ©tence avec son Ã©tat (vÃ©rifiÃ©e / en vÃ©rification).
  Widget _chipCompetence(ProCompetenceEtat c) {
    final verifiee = c.verifiee;
    return Chip(
      avatar: Icon(
        verifiee ? Icons.verified_rounded : Icons.hourglass_top_rounded,
        size: 18,
        color: verifiee ? AppColors.success : null,
      ),
      label: Text('${c.libelle}\n${c.libelleEtat}'),
    );
  }

  /// Carte d'un justificatif : Ã©tat + motif du refus + expiration.
  Widget _carteDocument(ProDocumentEtat d) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurface.withValues(alpha: 0.8);
    final couleurEtat = switch (d.statut) {
      'valide' => AppColors.success,
      'refuse' => AppColors.emergencyStrong,
      'expire' => AppColors.emergency,
      _ => scheme.onSurface.withValues(alpha: 0.75),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.description_outlined),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    d.typeLibelle,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  d.libelleEtat,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: couleurEtat,
                  ),
                ),
              ],
            ),
            if (d.statut == 'refuse' &&
                (d.motifRefus?.trim().isNotEmpty ?? false)) ...[
              const SizedBox(height: 8),
              Text(
                'Motif du refus : ${d.motifRefus}',
                style: TextStyle(fontSize: 15, height: 1.4, color: muted),
              ),
            ],
            if (d.statut == 'expire' && d.expireLe != null) ...[
              const SizedBox(height: 8),
              Text(
                'ExpirÃ© le ${d.expireLe!.day}/${d.expireLe!.month}/'
                '${d.expireLe!.year} â€” envoyez un justificatif Ã  jour.',
                style: TextStyle(fontSize: 15, color: muted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
