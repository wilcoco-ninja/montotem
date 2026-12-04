import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/totem_palette.dart';
import 'package:montotem/core/widgets/app_text_field.dart';
import 'package:montotem/core/widgets/app_ui.dart';

/// Équipe Administrative & Postes.
///
/// Les postes vivent dans la table `admin_roles` (user_id, level, granted_by)
/// — PAS dans des colonnes de `profiles`. La page fusionne donc deux sources :
///  - `admin_roles` : les postes réellement attribués (niveau + date) ;
///  - `profiles` où role = 'admin' : les comptes qui passent la barrière
///    console (is_admin) mais n'ont pas encore de poste affiché.
/// Toute écriture passe par les RPC security definer super_admin :
/// admin_attribuer_poste / admin_modifier_poste / admin_retirer_poste
/// (migration 20261204000001). Chaque changement est journalisé
/// automatiquement dans admin_audit_log (ROLE_ADMIN_*).
class AdminRolesScreen extends StatefulWidget {
  const AdminRolesScreen({super.key});

  @override
  State<AdminRolesScreen> createState() => _AdminRolesScreenState();
}

class _AdminRolesScreenState extends State<AdminRolesScreen> {
  static const List<String> _niveaux = <String>[
    'super_admin',
    'finance',
    'validator',
    'supervisor',
    'support',
  ];

  final SupabaseClient _sb = Supabase.instance.client;
  List<Map<String, dynamic>> _postes = [];
  List<Map<String, dynamic>> _journal = [];
  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _chargerPostes();
  }

  // ── Chargement ────────────────────────────────────────────────────────────

  Future<void> _chargerPostes({bool silencieux = false}) async {
    if (!mounted) return;
    if (!silencieux && _postes.isEmpty) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    } else if (silencieux) {
      setState(() => _isRefreshing = true);
    }

    try {
      final rows = await _sb
          .from('admin_roles')
          .select('user_id, level, granted_by, created_at')
          .order('created_at', ascending: false);
      final postes = (rows as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      // Comptes qui passent la barrière console mais sans poste attribué.
      final adminsSansPoste = await _sb
          .from('profiles')
          .select('id, first_name, last_name, phone, email, role, created_at')
          .eq('role', 'admin')
          .order('created_at', ascending: false);

      final ficheParId = <String, Map<String, dynamic>>{};
      for (final raw in adminsSansPoste as List) {
        final f = Map<String, dynamic>.from(raw as Map);
        ficheParId['${f['id']}'] = f;
      }

      final fusion = <Map<String, dynamic>>[];
      final dejaVus = <String>{};
      for (final p in postes) {
        final uid = '${p['user_id']}';
        dejaVus.add(uid);
        fusion.add({...ficheParId[uid] ?? <String, dynamic>{}, ...p});
      }
      for (final entry in ficheParId.entries) {
        if (!dejaVus.contains(entry.key)) {
          fusion.add({...entry.value, 'user_id': entry.key, 'level': null});
        }
      }

      // Les super_admin d'abord, puis par date de création du profil.
      fusion.sort((a, b) {
        final sa = a['level'] == 'super_admin' ? 0 : 1;
        final sb = b['level'] == 'super_admin' ? 0 : 1;
        if (sa != sb) return sa - sb;
        return '${b['user_id']}'.compareTo('${a['user_id']}');
      });

      if (!mounted) return;
      setState(() {
        _postes = fusion;
        _isLoading = false;
        _isRefreshing = false;
        _errorMessage = null;
      });
      // Journal d'audit : chargement secondaire, sans jamais faire échouer
      // l'écran si la table n'est pas encore déployée.
      await _chargerJournal(silencieux: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = _messageErreur(e);
        _isLoading = false;
        _isRefreshing = false;
      });
    }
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
      // Journal indisponible (table absente) : l'écran reste utilisable.
    }
  }

  // ── Messages d'erreur lisibles ────────────────────────────────────────────

  String _messageErreur(Object e) {
    final m = '$e';
    if (m.contains('COMPTE_INTROUVABLE')) {
      return 'Aucun compte MonTotem avec cet e-mail. La personne doit '
          'd’abord créer son compte (inscription client ou pro), puis '
          'attribuez-lui son poste ici.';
    }
    if (m.contains('DERNIER_SUPER_ADMIN')) {
      return 'Impossible : c’est le dernier administrateur principal. '
          'Attribuez d’abord le poste de super_admin à une autre personne.';
    }
    if (m.contains('AUTO_REVOCATION_INTERDITE')) {
      return 'Vous ne pouvez pas retirer votre propre poste administrateur.';
    }
    if (m.contains('SEUL_LE_SUPER_ADMIN')) {
      return 'Seul l’administrateur principal peut gérer les postes.';
    }
    if (m.contains('POSTE_INVALIDE')) {
      return 'Poste inconnu. Choisissez un poste dans la liste.';
    }
    if (m.contains('42501') || m.contains('permission denied')) {
      return 'Accès refusé : votre poste ne permet pas cette action.';
    }
    if (m.contains('PGRST202') || m.contains('Could not find the function')) {
      return 'Fonction SQL manquante : exécutez la migration '
          '20261204000001_admin_postes_tour_controle.sql dans Supabase.';
    }
    return 'Erreur : $m';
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

  // ── Libellés / couleurs des postes ────────────────────────────────────────

  String _libelleNiveau(String? niveau) => switch (niveau) {
    'super_admin' => 'Administrateur principal',
    'finance' => 'Finances & MoMo',
    'validator' => 'Validation Prestataires',
    'supervisor' => 'Superviseur Tour de Contrôle',
    'support' => 'Support Client & Signalements',
    _ => 'Sans poste (accès console)',
  };

  String _descriptionNiveau(String? niveau) => switch (niveau) {
    'super_admin' =>
      'Accès total : paramètres, postes, révocation d’accès, audit complet.',
    'finance' =>
      'Valide les recharges MoMo, ajuste le grand livre, pilote commissions.',
    'validator' =>
      'Approuve ou rejette les dossiers d’identité des prestataires (KYC).',
    'supervisor' =>
      'Tour de Contrôle : missions live, carte, supervision SOS, capacité.',
    'support' =>
      'Traite les litiges et signalements client / prestataire (arbitrage).',
    _ =>
      'Compte marqué admin sans poste : accès console minimal, '
          'attribuez-lui un poste via le menu de sa carte.',
  };

  IconData _iconeNiveau(String? niveau, {bool estMoi = false}) =>
      switch (niveau) {
        'super_admin' => Icons.workspace_premium_rounded,
        'finance' => Icons.payments_rounded,
        'validator' => Icons.verified_user_outlined,
        'supervisor' => Icons.travel_explore_rounded,
        'support' => Icons.support_agent_rounded,
        _ =>
          estMoi ? Icons.account_circle_rounded : Icons.person_outline_rounded,
      };

  Color _couleurNiveau(String? niveau) {
    final scheme = Theme.of(context).colorScheme;
    return switch (niveau) {
      'super_admin' => AppColors.gold,
      'finance' => scheme.secondary,
      'validator' => scheme.primary,
      'supervisor' => Totem.palmeFonce,
      'support' => Totem.lagune,
      _ => AppColors.textTertiaryLight,
    };
  }

  Map<String, int> get _statsNiveaux {
    final stats = <String, int>{};
    for (final p in _postes) {
      final niveau = p['level'] as String?;
      final cle = _niveaux.contains(niveau) ? niveau! : 'sans_poste';
      stats[cle] = (stats[cle] ?? 0) + 1;
    }
    return stats;
  }

  bool get _estDernierSuperAdmin =>
      _postes.where((p) => p['level'] == 'super_admin').length <= 1;

  // ── Attribuer un poste (RPC super_admin) ──────────────────────────────────

  Future<void> _attribuerPoste() async {
    final emailController = TextEditingController();
    final prenomController = TextEditingController();
    final nomController = TextEditingController();
    final telController = TextEditingController();
    String niveau = 'support';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text(
            'Attribuer un poste admin',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppTextField(
                    label: 'E-mail du compte MonTotem (déjà inscrit)',
                    icon: Icons.email_outlined,
                    controller: emailController,
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: AppTextField(
                          label: 'Prénom (optionnel)',
                          icon: Icons.person_outline,
                          controller: prenomController,
                          textInputAction: TextInputAction.next,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AppTextField(
                          label: 'Nom (optionnel)',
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
                    'Poste et permissions :',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: niveau,
                    decoration: InputDecoration(
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                    items: _niveaux.map((n) {
                      return DropdownMenuItem(
                        value: n,
                        child: Text(
                          _libelleNiveau(n),
                          style: const TextStyle(fontSize: 13.5),
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) setDialogState(() => niveau = val);
                    },
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Le compte doit déjà exister (la personne s’est inscrite '
                    'dans l’application). Son poste sera journalisé dans '
                    'l’audit.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: AppColors.textSecondaryLight,
                    ),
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
              onPressed: () {
                if (emailController.text.trim().isEmpty) {
                  _afficherMessage(
                    'L’e-mail du compte est obligatoire.',
                    erreur: true,
                  );
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Attribuer le poste'),
            ),
          ],
        ),
      ),
    );

    // Copier les valeurs AVANT de disposer les contrôleurs.
    final email = emailController.text.trim();
    final prenom = prenomController.text.trim();
    final nom = nomController.text.trim();
    final tel = telController.text.trim();
    final niveauChoisi = niveau;
    emailController.dispose();
    prenomController.dispose();
    nomController.dispose();
    telController.dispose();

    if (ok != true || !mounted) return;

    try {
      await _sb.rpc(
        'admin_attribuer_poste',
        params: {'p_email': email, 'p_level': niveauChoisi},
      );
      if (!mounted) return;
      _afficherMessage('Poste « ${_libelleNiveau(niveauChoisi)} » attribué.');
      await _chargerPostes(silencieux: true);
    } catch (e) {
      _afficherMessage(_messageErreur(e), erreur: true);
    }
  }

  // ── Modifier un poste (RPC super_admin) ───────────────────────────────────

  Future<void> _modifierPoste(Map<String, dynamic> poste) async {
    final uid = '${poste['user_id']}';
    final prenomController = TextEditingController(
      text: poste['first_name'] as String? ?? '',
    );
    final nomController = TextEditingController(
      text: poste['last_name'] as String? ?? '',
    );
    final telController = TextEditingController(
      text: poste['phone'] as String? ?? '',
    );
    String niveau = _niveaux.contains(poste['level'])
        ? poste['level'] as String
        : 'support';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text(
            'Modifier le poste',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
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
                    label: 'Téléphone',
                    icon: Icons.phone_outlined,
                    controller: telController,
                    textInputAction: TextInputAction.done,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Poste et permissions :',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: niveau,
                    decoration: InputDecoration(
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                    items: _niveaux.map((n) {
                      return DropdownMenuItem(
                        value: n,
                        child: Text(
                          _libelleNiveau(n),
                          style: const TextStyle(fontSize: 13.5),
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) setDialogState(() => niveau = val);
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
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );

    // Copier les valeurs AVANT de disposer les contrôleurs.
    final prenom = prenomController.text.trim();
    final nom = nomController.text.trim();
    final tel = telController.text.trim();
    final niveauChoisi = niveau;
    prenomController.dispose();
    nomController.dispose();
    telController.dispose();

    if (ok != true || !mounted) return;

    try {
      await _sb.rpc(
        'admin_modifier_poste',
        params: {
          'p_user_id': uid,
          'p_level': niveauChoisi,
          'p_prenom': prenom,
          'p_nom': nom,
          'p_tel': tel,
        },
      );
      if (!mounted) return;
      _afficherMessage('Poste mis à jour : ${_libelleNiveau(niveauChoisi)}.');
      await _chargerPostes(silencieux: true);
    } catch (e) {
      _afficherMessage(_messageErreur(e), erreur: true);
    }
  }

  // ── Retirer un poste (RPC super_admin) ────────────────────────────────────

  Future<void> _retirerPoste(Map<String, dynamic> poste) async {
    final uid = '${poste['user_id']}';
    final prenom = poste['first_name'] as String? ?? '';
    final nom = poste['last_name'] as String? ?? '';
    final nomComplet = '$prenom $nom'.trim();
    final estMoi = uid == _sb.auth.currentUser?.id;

    if (estMoi) {
      _afficherMessage(
        'Vous ne pouvez pas retirer votre propre poste administrateur.',
        erreur: true,
      );
      return;
    }
    if (poste['level'] == 'super_admin' && _estDernierSuperAdmin) {
      _afficherMessage(
        'Impossible : c’est le dernier administrateur principal. Attribuez '
        'd’abord le poste à une autre personne.',
        erreur: true,
      );
      return;
    }

    final confirme = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          nomComplet.isEmpty
              ? 'Retirer ce poste admin ?'
              : 'Retirer le poste de $nomComplet ?',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        content: const Text(
          'Cette personne ne pourra plus se connecter au tableau de bord '
          'administrateur de MonTotem. L’action sera journalisée dans l’audit.',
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
            child: const Text('Retirer le poste'),
          ),
        ],
      ),
    );

    if (confirme != true || !mounted) return;

    try {
      await _sb.rpc('admin_retirer_poste', params: {'p_user_id': uid});
      if (!mounted) return;
      _afficherMessage(
        nomComplet.isEmpty
            ? 'Poste admin retiré.'
            : 'Poste admin retiré pour $nomComplet.',
      );
      await _chargerPostes(silencieux: true);
    } catch (e) {
      _afficherMessage(_messageErreur(e), erreur: true);
    }
  }

  // ── UI ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Équipe Administrative & Postes'),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_add_alt_1_rounded),
            tooltip: 'Attribuer un poste admin',
            onPressed: _isLoading ? null : _attribuerPoste,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Actualiser',
            onPressed: _isLoading ? null : () => _chargerPostes(),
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
        onPressed: _isLoading ? null : _attribuerPoste,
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
            onRetry: () => _chargerPostes(),
          ),
        ),
      );
    }

    if (_postes.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _chargerPostes(silencieux: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 120),
            const EmptyState(
              icon: Icons.admin_panel_settings_outlined,
              title: 'Aucun poste administratif',
              message:
                  'Attribuez des postes administratifs pour déléguer la '
                  'gestion de MonTotem.',
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _chargerPostes(silencieux: true),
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
            '${_postes.length} compte(s) admin — '
            '${_statsNiveaux['sans_poste'] ?? 0} sans poste',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondaryLight,
            ),
          ),
          const SizedBox(height: 8),
          for (final poste in _postes) ...[
            _cartePoste(poste),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  /// Bandeau de statistiques : nombre de postes occupés par niveau.
  Widget _bandeauPostes() {
    final scheme = Theme.of(context).colorScheme;
    final stats = _statsNiveaux;

    Widget compteur(String cle, String libelle) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.navy.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              Text(
                '${stats[cle] ?? 0}',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                libelle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondaryLight,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Répartition des postes',
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              compteur('super_admin', 'Principal'),
              const SizedBox(width: 8),
              compteur('finance', 'Finance'),
              const SizedBox(width: 8),
              compteur('validator', 'Validateur'),
              const SizedBox(width: 8),
              compteur('supervisor', 'Superviseur'),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              compteur('support', 'Support'),
              const SizedBox(width: 8),
              compteur('sans_poste', 'Sans poste'),
            ],
          ),
        ],
      ),
    );
  }

  /// Définition claire de chaque poste : ce que le rôle peut faire.
  Widget _definitionPostes() {
    const postes = <(String, IconData, String)>[
      (
        'Administrateur principal',
        Icons.workspace_premium_rounded,
        'Accès total : paramètres système, rôles & postes, révocation d’accès, '
            'audit complet.',
      ),
      (
        'Finances & Mobile Money',
        Icons.payments_rounded,
        'Valide les recharges MoMo, ajuste le grand livre, pilote plafonds et '
            'commissions.',
      ),
      (
        'Validation des dossiers',
        Icons.verified_user_outlined,
        'Approuve ou rejette les dossiers d’identité des prestataires (KYC, '
            'CNI, selfie).',
      ),
      (
        'Superviseur général',
        Icons.travel_explore_rounded,
        'Accès à la Tour de Contrôle : missions live, carte, supervision SOS '
            'et capacité.',
      ),
      (
        'Support & Signalements',
        Icons.support_agent_rounded,
        'Traite les litiges et signalements client / prestataire (arbitrage, '
            'notes internes).',
      ),
    ];

    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Postes & permissions',
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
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

  /// Journal des changements de postes (table admin_audit_log, déclencheurs).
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
                      '${j['cible'] != null ? ' — agent ${j['cible']}' : ''}',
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

  Widget _cartePoste(Map<String, dynamic> poste) {
    final scheme = Theme.of(context).colorScheme;
    final prenom = (poste['first_name'] as String?) ?? '';
    final nom = (poste['last_name'] as String?) ?? '';
    final nomComplet = '$prenom $nom'.trim();
    final niveau = poste['level'] as String?;
    final estMoi = '${poste['user_id']}' == _sb.auth.currentUser?.id;
    final couleur = _couleurNiveau(niveau);

    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: couleur.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              _iconeNiveau(niveau, estMoi: estMoi),
              color: couleur,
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
                      ? ((poste['email'] as String?) ?? 'Compte admin')
                      : nomComplet,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  (poste['email'] as String?) ??
                      (poste['phone'] as String?) ??
                      '',
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.textSecondaryLight,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusPill(label: _libelleNiveau(niveau), color: couleur),
                    if (estMoi)
                      StatusPill(label: 'Vous', color: scheme.primary),
                    if (poste['created_at'] != null)
                      Text(
                        'Depuis le ${_dateCourte(poste['created_at'])}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textTertiaryLight,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _descriptionNiveau(niveau),
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: AppColors.textSecondaryLight,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (val) {
              if (val == 'edit') {
                _modifierPoste(poste);
              } else if (val == 'revoke') {
                _retirerPoste(poste);
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'edit',
                child: Text('Modifier le poste'),
              ),
              if (!estMoi && !_bloqueRevoke(niveau))
                PopupMenuItem(
                  value: 'revoke',
                  child: Text(
                    'Retirer le poste',
                    style: TextStyle(color: scheme.error),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Cache l’action de retrait sur le dernier super_admin (cohérent avec le
  /// garde-fou serveur) — sauf pour soi-même, déjà géré par le dialogue.
  bool _bloqueRevoke(String? niveau) =>
      niveau == 'super_admin' && _estDernierSuperAdmin;
}
