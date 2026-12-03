// lib/features/fun/presentation/widgets/carte_verification_conducteur.dart
//
// Carte de vérification (item 4) : dès que le conducteur approche à moins
// de 100 m (ou est arrivé), le divertissement se ferme et cette carte
// remplace le module d'attente. Elle affiche UNIQUEMENT les informations
// de vérification : photo de profil, plaque (ou identifiant court) et code
// de sécurité à 6 chiffres généré côté serveur à l'acceptation (F-32).
// Données réelles uniquement : un champ manquant affiche un libellé
// explicite, jamais une donnée inventée.

import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/widgets/app_ui.dart';

class CarteVerificationConducteur extends StatelessWidget {
  const CarteVerificationConducteur({
    super.key,
    required this.nom,
    this.photoUrl,
    this.plaque,
    this.code,
    this.numero,
    this.onAppeler,
  });

  final String nom;

  /// Photo de profil du conducteur (chemin/URL avatar public), ou null.
  final String? photoUrl;

  /// Plaque du véhicule déclaré, ou identifiant court de repli.
  final String? plaque;

  /// Code de sécurité à 6 chiffres à transmettre au conducteur, ou null.
  final String? code;

  final VoidCallback? onAppeler;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final codePropre = (code ?? '').trim();

    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.verified_user_rounded,
                size: 22,
                color: scheme.secondary,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Vérifiez avant de monter',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              if (onAppeler != null)
                IconButton.filledTonal(
                  iconSize: 22,
                  tooltip: 'Appeler le conducteur',
                  icon: const Icon(Icons.call_rounded),
                  onPressed: onAppeler,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _photo(context),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nom,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      (plaque ?? '').trim().isEmpty
                          ? 'Plaque non renseignée'
                          : 'Plaque : ${(plaque ?? '').trim()}',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: context.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                const Text(
                  'Code de sécurité',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  codePropre.isEmpty ? 'Non communiqué' : codePropre,
                  style: TextStyle(
                    fontSize: 30,
                    letterSpacing: 8,
                    fontWeight: FontWeight.w800,
                    color: codePropre.isEmpty
                        ? context.textSecondary
                        : scheme.primary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Ne partez que si la photo et la plaque correspondent. '
                  'Communiquez le code uniquement au bon conducteur.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: context.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Photo réelle si disponible, sinon l'icône du métier — jamais d'image
  /// générique qui ferait passer un inconnu pour le bon conducteur.
  Widget _photo(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final url = (photoUrl ?? '').trim();
    if (url.isEmpty) {
      return CircleAvatar(
        radius: 30,
        backgroundColor: scheme.primary.withValues(alpha: 0.12),
        child: Icon(Icons.person_rounded, size: 30, color: scheme.primary),
      );
    }
    return ClipOval(
      child: SizedBox(
        width: 60,
        height: 60,
        child: Image.network(
          url,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => CircleAvatar(
            radius: 30,
            backgroundColor: scheme.primary.withValues(alpha: 0.12),
            child: Icon(Icons.person_rounded, size: 30, color: scheme.primary),
          ),
        ),
      ),
    );
  }
}
