import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_space.dart';
import '../theme/space_scope.dart';
import '../theme/univers.dart';

/// En-tête d'identité d'un univers MONTOTEM.
///
/// Un seul widget pour les QUATRE univers, chacun avec sa signature :
///
///  - client / conducteur / prestataire : carte en DÉGRADÉ d'identité
///    (lagune, safran, signal) avec bordure de verre, glow de l'univers,
///    badge d'icône et titres compacts (letterSpacing resserré) ;
///  - admin : version PLATE et dense (surface unie, bordure fine, aucun
///    glow) pour préserver la lisibilité haute densité de la console.
///
/// Utilisable au sommet de n'importe quel écran vitrine en remplacement
/// d'une AppBar plate : [onRetour] ajoute un bouton retour rond, [action]
/// réserve la droite de l'en-tête (icône wallet, filtre…).
class EnteteUnivers extends StatelessWidget {
  const EnteteUnivers({
    super.key,
    required this.titre,
    this.sousTitre,
    this.icone,
    this.action,
    this.onRetour,
    this.compact = false,
  });

  /// Titre principal de l'écran.
  final String titre;

  /// Sous-titre (phrase d'identité, contexte de l'écran).
  final String? sousTitre;

  /// Icône du badge (défaut : icône d'identité de l'univers).
  final IconData? icone;

  /// Widget ancré à droite (bouton wallet, filtre…).
  final Widget? action;

  /// Si non null : bouton retour rond à gauche de l'en-tête.
  final VoidCallback? onRetour;

  /// Version compacte (moins de padding, rayon réduit) pour les écrans
  /// denses (listes longues, tablette).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final sig = Univers.ofContext(context);
    final space = SpaceScope.of(context);
    final admin = space == AppSpace.admin;
    final theme = Theme.of(context);
    final encre = admin ? theme.colorScheme.onSurface : sig.encre;
    final radius = compact ? (admin ? 8.0 : 18.0) : (admin ? 10.0 : 24.0);
    // Padding responsive : les grands écrans (tablette, web) respirent
    // davantage sans casser la mise en page des téléphones.
    final large = MediaQuery.widthOf(context) >= 720;
    final pad = compact
        ? const EdgeInsets.symmetric(horizontal: 14, vertical: 12)
        : EdgeInsets.symmetric(
            horizontal: large ? 24 : 18,
            vertical: large ? 20 : 16,
          );

    final Decoration decoration;
    final List<BoxShadow> lueurs = <BoxShadow>[];
    if (sig.gradient != null) {
      lueurs.add(
        BoxShadow(
          // Glow d'identité de l'univers (décor, jamais sous du texte).
          color: sig.glow.withValues(alpha: 0.35),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      );
      decoration = BoxDecoration(
        gradient: sig.gradient,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: AppColors.verreBord, width: 1.2),
        boxShadow: lueurs,
      );
    } else {
      // Univers admin : surface plate, bordure fine, AUCUNE lueur —
      // la console reste sobre et dense.
      decoration = BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: theme.colorScheme.outline.withValues(alpha: 0.6),
        ),
      );
    }

    final titreStyle = TextStyle(
      color: encre,
      fontSize: compact ? 19 : 22,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.5,
      height: 1.1,
    );
    final sousTitreStyle = TextStyle(
      color: encre.withValues(alpha: admin ? 0.75 : 0.85),
      fontSize: compact ? 12.5 : 13.5,
      fontWeight: FontWeight.w600,
      height: 1.25,
    );

    final Widget identite = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            titre,
            style: titreStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (sousTitre != null) ...[
            const SizedBox(height: 3),
            Text(
              sousTitre!,
              style: sousTitreStyle,
              // Version non compacte : 2 lignes autorisées — la phrase
              // d'identité ne doit pas dégénérer en pilule tronquée.
              maxLines: compact ? 1 : 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );

    return DecoratedBox(
      decoration: decoration,
      child: Padding(
        padding: pad,
        child: Row(
          children: [
            if (onRetour != null) ...[
              _RondRetour(encre: encre, admin: admin, onTap: onRetour!),
              const SizedBox(width: 12),
            ],
            Container(
              width: compact ? 38 : 44,
              height: compact ? 38 : 44,
              decoration: BoxDecoration(
                color: encre.withValues(alpha: 0.14),
                shape: BoxShape.circle,
                border: Border.all(color: encre.withValues(alpha: 0.30)),
              ),
              child: Icon(
                icone ?? sig.icone,
                size: compact ? 20 : 24,
                color: encre,
              ),
            ),
            const SizedBox(width: 12),
            identite,
            if (action != null) ...[const SizedBox(width: 8), action!],
          ],
        ),
      ),
    );
  }
}

/// Bouton retour rond posé sur l'en-tête de l'univers.
class _RondRetour extends StatelessWidget {
  const _RondRetour({
    required this.encre,
    required this.admin,
    required this.onTap,
  });

  final Color encre;
  final bool admin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: encre.withValues(alpha: admin ? 0.08 : 0.14),
            border: Border.all(color: encre.withValues(alpha: 0.30)),
          ),
          child: Icon(Icons.arrow_back_rounded, size: 20, color: encre),
        ),
      ),
    );
  }
}
