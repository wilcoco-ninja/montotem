import 'package:material_ui/material_ui.dart';

/// Affiche l'explication précédant une demande de permission (au moment de
/// l'usage). Retourne true si l'utilisateur choisit « Continuer » : seule
/// confirmation déclenche la demande système.
Future<bool> afficherExplicationPermission(
  BuildContext context,
  String explication,
) async {
  final reponse = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: const Text('Autorisation nécessaire'),
      content: Text(explication),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Continuer'),
        ),
      ],
    ),
  );
  return reponse ?? false;
}
