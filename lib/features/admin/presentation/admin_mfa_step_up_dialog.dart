import 'package:material_ui/material_ui.dart';

import 'package:montotem/features/admin/data/admin_mfa_service.dart';

class AdminMfaStepUpDialog extends StatefulWidget {
  const AdminMfaStepUpDialog({required this.mfaService, super.key});

  final AdminMfaService mfaService;

  static Future<bool?> show(
    BuildContext context, {
    required AdminMfaService mfaService,
  }) => showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AdminMfaStepUpDialog(mfaService: mfaService),
  );

  @override
  State<AdminMfaStepUpDialog> createState() => _AdminMfaStepUpDialogState();
}

class _AdminMfaStepUpDialogState extends State<AdminMfaStepUpDialog> {
  final _codeController = TextEditingController();
  bool _enCours = false;
  String? _erreur;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _verifier() async {
    final code = _codeController.text.trim().replaceAll(' ', '');
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _erreur = 'Saisissez exactement 6 chiffres.');
      return;
    }

    setState(() {
      _enCours = true;
      _erreur = null;
    });
    try {
      await widget.mfaService.reverifier(code);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on AdminMfaException catch (e) {
      if (!mounted) return;
      setState(() => _erreur = e.message);
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Vérification TOTP requise'),
    content: SingleChildScrollView(
      child: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Confirmez votre identité avec le code actuel de votre application '
              'd’authentification pour reprendre cette action.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _codeController,
              autofocus: true,
              keyboardType: TextInputType.number,
              maxLength: 6,
              onSubmitted: (_) => _verifier(),
              decoration: const InputDecoration(
                labelText: 'Code TOTP à 6 chiffres',
                counterText: '',
                border: OutlineInputBorder(),
              ),
            ),
            if (_erreur != null) ...[
              const SizedBox(height: 8),
              Text(
                _erreur!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _enCours ? null : () => Navigator.of(context).pop(false),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: _enCours ? null : _verifier,
        child: _enCours
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Vérifier'),
      ),
    ],
  );
}
