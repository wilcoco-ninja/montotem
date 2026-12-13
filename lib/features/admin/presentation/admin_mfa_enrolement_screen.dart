// Écran de sécurité MFA du poste admin (R7-F, flavor admin).
//
// Deux modes selon l'état du compte :
//   - ENRÔLEMENT (aucun facteur TOTP vérifié) : QR généré localement depuis
//     l'URI otpauth (qr_flutter — accord utilisateur) + secret en texte
//     copiable comme repli, puis saisie du premier code ;
//   - RE-VÉRIFICATION (facteur déjà vérifié, session à re-monter) : saisie
//     d'un nouveau code TOTP.
//
// La décision de sécurité reste côté serveur (admin_peut_partenaires +
// admin_reauth_recente, migration 20261108000023) : cet écran ne fait que
// guider l'administrateur.
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/widgets/app_button.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/admin/data/admin_mfa_service.dart';

class AdminMfaEnrolementScreen extends StatefulWidget {
  const AdminMfaEnrolementScreen({super.key, this.mfaService});

  /// Injection pour les tests — production : [AdminMfaService()].
  final AdminMfaService? mfaService;

  @override
  State<AdminMfaEnrolementScreen> createState() =>
      _AdminMfaEnrolementScreenState();
}

class _AdminMfaEnrolementScreenState extends State<AdminMfaEnrolementScreen> {
  late final AdminMfaService _mfa = widget.mfaService ?? AdminMfaService();

  bool _chargement = true;
  bool _actionEnCours = false;
  String? _erreur;

  // Mode enrôlement.
  EnrolementTotp? _enrolement;
  // Mode re-vérification (facteur déjà vérifié).
  bool _reverification = false;

  final _codeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _initialiser();
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _initialiser() async {
    setState(() {
      _chargement = true;
      _erreur = null;
    });
    try {
      final facteur = await _mfa.facteurVerifieId();
      if (!mounted) return;
      setState(() {
        _reverification = facteur != null;
        _chargement = facteur == null;
      });
      if (facteur == null) {
        await _demarrerEnrolement();
      }
    } on AdminMfaException catch (e) {
      if (!mounted) return;
      setState(() {
        _erreur = e.message;
        _chargement = false;
      });
    }
  }

  Future<void> _demarrerEnrolement() async {
    try {
      final enr = await _mfa.enroller(friendlyName: 'Console MonTotem');
      if (!mounted) return;
      setState(() {
        _enrolement = enr;
        _erreur = null;
        _chargement = false;
      });
    } on AdminMfaException catch (e) {
      if (!mounted) return;
      setState(() {
        _erreur = e.message;
        _chargement = false;
      });
    }
  }

  Future<void> _confirmerCode() async {
    final code = _codeController.text.trim().replaceAll(' ', '');
    if (code.length < 6) {
      setState(
        () => _erreur =
            'Saisissez le code à 6 chiffres de votre '
            'application d\'authentification.',
      );
      return;
    }
    setState(() {
      _actionEnCours = true;
      _erreur = null;
    });
    try {
      if (_reverification) {
        await _mfa.reverifier(code);
      } else {
        final enr = _enrolement;
        if (enr == null) {
          throw AdminMfaException(
            'Enrôlement non démarré — relancez l\'écran de sécurité.',
          );
        }
        await _mfa.verifierEnrolement(factorId: enr.factorId, code: code);
      }
      if (!mounted) return;
      setState(() => _actionEnCours = false);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Compte sécurisé'),
          content: const Text(
            'Votre session est maintenant protégée par une seconde étape '
            'd\'authentification (TOTP).',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Continuer'),
            ),
          ],
        ),
      );
      if (mounted && context.mounted) context.go('/admin/dashboard');
    } on AdminMfaException catch (e) {
      if (!mounted) return;
      setState(() {
        _erreur = e.message;
        _actionEnCours = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sécurité du compte admin'),
        automaticallyImplyLeading: false,
      ),
      body: ContentWidth(
        maxWidth: 520,
        child: _chargement
            ? const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                // Formulaire court : SingleChildScrollView (et non ListView
                // paresseuse) pour que le QR et la saisie du code restent un
                // bloc unique et trouvable même hors du viewport initial.
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _reverification
                                ? 'Nouvelle vérification requise'
                                : 'Activez la double protection (TOTP)',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _reverification
                                ? 'Pour continuer, confirmez votre identité avec '
                                      'un code de votre application '
                                      'd\'authentification.'
                                : 'Le poste d\'administration exige une seconde '
                                      'étape de connexion : un code à usage unique '
                                      'généré par votre application '
                                      'd\'authentification (TOTP). Le code SMS '
                                      'n\'est pas utilisé pour le personnel.',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (_erreur != null &&
                        !_reverification &&
                        _enrolement == null) ...[
                      Text(
                        _erreur!,
                        style: const TextStyle(
                          color: AppColors.emergency,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 12),
                      AppButton(
                        label: 'Réessayer',
                        onPressed: _actionEnCours ? null : _initialiser,
                      ),
                    ] else ...[
                      if (!_reverification && _enrolement != null) ...[
                        SoftCard(
                          child: Column(
                            children: [
                              Text(
                                '1. Scannez ce code avec votre application '
                                'd\'authentification (Google Authenticator, '
                                'Authy…)',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                              const SizedBox(height: 12),
                              // QR généré localement depuis l'URI otpauth.
                              QrImageView(
                                data: _enrolement!.uri,
                                size: 200,
                                backgroundColor: AppColors.surfaceLight,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Impossible de scanner ? Copiez ce secret dans '
                                'votre application :',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 8),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: scheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: SelectableText(
                                  _enrolement!.secret,
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      SoftCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _reverification
                                  ? '2. Saisissez le code actuel'
                                  : '2. Saisissez le premier code à 6 chiffres',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _codeController,
                              keyboardType: TextInputType.number,
                              maxLength: 6,
                              autofocus: _reverification,
                              decoration: const InputDecoration(
                                labelText: 'Code à 6 chiffres',
                                border: OutlineInputBorder(),
                                counterText: '',
                              ),
                              onSubmitted: (_) => _confirmerCode(),
                            ),
                            if (_erreur != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                _erreur!,
                                style: const TextStyle(
                                  color: AppColors.emergency,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            AppButton(
                              label: _reverification
                                  ? 'Vérifier et continuer'
                                  : 'Activer la double protection',
                              onPressed: _actionEnCours ? null : _confirmerCode,
                              loading: _actionEnCours,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}
