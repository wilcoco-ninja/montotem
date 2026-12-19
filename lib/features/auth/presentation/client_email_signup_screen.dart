import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'dart:async';

import 'package:montotem/core/router/route_continuation.dart';
import 'package:montotem/core/widgets/app_button.dart';
import 'package:montotem/core/widgets/app_text_field.dart';
import 'package:montotem/core/widgets/auth_layout.dart';
import 'package:montotem/features/auth/data/auth_service.dart'
    show ApiException, AuthService, SignUpSansTelephone;
import 'package:montotem/features/auth/presentation/consentement_row.dart';
import 'package:montotem/features/sos/data/pending_sos_request.dart';

/// Inscription CLIENT par e-mail + mot de passe, sans telephone.
///
/// Decision produit : le service SMS/WhatsApp est differe, donc l'inscription
/// client ne passe plus par le numero (l'OTP SMS reste disponible avec le
/// numero quand il sera active). Etapes :
///  1. creation du compte (signUp email + mot de passe) ;
///  2a. session ouverte -> /register/client (profil, photo facultative) ;
///  2b. « Confirm email » actif cote Supabase -> ecran de saisie du code
///      OTP à 6 chiffres (/register/verify/email), avec renvoi limite à
///      60 s. La session n'est ouverte qu'après verification du code.
/// Route : /register/client/email
class ClientEmailSignupScreen extends StatefulWidget {
  const ClientEmailSignupScreen({
    super.key,
    this.destination,
    this.authService,
  });

  final String? destination;
  final AuthService? authService;

  @override
  State<ClientEmailSignupScreen> createState() =>
      _ClientEmailSignupScreenState();
}

class _ClientEmailSignupScreenState extends State<ClientEmailSignupScreen> {
  late final AuthService _service;
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _motDePasse = TextEditingController();
  final _confirmation = TextEditingController();

  bool _chargement = false;
  bool _consentement = false;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    _service = widget.authService ?? AuthService();
  }

  void _annulerInscription() {
    PendingSosRequestStore.instance.clear();
    RouteContinuation.clearPending();
    context.go('/explore');
  }

  @override
  void dispose() {
    _email.dispose();
    _motDePasse.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  String? _validerEmail(String? v) {
    final t = v?.trim() ?? '';
    if (t.isEmpty) return 'Requis';
    final ok = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$').hasMatch(t);
    if (!ok) return 'Adresse e-mail invalide';
    return null;
  }

  String? _validerMotDePasse(String? v) {
    if (v == null || v.length < 8) return 'Au moins 8 caractères';
    return null;
  }

  String? _validerConfirmation(String? v) {
    if (v != _motDePasse.text) {
      return 'Les deux mots de passe ne correspondent pas';
    }
    return null;
  }

  Future<void> _soumettre() async {
    if (_chargement) return;
    FocusScope.of(context).unfocus();
    setState(() => _erreur = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (!_consentement) {
      setState(() {
        _erreur =
            'Veuillez accepter la politique de confidentialité pour '
            'créer votre compte.';
      });
      return;
    }
    setState(() => _chargement = true);
    try {
      final etat = await _service
          .inscrireSansTelephone(email: _email.text, password: _motDePasse.text)
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      if (etat == SignUpSansTelephone.emailAConfirmer) {
        context.go(
          '/register/verify/email'
          '?email=${Uri.encodeComponent(_email.text.trim().toLowerCase())}'
          '&next=/register/client'
          '${widget.destination == null ? '' : '&pending=${Uri.encodeComponent(widget.destination!)}'}',
        );
        return;
      }
      context.go(
        RouteContinuation.append('/register/client', widget.destination),
      );
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _erreur = e.message;
          _chargement = false;
        });
      }
    } on TimeoutException {
      if (mounted) {
        setState(() {
          _erreur = 'La création du compte prend trop de temps. Vérifiez votre réseau puis réessayez.';
          _chargement = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _erreur = 'Erreur réseau. Réessayez dans un instant.';
          _chargement = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.7);

    return AuthShell(
      title: 'Créez votre compte',
      subtitle:
          'E-mail + mot de passe. Vous pourrez utiliser les moyens '
          'de vérification disponibles ensuite.',
      icon: Icons.mail_outline_rounded,
      onBack: _chargement ? null : _annulerInscription,
      footer: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('Déjà un compte ?', style: TextStyle(color: muted)),
          TextButton(
            onPressed: _chargement
                ? null
                : () => context.go(
                    RouteContinuation.append('/login', widget.destination),
                  ),
            child: const Text(
              'Se connecter',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              label: 'Adresse e-mail',
              hint: 'vous@exemple.com',
              icon: Icons.email_outlined,
              controller: _email,
              enabled: !_chargement,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              validator: _validerEmail,
              onSubmitted: (_) =>
                  _chargement ? null : FocusScope.of(context).nextFocus(),
            ),
            const SizedBox(height: 14),
            AppTextField(
              label: 'Mot de passe',
              helper: 'Au moins 8 caractères',
              icon: Icons.lock_outline_rounded,
              controller: _motDePasse,
              obscure: true,
              enabled: !_chargement,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.newPassword],
              validator: _validerMotDePasse,
              onSubmitted: (_) =>
                  _chargement ? null : FocusScope.of(context).nextFocus(),
            ),
            const SizedBox(height: 14),
            AppTextField(
              label: 'Confirmez le mot de passe',
              icon: Icons.lock_reset_outlined,
              controller: _confirmation,
              obscure: true,
              enabled: !_chargement,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.newPassword],
              validator: _validerConfirmation,
              onSubmitted: (_) => _chargement ? null : _soumettre(),
            ),
            const SizedBox(height: 16),
            ConsentementRow(
              value: _consentement,
              onChanged: _chargement
                  ? null
                  : (v) => setState(() => _consentement = v ?? false),
            ),
            if (_erreur != null) ...[
              const SizedBox(height: 14),
              AuthErrorBanner(message: _erreur!),
            ],
            const SizedBox(height: 18),
            AppButton(
              label: 'Créer mon compte',
              icon: Icons.check_rounded,
              loading: _chargement,
              onPressed: _soumettre,
            ),
          ],
        ),
      ),
    );
  }
}
