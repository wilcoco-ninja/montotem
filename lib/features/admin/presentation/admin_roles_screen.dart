import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/widgets/app_text_field.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/core/theme/totem_palette.dart';

class AdminRolesScreen extends StatefulWidget {
  const AdminRolesScreen({super.key});

  @override
  State<AdminRolesScreen> createState() => _AdminRolesScreenState();
}

class _AdminRolesScreenState extends State<AdminRolesScreen> {
  final SupabaseClient _sb = Supabase.instance.client;
  List<Map<String, dynamic>> _admins = [];
  List<Map<String, dynamic>> _journal = [];
  Map<String, int> _statsPostes = {};
  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _chargerAdmins();
  }

  Future<void> _chargerAdmins({bool silencieux = false}) async {
    if (!mounted) return;
    if (!silencieux && _admins.isEmpty) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    } else if (silencieux) {
      setState(() => _isRefreshing = true);
    }

    try {
      final response = await _sb
          .from('profiles')
          .select(
            'id, first_name, last_name, phone, email, admin_role, is_super_admin, created_at',
          )
          .eq('is_admin', true)
          .order('created_at', ascending: false);

      if (!mounted) return;
      setState(() {
        _admins = (response as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _statsPostes = _compterPostes(_admins);
        _isLoading = false;
        _isRefreshing = false;
        _errorMessage = null;
      });
      // Journal d'audit : chargement secondaire, sans jamais faire echouer
      // l'ecran si la table n'est pas encore deploree.
      await _chargerJournal(silencieux: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Erreur lors du chargement de l’équipe admin : $e';
        _isLoading = false;
        _isRefreshing = false;
      });
    }
  }

  Map<String, int> _compterPostes(List<Map<String, dynamic>> admins) {
    final stats = <String, int>{};
    for (final a in admins) {
      final role = (a['admin_role'] as String?) ?? 'support';
      stats[role] = (stats[role] ?? 0) + 1;
    }
    return stats;
  }

  Future<void> _chargerJournal({bool silencieux = false}) async {
    try {
      final rows = await _sb
          .from('admin_audit_log')
          .select('id, admin_id, action, cible, details, created_at')
          .inFilter('action', [
            'ROLE_ADMIN_ATTRIBUE',
            'ROLE_ADMIN_MODIFIE',
            'ROLE_ADMIN_RETIRE',
          ])
          .order('created_at', ascending: false)
          .limit(20);
      if (!mounted) return;
      setState(() {
        _journal = (rows as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      });
    } catch (_) {
      // Journal indisponible (table absente) : l'ecran reste utilisable.
    }
  }

  void _afficherMessage(String texte, {bool erreur = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            texte,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          backgroundColor: erreur
              ? Theme.of(context).colorScheme.error
              : Theme.of(context).colorScheme.secondary,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _creerOuModifierAdmin({
    Map<String, dynamic>? adminExistant,
  }) async {
    final isNew = adminExistant == null;
    final idAdmin = adminExistant?['id'] as String?;
    final emailController = TextEditingController(
      text: adminExistant?['email'] as String? ?? '',
    );
    final prenomController = TextEditingController(
      text: adminExistant?['first_name'] as String? ?? '',
    );
    final nomController = TextEditingController(
      text: adminExistant?['last_name'] as String? ?? '',
    );
    final telController = TextEditingController(
      text: adminExistant?['phone'] as String? ?? '',
    );
    final passwordController = TextEditingController();

    String roleSelectionne =
        (adminExistant?['admin_role'] as String?) ?? 'support';

    final rolesDisponibles = {
      'support': 'Support & Signalements (Client/Prestataire)',
      'finance': 'Finances & Validation Mobile Money',
      'validator': 'Validation des Dossiers Prestataires',
      'supervisor': 'Superviseur Général (Tour de contrôle)',
      'super_admin': 'Administrateur Principal (Accès total)',
    };

    final resultat = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            isNew ? 'Créer un nouveau poste admin' : 'Modifier le rôle admin',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isNew) ...[
                    AppTextField(
                      label: 'Email professionnel',
                      icon: Icons.email_outlined,
                      controller: emailController,
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 12),
                    AppTextField(
                      label: 'Mot de passe initial (8+ caractères)',
                      icon: Icons.lock_outline,
                      obscure: true,
                      controller: passwordController,
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: AppTextField(
                          label: 'Prénom',
                          icon: Icons.person_outline,
                          controller: prenomController,
                          textInputAction: TextInputAction.next,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AppTextField(
                          label: 'Nom',
                          icon: Icons.person_outline,
                          controller: nomController,
                          textInputAction: TextInputAction.next,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    label: 'Téléphone (optionnel)',
                    icon: Icons.phone_outlined,
                    controller: telController,
                    textInputAction: TextInputAction.done,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Rôle et permissions de l’équipe :',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: roleSelectionne,
                    decoration: InputDecoration(
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                    items: rolesDisponibles.entries.map((e) {
                      return DropdownMenuItem(
                        value: e.key,
                        child: Text(
                          e.value,
                          style: const TextStyle(fontSize: 13.5),
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() => roleSelectionne = val);
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text(
                'Annuler',
                style: TextStyle(color: AppColors.textTertiaryLight),
              ),
            ),
            FilledButton(
              onPressed: () async {
                final email = emailController.text.trim();
                final prenom = prenomController.text.trim();
                final nom = nomController.text.trim();

                if (isNew &&
                    (email.isEmpty || passwordController.text.length < 8)) {
                  _afficherMessage(
                    'Email et mot de passe (8+ car.) obligatoires.',
                    erreur: true,
                  );
                  return;
                }

                try {
                  if (isNew) {
                    final authRes = await _sb.auth.signUp(
                      email: email,
                      password: passwordController.text,
                      data: {
                        'first_name': prenom,
                        'last_name': nom,
                        'is_admin': true,
                        'admin_role': roleSelectionne,
                      },
                    );
                    if (authRes.user == null) {
                      throw Exception('Échec de création du compte auth.');
                    }
                  } else if (idAdmin != null) {
                    await _sb
                        .from('profiles')
                        .update({
                          'first_name': prenom,
                          'last_name': nom,
                          'phone': telController.text.trim(),
                          'admin_role': roleSelectionne,
                          'is_super_admin': roleSelectionne == 'super_admin',
                        })
                        .eq('id', idAdmin);
                  }

                  if (!ctx.mounted) return;
                  Navigator.pop(ctx, true);
                  await _chargerAdmins(silencieux: true);
                  _afficherMessage(
                    isNew
                        ? 'Compte admin créé avec succès.'
                        : 'Rôle mis à jour.',
                  );
                } catch (e) {
                  _afficherMessage('Erreur : $e', erreur: true);
                }
              },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );

    emailController.dispose();
    prenomController.dispose();
    nomController.dispose();
    telController.dispose();
    passwordController.dispose();

    if (resultat == true) await _chargerAdmins(silencieux: true);
  }

  Future<void> _revoquerAdmin(Map<String, dynamic> admin) async {
    final prenom = admin['first_name'] as String? ?? '';
    final nom = admin['last_name'] as String? ?? '';
    final nomComplet = '$prenom $nom'.trim();

    // Garde-fou : impossible de revoquer son propre compte (anti-lockout).
    if (admin['id'] == _sb.auth.currentUser?.id) {
      _afficherMessage(
        'Vous ne pouvez pas révoquer votre propre compte administrateur.',
        erreur: true,
      );
      return;
    }

    final confirme = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Révoquer les accès de $nomComplet ?',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        content: const Text(
          'Cet utilisateur ne pourra plus se connecter au tableau de bord administrateur de MonTotem.',
          style: TextStyle(fontSize: 14.5, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: const Text('Révoquer l’accès'),
          ),
        ],
      ),
    );

    if (confirme != true) return;

    try {
      await _sb
          .from('profiles')
          .update({
            'is_admin': false,
            'admin_role': null,
            'is_super_admin': false,
          })
          .eq('id', admin['id'] as Object);

      _afficherMessage('Accès admin révoqué pour $nomComplet.');
      await _chargerAdmins(silencieux: true);
    } catch (e) {
      _afficherMessage('Erreur lors de la révocation : $e', erreur: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Équipe Administrative & Postes'),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_add_alt_1_rounded),
            tooltip: 'Créer un nouveau poste admin',
            onPressed: () => _creerOuModifierAdmin(),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Actualiser',
            onPressed: _isLoading ? null : () => _chargerAdmins(),
          ),
        ],
      ),
      body: ContentWidth(
        maxWidth: 900,
        child: Column(
          children: [
            if (_isRefreshing) const LinearProgressIndicator(minHeight: 2),
            Expanded(child: _buildCorps()),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _creerOuModifierAdmin(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Nouveau poste admin'),
      ),
    );
  }

  Widget _buildCorps() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null) {
      return Center(
        child: SingleChildScrollView(
          child: ErrorState(
            message: _errorMessage!,
            onRetry: () => _chargerAdmins(),
          ),
        ),
      );
    }

    if (_admins.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _chargerAdmins(silencieux: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 120),
            const EmptyState(
              icon: Icons.admin_panel_settings_outlined,
              title: 'Aucun administrateur secondaire',
              message: 'Créez des postes administratifs pour déléguer la gestion de MonTotem.',
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _chargerAdmins(silencieux: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
        children: [
          _bandeauPostes(),
          const SizedBox(height: 12),
          _definitionPostes(),
          const SizedBox(height: 12),
          if (_journal.isNotEmpty) ...[
            _journalAudit(),
            const SizedBox(height: 12),
          ],
          Text(
            '${_admins.length} poste(s) administratif(s) occupé(s)',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondaryLight,
            ),
          ),
          const SizedBox(height: 8),
          for (final admin in _admins) ...[
            _carteAdmin(admin),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  /// Bandeau de statistiques : nombre de postes occupes par role.
  Widget _bandeauPostes() {
    final roles = const <String>[
      'support',
      'finance',
      'validator',
      'supervisor',
    ];
    final scheme = Theme.of(context).colorScheme;

    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Répartition des postes',
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < roles.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.navy.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        Text(
                          '${_statsPostes[roles[i]] ?? 0}',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          switch (roles[i]) {
                            'finance' => 'Finance',
                            'validator' => 'Validateur',
                            'supervisor' => 'Superviseur',
                            _ => 'Support',
                          },
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textSecondaryLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          if ((_statsPostes['super_admin'] ?? 0) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Administrateur principal présent : ${_statsPostes['super_admin']}',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondaryLight,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Definition claire de chaque poste : ce que le role peut faire.
  Widget _definitionPostes() {
    final postes = const <(String, IconData, String)>[
      (
        'Support & Signalements',
        Icons.support_agent_rounded,
        'Traite les litiges et signalements client / prestataire (arbitrage, notes internes).',
      ),
      (
        'Finances & Mobile Money',
        Icons.payments_rounded,
        'Valide les recharges MoMo, ajuste le grand livre, pilote plafonds et commissions.',
      ),
      (
        'Validation des dossiers',
        Icons.verified_user_outlined,
        'Approuve ou rejette les dossiers d’identité des prestataires (KYC, CNI, selfie).',
      ),
      (
        'Superviseur général',
        Icons.travel_explore_rounded,
        'Accès à la Tour de Contrôle : missions live, carte, supervision SOS et capacité.',
      ),
      (
        'Administrateur principal',
        Icons.workspace_premium_rounded,
        'Accès total : paramètres système, rôles & postes, révocation d’accès, audit complet.',
      ),
    ];

    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Postes & permissions',
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          for (final (nom, icone, desc) in postes)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    icone,
                    size: 18,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          nom,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          desc,
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            color: AppColors.textSecondaryLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Journal des changements de roles (table admin_audit_log, triggers F-24).
  Widget _journalAudit() {
    String libelleAction(String action) => switch (action) {
      'ROLE_ADMIN_ATTRIBUE' => 'Rôle attribué',
      'ROLE_ADMIN_MODIFIE' => 'Rôle modifié',
      _ => 'Rôle retiré',
    };

    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.history_rounded,
                size: 18,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text(
                'Journal des changements (${_journal.length})',
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final j in _journal)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${libelleAction('${j['action']}')}'
                      '${j['cible'] != null ? ' — ${j['cible']}' : ''}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  Text(
                    _dateCourte(j['created_at']),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondaryLight,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _dateCourte(dynamic iso) {
    final d = DateTime.tryParse('$iso')?.toLocal();
    if (d == null) return '';
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${pad(d.day)}/${pad(d.month)}/${d.year} ${pad(d.hour)}:${pad(d.minute)}';
  }

  Widget _carteAdmin(Map<String, dynamic> admin) {
    final scheme = Theme.of(context).colorScheme;
    final prenom = (admin['first_name'] as String?) ?? '';
    final nom = (admin['last_name'] as String?) ?? '';
    final nomComplet = '$prenom $nom'.trim();
    final role = (admin['admin_role'] as String?) ?? 'support';
    final estSuperAdmin = admin['is_super_admin'] == true;

    final libelleRole = switch (role) {
      'finance' => 'Finances & MoMo',
      'validator' => 'Validation Prestataires',
      'supervisor' => 'Superviseur Tour de Contrôle',
      'super_admin' => 'Administrateur Principal',
      _ => 'Support Client & Signalements',
    };

    final couleurRole = switch (role) {
      'finance' => scheme.secondary,
      'validator' => scheme.primary,
      'supervisor' => Totem.palmeFonce,
      'super_admin' => AppColors.gold,
      _ => AppColors.textTertiaryLight,
    };

    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: couleurRole.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              estSuperAdmin
                  ? Icons.star_rounded
                  : Icons.admin_panel_settings_rounded,
              color: couleurRole,
              size: 26,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  nomComplet.isEmpty
                      ? ((admin['email'] as String?) ?? 'Admin')
                      : nomComplet,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  (admin['email'] as String?) ??
                      (admin['phone'] as String?) ??
                      '',
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.textSecondaryLight,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _dateCourte(admin['created_at']),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textTertiaryLight,
                  ),
                ),
                const SizedBox(height: 8),
                StatusPill(label: libelleRole, color: couleurRole),
              ],
            ),
          ),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (val) {
              if (val == 'edit') {
                _creerOuModifierAdmin(adminExistant: admin);
              } else if (val == 'revoke') {
                _revoquerAdmin(admin);
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'edit',
                child: Text('Modifier le poste'),
              ),
              if (!estSuperAdmin)
                PopupMenuItem(
                  value: 'revoke',
                  child: Text(
                    'Révoquer l’accès',
                    style: TextStyle(color: scheme.error),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
