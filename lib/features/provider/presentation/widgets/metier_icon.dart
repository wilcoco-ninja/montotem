import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/totem_icons.dart';
import 'package:montotem/features/provider/domain/provider_trades.dart';

/// Icône d'un métier MonTotem : pictogramme Totem dédié s'il existe dans
/// [kTotemsMetier] (Zémidjan, tricycles, dépanneuse, pneu…), sinon icône
/// Material de [kIconesMetier], sinon l'outil générique.
///
/// Le pictogramme garde son accent de marque (casque safran du Zémidjan,
/// onde SOS…) ; [color] ne colore que le trait. Aucune constante existante
/// n'est modifiée : kIconesMetier reste la source de repli.
class MetierIcon extends StatelessWidget {
  const MetierIcon(this.metier, {super.key, this.size = 24, this.color});

  final String metier;
  final double size;

  /// Couleur du trait (repli Material et pictogramme Totem). L'accent Totem
  /// reste celui de la marque si non fourni.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final totem = kTotemsMetier[metier];
    if (totem != null) {
      return TotemIcon(totem, size: size, color: color, semanticLabel: metier);
    }
    return Icon(kIconesMetier[metier] ?? Icons.build_outlined, size: size);
  }
}
