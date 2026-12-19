import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:montotem/core/theme/app_theme.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/services/request_contact_service.dart';
import 'package:montotem/core/widgets/app_button.dart';
import 'package:montotem/core/widgets/request_contact_button.dart';
import 'package:montotem/features/sos/data/sos_service.dart';
import 'package:montotem/features/sos/domain/sos_cycle.dart';

import 'pro_lieu_public_section.dart';

/// Suivi client d'une intervention SOS : frise du cycle
/// demande → acceptation → suivi → fin → paiement → avis.
///
/// Le statut est rechargé toutes les 10 s (réseau mobile instable : le
/// polling filtré sur UNE intervention est plus robuste qu'un channel
/// Realtime et se coupe proprement dans [dispose]).
class SosSuiviScreen extends StatefulWidget {
  const SosSuiviScreen({super.key, required this.interventionId});

  final String interventionId;

  @override
  State<SosSuiviScreen> createState() => _SosSuiviScreenState();
}

class _SosSuiviScreenState extends State<SosSuiviScreen> {
  static const Duration _delaiSondage = Duration(seconds: 10);

  final SosService _sos = SosService.instance;

  SosIntervention? _intervention;
  String? _erreur;
  bool _actionEnCours = false;
  Timer? _sonde;

  @override
  void initState() {
    super.initState();
    _charger();
    _sonde = Timer.periodic(_delaiSondage, (_) => _charger(silencieux: true));
  }

  @override
  void dispose() {
    _sonde?.cancel();
    super.dispose();
  }

  Future<void> _charger({bool silencieux = false}) async {
    if (!silencieux) {
      setState(() {
        _erreur = null;
      });
    }
    try {
      final i = await _sos.intervention(widget.interventionId);
      if (!mounted) return;
      setState(() {
        _intervention = i;
        _erreur = null;
      });
    } on SosException catch (e) {
      if (!mounted || silencieux) return;
      setState(() => _erreur = e.message);
    } catch (_) {
      if (!mounted || silencieux) return;
      setState(() => _erreur = 'Connexion impossible. Vérifiez votre réseau.');
    }
  }

  Future<void> _payer() async {
    final i = _intervention;
    if (i == null || _actionEnCours) return;
    final methode = await showModalBottomSheet<SosMethodePaiement>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Comment payez-vous le dépannage ?',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
            for (final m in SosMethodePaiement.values)
              ListTile(
                leading: Icon(m.icone),
                title: Text(m.libelle),
                onTap: () => Navigator.of(sheetContext).pop(m),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (methode == null) return;
    setState(() => _actionEnCours = true);
    try {
      await _sos.payer(i.id, methode);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Paiement ${methode.libelle} déclaré. Merci !')),
      );
    } on SosException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: AppTheme.errorColor,
        ),
      );
    } finally {
      if (mounted) setState(() => _actionEnCours = false);
      await _charger();
    }
  }

  Future<void> _noter() async {
    final i = _intervention;
    if (i == null || _actionEnCours) return;
    var stars = 5;
    final commentaire = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Votre avis sur le dépannage'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var s = 1; s <= 5; s++)
                    IconButton(
                      tooltip: '$s étoile${s > 1 ? 's' : ''}',
                      icon: Icon(
                        s <= stars
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        color: AppTheme.warningColor,
                        size: 34,
                      ),
                      onPressed: () => setDialogState(() => stars = s),
                    ),
                ],
              ),
              TextField(
                controller: commentaire,
                maxLines: 2,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: 'Commentaire (facultatif)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Plus tard'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Envoyer'),
            ),
          ],
        ),
      ),
    );
    commentaire.dispose();
    if (ok != true) return;
    setState(() => _actionEnCours = true);
    try {
      await _sos.noter(i.id, stars, commentaire.text);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Merci pour votre avis !')));
    } on SosException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: AppTheme.errorColor,
        ),
      );
    } finally {
      if (mounted) setState(() => _actionEnCours = false);
      await _charger();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final i = _intervention;
    return Scaffold(
      appBar: AppBar(title: const Text('Suivi du dépannage')),
      body: _erreur != null
          ? _Centre(
              icone: Icons.wifi_off_rounded,
              texte: _erreur!,
              action: 'Réessayer',
              onAction: _charger,
            )
          : i == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: () => _charger(),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (i.statut == SosStatut.annulee)
                    _Centre(
                      icone: Icons.cancel_rounded,
                      couleur: AppTheme.errorColor,
                      texte:
                          'Cette demande a été annulée. Vous pouvez relancer '
                          'une recherche depuis l\'assistant panne.',
                      action: 'Retour',
                      onAction: () => context.go('/'),
                    )
                  else ...[
                    _Frise(statut: i.statut),
                    const SizedBox(height: 20),
                    _CarteIntervention(i: i),
                    const SizedBox(height: 16),
                    for (final action in SosCycle.actions(
                      statut: i.statut,
                      estPrestataire: false,
                    ))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AppButton(
                          label: action == SosAction.payer
                              ? 'Déclarer le paiement (${_fcfa(i.devisTotalFcfa)})'
                              : action.libelle,
                          icon: action == SosAction.payer
                              ? Icons.payments_rounded
                              : Icons.star_rounded,
                          onPressed: _actionEnCours
                              ? null
                              : () => action == SosAction.payer
                                    ? _payer()
                                    : _noter(),
                        ),
                      ),
                    if (i.statut == SosStatut.payee || i.avis != null) ...[
                      const SizedBox(height: 8),
                      if (i.avis != null) _AvisCard(avis: i.avis!),
                    ],
                  ],
                  const SizedBox(height: 24),
                  Text(
                    'Dernière mise à jour : '
                    '${TimeOfDay.fromDateTime(DateTime.now()).format(context)}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.outline,
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

String _fcfa(int v) {
  final s = v.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return '$b FCFA';
}

class _Centre extends StatelessWidget {
  const _Centre({
    required this.icone,
    required this.texte,
    required this.action,
    required this.onAction,
    this.couleur,
  });

  final IconData icone;
  final String texte;
  final String action;
  final VoidCallback onAction;
  final Color? couleur;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icone, size: 56, color: couleur ?? AppTheme.warningColor),
            const SizedBox(height: 16),
            Text(texte, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            AppButton(label: action, onPressed: onAction),
          ],
        ),
      ),
    );
  }
}

/// Frise horizontale des 6 étapes du cycle.
class _Frise extends StatelessWidget {
  const _Frise({required this.statut});

  final SosStatut statut;

  static const _etapes = [
    'Demande',
    'Acceptée',
    'En cours',
    'Terminée',
    'Payé',
    'Avis',
  ];

  @override
  Widget build(BuildContext context) {
    final progression = SosCycle.progression(statut);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        child: Row(
          children: [
            for (var etape = 0; etape < _etapes.length; etape++) ...[
              Expanded(
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 14,
                      backgroundColor: etape <= progression
                          ? AppTheme.successColor
                          : scheme.surfaceContainerHighest,
                      child: etape <= progression
                          ? const Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: AppColors.surfaceLight,
                            )
                          : Text(
                              '${etape + 1}',
                              style: theme.textTheme.labelSmall,
                            ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _etapes[etape],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: etape == progression
                            ? FontWeight.w800
                            : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              if (etape < _etapes.length - 1)
                Container(
                  height: 2,
                  width: 10,
                  color: etape < progression
                      ? AppTheme.successColor
                      : scheme.surfaceContainerHighest,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CarteIntervention extends StatelessWidget {
  const _CarteIntervention({required this.i});

  final SosIntervention i;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(i.niveauSecurite.icone, color: AppTheme.errorColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${i.vehiculeCode} · ${i.panneCode}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('Statut : ${i.statut.libelle}'),
            if (i.contactName != null) ...[
              const SizedBox(height: 12),
              Text(
                'Contact de l’intervention',
                style: theme.textTheme.titleSmall,
              ),
              if (i.contactName != null && i.contactName!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(i.contactName!),
                ),
            ],
            if (i.statut != SosStatut.annulee) ...[
              const SizedBox(height: 12),
              RequestContactButton(
                type: RequestContactType.sos,
                requestId: i.id,
                accepted: i.statut != SosStatut.envoyee,
              ),
            ],
            if (i.repereLocal != null && i.repereLocal!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Repère : ${i.repereLocal}'),
              ),
            if (i.description != null && i.description!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Description : ${i.description}'),
              ),
            if (i.devisTotalFcfa > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Devis garanti : ${_fcfa(i.devisTotalFcfa)}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            // R6 (F) : « Se déplace chez vous » / « Atelier à [repère] » —
            // fiche publique flag-gated, affichage uniquement.
            if (i.prestataireId != null)
              ProLieuPublicSection(providerId: i.prestataireId!),
            if (i.events.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Journal', style: theme.textTheme.titleSmall),
              for (final e in i.events)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '· ${e.kind} — '
                    '${TimeOfDay.fromDateTime(e.creeLe).format(context)}',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AvisCard extends StatelessWidget {
  const _AvisCard({required this.avis});

  final SosAvis avis;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                for (var s = 1; s <= 5; s++)
                  Icon(
                    s <= avis.stars
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    color: AppTheme.warningColor,
                    size: 22,
                  ),
              ],
            ),
            if (avis.comment != null && avis.comment!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(avis.comment!),
              ),
          ],
        ),
      ),
    );
  }
}
