import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/responsive.dart';
import '../../../core/widgets/app_ui.dart';
import '../../../core/widgets/client_ui.dart';
import '../../auth/data/auth_service.dart';
import '../../requests/data/client_profile_service.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/widgets/transport_asset_image.dart';

/// Onglet « Compte » de l'espace client.
class ClientProfileScreen extends StatefulWidget {
  const ClientProfileScreen({super.key});

  @override
  State<ClientProfileScreen> createState() => _ClientProfileScreenState();
}

class _ClientProfileScreenState extends State<ClientProfileScreen> {
  final ClientProfileService _service = ClientProfileService();
  ClientProfile? _profil;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    if (_loading && _profil != null) return;
    setState(() => _loading = true);
    try {
      final p = await _service.charger().timeout(const Duration(seconds: 15));
      if (!mounted) return;
      setState(() {
        _profil = p;
        _loading = false;
      });
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _profil = null;
        _loading = false;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.tr('requestTimeout'))));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _profil = null;
        _loading = false;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.tr('networkLost'))));
    }
  }

  Future<void> _deconnecter() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Se déconnecter ?'),
        content: const Text('Vous pourrez vous reconnecter à tout moment.'),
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
            child: const Text('Se déconnecter'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    // La file outbox est conservée et reste liée à ce compte.
    if (!await AuthService().signOut()) return;

    if (!mounted) return;

    // 3. Redirection vers la page d'accueil / carte
    context.go('/');
  }

  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  /// Suppression de compte : double confirmation explicite, puis RPC serveur
  /// (anonymisation + révocation des sessions), puis sortie vers la carte.
  Future<void> _supprimerCompte() async {
    final confirme = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer votre compte ?'),
        content: const Text(
          'Cette action est définitive. Votre nom, votre contact et votre '
          'photo seront effacés, vos notifications et sessions supprimées. '
          'Les écritures financières déjà réalisées sont conservées de façon '
          'anonyme pour les obligations comptables.\n\n'
          'Voulez-vous vraiment supprimer votre compte ?',
        ),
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
            child: const Text('Supprimer définitivement'),
          ),
        ],
      ),
    );

    if (confirme != true) return;

    setState(() => _loading = true);
    try {
      if (!await _service.supprimerCompte()) {
        if (mounted) setState(() => _loading = false);
        return;
      }
      if (!mounted) return;
      context.go('/');
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.message.contains('COMPTE_ADMIN')
                ? 'Un compte administrateur se retire via un autre '
                      'administrateur.'
                : "Suppression impossible pour l'instant. Réessayez dans un "
                      'instant.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Suppression impossible pour l\'instant. Réessayez dans un '
            'instant.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mon compte'),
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
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _profil == null
            ? Center(
                child: SingleChildScrollView(
                  child: ErrorState(
                    message: 'Impossible de charger votre profil.',
                    onRetry: _charger,
                  ),
                ),
              )
            : _contenu(_profil!),
      ),
    );
  }

  Widget _contenu(ClientProfile p) {
    final scheme = Theme.of(context).colorScheme;
    final gutter = context.gutter;
    final contact = [
      if ((p.phone ?? '').isNotEmpty) p.phone!,
      if ((p.email ?? '').isNotEmpty) p.email!,
    ].join(' · ');

    return RefreshIndicator(
      onRefresh: _charger,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        children: [
          ContentWidth(
            maxWidth: 640,
            child: Padding(
              padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 12),

                  // ── Identité ───────────────────────────────────────────
                  Row(
                    children: [
                      ClientAvatar(
                        name: p.nomAffiche,
                        photoUrl: p.photoUrl,
                        radius: 34,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.nomAffiche,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                              ),
                            ),
                            if (contact.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text(
                                  contact,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    color: context.textSecondary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // ── Points d'étoiles ───────────────────────────────────
                  ClientCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.stars_rounded,
                              size: 32,
                              color: AppColors.gold,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                '${p.starPoints} points d\'étoiles',
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '+10 points par avis, +5 si votre commentaire fait '
                          'au moins 20 caractères.',
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.4,
                            color: context.textSecondary,
                          ),
                        ),
                        if (p.historique.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Divider(height: 1, color: scheme.outlineVariant),
                          for (final e in p.historique)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          e.libelle,
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          _date(e.date),
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: context.textTertiary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    '${e.delta >= 0 ? '+' : ''}${e.delta}',
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                      color: context.readable(
                                        AppColors.success,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── Raccourcis ─────────────────────────────────────────
                  ClientGroup(
                    children: [
                      ClientListRow(
                        icon: Icons.route_outlined,
                        leadingWidget: TransportAssetGroupIcon(
                          semanticLabel: context.tr('rides'),
                          size: 16,
                        ),
                        title: 'Mes courses',
                        onTap: () => context.push('/rides'),
                      ),
                      ClientListRow(
                        icon: Icons.card_giftcard_rounded,
                        title: "Coffres d'étoiles",
                        subtitle: 'Blagues et devinettes pendant l\'attente',
                        onTap: () => context.push('/coffres'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  ClientGroup(
                    children: [
                      ClientListRow(
                        icon: Icons.privacy_tip_outlined,
                        title: 'Politique de confidentialité',
                        subtitle: 'Données traitées, durée, vos droits (APDP)',
                        onTap: () => context.push('/confidentialite'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  ClientGroup(
                    children: [
                      ClientListRow(
                        icon: Icons.logout_rounded,
                        title: 'Se déconnecter',
                        destructive: true,
                        trailing: const SizedBox.shrink(),
                        onTap: _deconnecter,
                      ),
                      ClientListRow(
                        icon: Icons.person_off_rounded,
                        title: 'Supprimer mon compte',
                        subtitle: 'Efface vos données personnelles (définitif)',
                        destructive: true,
                        trailing: const SizedBox.shrink(),
                        onTap: _supprimerCompte,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
