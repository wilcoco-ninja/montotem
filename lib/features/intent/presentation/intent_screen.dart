import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:montotem/core/theme/app_theme.dart';

/// Écran d'intention : après connexion, le client ne voit qu'une seule
/// question : « Que puis-je faire pour toi ? »
///
/// Deux parcours :
///  - « Je suis en panne »       → assistant SOS complet
///    (/assistant/panne : position, sécurité, véhicule, panne, dépanneur) ;
///  - « Je veux faire une course » → choix du véhicule (Zémidjan, Cloboto,
///    Kloboto) puis parcours course (/ride/new).
class IntentScreen extends StatefulWidget {
  const IntentScreen({super.key});

  @override
  State<IntentScreen> createState() => _IntentScreenState();
}

class _IntentScreenState extends State<IntentScreen> {
  /// null = question principale ; sinon l'utilisateur a choisi « course »
  /// et voit les 3 véhicules.
  bool _choixCourse = false;

  void _retourQuestion() => setState(() => _choixCourse = false);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_choixCourse ? 'Quel véhicule ?' : 'MonTotem'),
        leading: _choixCourse
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: _retourQuestion,
              )
            : null,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
          children: [
            Text(
              _choixCourse
                  ? 'Avec quel véhicule ?'
                  : 'Que puis-je faire pour toi ?',
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 32),
            if (!_choixCourse) ...[
              _CarteIntention(
                icone: Icons.report_problem_rounded,
                couleur: AppTheme.errorColor,
                titre: 'Je suis en panne',
                sousTitre:
                    'Dépannage rapide : position, sécurité, véhicule, '
                    'dépanneur garanti.',
                onTap: () => context.push('/assistant/panne'),
              ),
              const SizedBox(height: 16),
              _CarteIntention(
                icone: Icons.two_wheeler_rounded,
                couleur: AppTheme.successColor,
                titre: 'Je veux faire une course',
                sousTitre: 'Zémidjan, Cloboto ou Kloboto, au prix officiel.',
                onTap: () => setState(() => _choixCourse = true),
              ),
            ] else ...[
              _CarteIntention(
                icone: Icons.two_wheeler_rounded,
                couleur: AppTheme.warningColor,
                titre: 'Zémidjan',
                sousTitre: 'Moto-taxi : rapide dans le trafic.',
                onTap: () => context.push('/ride/new?kind=zemidjan'),
              ),
              const SizedBox(height: 16),
              _CarteIntention(
                icone: Icons.directions_bus_filled_rounded,
                couleur: AppTheme.successColor,
                titre: 'Cloboto',
                sousTitre: 'Tricycle passagers :courses courtes, en famille.',
                onTap: () => context.push('/ride/new?kind=tricycle_passenger'),
              ),
              const SizedBox(height: 16),
              _CarteIntention(
                icone: Icons.local_shipping_rounded,
                couleur: AppTheme.successColor,
                titre: 'Kloboto',
                sousTitre: 'Tricycle fret : transport de marchandises.',
                onTap: () => context.push('/ride/new?kind=tricycle_fret'),
              ),
            ],
            const SizedBox(height: 32),
            TextButton(
              onPressed: () => context.go('/'),
              child: const Text('Explorer la carte'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CarteIntention extends StatelessWidget {
  const _CarteIntention({
    required this.icone,
    required this.couleur,
    required this.titre,
    required this.sousTitre,
    required this.onTap,
  });

  final IconData icone;
  final Color couleur;
  final String titre;
  final String sousTitre;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: couleur.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icone, color: couleur, size: 30),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titre,
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      sousTitre,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}
