import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart' show Position;

import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/utils/app_logger.dart';
import 'package:montotem/core/utils/app_request_timeout.dart';
import 'package:montotem/core/utils/user_error_message.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/features/auth/data/location_service.dart';
import 'package:montotem/features/provider/data/pro_lieu_service.dart';

/// Écran « Mon lieu de travail » (phase Lieux & Outillage, point E).
///
/// Deux façons légitimes d'exercer son métier — au même titre l'une que
/// l'autre, les deux cumulables :
///  - « J'ai un atelier, un garage ou une boutique » (lieu FIXE : adresse ou
///    repère local + position GPS capturée) ;
///  - « Je me déplace chez le client » (lieu MOBILE : rayon de déplacement,
///    borné par le serveur).
/// Un pro sans local mais équipé doit se sentir reconnu au même titre qu'un
/// pro avec garage : AUCUNE mention ne suggère qu'un local serait obligatoire.
///
/// Toute écriture passe par les RPC sécurisées ; une modification ramène le
/// statut à « déclaré » (la vérification par le personnel doit être refaite).
class ProviderLieuScreen extends StatefulWidget {
  const ProviderLieuScreen({super.key, this.service});

  /// Injecté pour les tests (défaut : le vrai service Supabase).
  final ProLieuService? service;

  @override
  State<ProviderLieuScreen> createState() => _ProviderLieuScreenState();
}

class _ProviderLieuScreenState extends State<ProviderLieuScreen> {
  late final ProLieuService _service = widget.service ?? ProLieuService();
  final LocationService _location = LocationService();

  List<ProLieu> _lieux = [];
  int _rayonMax = 50;
  bool _loading = true;
  bool _busy = false;
  String? _erreur;

  ProLieu? get _fixe => _lieux.where((l) => l.estFixe).firstOrNull;
  ProLieu? get _mobile => _lieux.where((l) => !l.estFixe).firstOrNull;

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
      final lieux = await _service.chargerMesLieux().timeout(appRequestTimeout);
      final max = await _service.rayonMaximum().timeout(appRequestTimeout);
      if (!mounted) return;
      setState(() {
        _lieux = lieux;
        _rayonMax = max;
      });
    } on ProLieuException catch (e) {
      AppLog.erreur('ProviderLieu', 'Chargement des lieux impossible', e);
      if (mounted) setState(() => _erreur = e.message);
    } catch (error) {
      AppLog.erreur('ProviderLieu', 'Chargement des lieux impossible', error);
      if (mounted) setState(() => _erreur = context.tr('loadError'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Capture GPS (position réelle de l'atelier / du point de départ).
  Future<Position?> _capturerGps() async {
    try {
      return await _location.getCurrentLocation();
    } on LocationPermissionException {
      _msg('Autorisez la localisation pour signaler votre position.');
    } on LocationTimeoutException {
      _msg(
        'Position GPS trop lente : réessayez dehors ou près d\'une fenêtre.',
      );
    } catch (_) {
      _msg('Position GPS indisponible pour le moment.');
    }
    return null;
  }

  Future<void> _enregistrerFixe() async {
    final lieu = _fixe;
    final libelle = lieu?.libelle ?? 'Atelier, garage ou boutique';
    final adresseCtrl = TextEditingController(text: lieu?.adresseTexte ?? '');
    final repereCtrl = TextEditingController(text: lieu?.repereLocal ?? '');
    Position? gps;

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: SafeArea(
            child: ContentWidth(
              maxWidth: 560,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Votre atelier, garage ou boutique',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: adresseCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Adresse (facultative)',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.location_city_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: repereCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Repère local (ex. : face station Total, derrière le marché)',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.signpost_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.gps_fixed),
                      label: Text(
                        gps == null
                            ? 'Capturer ma position GPS'
                            : 'Position capturée '
                                  '(${gps!.latitude.toStringAsFixed(4)}, '
                                  '${gps!.longitude.toStringAsFixed(4)})',
                      ),
                      onPressed: () async {
                        final p = await _capturerGps();
                        if (p != null) setSheet(() => gps = p);
                      },
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Les clients verront seulement un repère et une position '
                      'approximative — jamais votre adresse exacte avant '
                      'qu\'une commande ne soit acceptée.',
                      style: TextStyle(fontSize: 13),
                    ),
                    const SizedBox(height: 16),
                    AppButton(
                      label: 'Enregistrer mon lieu',
                      icon: Icons.store_outlined,
                      onPressed: () => Navigator.of(context).pop(true),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;

    if ((adresseCtrl.text.trim().isEmpty && repereCtrl.text.trim().isEmpty) ||
        gps == null) {
      _msg('Un lieu fixe demande un repère ou une adresse, et une position.');
      return;
    }

    setState(() => _busy = true);
    try {
      if (lieu == null) {
        await _service
            .declarerLieu(
              type: 'fixe',
              libelle: libelle,
              adresseTexte: adresseCtrl.text.trim().isEmpty
                  ? null
                  : adresseCtrl.text.trim(),
              repereLocal: repereCtrl.text.trim().isEmpty
                  ? null
                  : repereCtrl.text.trim(),
              latitude: gps!.latitude,
              longitude: gps!.longitude,
            )
            .timeout(appRequestTimeout);
      } else {
        await _service
            .modifierLieu(
              lieuId: lieu.id,
              libelle: libelle,
              adresseTexte: adresseCtrl.text.trim().isEmpty
                  ? null
                  : adresseCtrl.text.trim(),
              repereLocal: repereCtrl.text.trim().isEmpty
                  ? null
                  : repereCtrl.text.trim(),
              latitude: gps!.latitude,
              longitude: gps!.longitude,
            )
            .timeout(appRequestTimeout);
      }
      await _charger();
      if (mounted) _msg('Lieu enregistré : il sera vérifié par notre équipe.');
    } on ProLieuException catch (e) {
      if (mounted) _msg(e.message);
    } catch (error) {
      if (mounted) {
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'ProviderLieuWrite',
            ecriture: true,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _enregistrerMobile() async {
    final lieu = _mobile;
    final rayonCtrl = TextEditingController(text: '${lieu?.rayonKm ?? 10}');

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SafeArea(
          child: ContentWidth(
            maxWidth: 560,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Vous vous déplacez chez le client',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Avec vos outils, vous intervenez là où le client a besoin '
                    'de vous. Indiquez jusqu\'où vous acceptez de vous '
                    'déplacer.',
                    style: TextStyle(fontSize: 14),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: rayonCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Rayon de déplacement (km, 1 à $_rayonMax)',
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.map_outlined),
                      suffixText: 'km',
                    ),
                  ),
                  const SizedBox(height: 16),
                  AppButton(
                    label: 'Enregistrer mon rayon',
                    icon: Icons.directions_outlined,
                    onPressed: () => Navigator.of(context).pop(true),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;

    final rayon = int.tryParse(rayonCtrl.text.trim());
    if (rayon == null || rayon < 1 || rayon > _rayonMax) {
      _msg('Rayon invalide : entrez une valeur de 1 à $_rayonMax km.');
      return;
    }

    setState(() => _busy = true);
    try {
      if (lieu == null) {
        await _service
            .declarerLieu(
              type: 'mobile',
              libelle: 'Déplacement à domicile',
              rayonKm: rayon,
            )
            .timeout(appRequestTimeout);
      } else {
        await _service
            .modifierLieu(
              lieuId: lieu.id,
              libelle: 'Déplacement à domicile',
              rayonKm: rayon,
            )
            .timeout(appRequestTimeout);
      }
      await _charger();
      if (mounted) {
        _msg(
          'Rayon enregistré : les clients sauront que vous '
          'vous déplacez chez eux.',
        );
      }
    } on ProLieuException catch (e) {
      if (mounted) _msg(e.message);
    } catch (error) {
      if (mounted) {
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'ProviderLieuWrite',
            ecriture: true,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _supprimer(ProLieu lieu) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          lieu.estFixe
              ? 'Retirer votre lieu fixe ?'
              : 'Retirer votre mode mobile ?',
        ),
        content: const Text(
          'Vous pourrez le recréer à tout moment. Les clients ne verront '
          'plus cette information.',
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
    setState(() => _busy = true);
    try {
      await _service.supprimerLieu(lieu.id).timeout(appRequestTimeout);
      await _charger();
      if (mounted) _msg('Retiré.');
    } on ProLieuException catch (e) {
      if (mounted) _msg(e.message);
    } catch (error) {
      if (mounted) {
        _msg(
          messageErreurUtilisateur(
            context,
            error,
            source: 'ProviderLieuDelete',
            ecriture: true,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _carteLieu(ProLieu lieu) {
    final scheme = Theme.of(context).colorScheme;
    return SoftCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  lieu.estFixe ? Icons.store_outlined : Icons.directions_walk,
                  color: scheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    lieu.estFixe
                        ? 'Atelier, garage ou boutique'
                        : 'Je me déplace chez le client',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              lieu.estFixe
                  ? [
                      if (lieu.repereLocal != null)
                        'Repère : ${lieu.repereLocal}',
                      if (lieu.adresseTexte != null)
                        'Adresse : ${lieu.adresseTexte} (jamais montrée avant '
                            'une commande acceptée)',
                      if (lieu.latitude != null)
                        'Position approximative enregistrée',
                    ].join('\n')
                  : 'Rayon de déplacement : ${lieu.rayonKm} km autour de vous. '
                        'Votre position exacte n\'est jamais montrée.',
              style: const TextStyle(fontSize: 14, height: 1.4),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  lieu.estRefuse
                      ? Icons.error_outline
                      : lieu.estVerifie
                      ? Icons.verified_outlined
                      : Icons.hourglass_top,
                  size: 18,
                  color: lieu.estRefuse ? scheme.error : scheme.secondary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    lieu.estRefuse && lieu.motifRefus != null
                        ? '${lieu.libelleStatut} — ${lieu.motifRefus}'
                        : lieu.libelleStatut,
                    style: TextStyle(fontSize: 13, color: scheme.onSurface),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Modifier'),
                    onPressed: _busy
                        ? null
                        : (lieu.estFixe
                              ? _enregistrerFixe
                              : _enregistrerMobile),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('Retirer'),
                    onPressed: _busy ? null : () => _supprimer(lieu),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Mon lieu de travail')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _erreur != null
          ? Center(
              child: SingleChildScrollView(
                child: ErrorState(message: _erreur!, onRetry: _charger),
              ),
            )
          : ContentWidth(
              maxWidth: 720,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    'Comment exercez-vous votre métier ?',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Chez MonTotem, les deux façons de travailler se valent : '
                    'avec un local, ou équipé et en déplacement chez le '
                    'client. Vous pouvez cumuler les deux.',
                    style: TextStyle(fontSize: 14, height: 1.4),
                  ),
                  const SizedBox(height: 16),
                  if (_fixe != null)
                    _carteLieu(_fixe!)
                  else
                    SoftCard(
                      child: ListTile(
                        leading: Icon(
                          Icons.store_outlined,
                          color: scheme.primary,
                        ),
                        title: const Text(
                          'J\'ai un atelier, un garage ou une boutique',
                        ),
                        subtitle: const Text(
                          'Déclarez votre lieu : les clients verront un '
                          'repère et une position approximative.',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _busy ? null : _enregistrerFixe,
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (_mobile != null)
                    _carteLieu(_mobile!)
                  else
                    SoftCard(
                      child: ListTile(
                        leading: Icon(
                          Icons.directions_walk,
                          color: scheme.primary,
                        ),
                        title: const Text('Je me déplace chez le client'),
                        subtitle: const Text(
                          'Avec vos outils, indiquez votre rayon de '
                          'déplacement — votre position exacte n\'est '
                          'jamais montrée.',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _busy ? null : _enregistrerMobile,
                      ),
                    ),
                  const SizedBox(height: 16),
                  const Text(
                    'Vos lieux sont vérifiés par notre équipe avant d\'être '
                    'marqués « vérifiés ». Un lieu « déclaré » n\'est jamais '
                    'présenté comme vérifié aux clients.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
    );
  }
}
