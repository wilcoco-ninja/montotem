import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/utils/app_request_timeout.dart';
import 'package:montotem/core/utils/user_error_message.dart';
import 'package:montotem/core/utils/app_logger.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/provider/data/pro_documents_service.dart';
import 'package:montotem/features/provider/data/pro_stock_service.dart';

import 'provider_proposition_form.dart';

/// Écran « Mon stock de pièces » (phase R6, points B + C + E) — étagère
/// STRICTEMENT PRIVÉE du prestataire.
///
/// - Liste issue de la liste de pièces MonTotem (référentiel EXISTANT),
///   recherche par nom et filtre par famille ;
/// - pour chaque pièce, DEUX compteurs distincts « Neuf » et « Occasion »
///   (boutons +/- et saisie directe) ;
/// - retrait d'une ligne d'étagère (uniquement à quantité 0 — le journal
///   doit rester cohérent) ;
/// - formulaire « Proposer une pièce absente de la liste » (réutilise le
///   formulaire R3, type 'piece').
///
/// Le stock n'est JAMAIS visible des clients : seul l'écran affiche la
/// mention claire « Votre stock reste privé ». Les pièces UTILISÉES sur une
/// mission apparaissent seules sur la facture du client (état neuf/occasion
/// + quantité), sans les quantités en stock.
///
/// Toute écriture passe par les RPC sécurisées (migrations 14/15/16) ;
/// hors-ligne, la modification est rangée dans l'outbox idempotente et un
/// refus serveur définitif (stock insuffisant…) est signalé clairement.
class ProviderStockScreen extends StatefulWidget {
  const ProviderStockScreen({super.key, this.service});

  /// Injecté pour les tests (défaut : le vrai service Supabase).
  final ProStockService? service;

  @override
  State<ProviderStockScreen> createState() => _ProviderStockScreenState();
}

class _ProviderStockScreenState extends State<ProviderStockScreen> {
  late final ProStockService _service = widget.service ?? ProStockService();

  ProStockEtat _etat = ProStockEtat.vide;
  String _recherche = '';
  String? _famille;
  bool _loading = true;
  bool _busy = false;
  String? _erreur;

  List<String> get _familles {
    final noms = <String>{};
    for (final p in _etat.catalogue) {
      noms.add(p.libelleFamille);
    }
    return noms.toList()..sort();
  }

  List<PieceReferentiel> get _filtrees {
    final q = _recherche.trim().toLowerCase();
    return _etat.catalogue
        .where((p) {
          if (_famille != null && p.libelleFamille != _famille) return false;
          if (q.isEmpty) return true;
          return p.libelle.toLowerCase().contains(q) ||
              p.code.toLowerCase().contains(q);
        })
        .toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    _charger();
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _charger() async {
    setState(() {
      _loading = true;
      _erreur = null;
    });
    try {
      final etat = await _service.chargerEtat().timeout(appRequestTimeout);
      if (!mounted) return;
      setState(() => _etat = etat);
    } on ProStockException catch (e) {
      AppLog.erreur('ProviderStock', 'Chargement du stock impossible', e);
      if (mounted) setState(() => _erreur = e.message);
    } catch (error) {
      AppLog.erreur('ProviderStock', 'Chargement du stock impossible', error);
      if (mounted) setState(() => _erreur = context.tr('loadError'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _definirParCode(
    String pieceCode,
    String etat,
    int quantite,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final res = await _service
          .definirStock(pieceCode, etat, quantite)
          .timeout(appRequestTimeout);
      await _charger();
      if (mounted && res.message.isNotEmpty) _msg(res.message);
    } on ProStockException catch (e) {
      if (mounted) _msg(e.message);
    } catch (error) {
      if (mounted) {
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'ProviderStockWrite',
            ecriture: true,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Saisie directe de la quantité d'un compteur.
  Future<void> _saisirQuantite(String pieceCode, String etat, int actuelle) =>
      _saisirQuantiteGenerique(
        titre: 'Quantité en étagère ($etat)',
        actuelle: actuelle,
        min: 0,
        max: 9999,
      ).then((q) {
        if (q != null) return _definirParCode(pieceCode, etat, q);
      });

  Future<int?> _saisirQuantiteGenerique({
    required String titre,
    required int actuelle,
    required int min,
    required int max,
  }) {
    final ctrl = TextEditingController(text: '$actuelle');
    return showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(titre),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'Quantité',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              final q = int.tryParse(ctrl.text.trim());
              if (q == null || q < min || q > max) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Entrez un nombre de $min à $max.')),
                );
                return;
              }
              Navigator.of(context).pop(q);
            },
            child: const Text('Valider'),
          ),
        ],
      ),
    );
  }

  /// Retrait d'une ligne d'étagère (possible uniquement à quantité 0).
  Future<void> _retirer(String pieceCode, String etat) async {
    if (_busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Retirer cette ligne de l\'étagère ?'),
        content: const Text(
          'Vous ne pouvez retirer une pièce que lorsque sa quantité est à '
          'zéro. L\'historique de vos mouvements reste conservé.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Retirer'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final res = await _service
          .retirerStock(pieceCode, etat)
          .timeout(appRequestTimeout);
      await _charger();
      if (mounted) _msg(res.message);
    } on ProStockException catch (e) {
      if (mounted) _msg(e.message);
    } catch (error) {
      if (mounted) {
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'ProviderStockDelete',
            ecriture: true,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _proposerPiece() {
    montrerFormulaireProposition(
      context,
      service: _servicePropositions,
      onEnvoye: _charger,
    );
  }

  /// Le formulaire R3 est réutilisé tel quel : on lui passe le service
  /// documents (même RPC pro_proposer_referentiel, type 'piece' ajouté R6).
  ProDocumentsServiceBridge get _servicePropositions =>
      ProDocumentsServiceBridge();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Mon stock de pièces')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _erreur != null && _etat.catalogue.isEmpty
          ? Center(
              child: SingleChildScrollView(
                child: ErrorState(message: _erreur!, onRetry: _charger),
              ),
            )
          : ContentWidth(
              maxWidth: 720,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.lock_outline,
                              size: 18,
                              color: scheme.secondary,
                            ),
                            const SizedBox(width: 6),
                            const Expanded(
                              child: Text(
                                'Votre stock reste privé : les clients ne '
                                'voient jamais vos quantités. Seules les '
                                'pièces utilisées sur une mission apparaissent '
                                'sur la facture.',
                                style: TextStyle(fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                        if (_erreur != null) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Icon(
                                Icons.cloud_off_rounded,
                                size: 18,
                                color: scheme.error,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  _erreur!,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: scheme.error,
                                  ),
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Réessayer',
                                icon: const Icon(Icons.refresh, size: 20),
                                onPressed: _busy ? null : _charger,
                              ),
                            ],
                          ),
                        ],
                        if (!_etat.active) ...[
                          const SizedBox(height: 8),
                          Text(
                            'La fonctionnalité profil étendu est actuellement '
                            'désactivée : vos modifications seront refusées '
                            'jusqu\'à son activation.',
                            style: TextStyle(fontSize: 13, color: scheme.error),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextField(
                          onChanged: (v) => setState(() => _recherche = v),
                          decoration: const InputDecoration(
                            labelText: 'Rechercher une pièce',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.search),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 40,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: FilterChip(
                                  label: const Text('Toutes'),
                                  selected: _famille == null,
                                  onSelected: (_) =>
                                      setState(() => _famille = null),
                                ),
                              ),
                              for (final f in _familles)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: FilterChip(
                                    label: Text(f),
                                    selected: _famille == f,
                                    onSelected: (_) =>
                                        setState(() => _famille = f),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: _filtrees.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                _etat.catalogue.isEmpty
                                    ? 'La liste de pièces est vide pour le '
                                          'moment.'
                                    : 'Aucune pièce ne correspond à votre '
                                          'recherche.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(16),
                            itemCount: _filtrees.length,
                            itemBuilder: (context, i) =>
                                _cartePiece(_filtrees[i]),
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: AppButton(
                      label: 'Proposer une pièce absente de la liste',
                      icon: Icons.add_circle_outline,
                      onPressed: _proposerPiece,
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _cartePiece(PieceReferentiel piece) {
    final qNeuf = _etat.quantite(piece.code, 'neuf');
    final qOccasion = _etat.quantite(piece.code, 'occasion');
    final presente = qNeuf > 0 || qOccasion > 0;

    return SoftCard(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    piece.libelle,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    piece.libelleFamille,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _compteur(piece.code, 'neuf', 'Neuf', qNeuf)),
                const SizedBox(width: 12),
                Expanded(
                  child: _compteur(
                    piece.code,
                    'occasion',
                    'Occasion',
                    qOccasion,
                  ),
                ),
              ],
            ),
            if (presente) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Retirer de l\'étagère'),
                  onPressed: _busy
                      ? null
                      : () => _retirerDual(piece.code, qNeuf, qOccasion),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Retire les lignes mises à zéro (neuf et/ou occasion).
  Future<void> _retirerDual(String pieceCode, int qNeuf, int qOccasion) async {
    if (qNeuf > 0 || qOccasion > 0) {
      _msg('Mettez d\'abord la quantité à 0 pour retirer cette pièce.');
      return;
    }
    if (qNeuf == 0) await _retirer(pieceCode, 'neuf');
    if (qOccasion == 0 && mounted) await _retirer(pieceCode, 'occasion');
  }

  /// Compteur distinct « Neuf » / « Occasion » : −, quantité, +, saisie.
  Widget _compteur(String pieceCode, String etat, String label, int quantite) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove_circle_outline),
                tooltip: 'Retirer une unité ($label)',
                onPressed: _busy || quantite <= 0
                    ? null
                    : () => _definirParCode(pieceCode, etat, quantite - 1),
              ),
              InkWell(
                onTap: _busy
                    ? null
                    : () => _saisirQuantite(pieceCode, etat, quantite),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    '$quantite',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: quantite > 0 ? scheme.primary : scheme.outline,
                    ),
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add_circle_outline),
                tooltip: 'Ajouter une unité ($label)',
                onPressed: _busy
                    ? null
                    : () => _definirParCode(pieceCode, etat, quantite + 1),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Pont minimal vers ProDocumentsService : le formulaire R3
/// (montrerFormulaireProposition) attend ce type — on le réutilise tel quel
/// pour proposer une PIÈCE absente de la liste (type 'piece' ajouté R6).
typedef ProDocumentsServiceBridge = ProDocumentsService;
