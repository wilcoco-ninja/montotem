import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/router/route_continuation.dart';
import '../../../../core/theme/totem_palette.dart';
import '../../../../core/widgets/app_button.dart';

/// Les actions qui nécessitent un compte.
enum GatedAction {
  contacter,
  rendezVous,

  /// Voir les infos d'un prestataire ou d'un service prestataire.
  voirInfos,

  /// Commander une course en zémidjan ou en kloboto.
  course,

  /// Demander un dépannage express.
  depannage,
}

extension on GatedAction {
  String get titre => switch (this) {
    GatedAction.contacter => 'Pour contacter ce réparateur',
    GatedAction.rendezVous => 'Pour prendre rendez-vous',
    GatedAction.voirInfos => 'Pour voir les infos du prestataire',
    GatedAction.course => 'Pour commander votre course',
    GatedAction.depannage => 'Pour demander un dépannage',
  };
}

/// Exécute [onAllowed] si l'utilisateur est connecté ; sinon ouvre la
/// bottom sheet d'inscription rapide (le visiteur garde sa carte en arrière-plan).
Future<void> requireAuth(
  BuildContext context, {
  required GatedAction action,
  required VoidCallback onAllowed,
  String? prestataireNom,
  String? destination,
}) async {
  if (Supabase.instance.client.auth.currentSession != null) {
    onAllowed();
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => AuthGateSheet(
      action: action,
      prestataireNom: prestataireNom,
      destination: destination,
    ),
  );
}

class AuthGateSheet extends StatelessWidget {
  const AuthGateSheet({
    super.key,
    required this.action,
    this.prestataireNom,
    this.destination,
  });

  final GatedAction action;
  final String? prestataireNom;
  final String? destination;

  void _aller(BuildContext context, String route) {
    final router = GoRouter.of(context);
    Navigator.pop(context);
    router.push(RouteContinuation.append(route, destination));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: isDark
                      ? Totem.lagune.withValues(alpha: 0.36)
                      : Totem.safran.withValues(alpha: 0.30),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: const Icon(
                  Icons.bolt_rounded,
                  size: 34,
                  color: Totem.lagune,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              action.titre,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 21,
                height: 1.15,
                letterSpacing: -0.3,
                fontWeight: FontWeight.w900,
                color: scheme.onSurface,
              ),
            ),
            if (prestataireNom != null) ...[
              const SizedBox(height: 4),
              Text(
                prestataireNom!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              'Connectez-vous ou créez votre compte pour poursuivre '
              'sans perdre votre prochaine étape.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            AppButton(
              label: 'Continuer avec mon numéro',
              icon: Icons.phone_iphone_rounded,
              onPressed: () => _aller(context, '/register/client/email'),
            ),
            const SizedBox(height: 8),
            AppButton(
              label: 'Connexion avec mot de passe',
              variant: AppButtonVariant.text,
              onPressed: () => _aller(context, '/login'),
            ),
            AppButton(
              label: 'Continuer à explorer',
              variant: AppButtonVariant.text,
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }
}
