import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/totem_icons.dart';
import 'package:montotem/core/utils/travel_fee.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/core/widgets/entete_univers.dart';
import 'package:montotem/features/driver/data/driver_service.dart';
import 'package:montotem/features/provider/data/provider_identity_service.dart';
import 'package:montotem/features/requests/data/mission_service.dart';
import 'package:montotem/features/requests/presentation/widgets/provider_momo_sheet.dart';
import 'package:montotem/features/requests/domain/mission_payment_model.dart';
import 'package:montotem/features/auth/data/auth_service.dart';
import 'package:montotem/features/rides/domain/ride_model.dart';

Widget _iconeMode(RideKind? kind, Color couleur) {
  final glyph = switch (kind) {
    RideKind.zemidjan => TotemGlyph.zemidjan,
    RideKind.tricyclePassagers => TotemGlyph.clobotoPassager,
    RideKind.tricycleFret => TotemGlyph.klobotoColis,
    null => null,
  };
  if (glyph != null) {
    return TotemIcon(glyph, size: 44, color: couleur);
  }
  return Icon(
    kind?.icone ?? Icons.two_wheeler_rounded,
    size: 44,
    color: couleur,
  );
}

/// Profil conducteur : infos, indicateurs, wallet, dÃ©connexion.
class DriverProfileScreen extends StatefulWidget {
  const DriverProfileScreen({super.key});

  @override
  State<DriverProfileScreen> createState() => _DriverProfileScreenState();
}

class _DriverProfileScreenState extends State<DriverProfileScreen> {
  final DriverService _driver = DriverService();
  final ProviderIdentityService _identiteService = ProviderIdentityService();
  final MissionService _missionService = MissionService();

  DriverInfo? _info;
  IdentityStatus? _identite;
  Map<String, dynamic>? _wallet;
  int _nbAvis = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final info = await _driver.charger();
      final wallet = await _driver.wallet();
      final identite = await _identiteService.statut();
      if (!mounted) return;
      setState(() {
        _info = info;
        _wallet = wallet;
        _identite = identite;
        _error = null;
      });

      final uid = Supabase.instance.client.auth.currentUser?.id;
      if (uid != null) {
        try {
          final avis = await _missionService.statsAvis(uid);
          if (mounted) setState(() => _nbAvis = avis.nbAvis);
        } catch (_) {
          // Indicateur secondaire : son absence ne bloque pas le profil.
        }
      }
    } on DriverException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Impossible de charger votre profil. VÃ©rifiez la connexion.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Ouvre la feuille de configuration Mobile Money puis recharge le profil.
  Future<void> _configurerMomo() async {
    await showProviderMomoSheet(context);
    if (!mounted) return;
    await _charger();
  }

  /// Dossier d'identitÃ© : photos prises Ã  la camÃ©ra, vÃ©rifiÃ©es par l'admin.
  Widget _carteDossierIdentite(ColorScheme scheme, DriverInfo info) {
    final id = _identite;
    final soumis = id?.soumis ?? false;
    final statut = id?.statutValidation ?? info.statutValidation;

    final (icone, couleur, titre, sousTitre) = !soumis
        ? (
            Icons.photo_camera_rounded,
            scheme.error,
            'Dossier obligatoire â€” Ã  envoyer',
            'Prenez en photo votre piÃ¨ce d\'identitÃ©, votre visage et votre '
                'vÃ©hicule. Sans ce dossier, votre compte ne peut pas Ãªtre '
                'validÃ©.',
          )
        : switch (statut) {
            'approved' => (
              Icons.verified_rounded,
              AppColors.success,
              'Dossier validÃ©',
              'Votre identitÃ© est vÃ©rifiÃ©e. Vous Ãªtes visible des clients.',
            ),
            'rejected' => (
              Icons.error_outline_rounded,
              scheme.error,
              'Dossier refusÃ©',
              'Corrigez et renvoyez vos photos : '
                  '${id?.motifRefus ?? 'motif communiquÃ© par l\'administration'}.',
            ),
            _ => (
              Icons.hourglass_top_rounded,
              AppColors.amber,
              'En cours de vÃ©rification',
              'L\'administration MonTotem examine vos photos. '
                  'Vous serez notifiÃ© dÃ¨s la dÃ©cision.',
            ),
          };

    final aAction = !soumis || statut == 'rejected';
    return SoftCard(
      onTap: aAction
          ? () async {
              await context.push('/provider/identity');
              if (mounted) unawaited(_charger());
            }
          : null,
      color: aAction ? couleur.withValues(alpha: 0.08) : null,
      child: Row(
        children: [
          Icon(icone, size: 32, color: couleur),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titre,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: couleur,
                  ),
                ),
                Text(
                  sousTitre,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.35,
                    color: context.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (aAction)
            const Icon(Icons.chevron_right_rounded)
          else
            Icon(Icons.check_rounded, size: 22, color: couleur),
        ],
      ),
    );
  }

  Future<void> _deconnecter() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Se dÃ©connecter ?'),
        content: const Text('Vous pourrez vous reconnecter Ã  tout moment.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: const Text('Se dÃ©connecter'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (!await AuthService().signOut()) return;
    if (!mounted) return;
    context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    // En-tÃªte d'identitÃ© de l'univers conducteur en remplacement de
    // l'AppBar plate.
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: EnteteUnivers(
                titre: 'Mon profil conducteur',
                sousTitre: 'IdentitÃ©, vÃ©hicule et wallet',
                onRetour: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/driver/home');
                  }
                },
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: SingleChildScrollView(
                        child: ErrorState(message: _error!, onRetry: _charger),
                      ),
                    )
                  : _info == null
                  ? const Center(
                      child: EmptyState(
                        icon: Icons.person_off_rounded,
                        title: 'Profil introuvable',
                        message: 'Reconnectez-vous ou vÃ©rifiez votre inscription conducteur.',
                      ),
                    )
                  : _contenu(_info!),
            ),
          ],
        ),
      ),
    );
  }

  Widget _contenu(DriverInfo info) {
    final scheme = Theme.of(context).colorScheme;
    final wallet = _wallet;
    final balance = (wallet?['balance_fcfa'] as num?)?.toInt() ?? 0;
    final blocked = wallet?['blocked'] == true;

    return ContentWidth(
      maxWidth: 640,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SoftCard(
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  height: 44,
                  child: _iconeMode(info.rideKind, AppColors.amber),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        info.nomAffiche?.isNotEmpty == true
                            ? info.nomAffiche!
                            : (info.rideKind?.libelle ?? 'Conducteur'),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        info.ville?.isNotEmpty == true
                            ? '${info.rideKind?.libelle ?? 'Conducteur'} Â· ${info.ville}'
                            : (info.rideKind?.description ?? 'Conducteur'),
                        style: TextStyle(
                          fontSize: 14,
                          color: context.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      StatusPill(
                        label: info.libelleValidation,
                        color: info.valide
                            ? scheme.secondary
                            : info.rejete
                            ? scheme.error
                            : scheme.tertiary,
                        icon: info.valide
                            ? Icons.verified_rounded
                            : info.rejete
                            ? Icons.error_outline_rounded
                            : Icons.hourglass_top_rounded,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SectionTitle('Mon dossier d\'identitÃ©'),
          _carteDossierIdentite(scheme, info),
          if (!info.valide) ...[
            const SizedBox(height: 12),
            if (info.rejete)
              SoftCard(
                color: scheme.error.withValues(alpha: 0.08),
                child: Row(
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      color: scheme.error,
                      size: 30,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Dossier refusÃ©${info.rejectionReason == null ? '' : ' : ${info.rejectionReason}'}\n'
                        'Reprenez votre inscription pour corriger votre dossier.',
                        style: TextStyle(
                          fontSize: 14,
                          color: scheme.error,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              SoftCard(
                color: AppColors.amber.withValues(alpha: 0.10),
                child: Row(
                  children: [
                    const Icon(
                      Icons.hourglass_top_rounded,
                      color: AppColors.amber,
                      size: 30,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Votre dossier est en attente de validation par '
                        'l\'administration MonTotem. Vous recevrez une '
                        'notification dÃ¨s validation.',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: context.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SectionTitle('Mes courses'),
          SoftCard(
            onTap: () => context.push('/driver/rides'),
            child: const Row(
              children: [
                Icon(Icons.history_rounded, size: 30, color: AppColors.navy),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Historique de mes courses',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text('Courses terminÃ©es, en cours et annulÃ©es'),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
          const SectionTitle('Indicateurs'),
          SoftCard(
            child: Column(
              children: [
                InfoRow(
                  icon: Icons.star_rounded,
                  label: 'Ma note',
                  value:
                      '${info.noteMoyenne.toStringAsFixed(1)} ($_nbAvis avis)',
                ),
                InfoRow(
                  icon: Icons.task_alt_rounded,
                  label: 'Courses terminÃ©es',
                  value: '${info.missionsCompletees}',
                ),
                InfoRow(
                  icon: Icons.verified_rounded,
                  label: 'Statut',
                  value: info.libelleValidation,
                ),
              ],
            ),
          ),
          const SectionTitle('Mobile Money'),
          SoftCard(
            onTap: _configurerMomo,
            child: Row(
              children: [
                Icon(
                  info.momoConfigure
                      ? Icons.check_circle_rounded
                      : Icons.add_circle_outline_rounded,
                  color: info.momoConfigure
                      ? AppColors.success
                      : scheme.primary,
                  size: 30,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        info.momoConfigure
                            ? 'Compte configurÃ©'
                            : 'Configurer mon compte',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        info.momoConfigure
                            ? '${PayMethod.fromCode(info.momoOperateur).libelle}'
                                  ' Â· ${info.momoNumero ?? ''}'
                            : 'NÃ©cessaire pour recevoir les paiements '
                                  'Mobile Money des clients.',
                        style: TextStyle(
                          fontSize: 14,
                          color: context.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
          const SectionTitle('Portefeuille'),
          SoftCard(
            onTap: () => context.push('/provider/wallet'),
            child: Row(
              children: [
                Icon(
                  blocked
                      ? Icons.lock_outline_rounded
                      : Icons.account_balance_wallet_outlined,
                  color: blocked ? scheme.error : scheme.primary,
                  size: 32,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        TravelFee.fcfa(balance),
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        blocked
                            ? 'Portefeuille bloquÃ© Â· Rechargez-le'
                            : 'Mon solde',
                        style: TextStyle(
                          fontSize: 14,
                          color: blocked ? scheme.error : context.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
          const SizedBox(height: 24),
          AppButton(
            label: 'Se dÃ©connecter',
            icon: Icons.logout_rounded,
            variant: AppButtonVariant.secondary,
            onPressed: _deconnecter,
          ),
        ],
      ),
    );
  }
}
