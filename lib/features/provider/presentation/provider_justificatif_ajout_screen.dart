import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';

import 'package:montotem/core/security/protection_ecran.dart';
import 'package:montotem/core/services/photo_service.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/core/widgets/explication_permission.dart';
import 'package:montotem/features/provider/data/pro_documents_service.dart';

/// Ã‰cran Â« Ajouter un justificatif Â» (phase R3, point 2).
///
/// - Choisir le type dans la liste officielle (`justificatif_type`) ;
/// - Prendre une photo (appareil photo) OU choisir dans la galerie â€” deux
///   actions distinctes â€” ou joindre un fichier (image, PDF, Word, texte) ;
/// - Progression pendant l'envoi ;
/// - Hors-ligne : passage par l'outbox idempotente (client_request_id).
///
/// Types interdits (SVG, HTML, exÃ©cutables...) refusÃ©s cÃ´tÃ© client AVANT
/// l'envoi ; le serveur revÃ©rifie tout.
class ProviderJustificatifAjoutScreen extends StatefulWidget {
  const ProviderJustificatifAjoutScreen({super.key, this.service});

  /// InjectÃ© pour les tests (dÃ©faut : le vrai service Supabase).
  final ProDocumentsService? service;

  @override
  State<ProviderJustificatifAjoutScreen> createState() =>
      _ProviderJustificatifAjoutScreenState();
}

class _ProviderJustificatifAjoutScreenState
    extends State<ProviderJustificatifAjoutScreen> {
  late final ProDocumentsService _service =
      widget.service ?? ProDocumentsService();

  List<TypeJustificatif> _types = [];
  String? _typeChoisi;
  Uint8List? _bytes;
  String? _nomFichier;
  bool _loading = true;
  bool _envoi = false;
  double _progression = 0;

  @override
  void initState() {
    super.initState();
    unawaited(ProtectionEcran.activer());
    _chargerTypes();
  }

  @override
  void dispose() {
    unawaited(ProtectionEcran.desactiver());
    super.dispose();
  }

  void _msg(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _chargerTypes() async {
    try {
      final etat = await _service.chargerEtat();
      if (!mounted) return;
      setState(() {
        _types = etat.typesJustificatifs;
        _typeChoisi ??= _types.firstOrNull?.code;
      });
    } on ProDocumentsException catch (e) {
      if (mounted) _msg(e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Prendre une photo avec l'appareil photo â€” compression et permissions
  /// dÃ©lÃ©guÃ©es Ã  [PhotoService].
  Future<void> _prendrePhoto() => _choisirPhoto(SourcePhoto.appareil);

  /// Choisir une image dans la galerie â€” choix distinct de l'appareil photo.
  Future<void> _choisirGalerie() => _choisirPhoto(SourcePhoto.galerie);

  Future<void> _choisirPhoto(SourcePhoto source) async {
    if (_envoi) return;
    PhotoPreparee? photo;
    var message = '';
    var reglages = false;
    try {
      photo = await PhotoService.instance.capturer(
        source: source,
        confirmerDemande: () => afficherExplicationPermission(
          context,
          'Votre justificatif est photographiÃ© avec la camÃ©ra ou choisi dans '
          'votre galerie. MonTotem a besoin de votre autorisation pour y '
          'accÃ©der ; le document n\'est visible que de vous et de notre '
          'Ã©quipe de vÃ©rification.',
        ),
      );
    } on PhotoPermissionException catch (e) {
      message = e.etat == EtatPermissionPhoto.refusDefinitif
          ? "L'accÃ¨s est refusÃ© dÃ©finitivement. Autorisez-le dans les "
                'rÃ©glages du tÃ©lÃ©phone pour continuer.'
          : "L'accÃ¨s est nÃ©cessaire pour choisir une photo. RÃ©essayez.";
      reglages = e.etat == EtatPermissionPhoto.refusDefinitif;
    } on PhotoException catch (e) {
      message = e.message;
    } catch (_) {
      message = 'Impossible de charger la photo. Veuillez rÃ©essayer.';
    }
    if (!mounted) return;
    if (reglages) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Autorisez la camÃ©ra dans les rÃ©glages du tÃ©lÃ©phone pour '
            'continuer.',
          ),
          action: SnackBarAction(
            label: 'Ouvrir les rÃ©glages',
            onPressed: () => unawaited(PhotoService.instance.ouvrirReglages()),
          ),
        ),
      );
      return;
    }
    if (photo == null) {
      if (message.isNotEmpty) _msg(message);
      return;
    }
    setState(() {
      _bytes = photo!.octets;
      _nomFichier = 'photo_justificatif.jpg';
      _progression = 0;
    });
  }

  /// Choisir un document (PDF, Word, texte ou image) dans le stockage du
  /// tÃ©lÃ©phone â€” pour les diplÃ´mes et attestations numÃ©riques.
  Future<void> _choisirDocument() async {
    if (_envoi) return;
    try {
      final f = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const [
          'pdf',
          'doc',
          'docx',
          'txt',
          'jpg',
          'jpeg',
          'png',
          'webp',
        ],
      );
      if (f == null) return; // sÃ©lection annulÃ©e
      final bytes = await f.readAsBytes();
      if (!mounted) return;
      // Refus immÃ©diat des types interdits (le serveur revÃ©rifie).
      if (TypeFichierPro.depuisNom(f.name) == null) {
        _msg(
          'Type de fichier non autorisÃ© : joignez une image (JPEG, PNG, '
          'WebP), un PDF, un document Word ou un fichier texte.',
        );
        return;
      }
      setState(() {
        _bytes = bytes;
        _nomFichier = f.name;
        _progression = 0;
      });
    } catch (_) {
      if (mounted) _msg('Impossible de lire le document choisi.');
    }
  }

  Future<void> _envoyer() async {
    final bytes = _bytes;
    final type = _typeChoisi;
    if (_envoi || bytes == null || type == null) {
      if (bytes == null) _msg('Choisissez d\'abord votre fichier.');
      if (type == null) _msg('Choisissez d\'abord le type de justificatif.');
      return;
    }
    setState(() => _envoi = true);
    // Progression indÃ©terminÃ©e rÃ©guliÃ¨re pendant l'envoi.
    const pas = Duration(milliseconds: 300);
    var tic = 0;
    Timer.periodic(pas, (t) {
      if (!_envoi || !mounted) {
        t.cancel();
        return;
      }
      tic++;
      setState(() => _progression = (tic * 0.1).clamp(0.0, 0.9));
    });
    try {
      final resultat = await _service.envoyerDocument(
        bytes: bytes,
        nomFichier: _nomFichier!,
        typeCode: type,
      );
      if (!mounted) return;
      _msg(resultat.message);
      if (resultat.envoye && mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) {
        setState(() {
          _envoi = false;
          _progression = 0;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.8);

    return Scaffold(
      appBar: AppBar(title: const Text('Ajouter un justificatif')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ContentWidth(
              maxWidth: 640,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  Text(
                    'Un diplÃ´me n\'est jamais obligatoire â€” mais il fait '
                    'reconnaÃ®tre votre savoir-faire plus vite par les clients.',
                    style: TextStyle(fontSize: 16, height: 1.5, color: muted),
                  ),
                  const SizedBox(height: 16),

                  // 1. Type de justificatif.
                  DropdownButtonFormField<String>(
                    initialValue: _typeChoisi,
                    decoration: const InputDecoration(
                      labelText: 'Type de justificatif',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.category_outlined),
                    ),
                    items: _types
                        .map(
                          (t) => DropdownMenuItem(
                            value: t.code,
                            child: Text(t.libelle),
                          ),
                        )
                        .toList(),
                    onChanged: _envoi
                        ? null
                        : (v) => setState(() => _typeChoisi = v),
                  ),
                  const SizedBox(height: 20),

                  // 2. Fichier : photo (camÃ©ra), galerie ou document â€” deux
                  //    actions distinctes pour la photo et la galerie.
                  Row(
                    children: [
                      Expanded(
                        child: AppButton(
                          label: 'Prendre une photo',
                          icon: Icons.photo_camera_outlined,
                          variant: AppButtonVariant.secondary,
                          onPressed: _envoi ? null : _prendrePhoto,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: AppButton(
                          label: 'Choisir dans la galerie',
                          icon: Icons.photo_library_outlined,
                          variant: AppButtonVariant.secondary,
                          onPressed: _envoi ? null : _choisirGalerie,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  AppButton(
                    label: 'Choisir un document (PDF, Word, texte)',
                    icon: Icons.insert_drive_file_outlined,
                    variant: AppButtonVariant.secondary,
                    onPressed: _envoi ? null : _choisirDocument,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Formats acceptÃ©s : images (JPEG, PNG, WebP), PDF, Word, '
                    'texte â€” 10 Mo maximum.',
                    style: TextStyle(fontSize: 14, height: 1.4, color: muted),
                  ),
                  const SizedBox(height: 16),

                  // AperÃ§u + progression.
                  if (_bytes != null) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.description_outlined),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _nomFichier ?? '',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Retirer le fichier',
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    color: AppColors.emergencyStrong,
                                  ),
                                  onPressed: _envoi
                                      ? null
                                      : () => setState(() {
                                          _bytes = null;
                                          _nomFichier = null;
                                        }),
                                ),
                              ],
                            ),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.memory(
                                _bytes!,
                                height: 160,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => const SizedBox(
                                  height: 60,
                                  child: Center(
                                    child: Text(
                                      'AperÃ§u indisponible (document)',
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (_envoi) ...[
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: _progression),
                    const SizedBox(height: 6),
                    Text(
                      'Envoi en coursâ€¦',
                      style: TextStyle(fontSize: 15, color: muted),
                    ),
                  ],
                  const SizedBox(height: 16),

                  AppButton(
                    label: 'Envoyer le justificatif',
                    icon: Icons.send_rounded,
                    loading: _envoi,
                    onPressed: _envoyer,
                  ),
                ],
              ),
            ),
    );
  }
}
