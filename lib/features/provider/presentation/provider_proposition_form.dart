import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/widgets/app_button.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/provider/data/pro_documents_service.dart';

/// Formulaire « Proposer un métier, une compétence ou un diplôme absent de
/// la liste » (phase R3, point 3).
///
/// Le pro propose, l'ADMIN décide (RPC `pro_proposer_referentiel` : la
/// proposition reste en attente tant que l'admin ne l'a pas tranchée —
/// rien n'est ajouté au référentiel automatiquement).
Future<void> montrerFormulaireProposition(
  BuildContext context, {
  required ProDocumentsService service,
  VoidCallback? onEnvoye,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: _PropositionForm(service: service, onEnvoye: onEnvoye),
    ),
  );
}

class _PropositionForm extends StatefulWidget {
  const _PropositionForm({required this.service, this.onEnvoye});

  final ProDocumentsService service;
  final VoidCallback? onEnvoye;

  @override
  State<_PropositionForm> createState() => _PropositionFormState();
}

class _PropositionFormState extends State<_PropositionForm> {
  static const Map<String, String> _types = {
    'metier': 'Un métier',
    'competence': 'Une compétence',
    'diplome': 'Un diplôme',
    'vehicule': 'Un type de véhicule',
    'piece': 'Une pièce',
  };

  final _libelle = TextEditingController();
  final _description = TextEditingController();
  String _type = 'metier';
  bool _busy = false;

  @override
  void dispose() {
    _libelle.dispose();
    _description.dispose();
    super.dispose();
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _envoyer() async {
    final libelle = _libelle.text.trim();
    if (_busy) return;
    if (libelle.length < 2) {
      _msg('Écrivez au moins 2 lettres.');
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.service.proposerReferentiel(
        _type,
        libelle,
        _description.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      _msg('Proposition envoyée : notre équipe l\'examinera. Merci !');
      widget.onEnvoye?.call();
    } on ProDocumentsException catch (e) {
      if (mounted) _msg(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ContentWidth(
        maxWidth: 560,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Proposer un métier, une compétence ou un diplôme absent '
                'de la liste',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                'Votre métier ou votre diplôme ne figure pas dans la liste ? '
                'Proposez-le : notre équipe l\'examinera et l\'ajoutera s\'il '
                'convient.',
                style: TextStyle(
                  fontSize: 15,
                  height: 1.4,
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.8),
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: const InputDecoration(
                  labelText: 'Que voulez-vous proposer ?',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.category_outlined),
                ),
                items: _types.entries
                    .map(
                      (e) => DropdownMenuItem(
                        value: e.key,
                        child: Text(e.value),
                      ),
                    )
                    .toList(),
                onChanged: _busy ? null : (v) => setState(() => _type = v!),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _libelle,
                enabled: !_busy,
                maxLength: 120,
                decoration: const InputDecoration(
                  labelText: 'Nom exact (ex. : Réparation de radiateur)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _description,
                enabled: !_busy,
                maxLength: 400,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Petite explication (facultatif)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              AppButton(
                label: 'Envoyer ma proposition',
                icon: Icons.send_rounded,
                loading: _busy,
                onPressed: _envoyer,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
