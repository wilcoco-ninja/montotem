import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/totem_icons.dart';
import 'package:montotem/core/widgets/client_ui.dart';

/// Écran d'intention : après connexion, le client ne voit qu'une seule
/// question : « Que puis-je faire pour toi ? »
///
/// Deux parcours :
///  - « Je suis en panne »       → assistant SOS complet
///    (/assistant/panne : position, sécurité, véhicule, panne, dépanneur) ;
///  - « Je veux faire une course » → choix du véhicule (Zémidjan, Cloboto,
///    Kloboto) puis parcours course (/ride/new).
///
/// Nouvelle apparence (maquette client) : mêmes primitives que l'accueil
/// (ClientIntentTile, en-tête MonTotem, pictogrammes Totem). Les couleurs
/// d'accent sont des couleurs TEXTE AAA (≥ 7:1) ; le rouge d'urgence
/// ([AppColors.emergencyStrong]) reste réservé au parcours panne.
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

  // ── UI : nouvelle apparence (même vocabulaire que l'accueil client) ──────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            _entete(context),
            const SizedBox(height: 18),
            Text(
              _choixCourse
                  ? 'Avec quel véhicule ?'
                  : 'Que puis-je faire pour toi ?',
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                height: 1.15,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _choixCourse
                  ? 'Course au prix officiel, chauffeur vérifié.'
                  : 'Dites-moi ce dont vous avez besoin.',
              style: TextStyle(fontSize: 15, color: context.textSecondary),
            ),
            const SizedBox(height: 20),
            if (!_choixCourse) ...[
              ClientIntentTile(
                icon: const TotemIcon(
                  TotemGlyph.panne,
                  size: 30,
                  color: AppColors.emergencyStrong,
                ),
                etiquette: 'Urgence',
                titre: 'Je suis en panne',
                sousTitre: 'Position, sécurité, véhicule, dépanneur garanti.',
                color: AppColors.emergencyStrong,
                onTap: () => context.push('/assistant/panne'),
              ),
              const SizedBox(height: 12),
              ClientIntentTile(
                icon: TotemIcon(
                  TotemGlyph.zemidjan,
                  size: 30,
                  color: Theme.of(context).colorScheme.primary,
                ),
                etiquette: 'Prix officiel',
                titre: 'Je veux faire une course',
                sousTitre: 'Zémidjan, Cloboto ou Kloboto, au prix officiel.',
                color: Theme.of(context).colorScheme.primary,
                onTap: () => setState(() => _choixCourse = true),
              ),
            ] else ...[
              ClientIntentTile(
                icon: const TotemIcon(TotemGlyph.zemidjan, size: 30),
                etiquette: 'Safran',
                titre: 'Zémidjan',
                sousTitre: 'Moto-taxi : rapide dans le trafic.',
                color: AppColors.amberText,
                onTap: () => context.push('/ride/new?kind=zemidjan'),
              ),
              const SizedBox(height: 12),
              ClientIntentTile(
                icon: const TotemIcon(
                  TotemGlyph.clobotoPassager,
                  size: 30,
                  color: AppColors.successText,
                ),
                etiquette: 'Passagers',
                titre: 'Cloboto',
                sousTitre: 'Tricycle passagers : courses courtes, en famille.',
                color: AppColors.successText,
                onTap: () => context.push('/ride/new?kind=tricycle_passenger'),
              ),
              const SizedBox(height: 12),
              ClientIntentTile(
                icon: const TotemIcon(
                  TotemGlyph.klobotoColis,
                  size: 30,
                  color: AppColors.successText,
                ),
                etiquette: 'Fret',
                titre: 'Kloboto',
                sousTitre: 'Tricycle fret : transport de marchandises.',
                color: AppColors.successText,
                onTap: () => context.push('/ride/new?kind=tricycle_fret'),
              ),
            ],
            const SizedBox(height: 16),
            Center(
              child: TextButton(
                onPressed: () => context.go('/'),
                child: const Text('Explorer la carte'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// En-tête de marque, identique à l'accueil client (logo + badge).
  /// Le retour n'apparaît que sur l'écran de choix du véhicule.
  Widget _entete(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        if (_choixCourse) ...[
          IconButton(
            tooltip: 'Retour',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: _retourQuestion,
          ),
          const SizedBox(width: 4),
        ],
        const TotemIcon(TotemGlyph.mark, size: 34),
        const SizedBox(width: 10),
        Text(
          'MonTotem',
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.4,
            color: scheme.primary,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            'Client',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: scheme.primary,
            ),
          ),
        ),
        const Spacer(),
      ],
    );
  }
}
