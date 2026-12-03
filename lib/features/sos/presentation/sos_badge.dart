import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_theme.dart';
import 'package:montotem/core/theme/app_colors.dart';

/// Badges de compatibilité du parcours SOS (phase R4).
///
/// Règles :
///   - 'verifie'  → « Qualifié pour votre panne (vérifié) » (vert) ;
///   - 'declare'  → « Compétence déclarée, non vérifiée » (ambre — JAMAIS
///     présenté comme vérifié) ;
///   - toute autre valeur ou null → badge masqué (non compatible ou flag
///     désactivé : comportement actuel).
/// Aucun document, chemin de fichier ou pièce n'est affiché ici.

/// Libellé du badge de compatibilité, ou null si masqué.
String? sosCompatibiliteLibelle(String? compatibilite) =>
    switch (compatibilite) {
      'verifie' => 'Qualifié pour votre panne (vérifié)',
      'declare' => 'Compétence déclarée, non vérifiée',
      _ => null,
    };

/// Libellés des qualifications DÉRIVÉES (codes renvoyés par le serveur).
/// Code inconnu → null : jamais de donnée brute affichée au client.
String? sosQualificationLibelle(String code) => switch (code) {
  'diplome_verifie' => 'Diplôme vérifié',
  'maitre_artisan' => 'Attestation de maître artisan',
  'habilitation_validee' => 'Habilitation validée',
  _ => null,
};

/// Badge coloré unique (compatibilité ou qualification).
class SosBadge extends StatelessWidget {
  const SosBadge({
    super.key,
    required this.libelle,
    required this.couleur,
    required this.icone,
  });

  final String libelle;
  final Color couleur;
  final IconData icone;

  @override
  Widget build(BuildContext context) {
    // Fond pâle dérivé + texte plein : contraste élevé (objectif WCAG AAA)
    // sans jamais utiliser le rouge d'urgence (réservé au SOS / alertes
    // critiques — ici on reste vert/ambre).
    final fond = Color.alphaBlend(
      couleur.withValues(alpha: 0.14),
      AppColors.surfaceLight,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: couleur.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icone, size: 15, color: couleur),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              libelle,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: couleur, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

/// Badge de compatibilité d'un prestataire pour la panne choisie.
/// Masqué (n'affiche RIEN) si non compatible ou si les badges sont désactivés.
class SosBadgeCompatibilite extends StatelessWidget {
  const SosBadgeCompatibilite({super.key, required this.compatibilite});

  final String? compatibilite;

  @override
  Widget build(BuildContext context) {
    final libelle = sosCompatibiliteLibelle(compatibilite);
    if (libelle == null) return const SizedBox.shrink();
    return SosBadge(
      libelle: libelle,
      couleur: compatibilite == 'verifie'
          ? AppTheme.successColor
          : AppTheme.warningColor,
      icone: compatibilite == 'verifie'
          ? Icons.verified_rounded
          : Icons.history_edu_rounded,
    );
  }
}

/// Rangée de badges d'un prestataire : compatibilité + qualifications
/// dérivées + interventions réussies. Rien ne s'affiche sans données.
class SosBadgesPrestataire extends StatelessWidget {
  const SosBadgesPrestataire({
    super.key,
    required this.compatibilite,
    required this.qualifications,
    this.nbInterventionsReussies,
  });

  final String? compatibilite;
  final List<String> qualifications;
  final int? nbInterventionsReussies;

  @override
  Widget build(BuildContext context) {
    final badges = <Widget>[
      if (sosCompatibiliteLibelle(compatibilite) != null)
        SosBadgeCompatibilite(compatibilite: compatibilite),
      for (final q in qualifications)
        if (sosQualificationLibelle(q) != null)
          SosBadge(
            libelle: sosQualificationLibelle(q)!,
            couleur: AppTheme.primaryColor,
            icone: Icons.workspace_premium_rounded,
          ),
    ];

    final interventions = nbInterventionsReussies;
    final ligneInterventions = interventions != null && interventions > 0
        ? Text(
            '$interventions intervention(s) réussie(s)',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.outline,
              fontWeight: FontWeight.w600,
            ),
          )
        : null;

    if (badges.isEmpty && ligneInterventions == null) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (badges.isNotEmpty)
            Wrap(spacing: 6, runSpacing: 6, children: badges),
          if (ligneInterventions != null) ...[
            if (badges.isNotEmpty) const SizedBox(height: 4),
            ligneInterventions,
          ],
        ],
      ),
    );
  }
}
