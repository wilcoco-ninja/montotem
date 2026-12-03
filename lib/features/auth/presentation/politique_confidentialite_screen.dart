import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

/// Politique de confidentialité MonTotem.
///
/// Route publique : /confidentialite — accessible depuis l'écran de
/// consentement à l'inscription et depuis l'espace compte. Le même texte est
/// publié sur la passerelle web (/confidentialite) pour les exigences des
/// stores (Google Play, App Store).
///
/// Cadre légal : loi n° 2017-20 du 20 avril 2018 portant code du numérique en
/// République du Bénin (APDP — Autorité de Protection des Données à caractère
/// Personnel).
class PolitiqueConfidentialiteScreen extends StatelessWidget {
  const PolitiqueConfidentialiteScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurface.withValues(alpha: 0.75);

    Widget section(String titre, List<String> paragraphes) => Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titre,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          for (final p in paragraphes)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                p,
                style: TextStyle(fontSize: 14.5, height: 1.5, color: muted),
              ),
            ),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Politique de confidentialité'),
        leading: IconButton(
          tooltip: 'Retour',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/');
            }
          },
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Dernière mise à jour : novembre 2026',
                style: TextStyle(fontSize: 13, color: muted),
              ),
              const SizedBox(height: 16),
              section('1. Qui traite vos données ?', [
                "MonTotem est un service d'assistance et de dépannage routier "
                    'qui met en relation des usagers (clients, conducteurs) et des '
                    'prestataires (dépanneurs, réparateurs). Les données à '
                    'caractère personnel décrites dans la présente politique sont '
                    'traitées par MonTotem, responsable du traitement, conformément '
                    'à la loi n° 2017-20 du 20 avril 2018 portant code du numérique '
                    'en République du Bénin et sous le contrôle de l\'APDP '
                    '(Autorité de Protection des Données à caractère Personnel).',
              ]),
              section('2. Quelles données sont traitées ?', [
                'Compte : e-mail ou numéro de téléphone, mot de passe (jamais '
                    'lisible), nom et prénom ou pseudo, photo de profil.',
                'Localisation : position approximative pour la carte et le '
                    'matching, position précise pendant une course ou une mission '
                    'de dépannage (jamais en arrière-plan sans suivi actif).',
                "Dossiers prestataires : documents d'identité et justificatifs "
                    '(KYC), compétences, comptes de réception Mobile Money. Ces '
                    'documents sont stockés chiffrés, ne sont jamais publics et '
                    'ne sont consultables que par leur propriétaire et les '
                    'administrateurs habilités.',
                'Paiements : références de transaction, montants et statuts '
                    'des recharges et commissions. Aucun code PIN ni numéro de '
                    'carte ne transite par MonTotem — les paiements sont traités '
                    'par des prestataires agréés (Mobile Money, passerelles '
                    'certifiées).',
                'Technique : jetons de notification, type d\'appareil, '
                    "journaux de sécurité. Aucune donnée personnelle n'est écrite "
                    'dans les journaux applicatifs (ils sont masqués et désactivés '
                    'en production).',
              ]),
              section('3. Pourquoi ces données ?', [
                'Exécuter le service : créer votre compte, vous authentifier, '
                    'trouver le prestataire le plus proche, suivre la course ou la '
                    'mission, vous notifier.',
                'Sécuriser la plateforme : vérification des prestataires '
                    '(KYC), prévention de la fraude, sécurité des transactions '
                    "financières (obligation légale d'intérêt légitime).",
                'Améliorer le service : statistiques agrégées, sans '
                    'identification individuelle.',
                "Aucune donnée n'est vendue, louée ou cédée à des tiers à des "
                    'fins publicitaires. Aucun traceur publicitaire n\'est intégré '
                    "à l'application.",
              ]),
              section('4. Combien de temps ?', [
                'Les données de compte sont conservées tant que le compte est '
                    'actif. Après suppression de compte : les données '
                    "d'identification (nom, contact, photo) sont effacées ou "
                    'anonymisées ; les pièces relatives aux transactions et au '
                    'grand livre financier sont conservées au titre des '
                    'obligations comptables, sous forme non rattachable à votre '
                    'identité.',
              ]),
              section('5. Vos droits', [
                'Accès, rectification, opposition et effacement : depuis '
                    "l'application (Compte) ou en écrivant à l'équipe MonTotem "
                    'via les canaux de contact officiels publiés sur le site.',
                'Suppression du compte : Menu Compte → « Supprimer mon '
                    "compte ». L'opération est définitive : profil anonymisé, "
                    'notifications et jetons purgés, sessions révoquées.',
                "Vous pouvez également saisir l'APDP pour toute réclamation "
                    'relative à la protection de vos données personnelles.',
              ]),
              section('6. Sécurité', [
                'Chiffrement en transit (HTTPS uniquement), sessions et '
                    "jetons stockés dans l'enclave sécurisée de l'appareil, "
                    'contrôles d\'accès serveur par rôle (RLS), écritures '
                    'financières réservées aux fonctions serveur, protection des '
                    'écrans sensibles (documents KYC, portefeuille) contre la '
                    "capture d'écran. Les sauvegardes système de l'appareil "
                    "n'incluent pas les données de l'application.",
              ]),
              section('7. Mineurs', [
                "Le service n'est pas destiné aux personnes de moins de 18 "
                    "ans ; aucun compte n'est créé volontairement pour un mineur.",
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
