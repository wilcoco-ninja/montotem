import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_theme.dart';
import 'package:montotem/core/services/request_contact_service.dart';
import 'package:montotem/core/widgets/app_button.dart';
import 'package:montotem/core/widgets/request_contact_button.dart';
import 'package:montotem/features/sos/data/sos_service.dart';
import 'package:montotem/features/sos/domain/sos_cycle.dart';

/// Détail + actions prestataire sur une intervention SOS :
/// accepter/refuser (demande), démarrer (suivi), terminer (fin).
/// Les transitions sont validées par les RPC 063 ; en cas de transition
/// obsolète (autre session), l'erreur serveur est affichée et l'écran
/// se recharge.
class ProviderSosDetailScreen extends StatefulWidget {
  const ProviderSosDetailScreen({super.key, required this.interventionId});

  final String interventionId;

  @override
  State<ProviderSosDetailScreen> createState() =>
      _ProviderSosDetailScreenState();
}

class _ProviderSosDetailScreenState extends State<ProviderSosDetailScreen> {
  final SosService _sos = SosService.instance;

  SosIntervention? _intervention;
  String? _erreur;
  bool _actionEnCours = false;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    setState(() => _erreur = null);
    try {
      final i = await _sos.intervention(widget.interventionId);
      if (!mounted) return;
      setState(() => _intervention = i);
    } on SosException catch (e) {
      if (!mounted) return;
      setState(() => _erreur = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _erreur = 'Connexion impossible. Vérifiez votre réseau.');
    }
  }

  Future<void> _agir(
    Future<void> Function() action,
    String confirmation,
  ) async {
    if (_actionEnCours) return;
    setState(() => _actionEnCours = true);
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(confirmation)));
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

  Future<bool> _confirmer(String titre, String texte) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(titre),
        content: Text(texte),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Retour'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Confirmer'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final i = _intervention;
    return Scaffold(
      appBar: AppBar(title: const Text('Intervention SOS')),
      body: _erreur != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded, size: 56),
                    const SizedBox(height: 16),
                    Text(_erreur!, textAlign: TextAlign.center),
                    const SizedBox(height: 20),
                    AppButton(label: 'Réessayer', onPressed: _charger),
                  ],
                ),
              ),
            )
          : i == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  elevation: 0,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${i.vehiculeCode} · ${i.panneCode}',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text('Statut : ${i.statut.libelle}'),
                        if (i.contactName != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            'Contact client',
                            style: theme.textTheme.titleSmall,
                          ),
                          if (i.contactName != null &&
                              i.contactName!.isNotEmpty)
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
                            child: Text('Repère client : ${i.repereLocal}'),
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
                              'Devis garanti : ${i.devisTotalFcfa} FCFA',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Position : '
                            '${i.latitude.toStringAsFixed(5)}, '
                            '${i.longitude.toStringAsFixed(5)}',
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Sécurité annoncée : ${i.niveauSecurite.libelle}',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                for (final action in SosCycle.actions(
                  statut: i.statut,
                  estPrestataire: true,
                ))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AppButton(
                      label: action.libelle,
                      icon: switch (action) {
                        SosAction.accepter => Icons.check_circle_rounded,
                        SosAction.refuser => Icons.cancel_rounded,
                        SosAction.demarrer => Icons.play_arrow_rounded,
                        _ => Icons.task_alt_rounded,
                      },
                      onPressed: _actionEnCours
                          ? null
                          : () => _traiter(action, i.id),
                    ),
                  ),
                if (i.statut == SosStatut.annulee) const _LigneAnnulee(),
              ],
            ),
    );
  }

  Future<void> _traiter(SosAction action, String id) async {
    switch (action) {
      case SosAction.accepter:
        await _agir(
          () => _sos.repondre(id, accepter: true),
          'Demande acceptée — démarrez dès que vous êtes sur place.',
        );
      case SosAction.refuser:
        final confirme = await _confirmer(
          'Refuser cette demande ?',
          'Le client sera informé et pourra chercher un autre dépanneur.',
        );
        if (confirme) {
          await _agir(
            () => _sos.repondre(id, accepter: false),
            'Demande refusée.',
          );
        }
      case SosAction.demarrer:
        await _agir(
          () => _sos.demarrer(id),
          'Dépannage démarré — le client vous suit en direct.',
        );
      case SosAction.terminer:
        final confirme = await _confirmer(
          'Terminer le dépannage ?',
          'Le client sera invité à déclarer son paiement puis à vous noter.',
        );
        if (confirme) {
          await _agir(() => _sos.terminer(id), 'Dépannage terminé. Merci !');
        }
      case SosAction.payer || SosAction.noter:
        break;
    }
  }
}

class _LigneAnnulee extends StatelessWidget {
  const _LigneAnnulee();

  @override
  Widget build(BuildContext context) {
    return const Card(
      elevation: 0,
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded),
            SizedBox(width: 12),
            Expanded(child: Text('Cette demande a été annulée.')),
          ],
        ),
      ),
    );
  }
}
