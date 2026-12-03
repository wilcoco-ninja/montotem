import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:montotem/core/theme/app_colors.dart';

/// Bandeau de sécurité nocturne (21 h – 5 h) des écrans de suivi terrain.
///
/// Il n'apparaît QUE la nuit : en journée il rend un [SizedBox.shrink] et ne
/// coûte rien. La nuit, il met en avant les alertes de sécurité et donne un
/// accès immédiat aux contacts d'urgence / SOS, conformément au protocole
/// nuit de la série Travailleur. Un minuteur léger (60 s) bascule son
/// apparition/disparition sans rebuild du parent.
class BandeauSecuriteNuit extends StatefulWidget {
  const BandeauSecuriteNuit({super.key, this.afficherPartage = false});

  /// Côté Client (protocole nuit) : ajoute le bouton « Partager ma
  /// position » qui ouvre l'écran SOS avec partage direct activé.
  final bool afficherPartage;

  /// L'écran est-il dans le protocole nuit (21 h – 5 h) ?
  static bool dansLeProtocoleNuit([DateTime? moment]) {
    final h = (moment ?? DateTime.now()).hour;
    return h >= 21 || h < 5;
  }

  @override
  State<BandeauSecuriteNuit> createState() => _BandeauSecuriteNuitState();
}

class _BandeauSecuriteNuitState extends State<BandeauSecuriteNuit> {
  Timer? _horloge;
  bool _nuit = BandeauSecuriteNuit.dansLeProtocoleNuit();

  @override
  void initState() {
    super.initState();
    // Une vérification par minute suffit : le seuil change une fois par jour.
    _horloge = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted) return;
      final nuit = BandeauSecuriteNuit.dansLeProtocoleNuit();
      if (nuit != _nuit) setState(() => _nuit = nuit);
    });
  }

  @override
  void dispose() {
    _horloge?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_nuit) return const SizedBox.shrink();
    return Material(
      color: AppColors.navy,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            const Icon(
              Icons.dark_mode_rounded,
              size: 18,
              color: AppColors.brandYellow,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Mode nuit (21 h – 5 h) — restez vigilant',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.surfaceLight,
                    ),
                  ),
                  Text(
                    'Urgence ? Contacts d\'urgence et SOS à un geste.',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.surfaceLight.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ),
            ),
            if (widget.afficherPartage) ...[
              Material(
                color: AppColors.surfaceLight,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => unawaited(context.push('/sos?partage=1')),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.wifi_tethering_rounded,
                          size: 16,
                          color: AppColors.navy,
                        ),
                        SizedBox(width: 5),
                        Text(
                          'Partager ma position',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            color: AppColors.navy,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Material(
              color: AppColors.emergency,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => unawaited(context.push('/sos')),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.emergency_rounded,
                        size: 16,
                        color: AppColors.surfaceLight,
                      ),
                      SizedBox(width: 5),
                      Text(
                        'Urgence',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: AppColors.surfaceLight,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
