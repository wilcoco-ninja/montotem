import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/ride_model.dart';

/// Rangée des 4 moyens de paiement officiels MonTotem (maquettes client et
/// conducteur) : pilules compactes côte à côte, le moyen retenu pour la
/// course est surligné dans la couleur d'action de la marque.
class MoyensPaiementRow extends StatelessWidget {
  const MoyensPaiementRow({super.key, required this.methode});

  /// Moyen de paiement de la course (surligné dans la rangée).
  final RidePaymentMethod methode;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final m in RidePaymentMethod.values) ...[
          if (m != RidePaymentMethod.values.first) const SizedBox(width: 8),
          Expanded(
            child: _Pilule(methode: m, active: m == methode),
          ),
        ],
      ],
    );
  }
}

class _Pilule extends StatelessWidget {
  const _Pilule({required this.methode, required this.active});

  final RidePaymentMethod methode;
  final bool active;

  IconData get _icone => switch (methode) {
    RidePaymentMethod.cash => Icons.payments_outlined,
    RidePaymentMethod.mtn => Icons.smartphone_rounded,
    RidePaymentMethod.moov => Icons.smartphone_rounded,
    RidePaymentMethod.celtiis => Icons.smartphone_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final fond = active
        ? AppColors.success
        : Theme.of(context).colorScheme.primary.withValues(alpha: 0.06);
    final encre = active ? AppColors.surfaceLight : context.textSecondary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: active ? AppColors.success : encre.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(_icone, size: 14, color: encre),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              methode.libelle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: encre,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
