import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/admin/data/admin_partenaires_service.dart';

/// Poste Â« Responsable Partenaires Â» â€” file des LIEUX DE TRAVAIL Ã  vÃ©rifier
/// (phase R6, point G). MÃªmes filtres et mÃªme audit que la file des piÃ¨ces :
/// chaque ouverture de la file est auditÃ©e cÃ´tÃ© serveur
/// (admin_file_lieux, migration 20261108000017), chaque dÃ©cision passe par
/// admin_valider_lieu (auditÃ©e, seuls 'verifie' et 'refuse' â€” motif
/// obligatoire au refus).
///
/// Un lieu Â« vÃ©rifiÃ© Â» signifie visitÃ© ou confirmÃ© par le personnel ; sinon
/// il reste Â« dÃ©clarÃ© Â» et n'est JAMAIS prÃ©sentÃ© comme vÃ©rifiÃ© au client.
class AdminLieuxScreen extends StatefulWidget {
  const AdminLieuxScreen({super.key, this.service});

  /// Injection pour les tests â€” production : [AdminPartenairesService()].
  final AdminPartenairesService? service;

  @override
  State<AdminLieuxScreen> createState() => _AdminLieuxScreenState();
}

class _AdminLieuxScreenState extends State<AdminLieuxScreen> {
  late final AdminPartenairesService _service =
      widget.service ?? AdminPartenairesService();

  // Filtres (mÃªmes conventions que la file des piÃ¨ces).
  String _statut = 'a_verifier';
  String? _type;
  int? _ancienneteMinJours;

  List<LieuAVerifier> _lieux = const [];
  bool _chargement = true;
  bool _actionEnCours = false;
  String? _erreur;

  static const List<(String, String)> _statuts = [
    ('a_verifier', 'Ã€ vÃ©rifier'),
    ('declare', 'DÃ©clarÃ©s'),
    ('verifie', 'VÃ©rifiÃ©s'),
    ('refuse', 'RefusÃ©s'),
    ('tous', 'Tous'),
  ];
  static const List<(String?, String)> _types = [
    (null, 'Tous les types'),
    ('fixe', 'Lieux fixes'),
    ('mobile', 'Mobiles'),
  ];
  static const List<(int?, String)> _anciennetes = [
    (null, 'Toute anciennetÃ©'),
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
      final lieux = await _service.chargerLieux(
        statut: _statut,
        type: _type,
        ancienneteMinJours: _ancienneteMinJours,
      );
      if (!mounted) return;
      setState(() {
        _lieux = lieux;
        _chargement = false;
      });
    } on AdminPartenairesException catch (e) {
      if (!mounted) return;
      setState(() {
        _erreur = e.message;
        _chargement = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _erreur = 'Chargement impossible. VÃ©rifiez votre rÃ©seau.';
        _chargement = false;
      });
    }
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _valider(LieuAVerifier lieu) async {
    if (_actionEnCours) return;
    setState(() => _actionEnCours = true);
    try {
      await _service.validerLieu(lieu.providerId, lieu.id);
      _msg('Lieu vÃ©rifiÃ© : il est maintenant confirmÃ© par le personnel.');
      await _charger(silencieux: true);
    } on AdminPartenairesException catch (e) {
      _msg(e.message);
    } catch (_) {
      _msg('Action impossible pour le moment. RÃ©essayez.');
    }
    if (mounted) setState(() => _actionEnCours = false);
  }

  Future<void> _refuser(LieuAVerifier lieu) async {
    if (_actionEnCours) return;
    final motif = await _demanderMotif();
    if (motif == null || motif.trim().isEmpty) return;
    setState(() => _actionEnCours = true);
    try {
      await _service.refuserLieu(lieu.providerId, lieu.id, motif.trim());
      _msg('Lieu refusÃ© (motif enregistrÃ©).');
      await _charger(silencieux: true);
    } on AdminPartenairesException catch (e) {
      _msg(e.message);
    } catch (_) {
      _msg('Action impossible pour le moment. RÃ©essayez.');
    }
    if (mounted) setState(() => _actionEnCours = false);
  }

  Future<String?> _demanderMotif() {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Motif du refus (obligatoire)'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Expliquez pourquoi ce lieu ne peut pas Ãªtre confirmÃ©â€¦',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Refuser'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Lieux de travail Ã  vÃ©rifier')),
      body: Column(
        children: [
          // Filtres.
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (code, libelle) in _statuts)
                  ChoiceChip(
                    label: Text(libelle),
                    selected: _statut == code,
                    onSelected: (_) {
                      setState(() => _statut = code);
                      _charger();
                    },
                  ),
                for (final (code, libelle) in _types)
                  ChoiceChip(
                    label: Text(libelle),
                    selected: _type == code,
                    onSelected: (_) {
                      setState(() => _type = code);
                      _charger();
                    },
                  ),
                for (final (code, libelle) in _anciennetes)
                  ChoiceChip(
                    label: Text(libelle),
                    selected: _ancienneteMinJours == code,
                    onSelected: (_) {
                      setState(() => _ancienneteMinJours = code);
                      _charger();
                    },
                  ),
              ],
            ),
          ),
          Expanded(
            child: _chargement
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : _erreur != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _erreur!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: scheme.error),
                      ),
                    ),
                  )
                : _lieux.isEmpty
                ? const Center(child: Text('Aucun lieu dans cette file.'))
                : RefreshIndicator(
                    onRefresh: () => _charger(silencieux: true),
                    child: ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: _lieux.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, i) => _carteLieu(_lieux[i]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _carteLieu(LieuAVerifier lieu) {
    final scheme = Theme.of(context).colorScheme;
    return SoftCard(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  lieu.estMobile
                      ? Icons.directions_rounded
                      : Icons.storefront_rounded,
                  color: scheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    lieu.nom,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
                Chip(
                  label: Text(lieu.libelleStatut),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${lieu.libelleType} Â· ${lieu.libelle}'
              '${lieu.joursAttente != null ? ' Â· en attente depuis '
                        '${lieu.joursAttente} j' : ''}',
              style: TextStyle(fontSize: 13, color: scheme.onSurface),
            ),
            if (lieu.estMobile && lieu.rayonKm != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'Rayon de dÃ©placement : ${lieu.rayonKm} km',
                  style: TextStyle(fontSize: 12, color: scheme.onSurface),
                ),
              ),
            if (!lieu.estMobile) ...[
              if (lieu.repereLocal != null && lieu.repereLocal!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'RepÃ¨re : ${lieu.repereLocal}',
                    style: TextStyle(fontSize: 12, color: scheme.onSurface),
                  ),
                ),
              if (lieu.adresseTexte != null && lieu.adresseTexte!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'Adresse dÃ©clarÃ©e : ${lieu.adresseTexte}',
                    style: TextStyle(fontSize: 12, color: scheme.onSurface),
                  ),
                ),
            ],
            if (lieu.statut == 'declare') ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: 'VÃ©rifier',
                      icon: Icons.verified_rounded,
                      onPressed: _actionEnCours ? null : () => _valider(lieu),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AppButton(
                      label: 'Refuser',
                      icon: Icons.block_rounded,
                      variant: AppButtonVariant.secondary,
                      onPressed: _actionEnCours ? null : () => _refuser(lieu),
                    ),
                  ),
                ],
              ),
            ],
            if (lieu.statut == 'verifie' && lieu.verifieLe != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'VÃ©rifiÃ© le ${_date(lieu.verifieLe!)}',
                  style: TextStyle(fontSize: 12, color: scheme.outline),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year}';
}
