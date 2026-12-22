import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/models/app_user.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/console_palette.dart';
import 'package:montotem/features/admin/data/admin_service.dart';
import 'package:montotem/core/widgets/metier_or_transport_icon.dart';

/// Module d'administration pour la consultation et la recherche d'utilisateurs.
class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  final AdminService _adminService = AdminService();
  List<AppUser> _users = [];
  String _recherche = '';
  String _filtre = 'tous';
  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _errorMessage;

  /// Actualisation automatique (plus aucun bouton Actualiser).
  Timer? _rafraichissement;

  @override
  void initState() {
    super.initState();
    _chargerUtilisateurs();
    _rafraichissement = Timer.periodic(
      const Duration(seconds: 60),
      (_) => unawaited(_chargerUtilisateurs(silencieux: true)),
    );
  }

  @override
  void dispose() {
    _rafraichissement?.cancel();
    super.dispose();
  }

  Future<void> _chargerUtilisateurs({bool silencieux = false}) async {
    if (!mounted) return;
    if (!silencieux && _users.isEmpty) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    } else if (silencieux) {
      setState(() => _isRefreshing = true);
    }

    try {
      final users = await _adminService.obtenirUtilisateurs();
      if (!mounted) return;
      setState(() {
        _users = users;
        _isLoading = false;
        _isRefreshing = false;
        _errorMessage = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Impossible de charger la liste des utilisateurs.';
        _isLoading = false;
        _isRefreshing = false;
      });
    }
  }

  List<AppUser> get _utilisateursFiltres {
    final q = _recherche.trim().toLowerCase();
    return _users.where((u) {
      final matchRole = switch (_filtre) {
        'clients' => u.role == UserRole.client,
        'prestataires' => u.role == UserRole.provider,
        'admins' => u.role == UserRole.admin,
        _ => true,
      };
      if (!matchRole) return false;
      if (q.isEmpty) return true;
      return (u.name ?? '').toLowerCase().contains(q) ||
          (u.firstName ?? '').toLowerCase().contains(q) ||
          (u.businessName ?? '').toLowerCase().contains(q) ||
          (u.metier ?? '').toLowerCase().contains(q) ||
          (u.ville ?? '').toLowerCase().contains(q) ||
          u.phone.toLowerCase().contains(q) ||
          u.role.value.contains(q);
    }).toList();
  }

  Map<String, int> get _compteRoles => {
    'clients': _users.where((u) => u.role == UserRole.client).length,
    'prestataires': _users.where((u) => u.role == UserRole.provider).length,
    'admins': _users.where((u) => u.role == UserRole.admin).length,
    'tous': _users.length,
  };

  Color _couleurRole(UserRole role) {
    final scheme = Theme.of(context).colorScheme;
    return switch (role) {
      UserRole.admin => ConsolePalette.purple,
      UserRole.provider => scheme.onSecondary,
      UserRole.client => scheme.primary,
    };
  }

  String _libelleRole(UserRole role) => switch (role) {
    UserRole.admin => 'Admin',
    UserRole.provider => 'Prestataire',
    UserRole.client => 'Client',
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Annuaire des Utilisateurs'),
        actions: [const SizedBox(width: 8)],
      ),
      body: ContentWidth(
        maxWidth: 900,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                onChanged: (v) => setState(() => _recherche = v),
                decoration: InputDecoration(
                  hintText: 'Rechercher par nom, téléphone ou rôle...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                ),
              ),
            ),
            if (_isRefreshing) const LinearProgressIndicator(minHeight: 2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final entry in {
                      'tous': 'Tous',
                      'clients': 'Clients',
                      'prestataires': 'Prestataires',
                      'admins': 'Admins',
                    }.entries)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(
                            '${entry.value} '
                            '(${_compteRoles[entry.key] ?? 0})',
                          ),
                          selected: _filtre == entry.key,
                          showCheckmark: false,
                          onSelected: (_) =>
                              setState(() => _filtre = entry.key),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${_utilisateursFiltres.length} utilisateur(s) trouvé(s)',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondaryLight,
                  ),
                ),
              ),
            ),
            Expanded(child: _buildCorps()),
          ],
        ),
      ),
    );
  }

  void _afficherFiche(AppUser u) {
    final scheme = Theme.of(context).colorScheme;
    final nom = u.name ?? u.phone;

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: _couleurRole(u.role)
                        .withValues(alpha: 0.15),
                    child: Text(
                      nom.isNotEmpty ? nom[0].toUpperCase() : '?',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: _couleurRole(u.role),
                      ),
                    ),
                  ),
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
                        Text(
                          u.phone,
                          style: const TextStyle(
                            fontSize: 13.5,
                            color: AppColors.textSecondaryLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                  StatusPill(
                    label: _libelleRole(u.role),
                    color: _couleurRole(u.role),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _ligneFiche(
                'Inscription complète',
                u.inscriptionComplete ? 'Oui' : 'Non',
                icone: Icons.check_circle_outline_rounded,
              ),
              if (u.role == UserRole.provider) ...[
                _ligneFiche(
                  'Validation du dossier',
                  u.isApproved ? 'Approuvé' : 'En attente / rejeté',
                  icone: Icons.verified_user_outlined,
                ),
                if ((u.businessName ?? '').isNotEmpty)
                  _ligneFiche(
                    'Enseigne',
                    u.businessName!,
                    icone: Icons.storefront_rounded,
                  ),
                if ((u.metier ?? '').isNotEmpty)
                  _ligneFiche(
                    'Métier',
                    u.metier!,
                    iconePersonnalisee: MetierOrTransportIcon(
                      u.metier!,
                      size: 18,
                      transportFallbackIcon: Icons.build_rounded,
                    ),
                  ),
                if ((u.ville ?? '').isNotEmpty)
                  _ligneFiche(
                    'Ville',
                    u.ville!,
                    icone: Icons.location_city_rounded,
                  ),
                if ((u.ifu ?? '').isNotEmpty)
                  _ligneFiche('IFU', u.ifu!, icone: Icons.badge_outlined),
                if (u.latitude != null && u.longitude != null)
                  _ligneFiche(
                    'Position',
                    '${u.latitude!.toStringAsFixed(4)}, '
                        '${u.longitude!.toStringAsFixed(4)}',
                    icone: Icons.location_on_rounded,
                  ),
              ],
              const SizedBox(height: 16),
              OutlinedButton.icon(
                icon: const Icon(Icons.close_rounded, size: 18),
                label: const Text('Fermer'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: scheme.primary,
                ),
                onPressed: () => Navigator.pop(ctx),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ligneFiche(
    String label,
    String valeur, {
    IconData? icone,
    Widget? iconePersonnalisee,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          if (iconePersonnalisee != null) ...[
            iconePersonnalisee,
            const SizedBox(width: 8),
          ] else if (icone != null) ...[
            Icon(icone, size: 16, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
          ],
          Text('$label : ', style: const TextStyle(fontSize: 14)),
          Expanded(
            child: Text(
              valeur,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCorps() {
    if (_isLoading) return const Center(child: CircularProgressIndicator());

    if (_errorMessage != null) {
      return Center(
        child: SingleChildScrollView(
          child: ErrorState(
            message: _errorMessage!,
            onRetry: () => _chargerUtilisateurs(),
          ),
        ),
      );
    }

    if (_users.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _chargerUtilisateurs(silencieux: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 120),
            EmptyState(
              icon: Icons.people_outline_rounded,
              title: 'Aucun utilisateur enregistré',
            ),
          ],
        ),
      );
    }

    final liste = _utilisateursFiltres;

    return RefreshIndicator(
      onRefresh: () => _chargerUtilisateurs(silencieux: true),
      child: liste.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 100),
                EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'Aucun résultat pour cette recherche',
                ),
              ],
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              itemCount: liste.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final u = liste[index];
                final couleur = _couleurRole(u.role);
                final nom = u.name ?? u.phone;
                final initiale = nom.isNotEmpty ? nom[0].toUpperCase() : '?';

                return SoftCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: InkWell(
                    onTap: () => _afficherFiche(u),
                    borderRadius: BorderRadius.circular(16),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 22,
                          backgroundColor: couleur.withValues(alpha: 0.15),
                          child: Text(
                            initiale,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: couleur,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                nom,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                u.phone,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondaryLight,
                                ),
                              ),
                            ],
                          ),
                        ),
                        StatusPill(label: _libelleRole(u.role), color: couleur),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
