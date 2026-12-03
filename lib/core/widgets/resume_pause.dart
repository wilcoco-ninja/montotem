import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/utils/travel_fee.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/core/widgets/bandeau_securite_nuit.dart';

/// Résumé de fin de service (pause) : affiché quand le travailleur passe
/// hors ligne. Deux chiffres clairs, aucun divertissement, aucune saisie :
/// le travailleur levé sait exactement ce que sa journée a produit.
///
/// Le résumé est silencieux quand rien n'a été accompli aujourd'hui
/// (0 mission et 0 gain) : une pause vide ne mérite pas une feuille.
Future<void> montrerResumePause(
  BuildContext context, {
  required String libelleAction,
  required int missionsTerminees,
  required int gainsFcfa,
}) async {
  if (missionsTerminees == 0 && gainsFcfa == 0) return;
  final nuit = BandeauSecuriteNuit.dansLeProtocoleNuit();
  final pluriel = missionsTerminees > 1 ? 's' : '';
  final action = libelleAction[0].toUpperCase() + libelleAction.substring(1);

  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(ctx).bottom),
        child: Container(
          margin: const EdgeInsets.all(14),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.success.withValues(alpha: 0.5)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.emoji_food_beverage_rounded,
                    size: 30,
                    color: AppColors.success,
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Bonne pause !',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Votre service du jour, au moment de passer hors ligne :',
                style: TextStyle(fontSize: 15.5, color: ctx.textSecondary),
              ),
              const SizedBox(height: 14),
              SoftCard(
                child: Column(
                  children: [
                    InfoRow(
                      icon: Icons.task_alt_rounded,
                      label: '$action$pluriel terminée$pluriel aujourd\'hui',
                      value: '$missionsTerminees',
                    ),
                    InfoRow(
                      icon: Icons.payments_rounded,
                      label: 'Gains du jour',
                      value: TravelFee.fcfa(gainsFcfa),
                    ),
                  ],
                ),
              ),
              if (nuit) ...[
                const SizedBox(height: 12),
                const BandeauSecuriteNuit(),
              ],
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Merci, à bientôt'),
              ),
            ],
          ),
        ),
      );
    },
  );
}
