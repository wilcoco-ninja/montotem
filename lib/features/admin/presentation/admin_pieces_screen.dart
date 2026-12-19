import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/utils/user_error_message.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/admin/data/admin_partenaires_service.dart';
import 'package:montotem/features/admin/data/admin_mfa_service.dart';

/// Poste « Responsable Partenaires » — file des pièces à vérifier (R5).
///
/// - File filtrable par statut, métier, type de justificatif et ancienneté ;
/// - ouverture par lien signé COURT (5 à 15 min, F-29), chaque ouverture
///   auditée côté serveur (admin_ouvrir_document) ;
/// - actions : valider, refuser avec motif (obligatoire), fixer le niveau
///   (1, 2, 3) d'une compétence, poser une date d'expiration, enregistrer un
///   test pratique (grille, note, durée) ;
/// - JAMAIS de document affiché au-delà de cette console admin : l'image est
///   aperçue ici, les autres formats ouverts à l'extérieur par lien signé.
class AdminPiecesScreen extends StatefulWidget {
  const AdminPiecesScreen({super.key, this.service, this.mfaService});

  /// Injection pour les tests — production : [AdminPartenairesService()].
  final AdminPartenairesService? service;

  /// Injection pour les tests — production : [AdminMfaService()] (R7-F).
  final AdminMfaService? mfaService;

  @override
  State<AdminPiecesScreen> createState() => _AdminPiecesScreenState();
}

class _AdminPiecesScreenState extends State<AdminPiecesScreen> {
  late final AdminPartenairesService _service =
      widget.service ?? AdminPartenairesService();

  // Filtres.
  String _statut = 'a_verifier';
  String? _metier;
  String? _type;
  int? _ancienneteMinJours;

  List<PieceAVerifier> _pieces = const [];
  List<EntreeReferentiel> _metiers = const [];
  List<EntreeReferentiel> _types = const [];
  bool _chargement = true;
  bool _actionEnCours = false;
  String? _erreur;

  // R7-D/E : identifiant de l'administrateur connecté (prise exclusive) et
  // état de l'option antivirus (app_config — aucun fournisseur branché).
  String? _monUid;
  bool _antivirusActif = false;
  bool _peutRevoir = false;
  bool _peutGererDetails = false;

  // R7-F : porte MFA côté client — 0 = vérification en cours, 1 = OK,
  // 2 = bloqué (kill switch à 1 et session sans aal2). Le contrôle FINAL
  // reste côté serveur (admin_peut_partenaires) : ce blocage ne fait que
  // refléter le refus serveur avant l'appel.
  late final AdminMfaService _mfa = widget.mfaService ?? AdminMfaService();
  int _mfaEtat = 0;

  static const List<(String, String)> _statuts = [
    ('a_verifier', 'À vérifier'),
    ('valide', 'Vérifiées'),
    ('refuse', 'Refusées'),
    ('expire', 'Expirées'),
    ('tous', 'Toutes'),
  ];
  static const List<(int?, String)> _anciennetes = [
    (null, 'Toute ancienneté'),
    (7, '+ de 7 jours'),
    (30, '+ de 30 jours'),
  ];

  @override
  void initState() {
    super.initState();
    _monUid = _service.currentUserId;
    _chargerAntivirus();
    _verifierMfa();
    _charger();
  }

  /// Porte MFA (R7-F) : kill switch à 0 → jamais de blocage (comportement
  /// actuel). Kill switch à 1 → l'écran exige une session aal2.
  Future<void> _verifierMfa() async {
    try {
      final exige = await _service.mfaExige();
      if (!exige) {
        if (!mounted) return;
        setState(() => _mfaEtat = 1);
        return;
      }
      final ok = await _mfa.aal2Actif();
      if (!mounted) return;
      setState(() => _mfaEtat = ok ? 1 : 2);
    } catch (_) {
      // En cas d'échec technique, ne pas bloquer à tort côté client :
      // le refus éventuel viendra du serveur (message FR affiché).
      if (!mounted) return;
      setState(() => _mfaEtat = 1);
    }
  }

  /// Lit l'option antivirus dans app_config. En cas d'échec, l'option est
  /// considérée inactive (l'écran ne bloque jamais à tort) — le contrôle
  /// final reste côté serveur (admin_valider_document).
  Future<void> _chargerAntivirus() async {
    try {
      final actif = await _service.antivirusActif();
      if (!mounted) return;
      setState(() => _antivirusActif = actif);
    } catch (_) {
      // Option inactive par prudence — jamais de blocage côté client seul.
    }
  }

  Future<void> _charger({bool silencieux = false}) async {
    if (!mounted) return;
    setState(() {
      if (!silencieux) _chargement = true;
      _erreur = null;
    });
    try {
      final contexte = await _service.chargerContexteCourant();
      final permissionsRaw = contexte['permissions'];
      final permissions = permissionsRaw is List
          ? permissionsRaw.whereType<String>().toSet()
          : <String>{};
      final superAdmin = permissions.contains('*');
      if (!superAdmin && !permissions.contains('documents.read')) {
        throw const AdminPartenairesException(
          'Votre poste ne permet pas de lire les documents KYC.',
        );
      }
      if (!mounted) return;
      setState(() {
        _peutRevoir = superAdmin || permissions.contains('documents.review');
        _peutGererDetails = superAdmin;
      });

      if (_metiers.isEmpty && _types.isEmpty) {
        final metiers = await _service.chargerMetiers();
        final types = await _service.chargerTypesJustificatifs();
        if (!mounted) return;
        setState(() {
          _metiers = metiers;
          _types = types;
        });
      }
      final pieces = await _service.chargerFile(
        statut: _statut,
        metier: _metier,
        type: _type,
        ancienneteMinJours: _ancienneteMinJours,
      );
      if (!mounted) return;
      setState(() {
        _pieces = pieces;
        _chargement = false;
      });
    } on AdminPartenairesException catch (e) {
      if (!mounted) return;
      // Le serveur peut exiger une re-vérification MFA (ré-authentification
      // récente expirée) : décision de sécurité côté serveur, l'écran passe
      // en mode bloqué. Toute autre erreur reste un simple message (jamais
      // de blocage à tort côté client).
      final exigeReverification = e.message.toLowerCase().contains(
        'vérification de sécurité requise',
      );
      setState(() {
        if (exigeReverification) _mfaEtat = 2;
        _erreur = e.message;
        _chargement = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _erreur =
            'Impossible de vérifier les permissions KYC. '
            '${messageErreurUtilisateur(context, error, source: 'AdminPieces')}';
        _chargement = false;
      });
    }
  }

  void _message(String texte, {bool erreur = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            texte,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          backgroundColor: erreur ? AppColors.emergencyStrong : null,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _action(Future<void> Function() f, String succes) async {
    setState(() => _actionEnCours = true);
    try {
      await f();
      _message(succes);
      await _charger(silencieux: true);
    } on AdminPartenairesException catch (e) {
      _message(e.message, erreur: true);
    } finally {
      if (mounted) setState(() => _actionEnCours = false);
    }
  }

  // ---------------------------------------------------------------------------
  // Ouverture : lien signé court (5 à 15 min), audit côté serveur.
  // ---------------------------------------------------------------------------
  Future<void> _ouvrir(PieceAVerifier p) async {
    try {
      final url = await _service.urlOuvrirDocument(p.id);
      if (!mounted) return;
      if (p.estImage) {
        await showDialog<void>(
          context: context,
          builder: (_) => AlertDialog(
            title: Text('${p.typeLibelle} — ${p.nom}'),
            content: InteractiveViewer(child: Image.network(url)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Fermer'),
              ),
            ],
          ),
        );
      } else {
        final uri = Uri.parse(url);
        final lance = await canLaunchUrl(uri);
        if (lance) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } else {
          _message('Impossible d\'ouvrir la pièce.', erreur: true);
        }
      }
    } on AdminPartenairesException catch (e) {
      _signalerReauthRequise(e.message);
      _message(e.message, erreur: true);
    }
  }

  // ---------------------------------------------------------------------------
  // Actions : valider / refuser
  // ---------------------------------------------------------------------------
  Future<void> _valider(PieceAVerifier p) async {
    final avecExpiration = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Valider cette pièce ?'),
        content: const Text(
          'La pièce sera marquée « vérifié » et le prestataire '
          'conservera ce statut pour les badges clients.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, null),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Valider sans expiration'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Valider (expire dans 1 an)'),
          ),
        ],
      ),
    );
    if (avecExpiration == null) return;
    final expire = avecExpiration
        ? DateTime.now().add(const Duration(days: 365))
        : null;
    await _action(
      () => _service.validerDocument(p.id, expireLe: expire),
      'Pièce validée.',
    );
  }

  Future<void> _refuser(PieceAVerifier p) async {
    final motifCtrl = TextEditingController();
    final motif = await showDialog<String>(
      context: context,
      builder: (context) => _DialogueRefusPiece(controleur: motifCtrl),
    );
    if (motif == null || motif.isEmpty) return;
    await _action(
      () => _service.refuserDocument(p.id, motif),
      'Pièce refusée avec motif.',
    );
  }

  // ---------------------------------------------------------------------------
  // Détail : niveau des compétences + test pratique
  // ---------------------------------------------------------------------------
  Future<void> _ouvrirDetail(PieceAVerifier p) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PanneauDetailPiece(
        service: _service,
        piece: p,
        onMessage: (m, {erreur = false}) => _message(m, erreur: erreur),
        onTermine: () {
          _charger(silencieux: true);
          Navigator.of(context, rootNavigator: true).pop();
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Prise EXCLUSIVE (R7-D) : bail serveur de 15 min (app_config),
  // renouvelable, libéré à l'expiration. Deux administrateurs ne peuvent
  // pas traiter le même document.
  // ---------------------------------------------------------------------------
  Future<void> _prendre(PieceAVerifier p) async {
    setState(() => _actionEnCours = true);
    try {
      final expire = await _service.prendreVerif(p.id);
      if (!mounted) return;
      final hh = DateFormat('HH:mm').format(expire.toLocal());
      _message("Dossier pris en charge — bail jusqu'à $hh.");
      await _charger(silencieux: true);
    } on AdminPartenairesException catch (e) {
      _message(e.message, erreur: true);
    } finally {
      if (mounted) setState(() => _actionEnCours = false);
    }
  }

  Future<void> _prolonger(PieceAVerifier p) async {
    setState(() => _actionEnCours = true);
    try {
      final expire = await _service.prolongerVerif(p.id);
      if (!mounted) return;
      final hh = DateFormat('HH:mm').format(expire.toLocal());
      _message("Bail prolongé jusqu'à $hh.");
      await _charger(silencieux: true);
    } on AdminPartenairesException catch (e) {
      _message(e.message, erreur: true);
    } finally {
      if (mounted) setState(() => _actionEnCours = false);
    }
  }

  Future<void> _liberer(PieceAVerifier p) async {
    await _action(
      () => _service.libererVerif(p.id),
      'Dossier libéré — il redevient disponible pour un autre vérificateur.',
    );
  }

  /// Un refus serveur « nouvelle vérification de sécurité requise » (ré-auth
  /// expirée, R7-F) bascule l'écran en mode bloqué jusqu'à re-vérification.
  void _signalerReauthRequise(String message) {
    if (message.contains('vérification de sécurité requise')) {
      setState(() => _mfaEtat = 2);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_mfaEtat == 0) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pièces à vérifier')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_mfaEtat == 2) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pièces à vérifier')),
        body: ContentWidth(
          maxWidth: 520,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SoftCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.verified_user_outlined, size: 40),
                  const SizedBox(height: 12),
                  Text(
                    'Vérification de sécurité requise',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Ce poste exige une seconde étape d\'authentification '
                    '(TOTP). Sans elle, l\'ouverture des pièces est refusée '
                    'côté serveur.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  AppButton(
                    label: 'Sécuriser mon compte',
                    icon: Icons.security_rounded,
                    onPressed: () => context.go('/admin/mfa'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Pièces à vérifier')),
      body: ContentWidth(
        maxWidth: 900,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (valeur, libelle) in _statuts)
                    ChoiceChip(
                      label: Text(libelle),
                      selected: _statut == valeur,
                      onSelected: (_) {
                        setState(() => _statut = valeur);
                        _charger(silencieux: true);
                      },
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DropdownButtonFormField<String?>(
                    initialValue: _metier,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Métier',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text(
                          'Tous les métiers',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      for (final m in _metiers)
                        DropdownMenuItem<String?>(
                          value: m.code,
                          child: Text(
                            m.libelle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      setState(() => _metier = v);
                      _charger(silencieux: true);
                    },
                  ),
                  SizedBox(
                    width: 260,
                    child: DropdownButtonFormField<String?>(
                      initialValue: _type,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Type de justificatif',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text(
                            'Tous les types',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        for (final t in _types)
                          DropdownMenuItem<String?>(
                            value: t.code,
                            child: Text(
                              t.libelle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        setState(() => _type = v);
                        _charger(silencieux: true);
                      },
                    ),
                  ),
                  for (final (jours, libelle) in _anciennetes)
                    ChoiceChip(
                      label: Text(libelle),
                      selected: _ancienneteMinJours == jours,
                      onSelected: (_) {
                        setState(() => _ancienneteMinJours = jours);
                        _charger(silencieux: true);
                      },
                    ),
                ],
              ),
            ),
            if (_chargement) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: _erreur != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _erreur!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppColors.emergency),
                        ),
                      ),
                    )
                  : _pieces.isEmpty && !_chargement
                  ? const Center(
                      child: Text('Aucune pièce dans cette sélection.'),
                    )
                  : RefreshIndicator(
                      onRefresh: () => _charger(silencieux: true),
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          for (final p in _pieces)
                            _CartePiece(
                              piece: p,
                              actionEnCours: _actionEnCours,
                              monUid: _monUid,
                              antivirusActif: _antivirusActif,
                              peutRevoir: _peutRevoir,
                              peutGererDetails: _peutGererDetails,
                              onOuvrir: () => _ouvrir(p),
                              onDetail: () => _ouvrirDetail(p),
                              onValider: () => _valider(p),
                              onRefuser: () => _refuser(p),
                              onPrendre: () => _prendre(p),
                              onProlonger: () => _prolonger(p),
                              onLiberer: () => _liberer(p),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CartePiece extends StatelessWidget {
  const _CartePiece({
    required this.piece,
    required this.actionEnCours,
    required this.monUid,
    required this.antivirusActif,
    required this.peutRevoir,
    required this.peutGererDetails,
    required this.onOuvrir,
    required this.onDetail,
    required this.onValider,
    required this.onRefuser,
    required this.onPrendre,
    required this.onProlonger,
    required this.onLiberer,
  });

  final PieceAVerifier piece;
  final bool actionEnCours;

  /// R7-D : identifiant de l'administrateur connecté — une prise d'autrui
  /// désactive les actions (une seule personne traite un document à la fois).
  final String? monUid;

  /// R7-C : option antivirus activée dans app_config (aucun fournisseur
  /// branché sans accord) — le bouton Valider reste désactivé tant que le
  /// document n'est pas au statut « scan_ok ».
  final bool antivirusActif;
  final bool peutRevoir;
  final bool peutGererDetails;

  final VoidCallback onOuvrir;
  final VoidCallback onDetail;
  final VoidCallback onValider;
  final VoidCallback onRefuser;
  final VoidCallback onPrendre;
  final VoidCallback onProlonger;
  final VoidCallback onLiberer;

  String get _tailleLisible {
    final mo = piece.taille / (1024 * 1024);
    if (mo >= 1) return '${mo.toStringAsFixed(1)} Mo';
    return '${(piece.taille / 1024).toStringAsFixed(0)} Ko';
  }

  Widget _badge(BuildContext context, String texte, Color fond, Color texte2) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        texte,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(fontWeight: FontWeight.w700, color: texte2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final format = DateFormat('dd/MM/yyyy à HH:mm');
    final formatHeure = DateFormat('HH:mm');
    final estMaPrise = piece.prisePar != null && piece.prisePar == monUid;
    final estPrisParAutre = piece.prisePar != null && piece.prisePar != monUid;
    final scanBloque = antivirusActif && piece.scanStatut != 'scan_ok';
    final peutValider = !estPrisParAutre && !actionEnCours && !scanBloque;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    piece.nom,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                // Alerte de délai (R7-D : J+3 puis J+7 — clés app_config) ;
                // le badge historique « >= 7 j » reste en repli.
                if (piece.alerte == 'j7' || piece.joursAttente >= 7)
                  _badge(
                    context,
                    "${piece.joursAttente} j d'attente — urgent",
                    AppColors.amber.withValues(alpha: 0.16),
                    AppColors.amberText,
                  )
                else if (piece.alerte == 'j3' || piece.joursAttente >= 3)
                  _badge(
                    context,
                    "${piece.joursAttente} j d'attente",
                    AppColors.amber.withValues(alpha: 0.16),
                    AppColors.amberText,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${piece.typeLibelle} · ${piece.statutLibelle} · $_tailleLisible',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: Theme.of(context).colorScheme.outline),
            ),
            const SizedBox(height: 4),
            Text(
              'Métiers : ${piece.metiers.isEmpty ? '—' : piece.metiers.join(', ')}'
              ' · Soumise le ${format.format(piece.soumisLe.toLocal())}',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: Theme.of(context).colorScheme.outline),
            ),
            // R7-C : signalements automatiques du pré-contrôle (doublon,
            // antivirus) — jamais de blocage automatique du doublon.
            if (piece.doublon ||
                piece.scanStatut == 'scan_en_attente' ||
                piece.scanStatut == 'scan_ok' ||
                piece.scanStatut == 'scan_refuse') ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (piece.doublon)
                    _badge(
                      context,
                      'Même fichier soumis par un autre compte',
                      AppColors.amber.withValues(alpha: 0.16),
                      AppColors.amberText,
                    ),
                  if (piece.scanStatut == 'scan_en_attente')
                    _badge(
                      context,
                      'Scan antivirus : en attente',
                      Theme.of(context).colorScheme.outline
                          .withValues(alpha: 0.14),
                      Theme.of(context).colorScheme.onSurface,
                    )
                  else if (piece.scanStatut == 'scan_ok')
                    _badge(
                      context,
                      'Scan antivirus : OK',
                      AppColors.success.withValues(alpha: 0.16),
                      AppColors.successText,
                    )
                  else if (piece.scanStatut == 'scan_refuse')
                    _badge(
                      context,
                      'Scan antivirus : refusé',
                      AppColors.emergency.withValues(alpha: 0.16),
                      AppColors.emergencyStrong,
                    ),
                ],
              ),
            ],
            // R7-D : état de la prise exclusive.
            if (piece.prisePar != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: estMaPrise
                      ? AppColors.success.withValues(alpha: 0.10)
                      : Theme.of(context).colorScheme.outline
                            .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  estMaPrise
                      ? 'Vous traitez ce dossier — bail jusqu\'à '
                            '${piece.priseExpireLe == null ? '—' : formatHeure.format(piece.priseExpireLe!.toLocal())}'
                      : 'Pris par ${piece.priseParNom ?? 'un autre vérificateur'}'
                            '${piece.priseExpireLe == null ? '' : ' jusqu\'à ${formatHeure.format(piece.priseExpireLe!.toLocal())}'}'
                            ' — actions désactivées.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (peutRevoir && piece.prisePar == null)
                  AppButton(
                    label: 'Prendre le dossier',
                    icon: Icons.back_hand_rounded,
                    variant: AppButtonVariant.secondary,
                    onPressed: actionEnCours ? null : onPrendre,
                  ),
                if (peutRevoir && estMaPrise) ...[
                  AppButton(
                    label: 'Prolonger le bail',
                    icon: Icons.update_rounded,
                    variant: AppButtonVariant.secondary,
                    onPressed: actionEnCours ? null : onProlonger,
                  ),
                  AppButton(
                    label: 'Libérer',
                    icon: Icons.lock_open_rounded,
                    variant: AppButtonVariant.secondary,
                    onPressed: actionEnCours ? null : onLiberer,
                  ),
                ],
                AppButton(
                  label: 'Ouvrir (lien court)',
                  icon: Icons.open_in_new_rounded,
                  variant: AppButtonVariant.secondary,
                  onPressed: estPrisParAutre || actionEnCours ? null : onOuvrir,
                ),
                if (peutGererDetails)
                  AppButton(
                    label: 'Détail du pro',
                    icon: Icons.person_search_rounded,
                    variant: AppButtonVariant.secondary,
                    onPressed: estPrisParAutre || actionEnCours
                        ? null
                        : onDetail,
                  ),
                if (peutRevoir) ...[
                  Tooltip(
                    message: scanBloque
                        ? 'Scan antivirus requis avant validation '
                              "(statut actuel : ${piece.scanStatut ?? '—'})"
                        : estPrisParAutre
                        ? 'Dossier pris par un autre vérificateur.'
                        : '',
                    child: AppButton(
                      label: 'Valider',
                      icon: Icons.check_rounded,
                      onPressed: peutValider ? onValider : null,
                    ),
                  ),
                  Tooltip(
                    message: estPrisParAutre
                        ? 'Dossier pris par un autre vérificateur.'
                        : '',
                    child: AppButton(
                      label: 'Refuser',
                      icon: Icons.close_rounded,
                      variant: AppButtonVariant.danger,
                      onPressed: !estPrisParAutre && !actionEnCours
                          ? onRefuser
                          : null,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Panneau détail d'un pro : fixer le niveau des compétences (1, 2, 3),
/// valider/refuser les métiers déclarés, enregistrer un test pratique.
/// Dialogue de refus d'une pièce — motif OBLIGATOIRE : le bouton reste
/// désactivé tant que le motif est vide (contrôle client + contrôle serveur).
class _DialogueRefusPiece extends StatefulWidget {
  const _DialogueRefusPiece({required this.controleur});

  final TextEditingController controleur;

  @override
  State<_DialogueRefusPiece> createState() => _DialogueRefusPieceState();
}

class _DialogueRefusPieceState extends State<_DialogueRefusPiece> {
  @override
  void dispose() {
    widget.controleur.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Refuser cette pièce'),
      content: TextField(
        controller: widget.controleur,
        autofocus: true,
        maxLines: 3,
        decoration: const InputDecoration(
          labelText: 'Motif du refus (obligatoire, visible par le pro)',
          hintText: 'Ex. : photo illisible, renvoyez une photo nette.',
        ),
        onChanged: (_) => setState(() {}),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          // Refus sans motif impossible (contrôle serveur + client).
          onPressed: widget.controleur.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, widget.controleur.text.trim()),
          child: const Text('Refuser'),
        ),
      ],
    );
  }
}

class _PanneauDetailPiece extends StatefulWidget {
  const _PanneauDetailPiece({
    required this.service,
    required this.piece,
    required this.onMessage,
    required this.onTermine,
  });

  final AdminPartenairesService service;
  final PieceAVerifier piece;
  final void Function(String message, {bool erreur}) onMessage;
  final VoidCallback onTermine;

  @override
  State<_PanneauDetailPiece> createState() => _PanneauDetailPieceState();
}

class _PanneauDetailPieceState extends State<_PanneauDetailPiece> {
  List<CompetenceProAdmin> _competences = const [];
  bool _chargement = true;
  bool _actionEnCours = false;
  int? _noteTest;
  final TextEditingController _dureeCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _chargerCompetences();
  }

  @override
  void dispose() {
    _dureeCtrl.dispose();
    super.dispose();
  }

  Future<void> _chargerCompetences() async {
    try {
      final liste = await widget.service.chargerCompetencesPro(
        widget.piece.providerId,
      );
      if (!mounted) return;
      setState(() {
        _competences = liste;
        _chargement = false;
      });
    } on AdminPartenairesException catch (e) {
      if (!mounted) return;
      widget.onMessage(e.message, erreur: true);
      setState(() => _chargement = false);
    }
  }

  Future<void> _fixerNiveau(CompetenceProAdmin c, int niveau) async {
    setState(() => _actionEnCours = true);
    try {
      await widget.service.validerCompetence(
        widget.piece.providerId,
        c.competenceCode,
        niveau,
      );
      widget.onMessage('Niveau $niveau enregistré pour ${c.libelle}.');
      await _chargerCompetences();
    } on AdminPartenairesException catch (e) {
      widget.onMessage(e.message, erreur: true);
    } finally {
      if (mounted) setState(() => _actionEnCours = false);
    }
  }

  Future<void> _enregistrerTest() async {
    final note = _noteTest;
    if (note == null) {
      widget.onMessage(
        'Choisissez une note pour le test pratique.',
        erreur: true,
      );
      return;
    }
    setState(() => _actionEnCours = true);
    try {
      await widget.service.enregistrerTestPratique(
        widget.piece.providerId,
        widget.piece.metiers.isNotEmpty ? widget.piece.metiers.first : '',
        note: note,
        dureeSecondes: int.tryParse(_dureeCtrl.text.trim()),
      );
      widget.onMessage('Test pratique enregistré.');
      widget.onTermine();
    } on AdminPartenairesException catch (e) {
      widget.onMessage(e.message, erreur: true);
    } finally {
      if (mounted) setState(() => _actionEnCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              SectionTitle('Compétences de ${widget.piece.nom}'),
              if (_chargement)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_competences.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Aucune compétence déclarée — demandez au pro de les '
                    'déclarer depuis « Mes métiers et compétences ».',
                  ),
                )
              else
                for (final c in _competences)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.libelle,
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                '${c.sourceLibelle} · déclaré niveau '
                                '${c.niveauDeclare}'
                                '${c.estVerifiee ? ' · vérifié niveau ${c.niveauValide}' : ' · non vérifié'}',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .outline,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        for (final niveau in const [1, 2, 3])
                          Padding(
                            padding: const EdgeInsets.only(left: 4),
                            child: ChoiceChip(
                              label: Text('$niveau'),
                              selected: c.niveauValide == niveau,
                              onSelected: _actionEnCours
                                  ? null
                                  : (_) => _fixerNiveau(c, niveau),
                            ),
                          ),
                      ],
                    ),
                  ),
              const Divider(height: 24),
              const SectionTitle('Test pratique'),
              DropdownButtonFormField<int>(
                initialValue: _noteTest,
                decoration: const InputDecoration(
                  labelText: 'Note (0 à 100)',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (var n = 0; n <= 100; n += 5)
                    DropdownMenuItem<int>(value: n, child: Text('$n')),
                ],
                onChanged: (v) => setState(() => _noteTest = v),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _dureeCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Durée (secondes, facultatif)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              AppButton(
                label: 'Enregistrer le test pratique',
                icon: Icons.fact_check_rounded,
                onPressed: _actionEnCours ? null : _enregistrerTest,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
