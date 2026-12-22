import 'dart:async';

import 'package:flutter/foundation.dart' show Uint8List, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/services/photo_service.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/utils/app_logger.dart';
import 'package:montotem/core/widgets/explication_permission.dart';

/// Sélecteur de photo — le parent est la source de vérité via [bytes].
/// Le widget ne conserve en interne que l'état "en cours de sélection".
///
/// Toute la mécanique (permission au moment de l'usage, caméra absente,
/// compression, suppression des métadonnées) est déléguée à [PhotoService].
class PhotoPickerField extends StatefulWidget {
  const PhotoPickerField({
    super.key,
    required this.label,
    required this.icon,
    required this.onChanged,
    this.bytes,
  });

  final String label;
  final IconData icon;
  final ValueChanged<Uint8List?> onChanged;
  final Uint8List? bytes;

  @override
  State<PhotoPickerField> createState() => _PhotoPickerFieldState();
}

class _PhotoPickerFieldState extends State<PhotoPickerField> {
  bool _isPicking = false;

  Future<void> _choisir() async {
    final source = await _afficherMenuSource();
    if (source == null || !mounted) return;
    await _pick(source);
  }

  Future<SourcePhoto?> _afficherMenuSource() {
    final colorScheme = Theme.of(context).colorScheme;

    return showModalBottomSheet<SourcePhoto>(
      context: context,
      builder: (context) => SafeArea(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Choisir la source',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 8),
              _optionTile(
                icon: Icons.photo_camera_outlined,
                iconColor: colorScheme.primary,
                title: 'Prendre une photo',
                subtitle: kIsWeb
                    ? 'Utiliser la caméra du navigateur'
                    : 'Prendre une nouvelle photo',
                onTap: () => Navigator.pop(context, SourcePhoto.appareil),
              ),
              const SizedBox(height: 8),
              _optionTile(
                icon: Icons.photo_library_outlined,
                iconColor: colorScheme.secondary,
                title: 'Choisir dans la galerie',
                subtitle: kIsWeb
                    ? 'Sélectionner un fichier'
                    : 'Choisir une photo existante',
                onTap: () => Navigator.pop(context, SourcePhoto.galerie),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _optionTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(icon, color: iconColor, size: 24),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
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

  Future<bool> _expliquerPermission() => afficherExplicationPermission(
    context,
    "Votre photo (profil, pièces d'identité) est prise ou choisie avec "
    "l'appareil. MonTotem a besoin de votre autorisation pour y accéder. "
    "Elle n'est utilisée que pour votre compte.",
  );

  Future<void> _pick(SourcePhoto source) async {
    setState(() => _isPicking = true);
    PhotoPreparee? photo;
    var message = '';
    var reglages = false;
    try {
      photo = await PhotoService.instance.capturer(
        source: source,
        confirmerDemande: _expliquerPermission,
      );
    } on PhotoPermissionException catch (e) {
      message = e.etat == EtatPermissionPhoto.refusDefinitif
          ? "L'accès est refusé définitivement. Autorisez-le dans les "
                'réglages du téléphone pour continuer.'
          : "L'accès est nécessaire pour choisir une photo. Réessayez.";
      reglages = e.etat == EtatPermissionPhoto.refusDefinitif;
    } on PhotoException catch (e) {
      message = e.message;
    } catch (e) {
      AppLog.erreur('PhotoPickerField', 'Sélection photo impossible', e);
      message = 'Impossible de charger la photo. Veuillez réessayer.';
    }
    if (!mounted) return;
    setState(() => _isPicking = false);
    if (photo != null) {
      widget.onChanged(photo.octets);
      return;
    }
    if (message.isEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 4),
        action: reglages
            ? SnackBarAction(
                label: 'Ouvrir les réglages',
                onPressed: () =>
                    unawaited(PhotoService.instance.ouvrirReglages()),
              )
            : null,
      ),
    );
  }

  void _supprimerPhoto() {
    widget.onChanged(null);
  }

  @override
  Widget build(BuildContext context) {
    final bytes = widget.bytes;
    final theme = Theme.of(context);

    return Semantics(
      container: true,
      explicitChildNodes: true,
      button: true,
      label: bytes == null
          ? context.tr('addPhotoSemantics').replaceAll('{label}', widget.label)
          : context.tr('editPhotoSemantics').replaceAll(
              '{label}',
              widget.label,
            ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _isPicking ? null : _choisir,
        child: Container(
          constraints: const BoxConstraints(minHeight: 140),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: bytes == null
                  ? theme.dividerColor
                  : theme.colorScheme.primary,
              width: 2,
            ),
            color: bytes == null
                ? theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.3,
                  )
                : null,
          ),
          clipBehavior: Clip.antiAlias,
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: _isPicking
                ? const Center(child: CircularProgressIndicator())
                : bytes != null
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.memory(
                        bytes,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => const Center(
                          child: Icon(Icons.broken_image, size: 36),
                        ),
                      ),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: CircleAvatar(
                          radius: 14,
                          backgroundColor: theme.colorScheme.primary,
                          child: const Icon(
                            Icons.check,
                            size: 16,
                            color: AppColors.surfaceLight,
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 0,
                        right: 0,
                        child: Semantics(
                          container: true,
                          button: true,
                          label: context.tr('removePhoto'),
                          onTap: _supprimerPhoto,
                          excludeSemantics: true,
                          child: IconButton(
                            key: const Key('photo_remove_button'),
                            tooltip: context.tr('removePhoto'),
                            onPressed: _supprimerPhoto,
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            padding: EdgeInsets.zero,
                            icon: CircleAvatar(
                              radius: 14,
                              backgroundColor: theme.colorScheme.error
                                  .withValues(alpha: 0.9),
                              child: const Icon(
                                Icons.close,
                                size: 16,
                                color: AppColors.surfaceLight,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        widget.icon,
                        size: 36,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        widget.label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: theme.colorScheme.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Appuyez pour ajouter',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
