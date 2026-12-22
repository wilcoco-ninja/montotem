import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/utils/app_logger.dart';
import 'package:montotem/core/utils/app_request_timeout.dart';
import 'package:montotem/core/utils/user_error_message.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/core/widgets/metier_or_transport_icon.dart';
import 'package:montotem/features/provider/data/pro_documents_service.dart';
import 'package:montotem/features/provider/domain/provider_trades.dart';

import 'provider_proposition_form.dart';

/// Écran « Mes métiers et compétences » (phase R3).
///
/// Chaque élément porte son état : déclaré (en vérification), vérifié,
/// refusé (avec le motif), expiré — et le bouton « Demander un test
/// pratique » par métier. Les écritures passent par les RPC sécurisés ;
/// le serveur reste la seule autorité (flag `pro.documents.enabled`).
class ProviderMetiersScreen extends StatefulWidget {
  const ProviderMetiersScreen({super.key, this.service});

  /// Injecté pour les tests (défaut : le vrai service Supabase).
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
      final etat = await _service.chargerEtat().timeout(appRequestTimeout);
      if (!mounted) return;
      setState(() => _etat = etat);
    } on ProDocumentsException catch (e) {
      AppLog.erreur('ProviderMetiers', 'Chargement des métiers impossible', e);
      if (mounted) setState(() => _erreur = e.message);
    } catch (error) {
      AppLog.erreur(
        'ProviderMetiers',
        'Chargement des métiers impossible',
        error,
      );
      if (mounted) setState(() => _erreur = context.tr('loadError'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _declarerMetier(MetierDisponible m) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _service.declarerMetier(m.code).timeout(appRequestTimeout);
      await _charger();
      if (mounted) {
        _msg(
          'Métier « ${m.libelle} » déclaré : il sera vérifié '
          'par notre équipe.',
        );
      }
    } on ProDocumentsException catch (e) {
      if (mounted) _msg(e.message);
    } catch (error) {
      if (mounted) {
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'ProviderMetiersWrite',
            ecriture: true,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _demanderTest(ProMetierEtat m) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _service.demanderTestPratique(m.code).timeout(appRequestTimeout);
      if (mounted) {
        _msg('Demande de test pratique envoyée pour « ${m.libelle} ».');
      }
    } on ProDocumentsException catch (e) {
      if (mounted) _msg(e.message);
    } catch (error) {
      if (mounted) {
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'ProviderMetiersTest',
            ecriture: true,
          ),
        );
      }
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
      await _service
          .declarerCompetence(c.code, niveau, null)
          .timeout(appRequestTimeout);
      await _charger();
      if (mounted) _msg('Compétence « ${c.libelle} » déclarée.');
    } on ProDocumentsException catch (e) {
      if (mounted) _msg(e.message);
    } catch (error) {
      if (mounted) {
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'ProviderMetiersSkill',
            ecriture: true,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Niveau de maîtrise déclaré (1 = bases, 2 = confirmé, 3 = expert).
  Future<int?> _choisirNiveau(String libelle) => showModalBottomSheet<int>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Votre niveau pour cette compétence',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          ListTile(
            title: Text('Niveau 1 — bases (pour « $libelle »)'),
            subtitle: const Text('Je sais faire les gestes essentiels.'),
            onTap: () => Navigator.pop(context, 1),
          ),
          ListTile(
            title: const Text('Niveau 2 — confirmé'),
            subtitle: const Text('Je travaille seul, sans supervision.'),
            onTap: () => Navigator.pop(context, 2),
          ),
          ListTile(
            title: const Text('Niveau 3 — expert'),
            subtitle: const Text('Travaux sensibles (habilitation exigée).'),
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
      appBar: AppBar(title: const Text('Mes métiers et compétences')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _erreur != null
          ? Center(
              child: SingleChildScrollView(
                child: ErrorState(message: _erreur!, onRetry: _charger),
              ),
            )
          : RefreshIndicator(
              onRefresh: _charger,
              child: ContentWidth(
                maxWidth: 720,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    if (!_etat.active)
                      Card(
                        margin: const EdgeInsets.only(bottom: 16),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              // Non critique : le rouge reste réservé au SOS.
                              Icon(
                                Icons.schedule_rounded,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'La vérification des métiers et documents '
                                  'est en cours de déploiement. Vous pouvez '
                                  'déjà déclarer vos métiers et compétences.',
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

                    // Point 5 : le savoir-faire reconnu, sans diplôme obligatoire.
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

                    // Mes métiers.
                    SectionTitle('Mes métiers (${_etat.metiers.length})'),
                    if (_etat.erreurMetiers != null)
                      _sectionErreur(
                        'Impossible de charger vos métiers déclarés.',
                        _charger,
                      )
                    else if (_etat.metiers.isEmpty)
                      Text(
                        'Aucun métier déclaré pour le moment.',
                        style: TextStyle(fontSize: 16, color: muted),
                      )
                    else
                      ..._etat.metiers.map(_carteMetier),

                    // Métiers du référentiel encore à déclarer.
                    if (_etat.erreurReferentielMetiers != null)
                      _sectionErreur(
                        'La liste des métiers n’est pas disponible.',
                        _charger,
                      )
                    else if (_etat.metiersDisponibles.isNotEmpty) ...[
                      const SectionTitle('Déclarer un métier'),
                      Text(
                        'Choisissez dans la liste officielle : votre déclaration '
                        'sera vérifiée par notre équipe.',
                        style: TextStyle(fontSize: 15, color: muted),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _etat.metiersDisponibles
                            .map(
                              (m) => ActionChip(
                                avatar: _avatarMetier(m),
                                label: Text(m.libelle),
                                onPressed: _busy
                                    ? null
                                    : () => _declarerMetier(m),
                              ),
                            )
                            .toList(),
                      ),
                    ] else ...[
                      const SectionTitle('Déclarer un métier'),
                      Text(
                        'Aucun métier disponible pour le moment.',
                        style: TextStyle(fontSize: 15, color: muted),
                      ),
                    ],

                    // Mes compétences.
                    SectionTitle(
                      'Mes compétences (${_etat.competences.length})',
                    ),
                    if (_etat.erreurCompetences != null)
                      _sectionErreur(
                        'Impossible de charger vos compétences déclarées.',
                        _charger,
                      )
                    else if (_etat.competences.isEmpty)
                      Text(
                        'Aucune compétence déclarée pour le moment.',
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

                    // Compétences du référentiel encore à déclarer.
                    if (_etat.erreurReferentielCompetences != null)
                      _sectionErreur(
                        'La liste des compétences n’est pas disponible.',
                        _charger,
                      )
                    else if (_etat.competencesDisponibles.isNotEmpty) ...[
                      const SectionTitle('Ajouter une compétence'),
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
                    ] else ...[
                      const SectionTitle('Ajouter une compétence'),
                      Text(
                        'Aucune compétence disponible pour le moment.',
                        style: TextStyle(fontSize: 15, color: muted),
                      ),
                    ],

                    // Mes justificatifs.
                    SectionTitle(
                      'Mes justificatifs (${_etat.documents.length})',
                    ),
                    if (_etat.erreurDocuments != null)
                      _sectionErreur(
                        'Impossible de charger vos justificatifs.',
                        _charger,
                      )
                    else if (_etat.documents.isEmpty)
                      Text(
                        'Aucun justificatif envoyé. Un diplôme n\'est jamais '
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

                    // Point 3 : proposer un élément absent de la liste.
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

  Widget _sectionErreur(String message, Future<void> Function() retry) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message, style: const TextStyle(fontSize: 15)),
            const SizedBox(height: 10),
            AppButton(
              label: 'Réessayer',
              icon: Icons.refresh_rounded,
              variant: AppButtonVariant.secondary,
              onPressed: retry,
            ),
          ],
        ),
      ),
    );
  }

  Widget _avatarMetier(MetierDisponible metier) {
    return MetierOrTransportIcon(
      metier.libelle,
      code: metier.code,
      size: 24,
      transportFallbackIcon: Icons.build_outlined,
      transportGlyph: kTotemsMetier[metier.libelle],
      assetKey: ValueKey('metier_asset_${metier.code}'),
    );
  }

  /// Carte d'un métier déclaré : état + bouton « Demander un test pratique ».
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

  /// Chip d'une compétence avec son état (vérifiée / en vérification).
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

  /// Carte d'un justificatif : état + motif du refus + expiration.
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
                'Expiré le ${d.expireLe!.day}/${d.expireLe!.month}/'
                '${d.expireLe!.year} — envoyez un justificatif à jour.',
                style: TextStyle(fontSize: 15, color: muted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
