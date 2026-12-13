import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/router/route_continuation.dart';
import 'package:montotem/core/widgets/app_button.dart';
import 'package:montotem/core/widgets/auth_layout.dart';
import 'package:montotem/features/auth/data/auth_service.dart';
import 'package:montotem/features/sos/data/pending_sos_request.dart';

/// Saisie du code OTP à 6 chiffres reçu par E-MAIL (confirmation
/// d'inscription). La session n'est ouverte qu'après vérification réussie
/// (`verifyOTP` type signup) : aucun accès aux écrans protégés avant.
///
/// Renvoi du code limité par un compte à rebours de 60 s (et côté serveur
/// par `max_frequency`). Le code n'est jamais journalisé.
class EmailOtpVerifyScreen extends StatefulWidget {
  const EmailOtpVerifyScreen({
    super.key,
    required this.email,
    this.pendingDestination,
  });

  final String email;
  final String? pendingDestination;

  @override
  State<EmailOtpVerifyScreen> createState() => _EmailOtpVerifyScreenState();
}

class _EmailOtpVerifyScreenState extends State<EmailOtpVerifyScreen> {
  static const int _delaiRenvoiSecondes = 60;

  final AuthService _service = AuthService();
  final _codeController = TextEditingController();

  bool _chargement = false;
  String? _erreur;
  int _delaiRenvoi = _delaiRenvoiSecondes;
  Timer? _minuteur;

  @override
  void initState() {
    super.initState();
    if (widget.email.trim().isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go('/login');
      });
      return;
    }
    _demarrerDelaiRenvoi();
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  void _demarrerDelaiRenvoi() {
    _minuteur?.cancel();
    setState(() => _delaiRenvoi = _delaiRenvoiSecondes);
    _minuteur = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_delaiRenvoi <= 1) {
        t.cancel();
        setState(() => _delaiRenvoi = 0);
      } else {
        setState(() => _delaiRenvoi -= 1);
      }
    });
  }

  Future<void> _verifier() async {
    if (_chargement) return;

    final code = _codeController.text.trim();
    if (code.length < 6) {
      setState(() => _erreur = 'Entrez le code complet à 6 chiffres.');
      return;
    }

    setState(() {
      _chargement = true;
      _erreur = null;
    });

    try {
      await _service.verifyEmailOtp(widget.email, code);
      if (!mounted) return;
      context.go(
        RouteContinuation.append(
          '/register/client',
          widget.pendingDestination,
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _erreur = e.message;
        _chargement = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _erreur = 'Vérification impossible. Vérifiez votre connexion.';
        _chargement = false;
      });
    }
  }

  Future<void> _renvoyer() async {
    if (_chargement || _delaiRenvoi > 0) return;

    setState(() {
      _chargement = true;
      _erreur = null;
    });
    try {
      await _service.resendEmailOtp(widget.email);
      if (!mounted) return;
      setState(() => _chargement = false);
      _demarrerDelaiRenvoi();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nouveau code envoyé par e-mail.')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _erreur = e.message;
        _chargement = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _erreur = 'Impossible de renvoyer le code. Vérifiez votre connexion.';
        _chargement = false;
      });
    }
  }

  Future<void> _retour() async {
    PendingSosRequestStore.instance.clear();
    RouteContinuation.clearPending();
    await _service.signOut();
    if (!mounted) return;
    context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final emailMasque = _masquerEmail(widget.email);

    return AuthShell(
      title: 'Confirmez votre e-mail',
      subtitle: 'Code à 6 chiffres envoyé à\n$emailMasque',
      icon: Icons.mark_email_unread_outlined,
      onBack: _chargement ? null : _retour,
      footer: TextButton.icon(
        onPressed: _chargement ? null : _retour,
        icon: const Icon(Icons.close_rounded, size: 18),
        label: const Text("Annuler l'inscription"),
        style: TextButton.styleFrom(
          foregroundColor: onSurface.withValues(alpha: 0.7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _codeController,
            enabled: !_chargement,
            autofocus: true,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            maxLength: 6,
            autofillHints: const [AutofillHints.oneTimeCode],
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: 10,
            ),
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (val) {
              if (_erreur != null) setState(() => _erreur = null);
              if (val.trim().length == 6 && !_chargement) _verifier();
            },
            decoration: const InputDecoration(
              hintText: '••••••',
              counterText: '',
              contentPadding: EdgeInsets.symmetric(vertical: 20),
            ),
          ),
          if (_erreur != null) ...[
            const SizedBox(height: 14),
            AuthErrorBanner(message: _erreur!),
          ],
          const SizedBox(height: 22),
          AppButton(
            label: 'Vérifier le code',
            icon: Icons.verified_outlined,
            loading: _chargement,
            onPressed: _verifier,
          ),
          const SizedBox(height: 4),
          AppButton(
            label: _delaiRenvoi > 0
                ? 'Renvoyer le code (${_delaiRenvoi}s)'
                : 'Renvoyer le code',
            variant: AppButtonVariant.text,
            onPressed: (_chargement || _delaiRenvoi > 0) ? null : _renvoyer,
          ),
        ],
      ),
    );
  }

  /// Affiche un e-mail partiellement masqué (jamais complet à l'écran
  /// partagé, jamais dans les logs) : j•••••@domaine.
  static String _masquerEmail(String email) {
    final at = email.indexOf('@');
    if (at <= 0) return email;
    final nom = email.substring(0, at);
    final domaine = email.substring(at);
    return '${nom.substring(0, 1)}•••••$domaine';
  }
}
