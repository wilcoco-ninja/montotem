import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/route_guard.dart';
import '../../../core/theme/app_colors.dart';

/// Écran de découverte : ce qu'un visiteur voit en ouvrant l'application
/// AVANT la carte et sa position. Présente les 3 interfaces MonTotem
/// (Client, Pro métier, Conducteur) dans le style des maquettes :
/// cartes bleu nuit (bgDark du thème, jamais de noir absolu) à accents
/// ambre/or de la marque.
class DecouverteScreen extends StatelessWidget {
  const DecouverteScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // En-tête de marque : logo discret + nom + signature.
              Row(
                children: [
                  Material(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(14),
                    child: const Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(
                        Icons.tour_rounded,
                        color: AppColors.surfaceLight,
                        size: 26,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'MonTotem',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Votre totem de mobilité au Bénin : zémidjan, cloboto, '
                'kloboto, dépannage et SOS — le prestataire vérifié le plus '
                'proche vient à vous.',
                style: TextStyle(
                  fontSize: 15.5,
                  height: 1.45,
                  color: context.textSecondary,
                ),
              ),
              const SizedBox(height: 22),
              const _CarteInterface(
                titre: 'Client',
                sousTitre: 'Commandez une course ou un dépannage en 2 clics, '
                    'suivez votre chauffeur en direct.',
                icone: Icons.person_pin_circle_rounded,
                accent: AppColors.brandYellow,
                trajet: '/',
                cta: 'Ouvrir la carte',
                principal: true,
              ),
              const SizedBox(height: 14),
              const _CarteInterface(
                titre: 'Pro métier',
                sousTitre: 'Atelier, garage, boutique : recevez les clients '
                    'en panne près de vous, appelez-les, échangez.',
                icone: Icons.build_circle_rounded,
                accent: AppColors.amber,
                trajet: '/pro/login',
                cta: 'Espace Pro',
              ),
              const SizedBox(height: 14),
              const _CarteInterface(
                titre: 'Conducteur',
                sousTitre: 'Zémidjan, cloboto, kloboto : gagnez en conduisant, '
                    'au prix officiel.',
                icone: Icons.two_wheeler_rounded,
                accent: AppColors.gold,
                trajet: '/driver/login',
                cta: 'Espace Conducteur',
              ),
              const SizedBox(height: 26),
              FilledButton.icon(
                onPressed: () {
                  // Le visiteur entre : la carte ’/’ redevient
                  // directement accessible (sinon la garde le
                  // renverrait ici en boucle).
                  RouteGuard.decouverteValidee = true;
                  context.go('/');
                },
                icon: const Icon(Icons.map_rounded),
                label: const Text(
                  'Entrer comme visiteur',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => context.go('/login'),
                icon: const Icon(Icons.phone_iphone_rounded),
                label: const Text(
                  'S’inscrire / se connecter',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Prix officiels, chauffeurs vérifiés, protocole nuit 21 h — '
                '5 h. En continuant, vous acceptez notre politique de '
                'confidentialité.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: context.textSecondary),
              ),
              Align(
                alignment: Alignment.center,
                child: TextButton(
                  onPressed: () => context.push('/confidentialite'),
                  child: const Text('Voir la politique de confidentialité'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Carte d'interface : fond bleu nuit Totem (bgDark), icône sur pastille
/// ambre/or, bouton d'entrée. Chaque interface garde son accent.
class _CarteInterface extends StatelessWidget {
  const _CarteInterface({
    required this.titre,
    required this.sousTitre,
    required this.icone,
    required this.accent,
    required this.trajet,
    required this.cta,
    this.principal = false,
  });

  final String titre;
  final String sousTitre;
  final IconData icone;
  final Color accent;
  final String trajet;
  final String cta;

  /// La carte Client est mise en avant (bordure ambre plus visible).
  final bool principal;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.bgDark,
      borderRadius: BorderRadius.circular(20),
      elevation: 2,
      shadowColor: AppColors.navy.withValues(alpha: 0.55),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          if (trajet == '/') RouteGuard.decouverteValidee = true;
          context.go(trajet);
        },
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: principal
                  ? accent.withValues(alpha: 0.85)
                  : accent.withValues(alpha: 0.35),
              width: principal ? 2 : 1,
            ),
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.18),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icone, color: accent, size: 26),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      titre,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        color: AppColors.inkDark,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: accent,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                sousTitre,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: AppColors.textSecondaryDark,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.tonalIcon(
                onPressed: () => context.go(trajet),
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: AppColors.bgDark,
                ),
                icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                label: Text(
                  cta,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
