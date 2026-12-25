import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/totem_assets.dart';
import '../../../core/widgets/transport_asset_image.dart';
import '../../requests/data/mission_service.dart';
import '../../requests/domain/mission_model.dart';
import '../../rides/data/ride_service.dart';
import '../data/fun_service.dart';
import '../domain/rire_data.dart';

Widget _iconeCoffre(CoffreRire coffre, {required double size}) {
  final code = coffre.transportCode;
  if (code != null && TotemAssets.transportAssetForCode(code) != null) {
    return TransportAssetImage(
      code: code,
      semanticLabel: coffre.titre,
      size: size,
      color: coffre.couleur,
    );
  }
  return Icon(coffre.icone, color: coffre.couleur, size: size);
}

/// Écran « Coffres d'étoiles » : une bibliothèque de 6 coffres, un par
/// catégorie (Enfants, École, Zémidjan, Animaux, Loufoque, Futé).
///
/// • Chaque coffre a sa propre apparence (icône, couleur, arrondi) et son
///   propre coût de révélation en points d'étoiles (2 à 6 étoiles).
/// • Les points d'étoiles se gagnent en laissant un avis/note au
///   prestataire ou conducteur après le service (+10, +5 si le commentaire
///   fait 20 caractères ou plus).
/// • La question de la blague/devinette est visible ; la réponse (chute)
///   se déverrouille avec les points. Deviner correctement une devinette
///   reste gratuit.
/// • Une sonde vérifie toutes les 8 secondes l'état du service : dès qu'il
///   est terminé, le jeu s'arrête automatiquement.
class CoffresScreen extends StatefulWidget {
  const CoffresScreen({super.key});

  @override
  State<CoffresScreen> createState() => _CoffresScreenState();
}

class _CoffresScreenState extends State<CoffresScreen> {
  /// Réponses déjà déverrouillées (mémorisées localement : on ne paye
  /// jamais deux fois la même).
  static const String _cleReveles = 'fun_reveles';

  final FunService _fun = FunService();
  final RideService _rides = RideService();
  final MissionService _missions = MissionService();

  int _solde = 0;
  bool _chargement = true;
  bool _payementEnCours = false;
  String? _erreur;

  /// Coffre actuellement ouvert (null = grille de tous les coffres).
  CoffreRire? _coffreOuvert;

  final Set<String> _reveles = <String>{};

  /// Suivi de l'attente : null (inconnu), true (en attente), false (libre).
  bool? _serviceActif;

  /// Le service surveillé vient de se terminer : le jeu s'arrête.
  bool _serviceTermine = false;
  Timer? _sonde;

  @override
  void initState() {
    super.initState();
    _chargerTout();
  }

  @override
  void dispose() {
    _sonde?.cancel();
    super.dispose();
  }

  Future<void> _chargerTout() async {
    setState(() => _chargement = true);
    String? erreur;
    try {
      final solde = await _fun.soldeEtoiles();
      if (!mounted) return;
      setState(() => _solde = solde);
    } on FunException catch (e) {
      erreur = e.message;
    } catch (_) {
      erreur = 'Connexion impossible. Réessayez.';
    }
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _chargement = false;
      _erreur = erreur;
      _reveles
        ..clear()
        ..addAll(prefs.getStringList(_cleReveles) ?? <String>[]);
    });
    _serviceActif = await _serviceActifMaintenant();
    if (!mounted) return;
    setState(() {});
    _demarrerSonde();
  }

  Future<void> _memoriserReveles() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_cleReveles, _reveles.toList());
  }

  /// true si une course ou un dépannage du client est en cours (attente).
  Future<bool> _serviceActifMaintenant() async {
    try {
      final ride = await _rides.courseActiveClient();
      if (ride != null) return true;
      final missions = await _missions.mesMissions();
      for (final m in missions) {
        if (m.status.actif || m.status == MissionStatus.pending) return true;
      }
    } catch (_) {
      // Réseau absent : on garde l'état courant, sans stopper le jeu.
      return _serviceActif ?? false;
    }
    return false;
  }

  /// Sonde d'attente : toutes les 8 secondes, on vérifie l'état du service.
  /// Passage d'actif à non-actif = fin du travail : le jeu s'arrête.
  void _demarrerSonde() {
    _sonde?.cancel();
    _sonde = Timer.periodic(const Duration(seconds: 8), (_) async {
      final actif = await _serviceActifMaintenant();
      if (!mounted || _serviceTermine) return;
      if (!actif && _serviceActif == true) {
        _sonde?.cancel();
        setState(() {
          _serviceActif = false;
          _serviceTermine = true;
        });
        return;
      }
      setState(() => _serviceActif = actif);
    });
  }

  /// Déverrouille la réponse d'un élément : dépense le coût du coffre côté
  /// serveur (depenser_etoiles), mémorise l'élément comme révélé.
  Future<void> _reveler(ItemRire item) async {
    final coffre = _coffreOuvert;
    if (coffre == null || _payementEnCours || _reveles.contains(item.id)) {
      return;
    }
    if (_solde < coffre.coutRevelation) {
      setState(() {
        _erreur =
            'Il vous manque ${coffre.coutRevelation - _solde} étoile(s). '
            'Gagnez-en en laissant un avis après vos courses !';
      });
      return;
    }
    setState(() {
      _payementEnCours = true;
      _erreur = null;
    });
    try {
      final solde = await _fun.ouvrirCoffre(cout: coffre.coutRevelation);
      if (!mounted) return;
      setState(() {
        _solde = solde;
        _reveles.add(item.id);
      });
      await _memoriserReveles();
    } on FunException catch (e) {
      if (!mounted) return;
      setState(() => _erreur = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _erreur = 'Connexion impossible. Vérifiez votre réseau et réessayez.';
      });
    }
    if (mounted) setState(() => _payementEnCours = false);
  }

  /// Révélation gratuite : la devinette a été devinée correctement.
  Future<void> _revelerGratuitement(ItemRire item) async {
    if (_reveles.contains(item.id)) return;
    setState(() => _reveles.add(item.id));
    await _memoriserReveles();
  }

  void _ouvrirCoffre(CoffreRire coffre) {
    setState(() {
      _coffreOuvert = coffre;
      _erreur = null;
    });
  }

  void _fermerCoffre() {
    setState(() {
      _coffreOuvert = null;
      _erreur = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: _coffreOuvert == null,
      onPopInvokedWithResult: (aSansPop, _) {
        if (!aSansPop && _coffreOuvert != null) _fermerCoffre();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_coffreOuvert?.titre ?? 'Coffres d’étoiles'),
          leading: IconButton(
            tooltip: 'Retour',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () {
              if (_coffreOuvert != null) {
                _fermerCoffre();
                return;
              }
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
          child: _chargement
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _carteSolde(scheme),
                      if (_serviceTermine) ...[
                        const SizedBox(height: 16),
                        _banniere(
                          scheme,
                          couleur: AppColors.success,
                          icone: Icons.celebration_rounded,
                          texte:
                              'Service terminé ! On arrête le jeu ici — '
                              'à bientôt pour une nouvelle attente. ',
                        ),
                      ] else if (_serviceActif == true) ...[
                        const SizedBox(height: 16),
                        _banniere(
                          scheme,
                          couleur: AppColors.amber,
                          icone: Icons.hourglass_top_rounded,
                          texte:
                              'Votre course ou dépannage est en cours : '
                              'installez-vous confortablement, les coffres '
                              'sont là pour vous faire patienter !',
                        ),
                      ],
                      const SizedBox(height: 16),
                      if (_erreur != null) ...[
                        Text(
                          _erreur!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: scheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 320),
                        switchInCurve: Curves.easeOutCubic,
                        child: _coffreOuvert == null
                            ? _grilleCoffres(
                                key: const ValueKey<String>('grille'),
                              )
                            : _contenuCoffre(
                                key: ValueKey<String>(
                                  'coffre-${_coffreOuvert!.categorie}',
                                ),
                                coffre: _coffreOuvert!,
                              ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _carteSolde(ColorScheme scheme) {
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(Icons.stars_rounded, size: 36, color: AppColors.gold),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$_solde points d\'étoiles',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'Gagnez des étoiles en laissant un avis (+10, +5 si le '
                    'commentaire fait 20 caractères ou plus).',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: context.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _banniere(
    ColorScheme scheme, {
    required Color couleur,
    required IconData icone,
    required String texte,
  }) {
    return Card(
      elevation: 0,
      color: couleur.withValues(alpha: 0.12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(icone, color: couleur),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                texte,
                style: const TextStyle(fontSize: 14.5, height: 1.35),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _grilleCoffres({Key? key}) {
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Choisissez votre coffre',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          'Chaque coffre cache ses blagues et devinettes : la réponse se '
          'déverrouille avec vos étoiles (2 à 6 selon le coffre).',
          style: TextStyle(fontSize: 13.5, color: context.textSecondary),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, contraintes) {
            final deuxColonnes = contraintes.maxWidth > 560;
            return GridView.count(
              crossAxisCount: deuxColonnes ? 2 : 1,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: deuxColonnes ? 1.45 : 2.6,
              children: [
                for (final coffre in kCoffresRire)
                  _CarteCoffre(
                    coffre: coffre,
                    onOuvrir: () => _ouvrirCoffre(coffre),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        Text(
          'Astuce : devinez la réponse d\'une devinette — c\'est gratuit quand '
          'vous trouvez tout seul !',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: context.textSecondary),
        ),
      ],
    );
  }

  Widget _contenuCoffre({Key? key, required CoffreRire coffre}) {
    final blagues = coffre.blagues;
    final devinettes = coffre.devinettes;
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _enteteCoffre(coffre),
        const SizedBox(height: 16),
        if (blagues.isNotEmpty) ...[
          _titreSection(
            Icons.emoji_emotions_rounded,
            'Blagues',
            blagues.length,
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < blagues.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _CarteItem(
                item: blagues[i],
                coffre: coffre,
                revelee: _reveles.contains(blagues[i].id),
                payementEnCours: _payementEnCours,
                solde: _solde,
                onReveler: () => _reveler(blagues[i]),
                onReussi: () => _revelerGratuitement(blagues[i]),
              ),
            ),
        ],
        if (devinettes.isNotEmpty) ...[
          _titreSection(Icons.quiz_rounded, 'Devinettes', devinettes.length),
          const SizedBox(height: 8),
          for (var i = 0; i < devinettes.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _CarteItem(
                item: devinettes[i],
                coffre: coffre,
                revelee: _reveles.contains(devinettes[i].id),
                payementEnCours: _payementEnCours,
                solde: _solde,
                onReveler: () => _reveler(devinettes[i]),
                onReussi: () => _revelerGratuitement(devinettes[i]),
              ),
            ),
        ],
      ],
    );
  }

  Widget _enteteCoffre(CoffreRire coffre) {
    return Card(
      elevation: 0,
      color: coffre.couleur.withValues(alpha: 0.10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(coffre.rayonBord),
        side: BorderSide(color: coffre.couleur.withValues(alpha: 0.55)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: coffre.couleur.withValues(alpha: 0.18),
                shape: BoxShape.circle,
              ),
              child: _iconeCoffre(coffre, size: 30),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    coffre.titre,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${coffre.blagues.length} blagues · '
                    '${coffre.devinettes.length} devinettes · '
                    'réponse à ${coffre.coutRevelation} ★',
                    style: TextStyle(
                      fontSize: 13,
                      color: context.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _titreSection(IconData icone, String titre, int nombre) {
    return Row(
      children: [
        Icon(icone, size: 18, color: AppColors.gold),
        const SizedBox(width: 6),
        Text(
          '$titre ($nombre)',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
      ],
    );
  }
}

/// Une carte de la grille : le coffre avec son apparence propre.
class _CarteCoffre extends StatelessWidget {
  const _CarteCoffre({required this.coffre, required this.onOuvrir});

  final CoffreRire coffre;
  final VoidCallback onOuvrir;

  @override
  Widget build(BuildContext context) {
    final nbBlagues = coffre.blagues.length;
    final nbDevinettes = coffre.devinettes.length;
    return Card(
      elevation: 0,
      color: coffre.couleur.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(coffre.rayonBord),
        side: BorderSide(color: coffre.couleur.withValues(alpha: 0.55)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(coffre.rayonBord),
        onTap: onOuvrir,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: coffre.couleur.withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                ),
                child: _iconeCoffre(coffre, size: 28),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      coffre.titre,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      coffre.sousTitre,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: context.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          Icons.lock_rounded,
                          size: 13,
                          color: coffre.couleur,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Réponse : ${coffre.coutRevelation} ★ '
                          '· $nbBlagues blagues · $nbDevinettes devinettes',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: coffre.couleur,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: coffre.couleur),
            ],
          ),
        ),
      ),
    );
  }
}

/// Une carte du coffre : blague à chute masquée ou devinette à deviner.
/// La réponse se déverrouille avec les étoiles du coffre — sauf si le
/// joueur trouve tout seul la devinette (gratuit).
class _CarteItem extends StatefulWidget {
  const _CarteItem({
    required this.item,
    required this.coffre,
    required this.revelee,
    required this.payementEnCours,
    required this.solde,
    required this.onReveler,
    required this.onReussi,
  });

  final ItemRire item;
  final CoffreRire coffre;
  final bool revelee;
  final bool payementEnCours;
  final int solde;
  final VoidCallback onReveler;
  final VoidCallback onReussi;

  @override
  State<_CarteItem> createState() => _CarteItemState();
}

class _CarteItemState extends State<_CarteItem> {
  final TextEditingController _reponse = TextEditingController();
  bool? _juste;

  @override
  void dispose() {
    _reponse.dispose();
    super.dispose();
  }

  /// Minuscules, sans accents et sans ponctuation, pour comparer calmement.
  String _normaliser(String s) {
    const avecAccents = 'àáâãäçèéêëìíîïñòóôõöùúûüýÿ';
    const sansAccents = 'aaaaaceeeeiiiinooooouuuuyy';
    final bas = s.toLowerCase();
    final buf = StringBuffer();
    for (final r in bas.runes) {
      final ch = String.fromCharCode(r);
      final i = avecAccents.indexOf(ch);
      buf.write(i >= 0 ? sansAccents[i] : ch);
    }
    return buf
        .toString()
        .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
        .replaceAll(RegExp(r' +'), ' ')
        .trim();
  }

  bool _bonneReponse() {
    final texte = _normaliser(_reponse.text);
    for (final mot in widget.item.motsAcceptes) {
      if (texte.contains(_normaliser(mot))) return true;
    }
    return false;
  }

  void _valider() {
    final juste = _bonneReponse();
    setState(() => _juste = juste);
    if (juste) widget.onReussi();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final item = widget.item;
    final coffre = widget.coffre;
    final estDevinette = item.type == RireType.devinette;
    final revelee = widget.revelee;
    final cout = coffre.coutRevelation;
    final paye = widget.payementEnCours;
    final soldeInsuffisant = widget.solde < cout;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  estDevinette
                      ? Icons.quiz_rounded
                      : Icons.emoji_emotions_rounded,
                  size: 22,
                  color: coffre.couleur,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${item.etiquette} · ${item.categorie}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (!revelee)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: coffre.couleur.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$cout ★',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: coffre.couleur,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(item.avant, style: const TextStyle(fontSize: 16, height: 1.4)),
            const SizedBox(height: 12),
            if (revelee) ...[
              if (estDevinette && _juste == true)
                const _EtoilesBravo(texte: 'Bravo ! Bonne réponse :'),
              if (estDevinette && _juste == false)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Presque ! La bonne réponse :',
                    style: TextStyle(
                      color: scheme.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              _blocReponse(
                estDevinette ? 'La réponse :' : 'La chute :',
                item.reponse,
              ),
            ] else ...[
              if (estDevinette) ..._formulaireReponse(),
              const SizedBox(height: 10),
              _zoneRevelation(scheme, cout, paye, soldeInsuffisant),
            ],
          ],
        ),
      ),
    );
  }

  /// Réponse verrouillée : les étoiles suffisent à l'ouvrir.
  Widget _zoneRevelation(
    ColorScheme scheme,
    int cout,
    bool paye,
    bool soldeInsuffisant,
  ) {
    final coffre = widget.coffre;
    final estDevinette = widget.item.type == RireType.devinette;
    final libelle = estDevinette
        ? 'Voir la réponse ($cout ★)'
        : 'Révéler la chute ($cout ★)';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: coffre.couleur.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(Icons.lock_rounded, size: 16, color: coffre.couleur),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  estDevinette
                      ? 'Réponse verrouillée — déverrouillez avec vos étoiles '
                            'ou trouvez la réponse !'
                      : 'Chute verrouillée — déverrouillez avec vos étoiles.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: context.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: paye ? null : (soldeInsuffisant ? null : widget.onReveler),
          icon: paye
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.key_rounded),
          label: Text(libelle),
        ),
      ],
    );
  }

  Widget _blocReponse(String titre, String texte) {
    final coffre = widget.coffre;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: coffre.couleur.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titre,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(texte, style: const TextStyle(fontSize: 15, height: 1.35)),
        ],
      ),
    );
  }

  List<Widget> _formulaireReponse() {
    return [
      TextField(
        controller: _reponse,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _valider(),
        decoration: const InputDecoration(
          hintText: 'Votre réponse ici…',
          isDense: true,
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: FilledButton.tonal(
              onPressed: widget.revelee ? null : _valider,
              child: const Text('Je devine'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 4),
    ];
  }
}

/// Célébration d'une bonne réponse : une rafale d'étoiles qui jaillissent
/// une à une (courbe élastique).
class _EtoilesBravo extends StatelessWidget {
  const _EtoilesBravo({required this.texte});

  final String texte;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          const Icon(Icons.emoji_events_rounded, color: AppColors.successText),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              texte,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                color: AppColors.successText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
