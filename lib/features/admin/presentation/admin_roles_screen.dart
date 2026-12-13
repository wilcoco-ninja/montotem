import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/totem_palette.dart';
import 'package:montotem/core/widgets/app_text_field.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/admin/data/admin_request_timeout.dart';
import 'package:montotem/features/admin/data/admin_mfa_service.dart';
import 'package:montotem/features/admin/presentation/admin_mfa_step_up_dialog.dart';

/// Équipe Administrative & Postes.
///
/// Les postes, leurs permissions et les affectations sont gérés côté serveur.
class AdminRolesScreen extends StatefulWidget {
  const AdminRolesScreen({super.key});

  @override
  State<AdminRolesScreen> createState() => _AdminRolesScreenState();
}

class _AdminRolesScreenState extends State<AdminRolesScreen> {
  static const Duration _delaiRequete = adminRequestTimeout;

  final SupabaseClient _sb = Supabase.instance.client;

  /// Actualisation automatique (plus aucun bouton Actualiser).
  Timer? _rafraichissement;
  List<Map<String, dynamic>> _postes = [];
  List<Map<String, dynamic>> _definitions = [];
  List<Map<String, dynamic>> _cataloguePermissions = [];
  List<Map<String, dynamic>> _journal = [];
  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _errorMessage;

  List<String> get _niveaux => _definitions
      .map((definition) => '${definition['role_code']}')
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    _chargerPostes();
    _rafraichissement = Timer.periodic(
      const Duration(seconds: 60),
      (_) => unawaited(_chargerPostes(silencieux: true)),
    );
  }

  @override
  void dispose() {
    _rafraichissement?.cancel();
    super.dispose();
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
      final responses = await Future.wait<dynamic>([
        _sb.rpc('admin_roles_assignations_lister').timeout(_delaiRequete),
        _sb.rpc('admin_role_definitions_lister').timeout(_delaiRequete),
      ]);
      final postes = _lignesJson(responses[0]);
      final definitions = _lignesJson(responses[1]);
      if (definitions.isEmpty) {
        throw const FormatException('Le catalogue des postes est vide.');
      }
      postes.sort((a, b) {
        final sa = a['level'] == 'super_admin' ? 0 : 1;
        final sb = b['level'] == 'super_admin' ? 0 : 1;
        if (sa != sb) return sa - sb;
        return '${b['created_at']}'.compareTo('${a['created_at']}');
      });

      if (!mounted) return;
      setState(() {
        _postes = postes;
        _definitions = definitions;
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

  List<Map<String, dynamic>> _lignesJson(dynamic response) {
    if (response is! List) {
      throw const FormatException('Réponse serveur invalide.');
    }
    return response
        .whereType<Map<dynamic, dynamic>>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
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
            'ADMIN_ROLE_CREE',
            'ADMIN_ROLE_MODIFIE',
            'ADMIN_ROLE_SUPPRIME',
          ])
          .order('created_at', ascending: false)
          .limit(20)
          .timeout(_delaiRequete);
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
    if (e is AdminMfaException) return e.message;
    if (_exigeDefiMfa(e)) {
      return 'Une nouvelle vérification TOTP est nécessaire. Réessayez.';
    }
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
    if (m.contains('SEUL_LE_SUPER_ADMIN') ||
        m.contains('RESERVE_SUPER_ADMIN')) {
      return 'Seul l’administrateur principal peut gérer les postes.';
    }
    if (m.contains('POSTE_INVALIDE')) {
      return 'Poste inconnu. Choisissez un poste dans la liste.';
    }
    if (m.contains('ROLE_ENCORE_ATTRIBUE')) {
      return 'Retirez d’abord ce poste à tous ses titulaires avant de le supprimer.';
    }
    if (m.contains('ROLE_INTROUVABLE')) {
      return 'Ce poste n’existe plus ou a déjà été supprimé.';
    }
    if (m.contains('ROLE_SYSTEME')) {
      return 'Ce poste système ne peut pas être supprimé ou modifié.';
    }
    if (m.contains('ROLE_CODE_INVALIDE') ||
        m.contains('ROLE_NOM_INVALIDE') ||
        m.contains('ROLE_DESCRIPTION_TROP_LONGUE') ||
        m.contains('PERMISSION_INCONNUE')) {
      return 'Le poste contient un code, un nom ou une permission invalide.';
    }
    if (m.contains('42501') || m.contains('permission denied')) {
      return 'Accès refusé : votre poste ne permet pas cette action.';
    }
    if (m.contains('PGRST202') || m.contains('Could not find the function')) {
      return 'Fonction SQL manquante : exécutez la migration '
          '20261211000002_dynamic_admin_rbac.sql dans Supabase.';
    }
    return 'Erreur : $m';
  }

  bool _exigeDefiMfa(Object error) {
    if (error is! PostgrestException || error.code != '42501') return false;
    final message = '${error.message} ${error.details} ${error.hint}'
        .toLowerCase();
    return message.contains('aal2') ||
        message.contains('mfa') ||
        message.contains('totp') ||
        message.contains('réauth') ||
        message.contains('reauth');
  }

  Future<bool> _executerAvecStepUp(Future<void> Function() action) async {
    try {
      await action().timeout(_delaiRequete);
      return true;
    } on PostgrestException catch (error) {
      if (!_exigeDefiMfa(error)) rethrow;

      final superAdmin = await _sb.rpc('is_super_admin').timeout(_delaiRequete);
      if (superAdmin != true) rethrow;

      final mfa = AdminMfaService();
      final facteur = await mfa.facteurVerifieId();
      if (!mounted) return false;
      if (facteur == null) {
        _afficherMessage(
          'Enrôlez d’abord un facteur TOTP pour confirmer les actions sensibles.',
          erreur: true,
        );
        context.go('/admin/mfa');
        return false;
      }

      final verifie = await AdminMfaStepUpDialog.show(context, mfaService: mfa);
      if (verifie != true || !mounted) return false;

      await action().timeout(_delaiRequete);
      return true;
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

  // ── Libellés / couleurs des postes ────────────────────────────────────────

  Map<String, dynamic>? _definition(String? code) {
    for (final definition in _definitions) {
      if (definition['role_code'] == code) return definition;
    }
    return null;
  }

  String _libelleNiveau(String? niveau) =>
      _definition(niveau)?['display_name'] as String? ??
      'Poste supprimé ou inconnu';

  String _descriptionNiveau(String? niveau) =>
      _definition(niveau)?['description'] as String? ?? '';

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
      if (niveau != null) stats[niveau] = (stats[niveau] ?? 0) + 1;
    }
    return stats;
  }

  bool get _estDernierSuperAdmin =>
      _postes.where((p) => p['level'] == 'super_admin').length <= 1;

  Future<void> _gererRolesEtPermissions() async {
    try {
      final response = await _sb
          .rpc('admin_permission_catalogue_lister')
          .timeout(_delaiRequete);
      final permissions = _lignesJson(response);
      if (!mounted) return;
      setState(() => _cataloguePermissions = permissions);

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, actualiserDialogue) => AlertDialog(
            title: const Text('Postes et permissions'),
            content: SizedBox(
              width: 720,
              height: 560,
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: () =>
                          _editerDefinition(null, actualiserDialogue),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Créer un poste'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final definition in _definitions)
                          Card(
                            child: ListTile(
                              title: Text(
                                '${definition['display_name']}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                '${definition['role_code']} · '
                                '${(definition['permissions'] as List?)?.length ?? 0} permission(s)'
                                '${definition['is_system'] == true ? ' · système' : ''}',
                              ),
                              trailing: definition['is_system'] == true
                                  ? const Icon(Icons.lock_outline_rounded)
                                  : PopupMenuButton<String>(
                                      onSelected: (action) {
                                        if (action == 'edit') {
                                          _editerDefinition(
                                            definition,
                                            actualiserDialogue,
                                          );
                                        } else {
                                          _supprimerDefinition(
                                            definition,
                                            actualiserDialogue,
                                          );
                                        }
                                      },
                                      itemBuilder: (context) => const [
                                        PopupMenuItem(
                                          value: 'edit',
                                          child: Text('Modifier'),
                                        ),
                                        PopupMenuItem(
                                          value: 'delete',
                                          child: Text('Supprimer'),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Fermer'),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      _afficherMessage(_messageErreur(e), erreur: true);
    }
  }

  Future<void> _editerDefinition(
    Map<String, dynamic>? definition,
    StateSetter actualiserDialogue,
  ) async {
    final codeController = TextEditingController(
      text: '${definition?['role_code'] ?? ''}',
    );
    final nomController = TextEditingController(
      text: '${definition?['display_name'] ?? ''}',
    );
    final descriptionController = TextEditingController(
      text: '${definition?['description'] ?? ''}',
    );
    final permissions = <String>{
      if (definition?['permissions'] is List)
        ...(definition!['permissions'] as List).whereType<String>(),
    };
    final categories =
        _cataloguePermissions
            .map((permission) => '${permission['category']}')
            .toSet()
            .toList()
          ..sort();

    final confirme = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, actualiserFormulaire) => AlertDialog(
          title: Text(
            definition == null ? 'Créer un poste' : 'Configurer le poste',
          ),
          content: SizedBox(
            width: 680,
            height: 540,
            child: Column(
              children: [
                TextField(
                  controller: codeController,
                  enabled: definition == null,
                  decoration: const InputDecoration(
                    labelText: 'Code du poste (ex. operations_bj)',
                    helperText:
                        'Minuscules, chiffres et _; le code ne change plus.',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: nomController,
                  decoration: const InputDecoration(labelText: 'Nom affiché'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: descriptionController,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
                const Divider(height: 24),
                Expanded(
                  child: ListView(
                    children: [
                      for (final category in categories) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            category,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        for (final permission in _cataloguePermissions.where(
                          (entry) => entry['category'] == category,
                        ))
                          CheckboxListTile(
                            dense: true,
                            value: permissions.contains(
                              permission['permission_code'],
                            ),
                            title: Text('${permission['display_name']}'),
                            subtitle: Text('${permission['permission_code']}'),
                            onChanged: (value) {
                              final code = '${permission['permission_code']}';
                              if (value == true) {
                                permissions.add(code);
                              } else {
                                permissions.remove(code);
                              }
                              actualiserFormulaire(() {});
                            },
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    final code = codeController.text.trim();
    final nom = nomController.text.trim();
    final description = descriptionController.text.trim();
    final permissionsChoisies = permissions.toList(growable: false);
    codeController.dispose();
    nomController.dispose();
    descriptionController.dispose();
    if (confirme != true || !mounted) return;

    try {
      final termine = await _executerAvecStepUp(() async {
        await _sb.rpc(
          'admin_role_sauvegarder',
          params: {
            'p_role_code': code,
            'p_display_name': nom,
            'p_description': description,
            'p_permission_codes': permissionsChoisies,
          },
        );
      });
      if (!termine || !mounted) return;
      await _chargerPostes(silencieux: true);
      actualiserDialogue(() {});
      _afficherMessage('Poste et permissions enregistrés.');
    } catch (e) {
      _afficherMessage(_messageErreur(e), erreur: true);
    }
  }

  Future<void> _supprimerDefinition(
    Map<String, dynamic> definition,
    StateSetter actualiserDialogue,
  ) async {
    final code = '${definition['role_code']}';
    final confirme = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Supprimer ce poste ?'),
        content: Text(
          'Le poste « ${definition['display_name']} » sera supprimé. '
          'Un poste encore attribué ne peut pas être supprimé.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirme != true || !mounted) return;

    try {
      final termine = await _executerAvecStepUp(() async {
        await _sb.rpc('admin_role_supprimer', params: {'p_role_code': code});
      });
      if (!termine || !mounted) return;
      await _chargerPostes(silencieux: true);
      actualiserDialogue(() {});
      _afficherMessage('Poste supprimé.');
    } catch (e) {
      _afficherMessage(_messageErreur(e), erreur: true);
    }
  }

  // ── Attribuer un poste (RPC super_admin) ──────────────────────────────────

  Future<void> _attribuerPoste() async {
    final emailController = TextEditingController();
    String niveau = _niveaux.contains('support') ? 'support' : _niveaux.first;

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

    // Copier les valeurs AVANT de disposer le contrôleur.
    final email = emailController.text.trim();
    final niveauChoisi = niveau;
    emailController.dispose();

    if (ok != true || !mounted) return;

    try {
      final termine = await _executerAvecStepUp(() async {
        await _sb.rpc(
          'admin_attribuer_poste',
          params: {'p_email': email, 'p_level': niveauChoisi},
        );
      });
      if (!termine || !mounted) return;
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
        : _niveaux.first;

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
      final termine = await _executerAvecStepUp(() async {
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
      });
      if (!termine || !mounted) return;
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
      final termine = await _executerAvecStepUp(() async {
        await _sb.rpc('admin_retirer_poste', params: {'p_user_id': uid});
      });
      if (!termine || !mounted) return;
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
        actions: const [],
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
          FilledButton.icon(
            onPressed: _gererRolesEtPermissions,
            icon: const Icon(Icons.tune_rounded),
            label: const Text('Créer et configurer les postes'),
          ),
          const SizedBox(height: 12),
          if (_journal.isNotEmpty) ...[
            _journalAudit(),
            const SizedBox(height: 12),
          ],
          Text(
            '${_postes.length} compte(s) avec un poste administrateur',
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

    Widget compteur(String cle, String libelle) => SizedBox(
      width: 140,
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
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final definition in _definitions)
                compteur(
                  '${definition['role_code']}',
                  '${definition['display_name']}',
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Définition claire de chaque poste : ce que le rôle peut faire.
  Widget _definitionPostes() {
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
          for (final definition in _definitions)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    _iconeNiveau('${definition['role_code']}'),
                    size: 18,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${definition['display_name']}',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${definition['description']}',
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
      'ROLE_ADMIN_RETIRE' => 'Rôle retiré',
      'ADMIN_ROLE_CREE' => 'Définition de poste créée',
      'ADMIN_ROLE_MODIFIE' => 'Permissions de poste modifiées',
      'ADMIN_ROLE_SUPPRIME' => 'Définition de poste supprimée',
      _ => action,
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
