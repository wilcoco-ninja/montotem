import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/widgets/app_button.dart';
import 'package:montotem/core/widgets/app_text_field.dart';
import 'package:montotem/core/widgets/auth_layout.dart';
import 'package:montotem/features/admin/data/admin_mfa_service.dart';
import 'package:montotem/features/auth/data/auth_service.dart';

/// Porte ADMIN : console d'administration, e-mail + mot de passe, compte
/// Supabase dont le profil a le rôle `admin`. Aucune autre porte n'y mène :
/// l'adresse n'est liée depuis aucun écran public.
///
/// Route : /admin/login (web uniquement)
class AdminLoginScreen extends StatefulWidget {
  const AdminLoginScreen({super.key});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  static const int _maxEssais = 5;
  static const Duration _blocage = Duration(seconds: 60);
  static const Duration _delaiRequete = Duration(seconds: 15);

  final _formKey = GlobalKey<FormState>();
  final AuthService _authService = AuthService();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  bool _isLoading = false;
  String? _errorMessage;
  int _echecs = 0;
  DateTime? _bloqueJusqua;
  String? _sessionRefusee;

  @override
  void initState() {
    super.initState();
    unawaited(_verifierSessionExistante());
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _verifierSessionExistante() async {
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return;
    setState(() {
      _isLoading = true;
      _sessionRefusee = null;
    });
    try {
      final isAdmin = await client
          .rpc('admin_a_un_poste')
          .timeout(_delaiRequete);
      if (isAdmin != true) {
        if (mounted) {
          setState(
            () => _sessionRefusee =
                'Accès refusé : ce compte n’est pas administrateur.',
          );
        }
        return;
      }
      final uid = client.auth.currentUser?.id;
      if (uid != null) {
        final row = await client
            .from('profiles')
            .select('role, inscription_complete')
            .eq('id', uid)
            .maybeSingle()
            .timeout(_delaiRequete);
        if (row?['role'] != 'admin' || row?['inscription_complete'] != true) {
          if (mounted) {
            setState(
              () => _sessionRefusee =
                  'Accès refusé : profil administrateur incomplet.',
            );
          }
          return;
        }
      }
      final mfa = AdminMfaService();
      final besoinEnrolement = await mfa.besoinEnrolement();
      final aal2Actif = await mfa.aal2Actif();
      if (besoinEnrolement || !aal2Actif) {
        if (mounted) context.go('/admin/mfa');
        return;
      }
      if (mounted) context.go('/admin/dashboard');
    } catch (e, stackTrace) {
      developer.log(
        'Vérification de la session admin impossible',
        error: e,
        stackTrace: stackTrace,
        name: 'AdminLoginScreen',
      );
      if (mounted) {
        setState(
          () => _sessionRefusee = 'Accès refusé : impossible de vérifier les droits administrateur.',
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _seDeconnecter() async {
    setState(() {
      _isLoading = true;
      _sessionRefusee = null;
    });
    try {
      await _authService.signOut().timeout(_delaiRequete);
    } catch (e, stackTrace) {
      developer.log(
        'Déconnexion admin impossible',
        error: e,
        stackTrace: stackTrace,
        name: 'AdminLoginScreen',
      );
      if (mounted) {
        setState(() {
          _errorMessage = 'Déconnexion impossible. Réessayez.';
        });
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _seConnecter() async {
    FocusScope.of(context).unfocus();

    final fin = _bloqueJusqua;
    if (fin != null && DateTime.now().isBefore(fin)) {
      final reste = fin.difference(DateTime.now()).inSeconds + 1;
      setState(() => _errorMessage = 'Trop d\'essais. Patientez $reste s.');
      return;
    }

    setState(() => _errorMessage = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _isLoading = true);
    try {
      final success = await _authService
          .signInAdmin(_emailController.text.trim(), _passwordController.text)
          .timeout(_delaiRequete);
      if (!mounted) return;

      if (!success) {
        _echecs++;
        if (_echecs >= _maxEssais) {
          _bloqueJusqua = DateTime.now().add(_blocage);
          _echecs = 0;
        }
        setState(
          () => _errorMessage =
              'E-mail ou mot de passe incorrect, ou compte non administrateur.',
        );
        return;
      }

      _echecs = 0;
      TextInput.finishAutofillContext();
      final uid = Supabase.instance.client.auth.currentUser?.id;
      if (uid != null) {
        final row = await Supabase.instance.client
            .from('profiles')
            .select('role, inscription_complete')
            .eq('id', uid)
            .maybeSingle()
            .timeout(_delaiRequete);
        if (row?['role'] != 'admin' || row?['inscription_complete'] != true) {
          await _authService.signOut();
          if (mounted) {
            setState(
              () => _sessionRefusee =
                  'Accès refusé : profil administrateur incomplet.',
            );
          }
          return;
        }
      }
      // MFA obligatoire avant toute navigation vers la console.
      final mfa = AdminMfaService();
      final besoinEnrolement = await mfa.besoinEnrolement();
      final aal2Actif = await mfa.aal2Actif();
      final destination = besoinEnrolement || !aal2Actif
          ? '/admin/mfa'
          : '/admin/dashboard';
      if (!mounted) return;
      context.go(destination);
    } catch (e, stackTrace) {
      developer.log(
        'Erreur de connexion admin',
        error: e,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(
        () => _errorMessage = e is TimeoutException
            ? 'La connexion est trop lente. Vérifiez le réseau et réessayez.'
            : 'Une erreur de connexion est survenue. Veuillez réessayer.',
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) {
      return AuthShell(
        title: 'Console web uniquement',
        subtitle:
            'L\'administration de MONTOTEM s\'utilise depuis un '
            'navigateur sur ordinateur.',
        icon: Icons.desktop_windows_outlined,
        onBack: () => context.go('/explore'),
        child: AppButton(
          label: 'Retour à l\'application',
          icon: Icons.arrow_back_rounded,
          onPressed: () => context.go('/explore'),
        ),
      );
    }

    // R7-F : retour après déconnexion pour inactivité (AdminSessionGarde).
    final inactif =
        GoRouterState.of(context).uri.queryParameters['inactif'] == '1';
    return AuthShell(
      title: 'Connexion à la console',
      subtitle: 'Identifiants de l\'équipe MONTOTEM',
      icon: Icons.admin_panel_settings_outlined,
      onBack: _isLoading ? null : () => context.go('/explore'),
      child: AutofillGroup(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (inactif) ...[
                const AuthErrorBanner(
                  message:
                      'Session expirée après inactivité — reconnectez-vous.',
                ),
                const SizedBox(height: 16),
              ],
              if (_sessionRefusee != null) ...[
                AuthErrorBanner(message: _sessionRefusee!),
                const SizedBox(height: 10),
                AppButton(
                  label: 'Se déconnecter',
                  icon: Icons.logout_rounded,
                  loading: _isLoading,
                  onPressed: _seDeconnecter,
                ),
                const SizedBox(height: 16),
              ],
              AppTextField(
                label: 'Adresse e-mail',
                icon: Icons.email_outlined,
                controller: _emailController,
                enabled: !_isLoading,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                validator: (value) {
                  final v = value?.trim() ?? '';
                  if (v.isEmpty) return 'Veuillez saisir votre e-mail';
                  if (!v.contains('@') || !v.contains('.')) {
                    return 'Adresse e-mail invalide';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              AppTextField(
                label: 'Mot de passe',
                icon: Icons.lock_outline,
                controller: _passwordController,
                enabled: !_isLoading,
                obscure: true,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                validator: (value) => (value == null || value.isEmpty)
                    ? 'Veuillez saisir votre mot de passe'
                    : null,
                onSubmitted: (_) {
                  if (!_isLoading) _seConnecter();
                },
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 16),
                AuthErrorBanner(message: _errorMessage!),
              ],
              const SizedBox(height: 22),
              AppButton(
                label: 'Ouvrir la console',
                icon: Icons.login_rounded,
                loading: _isLoading,
                onPressed: _seConnecter,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
