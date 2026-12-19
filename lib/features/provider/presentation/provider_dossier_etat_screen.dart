import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/security/protection_ecran.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/utils/app_request_timeout.dart';
import 'package:montotem/core/utils/app_logger.dart';
import 'package:montotem/core/utils/user_error_message.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/auth/data/quick_auth_service.dart';
import 'package:montotem/features/provider/data/pro_compte_service.dart';

/// Écran « Mon dossier d'inscription » (phase R7, points A + B).
///
/// Principe : inscription ≠ vérification ≠ visibilité.
/// - le prestataire confirme son contact (OTP NATIF Supabase Auth : SMS,
///   WhatsApp ou email au choix) puis soumet son dossier ;
/// - la vérification est ASYNCHRONE : le dossier attend une décision de
///   l'équipe partenaires (délai de traitement annoncé lu dans app_config,
///   72 h par défaut) — un afflux d'inscriptions crée une file d'attente,
///   jamais un blocage ;
/// - aucune décision de sécurité côté client : le serveur relit le contact
///   dans auth.users, la machine à états est un trigger serveur, et le
///   contact confirmé ne donne AUCUN badge (il prouve l'accès au numéro ou
///   à l'email, pas l'identité).
///
/// Le contact confirmé est TOUJOURS celui de la session (numéro / email
/// lus dans auth.currentUser) : jamais un numéro tiers — cela éviterait
/// de déplacer la confirmation hors du compte du prestataire.
///
/// Flag `pro.onboarding_v2.enabled` = 0 : l'entrée est masquée dans le
/// profil, et cet écran affiche un bandeau d'information (le serveur
/// refuse toute écriture de toute façon).
class ProviderDossierEtatScreen extends StatefulWidget {
  const ProviderDossierEtatScreen({super.key, this.service});

  /// Injecté pour les tests (défaut : le vrai service Supabase).
  final ProCompteService? service;

  @override
  State<ProviderDossierEtatScreen> createState() =>
      _ProviderDossierEtatScreenState();
}

class _ProviderDossierEtatScreenState extends State<ProviderDossierEtatScreen> {
  late final ProCompteService _service = widget.service ?? ProCompteService();
  final QuickAuthService _auth = QuickAuthService();

  ProCompteEtatCourant _etat = ProCompteEtatCourant.vide;
  int _delaiHeures = 72;
  bool _loading = true;
  bool _busy = false;
  String? _erreur;

  // R7-E : état de visibilité SOS (niveau de panne choisi 1/2/3).
  // La carte n'apparaît que si le serveur répond (flag R7 ouvert) —
  // en cas d'échec elle est simplement masquée, sans blocage.
  ProVisibiliteEtat? _visibilite;
  int _niveauVisibilite = 1;

  @override
  void initState() {
    super.initState();
    unawaited(ProtectionEcran.activer());
    _charger();
  }

  @override
  void dispose() {
    unawaited(ProtectionEcran.desactiver());
    super.dispose();
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _charger() async {
    setState(() {
      _loading = true;
      _erreur = null;
    });
    try {
      final etat = await _service.chargerEtat().timeout(appRequestTimeout);
      final delai = await _service.delaiTraitementHeures().timeout(
        appRequestTimeout,
      );
      ProVisibiliteEtat? visibilite;
      try {
        visibilite = await _service
            .visibiliteEtat(niveauPanne: _niveauVisibilite)
            .timeout(appRequestTimeout);
      } catch (error) {
        AppLog.erreur(
          'ProviderDossier',
          'Chargement de la visibilité SOS indisponible',
          error,
        );
      }
      if (!mounted) return;
      setState(() {
        _etat = etat;
        _delaiHeures = delai;
        _visibilite = visibilite;
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _erreur = messageErreurUtilisateur(
            context,
            error,
            source: 'ProviderDossier',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Change le niveau de panne simulé (1/2/3) et relit la visibilité côté
  /// serveur (pro_visibilite_etat) — aucune décision prise côté client.
  Future<void> _changerNiveau(int niveau) async {
    setState(() => _niveauVisibilite = niveau);
    try {
      final v = await _service
          .visibiliteEtat(niveauPanne: niveau)
          .timeout(appRequestTimeout);
      if (!mounted) return;
      setState(() => _visibilite = v);
    } catch (error) {
      if (mounted) {
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'ProviderDossierVisibility',
          ),
        );
      }
    }
  }

  // ── Confirmation du contact (OTP natif Supabase) ─────────────────────────

  Future<void> _confirmerParSms({required bool whatsapp}) async {
    final phone = _contactsSession.$1;
    if (phone == null || phone.isEmpty) {
      _msg('Aucun numéro de téléphone sur votre compte : confirmez par email.');
      return;
    }
    await _envoyerPuisVerifier(
      titre: whatsapp ? 'Code envoyé par WhatsApp' : 'Code envoyé par SMS',
      consigne: 'Saisissez le code reçu au numéro de votre compte.',
      envoyer: () => _auth.sendOtp(
        phone,
        channel: whatsapp ? OtpChannel.whatsapp : OtpChannel.sms,
      ),
      verifier: (code) => _auth.verifyOtp(phone, code),
      canal: whatsapp ? 'whatsapp' : 'sms',
    );
  }

  Future<void> _confirmerParEmail() async {
    final email = _contactsSession.$2;
    if (email == null || email.isEmpty) {
      _msg('Aucune adresse email sur votre compte : confirmez par SMS.');
      return;
    }
    await _envoyerPuisVerifier(
      titre: 'Code envoyé par email',
      consigne: 'Saisissez le code reçu à l\'adresse de votre compte.',
      envoyer: () => _auth.sendOtpEmail(email),
      verifier: (code) => _auth.verifyOtpEmail(email, code),
      canal: 'email',
    );
  }

  /// Envoie le code OTP natif, demande sa saisie, vérifie, puis déclare la
  /// confirmation côté serveur (RPC `pro_confirmer_contact` — le serveur
  /// relit le contact dans auth.users, le client ne le fournit jamais).
  Future<void> _envoyerPuisVerifier({
    required String titre,
    required String consigne,
    required Future<void> Function() envoyer,
    required Future<void> Function(String code) verifier,
    required String canal,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await envoyer().timeout(appRequestTimeout);
      if (!mounted) return;
      final code = await _demanderCode(titre, consigne);
      if (code == null || code.trim().isEmpty) return;
      await verifier(code.trim()).timeout(appRequestTimeout);
      final res = await _service
          .confirmerContact(canal)
          .timeout(appRequestTimeout);
      if (!mounted) return;
      _msg(res.message);
      await _charger();
    } on QuickAuthException catch (e) {
      if (mounted) _msg(e.message);
    } on ProCompteException catch (e) {
      if (mounted) _msg(e.message);
    } catch (error) {
      if (mounted) {
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'ProviderDossierContact',
            ecriture: true,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Boîte de saisie du code (6 chiffres attendus — jamais de code stocké
  /// côté client au-delà de la saisie).
  Future<String?> _demanderCode(String titre, String consigne) {
    final controleur = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(titre),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(consigne),
            const SizedBox(height: 12),
            TextField(
              controller: controleur,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Code reçu',
                hintText: '••••••',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controleur.text),
            child: const Text('Confirmer'),
          ),
        ],
      ),
    );
  }

  // ── Soumission du dossier ─────────────────────────────────────────────────

  Future<void> _soumettre() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final res = await _service.soumettreDossier().timeout(appRequestTimeout);
      if (!mounted) return;
      _msg(res.message);
      await _charger();
    } on ProCompteException catch (e) {
      if (mounted) _msg(e.message);
    } catch (error) {
      if (mounted) {
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'ProviderDossierWrite',
            ecriture: true,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── Construction ──────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Mon dossier d\'inscription')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _erreur != null
          ? Center(
              child: SingleChildScrollView(
                child: ErrorState(message: _erreur!, onRetry: _charger),
              ),
            )
          : ContentWidth(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!_etat.active)
                      SoftCard(
                        child: Column(
                          children: [
                            const Icon(Icons.lock_outline_rounded, size: 32),
                            const SizedBox(height: 8),
                            Text(
                              'Le suivi de dossier est momentanément '
                              'indisponible.',
                              style: Theme.of(context).textTheme.titleMedium,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Votre inscription reste enregistrée : '
                              'revenez un peu plus tard.',
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      )
                    else ...[
                      _carteEtat(scheme),
                      const SizedBox(height: 16),
                      _carteEtapes(scheme),
                      const SizedBox(height: 16),
                      if (_visibilite != null) ...[
                        _carteVisibilite(scheme),
                        const SizedBox(height: 16),
                      ],
                      _carteAction(scheme),
                    ],
                    const SizedBox(height: 28),
                  ],
                ),
              ),
            ),
    );
  }

  /// Carte d'état principal (pastille + message adapté).
  Widget _carteEtat(ColorScheme scheme) {
    final etat = _etat.etat;
    final (couleur, icone, message) = switch (etat) {
      ProCompteEtat.inscrit => (
        scheme.primary,
        Icons.person_outline_rounded,
        'Votre inscription est créée. Confirmez votre contact pour '
            'continuer.',
      ),
      ProCompteEtat.contactConfirme => (
        scheme.secondary,
        Icons.mark_email_read_outlined,
        'Contact confirmé : soumettez votre dossier pour l\'examen.',
      ),
      ProCompteEtat.dossierSoumis => (
        scheme.tertiary,
        Icons.schedule_rounded,
        'Dossier reçu : votre examen est en file. Réponse annoncée sous '
            '~$_delaiHeures h.',
      ),
      ProCompteEtat.enVerification => (
        scheme.tertiary,
        Icons.fact_check_outlined,
        'Votre dossier est en cours d\'examen par l\'équipe partenaires. '
            'Réponse annoncée sous ~$_delaiHeures h.',
      ),
      ProCompteEtat.verifie => (
        scheme.secondary,
        Icons.verified_outlined,
        'Votre dossier est vérifié : votre profil est renforcé auprès des '
            'clients.',
      ),
      ProCompteEtat.refuse => (
        AppColors.emergency,
        Icons.error_outline_rounded,
        'Votre dossier a été refusé. L\'équipe partenaires peut vous '
            'réouvrir la soumission après correction.',
      ),
      ProCompteEtat.suspendu => (
        AppColors.emergency,
        Icons.block_rounded,
        'Votre compte est suspendu : contactez notre équipe.',
      ),
    };
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatusPill(label: etat.libelle, color: couleur, icon: icone),
          const SizedBox(height: 12),
          Text(message, style: Theme.of(context).textTheme.bodyLarge),
          if (_etat.majLe != null) ...[
            const SizedBox(height: 8),
            Text(
              'Dernière mise à jour : '
              '${_formatDate(_etat.majLe!)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  /// Parcours affiché : les étapes du prestataire (la machine à états est
  /// côté serveur — cet affichage n'autorise rien, il montre le chemin).
  Widget _carteEtapes(ColorScheme scheme) {
    const etapes = [
      ProCompteEtat.inscrit,
      ProCompteEtat.contactConfirme,
      ProCompteEtat.dossierSoumis,
      ProCompteEtat.enVerification,
      ProCompteEtat.verifie,
    ];
    final indiceCourant = etapes.indexOf(_etat.etat);
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Votre parcours'),
          for (var i = 0; i < etapes.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(
                    i < indiceCourant
                        ? Icons.check_circle_rounded
                        : i == indiceCourant
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded,
                    color: i < indiceCourant
                        ? scheme.secondary
                        : i == indiceCourant
                        ? scheme.primary
                        : scheme.outline,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      etapes[i].libelle,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: i == indiceCourant
                            ? FontWeight.w800
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          const Text(
            'Chaque étape est vérifiée par notre équipe : votre inscription '
            'et vos informations restent protégées.',
            style: TextStyle(fontSize: 13),
          ),
        ],
      ),
    );
  }

  /// Carte « Ma visibilité SOS » (R7-E) : montre, pour un niveau de panne
  /// choisi (1/2/3), pourquoi le prestataire est ou n'est pas visible.
  /// - chaque étape est lue côté serveur (pro_visibilite_etat) : contact
  ///   confirmé, recharge suffisante (seulement si un seuil est posé dans
  ///   app_config), compétence compatible, dossier vérifié ;
  /// - le message affiché vient du serveur : première étape manquante, en
  ///   français, JAMAIS de motif interne de l'équipe ;
  /// - la recharge aide la visibilité mais ne donne JAMAIS le statut
  ///   « vérifié » (décision humaine de l'équipe partenaires).
  Widget _carteVisibilite(ColorScheme scheme) {
    final v = _visibilite!;
    final etapes = <(bool, String)>[
      (v.contactOk, 'Contact confirmé'),
      if (v.seuilFcfa > 0)
        (
          v.rechargeOk,
          'Recharge suffisante '
              '(${v.soldeFcfa} FCFA disponibles, seuil ${v.seuilFcfa} FCFA)',
        ),
      (v.competenceOk, 'Compétence compatible avec ce niveau de panne'),
      (v.verifieOk, 'Dossier vérifié par notre équipe'),
    ];
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Ma visibilité SOS'),
          const Text(
            'Selon la gravité de la panne (niveau 1 = simple, niveau 3 = '
            'critique), chaque étape ci-dessous doit être cochée pour que '
            'les clients vous trouvent.',
            style: TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final n in const [1, 2, 3])
                ChoiceChip(
                  label: Text('Panne niveau $n'),
                  selected: _niveauVisibilite == n,
                  onSelected: (_) => _changerNiveau(n),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final (ok, libelle) in etapes)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(
                    ok
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_off_rounded,
                    color: ok ? scheme.secondary : scheme.outline,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      libelle,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          StatusPill(
            label: v.visible
                ? 'Visible pour ce niveau de panne'
                : 'Pas encore visible pour ce niveau',
            color: v.visible ? scheme.secondary : scheme.primary,
            icon: v.visible
                ? Icons.visibility_rounded
                : Icons.visibility_off_rounded,
          ),
          if (v.message.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(v.message, style: const TextStyle(fontSize: 13)),
          ],
          const SizedBox(height: 8),
          const Text(
            'La recharge peut aider votre visibilité : elle ne donne jamais '
            'le statut « vérifié », qui est décidé par notre équipe.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }

  /// Contacts de la SESSION (jamais saisis par l'utilisateur) — lus en
  /// tolérant l'absence de session (tests, déconnexion) : null alors.
  (String? phone, String? email) get _contactsSession {
    try {
      final user = Supabase.instance.client.auth.currentUser;
      return (user?.phone, user?.email);
    } catch (_) {
      return (null, null);
    }
  }

  /// Carte d'action : ce que le prestataire PEUT faire maintenant — et
  /// rien d'autre (aucun état posé au-delà de « dossier soumis »).
  Widget _carteAction(ColorScheme scheme) {
    final (phone, email) = _contactsSession;

    switch (_etat.etat) {
      case ProCompteEtat.inscrit:
        return SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionTitle('Confirmez votre contact'),
              const Text(
                'Le contact confirmé prouve l\'accès à votre numéro ou à '
                'votre email. Il ne remplace pas la vérification de votre '
                'identité et ne donne aucun badge.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              if (phone != null && phone.isNotEmpty) ...[
                AppButton(
                  label: 'Recevoir un code par SMS',
                  icon: Icons.sms_outlined,
                  loading: _busy,
                  onPressed: () => _confirmerParSms(whatsapp: false),
                ),
                const SizedBox(height: 8),
                AppButton(
                  label: 'Recevoir un code par WhatsApp',
                  icon: Icons.chat_outlined,
                  variant: AppButtonVariant.secondary,
                  loading: _busy,
                  onPressed: () => _confirmerParSms(whatsapp: true),
                ),
                const SizedBox(height: 8),
              ],
              if (email != null && email.isNotEmpty)
                AppButton(
                  label: 'Recevoir un code par email',
                  icon: Icons.alternate_email_rounded,
                  variant: phone != null && phone.isNotEmpty
                      ? AppButtonVariant.secondary
                      : AppButtonVariant.primary,
                  loading: _busy,
                  onPressed: _confirmerParEmail,
                ),
            ],
          ),
        );
      case ProCompteEtat.contactConfirme:
        return SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionTitle('Soumettez votre dossier'),
              const Text(
                'Vos informations sont enregistrées. Soumettez-les : '
                'l\'équipe partenaires les examine sans bloquer votre '
                'activité.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              AppButton(
                label: 'Soumettre mon dossier',
                icon: Icons.send_rounded,
                loading: _busy,
                onPressed: _soumettre,
              ),
            ],
          ),
        );
      case ProCompteEtat.dossierSoumis:
      case ProCompteEtat.enVerification:
        return SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionTitle('Examen en cours'),
              const Text(
                'Votre dossier attend une décision : l\'afflux d\'inscriptions '
                'crée une file d\'attente, jamais un blocage. Vous serez '
                'informé de la décision.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 8),
              InfoRow(
                icon: Icons.timer_outlined,
                label: 'Délai annoncé',
                value: '~$_delaiHeures heures',
              ),
            ],
          ),
        );
      case ProCompteEtat.verifie:
        return const SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionTitle('Dossier vérifié'),
              Text(
                'Merci : votre profil gagne la confiance des clients. '
                'Vos métiers et compétences vérifiés restent visibles dans '
                'les écrans dédiés.',
                style: TextStyle(fontSize: 13),
              ),
            ],
          ),
        );
      case ProCompteEtat.refuse:
        return SoftCard(
          color: scheme.surfaceContainerHighest,
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionTitle('Dossier refusé'),
              Text(
                'Un refus n\'est pas une fin : après correction de votre '
                'dossier, l\'équipe partenaires peut vous rouvrir la '
                'soumission. La fraude, elle, passe par une suspension.',
                style: TextStyle(fontSize: 13),
              ),
            ],
          ),
        );
      case ProCompteEtat.suspendu:
        return SoftCard(
          color: scheme.surfaceContainerHighest,
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionTitle('Compte suspendu'),
              Text(
                'Contactez notre équipe : la réactivation est décidée par un '
                'humain, jamais automatique.',
                style: TextStyle(fontSize: 13),
              ),
            ],
          ),
        );
    }
  }

  String _formatDate(DateTime d) {
    String deux(int n) => n.toString().padLeft(2, '0');
    return '${deux(d.day)}/${deux(d.month)}/${d.year} '
        '${deux(d.hour)}:${deux(d.minute)}';
  }
}
