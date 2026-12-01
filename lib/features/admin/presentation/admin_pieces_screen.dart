import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/widgets/app_button.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/admin/data/admin_partenaires_service.dart';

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
  const AdminPiecesScreen({super.key, this.service});

  /// Injection pour les tests — production : [AdminPartenairesService()].
  final AdminPartenairesService? service;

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
    _charger();
  }

  Future<void> _charger({bool silencieux = false}) async {
    if (!mounted) return;
    setState(() {
      if (!silencieux) _chargement = true;
      _erreur = null;
    });
    try {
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
      setState(() {
        _erreur = e.message;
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
    await _action(() => _service.validerDocument(p.id, expireLe: expire),
        'Pièce validée.');
  }

  Future<void> _refuser(PieceAVerifier p) async {
    final motifCtrl = TextEditingController();
    final motif = await showDialog<String>(
      context: context,
      builder: (context) => _DialogueRefusPiece(controleur: motifCtrl),
    );
    if (motif == null || motif.isEmpty) return;
    await _action(() => _service.refuserDocument(p.id, motif),
        'Pièce refusée avec motif.');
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

  @override
  Widget build(BuildContext context) {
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
                    decoration: const InputDecoration(
                      labelText: 'Métier',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Tous les métiers'),
                      ),
                      for (final m in _metiers)
                        DropdownMenuItem<String?>(
                          value: m.code,
                          child: Text(m.libelle),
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
                      decoration: const InputDecoration(
                        labelText: 'Type de justificatif',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Tous les types'),
                        ),
                        for (final t in _types)
                          DropdownMenuItem<String?>(
                            value: t.code,
                            child: Text(t.libelle),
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
                          style: TextStyle(color: AppColors.emergency),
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
                                  onOuvrir: () => _ouvrir(p),
                                  onDetail: () => _ouvrirDetail(p),
                                  onValider: () => _valider(p),
                                  onRefuser: () => _refuser(p),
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
    required this.onOuvrir,
    required this.onDetail,
    required this.onValider,
    required this.onRefuser,
  });

  final PieceAVerifier piece;
  final bool actionEnCours;
  final VoidCallback onOuvrir;
  final VoidCallback onDetail;
  final VoidCallback onValider;
  final VoidCallback onRefuser;

  String get _tailleLisible {
    final mo = piece.taille / (1024 * 1024);
    if (mo >= 1) return '${mo.toStringAsFixed(1)} Mo';
    return '${(piece.taille / 1024).toStringAsFixed(0)} Ko';
  }

  @override
  Widget build(BuildContext context) {
    final format = DateFormat('dd/MM/yyyy à HH:mm');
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
                if (piece.joursAttente >= 7)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.amber.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${piece.joursAttente} j d\'attente',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${piece.typeLibelle} · ${piece.statutLibelle} · $_tailleLisible',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              'Métiers : ${piece.metiers.isEmpty ? '—' : piece.metiers.join(', ')}'
              ' · Soumise le ${format.format(piece.soumisLe.toLocal())}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                AppButton(
                  label: 'Ouvrir (lien court)',
                  icon: Icons.open_in_new_rounded,
                  variant: AppButtonVariant.secondary,
                  onPressed: actionEnCours ? null : onOuvrir,
                ),
                AppButton(
                  label: 'Détail du pro',
                  icon: Icons.person_search_rounded,
                  variant: AppButtonVariant.secondary,
                  onPressed: actionEnCours ? null : onDetail,
                ),
                AppButton(
                  label: 'Valider',
                  icon: Icons.check_rounded,
                  onPressed: actionEnCours ? null : onValider,
                ),
                AppButton(
                  label: 'Refuser',
                  icon: Icons.close_rounded,
                  variant: AppButtonVariant.danger,
                  onPressed: actionEnCours ? null : onRefuser,
                ),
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
      final liste = await widget.service
          .chargerCompetencesPro(widget.piece.providerId);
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
      widget.onMessage('Choisissez une note pour le test pratique.',
          erreur: true);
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
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                '${c.sourceLibelle} · déclaré niveau '
                                '${c.niveauDeclare}'
                                '${c.estVerifiee
                                    ? ' · vérifié niveau ${c.niveauValide}'
                                    : ' · non vérifié'}',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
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
              SectionTitle('Test pratique'),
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
