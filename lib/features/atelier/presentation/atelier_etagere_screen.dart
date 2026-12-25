import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/app_theme.dart';
import 'package:montotem/core/utils/travel_fee.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/core/widgets/metier_icon.dart';
import 'package:montotem/features/atelier/data/atelier_service.dart';
import 'package:montotem/features/atelier/domain/atelier_models.dart';

/// Écran « Mon étagère » — le prestataire note ses pièces, ses prix et ses
/// quantités ; le client les voit depuis son profil. Écritures = RPC
/// sécurisées (kill switch + audit côté serveur).
///
/// Règles visuelles : le rouge d'urgence reste réservé aux alertes
/// critiques/SOS — la rupture de stock est affichée en ambre (texte AAA).
class AtelierEtagereScreen extends StatefulWidget {
  const AtelierEtagereScreen({super.key});

  @override
  State<AtelierEtagereScreen> createState() => _AtelierEtagereScreenState();
}

class _AtelierEtagereScreenState extends State<AtelierEtagereScreen> {
  final AtelierService _service = AtelierService();

  AtelierEtagere _etagere = AtelierEtagere.vide;
  bool _chargement = true;
  bool _envoi = false;
  String? _erreur;
  String? _rayonFiltre; // null = tous les rayons

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    setState(() {
      _chargement = true;
      _erreur = null;
    });
    try {
      final e = await _service.charger();
      if (!mounted) return;
      setState(() => _etagere = e);
    } on AtelierException catch (e) {
      if (!mounted) return;
      setState(() => _erreur = e.message);
    } finally {
      if (mounted) setState(() => _chargement = false);
    }
  }

  Future<void> _sauver(
    AtelierPieceStock item,
    int quantite,
    int prix,
    bool manquante,
  ) async {
    if (!_etagere.active || _envoi) return;
    setState(() => _envoi = true);
    try {
      await _service.ajusterStock(
        pieceId: item.piece.id,
        quantite: quantite,
        prixFcfa: prix,
        manquante: manquante,
      );
      if (!mounted) return;
      final nouveau = AtelierPieceStock(
        piece: item.piece,
        quantite: quantite,
        prixFcfa: prix,
        manquante: manquante,
      );
      setState(() {
        _etagere = AtelierEtagere(
          categories: _etagere.categories,
          pieces: _etagere.pieces
              .map((p) => p.piece.id == item.piece.id ? nouveau : p)
              .toList(growable: false),
          carburants: _etagere.carburants,
          active: _etagere.active,
          estStation: _etagere.estStation,
        );
      });
    } on AtelierException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Mon étagère')),
      floatingActionButton: _etagere.active
          ? FloatingActionButton.extended(
              heroTag: 'atelier_ajout_piece',
              onPressed: _envoi ? null : _ouvrirAjoutPiece,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Ajouter une pièce'),
            )
          : null,
      body: _chargement
          ? const Center(child: CircularProgressIndicator())
          : _erreur != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_erreur!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _charger,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Réessayer'),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _charger,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  if (!_etagere.active) ...[
                    _bandeDesactivee(),
                    const SizedBox(height: 8),
                  ],
                  if (_etagere.estStation) ...[
                    const SectionTitle('Station — carburants'),
                    for (final c in _etatCarburants().values)
                      _ligneCarburant(c),
                    const SizedBox(height: 8),
                  ],
                  const SectionTitle('Rayons'),
                  _rayonsChips(scheme),
                  const SizedBox(height: 6),
                  if (_piecesFiltrees().isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 32),
                      child: Text(
                        'Étagère vide pour ce rayon.\n'
                        'Ajoutez vos pièces avec le bouton « Ajouter une '
                        'pièce » ou notez votre stock sur une pièce du '
                        'référentiel.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          height: 1.5,
                          color: context.textSecondary,
                        ),
                      ),
                    )
                  else
                    for (final item in _piecesFiltrees()) _lignePiece(item),
                ],
              ),
            ),
    );
  }

  Widget _bandeDesactivee() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.warningColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded, color: AppColors.amberText),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              "L'étagère est désactivée pour le moment. "
              'Vous pouvez consulter vos pièces, mais pas les modifier.',
              style: TextStyle(height: 1.4, color: context.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  List<AtelierPieceStock> _piecesFiltrees() {
    final f = _rayonFiltre;
    if (f == null) return _etagere.pieces;
    return _etagere.pieces
        .where((p) => p.piece.categorieId == f)
        .toList(growable: false);
  }

  Widget _rayonsChips(ColorScheme scheme) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ChoiceChip(
          label: const Text('Tous'),
          selected: _rayonFiltre == null,
          onSelected: (_) => setState(() => _rayonFiltre = null),
        ),
        for (final c in _etagere.categories)
          ChoiceChip(
            label: Text(c.nom),
            selected: _rayonFiltre == c.id,
            onSelected: (_) => setState(() => _rayonFiltre = c.id),
          ),
      ],
    );
  }

  /// Ligne d'une pièce : pastille de quantité (− / +), prix, badge rupture,
  /// suppression pour les pièces personnalisées.
  Widget _lignePiece(AtelierPieceStock item) {
    final scheme = Theme.of(context).colorScheme;
    final editable = _etagere.active && !_envoi;
    final duree = _etagere.categories
        .where((c) => c.id == item.piece.categorieId)
        .map((c) => c.dureeMaxMinutes)
        .firstOrNull;
    return SoftCard(
      onTap: editable ? () => _ouvrirEditionPiece(item) : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.piece.nom,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                        ),
                      ),
                    ),
                    if (item.piece.personnalisee)
                      IconButton(
                        tooltip: 'Retirer cette pièce',
                        icon: Icon(
                          Icons.delete_outline_rounded,
                          size: 20,
                          color: context.textTertiary,
                        ),
                        onPressed: editable
                            ? () => _supprimerPiecePersonnalisee(item)
                            : null,
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${labelTypesVehicule(item.piece.typesVehicule)}'
                  '${duree != null ? ' · ≤ $duree min' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: context.textTertiary),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      TravelFee.fcfa(item.prixFcfa),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: scheme.primary,
                      ),
                    ),
                    if (item.enRupture) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.warningColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          item.manquante ? 'PIÈCE MANQUANTE' : 'RUPTURE',
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.4,
                            color: AppColors.amberText,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // Compteur d'étagère : − quantité +. L'étagère se vide quand le
          // stock tombe à 0 (badge rupture automatique).
          Container(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Retirer une unité',
                  visualDensity: VisualDensity.compact,
                  onPressed: editable && item.quantite > 0
                      ? () => _sauver(
                          item,
                          item.quantite - 1,
                          item.prixFcfa,
                          item.quantite - 1 <= 0 || item.manquante,
                        )
                      : null,
                  icon: const Icon(Icons.remove_rounded, size: 18),
                ),
                Text(
                  '${item.quantite}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                IconButton(
                  tooltip: 'Ajouter une unité',
                  visualDensity: VisualDensity.compact,
                  onPressed: editable
                      ? () => _sauver(
                          item,
                          item.quantite + 1,
                          item.prixFcfa,
                          false,
                        )
                      : null,
                  icon: const Icon(Icons.add_rounded, size: 18),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Édition d'une pièce (quantité, prix, pièce manquante) ─────────────────

  Future<void> _ouvrirEditionPiece(AtelierPieceStock item) async {
    final quantite = TextEditingController(text: '${item.quantite}');
    final prix = TextEditingController(text: '${item.prixFcfa}');
    var manquante = item.manquante;

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            24 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                item.piece.nom,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: quantite,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Quantité en stock',
                  hintText: '0 à 10 000',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: prix,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Prix de la pièce (FCFA)',
                  hintText: 'Fixé par vous',
                ),
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  "Je n'ai pas cette pièce en rechange",
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Le client le verra sur votre étagère.',
                  style: TextStyle(fontSize: 12.5),
                ),
                value: manquante,
                onChanged: (v) => setSheet(() => manquante = v),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Enregistrer'),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;

    final q = int.tryParse(quantite.text.trim()) ?? -1;
    final p = int.tryParse(prix.text.trim()) ?? -1;
    if (q < 0 || q > 10000) {
      _snack('Quantité invalide (0 à 10 000).');
      return;
    }
    if (p < 0 || p > 10000000) {
      _snack('Prix invalide.');
      return;
    }
    await _sauver(item, q, p, manquante || q == 0);
  }

  // ── Ajout d'une pièce personnalisée (catalogue hybride) ───────────────────

  Future<void> _ouvrirAjoutPiece() async {
    if (_etagere.categories.isEmpty) return;
    final nom = TextEditingController();
    final quantite = TextEditingController(text: '0');
    final prix = TextEditingController();
    var categorie = _etagere.categories.first;
    final types = <String>{'moto'};

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            24 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Nouvelle pièce',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nom,
                  maxLength: 80,
                  decoration: const InputDecoration(
                    labelText: 'Nom de la pièce',
                    hintText: 'Ex. Durite carburant',
                  ),
                ),
                const SizedBox(height: 8),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Rayon', style: TextStyle(fontSize: 13)),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final c in _etagere.categories)
                      ChoiceChip(
                        label: Text(c.nom),
                        selected: categorie.id == c.id,
                        onSelected: (_) => setSheet(() => categorie = c),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Véhicules compatibles',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final t in kLabelsTypesVehicule.entries)
                      FilterChip(
                        label: Text(t.value),
                        selected: types.contains(t.key),
                        onSelected: (v) => setSheet(() {
                          if (v) {
                            types.add(t.key);
                          } else {
                            types.remove(t.key);
                          }
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: quantite,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Quantité',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: prix,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Prix (FCFA)',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Ajouter à mon étagère'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok != true) return;

    final n = nom.text.trim();
    final q = int.tryParse(quantite.text.trim()) ?? 0;
    final p = int.tryParse(prix.text.trim()) ?? 0;
    if (n.isEmpty) {
      _snack('Donnez un nom à la pièce.');
      return;
    }
    if (types.isEmpty) {
      _snack('Choisissez au moins un type de véhicule.');
      return;
    }
    if (q < 0 || q > 10000 || p < 0 || p > 10000000) {
      _snack('Quantité ou prix invalide.');
      return;
    }

    setState(() => _envoi = true);
    try {
      await _service.creerPiecePersonnalisee(
        nom: n,
        categorieId: categorie.id,
        typesVehicule: types.toList(growable: false),
        quantite: q,
        prixFcfa: p,
      );
      await _charger();
    } on AtelierException catch (e) {
      _snack(e.message);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  Future<void> _supprimerPiecePersonnalisee(AtelierPieceStock item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Retirer cette pièce ?'),
        content: Text(
          '« ${item.piece.nom} » disparaîtra de votre étagère. '
          'Cette action est définitive.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Retirer'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _envoi = true);
    try {
      await _service.supprimerPiecePersonnalisee(pieceId: item.piece.id);
      await _charger();
    } on AtelierException catch (e) {
      _snack(e.message);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  // ── Station-service : carburants ──────────────────────────────────────────

  Map<String, StationCarburant> _etatCarburants() {
    final existants = {for (final c in _etagere.carburants) c.typeCarburant: c};
    return {
      for (final t in const ['essence', 'gasoil', 'gpl'])
        t:
            existants[t] ??
            StationCarburant(typeCarburant: t, litresMax: 0, prixLitreFcfa: 0),
    };
  }

  /// Libellés français des carburants (UI uniquement).
  static const Map<String, String> _labelsCarburant = <String, String>{
    'essence': 'Essence',
    'gasoil': 'Gasoil',
    'gpl': 'GPL',
  };

  Widget _ligneCarburant(StationCarburant c) {
    final editable = _etagere.active && !_envoi;
    return SoftCard(
      onTap: editable ? () => _editerCarburant(c) : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          const MetierIcon("Station d'essence", size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _labelsCarburant[c.typeCarburant] ?? c.typeCarburant,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          Text(
            c.litresMax <= 0
                ? 'À renseigner'
                : 'max ${c.litresMax} L · ${TravelFee.fcfa(c.prixLitreFcfa)}/L',
            style: TextStyle(fontSize: 13, color: context.textSecondary),
          ),
          const Icon(Icons.chevron_right_rounded, size: 20),
        ],
      ),
    );
  }

  Future<void> _editerCarburant(StationCarburant c) async {
    final litres = TextEditingController(
      text: c.litresMax > 0 ? '${c.litresMax}' : '',
    );
    final prix = TextEditingController(
      text: c.prixLitreFcfa > 0 ? '${c.prixLitreFcfa}' : '',
    );

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          24 + MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Carburant — ${c.typeCarburant}',
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: litres,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Litres maximum transportables',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: prix,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Prix du litre (FCFA)',
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;

    final l = int.tryParse(litres.text.trim()) ?? -1;
    final p = int.tryParse(prix.text.trim()) ?? -1;
    if (l < 1 || l > 100000) {
      _snack('Litres max invalides (1 à 100 000).');
      return;
    }
    if (p < 0 || p > 1000000) {
      _snack('Prix du litre invalide.');
      return;
    }
    setState(() => _envoi = true);
    try {
      await _service.definirCarburant(
        typeCarburant: c.typeCarburant,
        litresMax: l,
        prixLitreFcfa: p,
      );
      await _charger();
    } on AtelierException catch (e) {
      _snack(e.message);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
