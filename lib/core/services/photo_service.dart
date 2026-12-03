import 'dart:async';
import 'dart:io' show File;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:montotem/core/utils/app_logger.dart';

/// Source d'acquisition d'une photo.
enum SourcePhoto { appareil, galerie }

/// Permission liée à l'acquisition d'une photo.
enum PermissionPhoto { appareil, galerie }

/// État de la permission vu par le système.
enum EtatPermissionPhoto {
  accordee,
  refusee,
  refusDefinitif,
  restreinte,
  indisponible,
}

/// Photo prête à l'emploi : JPEG recompressé, orienté correctement, sans
/// métadonnées EXIF/GPS (la vie privée ne part pas avec le fichier).
class PhotoPreparee {
  const PhotoPreparee({
    required this.octets,
    required this.largeur,
    required this.hauteur,
  });

  final Uint8List octets;
  final int largeur;
  final int hauteur;

  String get mime => 'image/jpeg';
  String get extension => 'jpg';
}

/// Échec d'acquisition ou de préparation, avec code stable et message
/// directement affichable à l'utilisateur. Jamais un crash : toute erreur
/// plugin/donnée est convertie en [PhotoException] ou [PhotoPermissionException].
class PhotoException implements Exception {
  const PhotoException(this.code, this.message);

  /// Codes : CAMERA_INDISPONIBLE, CAPTURE_INTERROMPUE, PICKER_INDISPONIBLE,
  /// LECTURE_IMPOSSIBLE, TRAITEMENT_IMPOSSIBLE, FORMAT_INVALIDE,
  /// FICHIER_TROP_LOURD.
  final String code;
  final String message;

  @override
  String toString() => message;
}

/// Permission refusée par l'utilisateur ou le système. L'écran affiche
/// l'explication et, pour [EtatPermissionPhoto.refusDefinitif], un bouton
/// vers les réglages ([PhotoService.ouvrirReglages]).
class PhotoPermissionException implements Exception {
  const PhotoPermissionException(this.etat);

  final EtatPermissionPhoto etat;
}

/// Passerelle de permissions : isolée derrière une interface pour rester
/// testable sans plugin (les tests injectent leurs propres états).
abstract interface class PasserellePermissions {
  Future<EtatPermissionPhoto> verifier(PermissionPhoto permission);

  Future<EtatPermissionPhoto> demander(PermissionPhoto permission);

  Future<void> ouvrirReglages();
}

/// Implémentation réelle (permission_handler).
///
/// Galerie sur Android : le sélecteur système (Photo Picker) ne demande
/// aucune permission — accordée sans appel système. Galerie sur iOS :
/// image_picker passe par PHPicker, sans permission sur iOS 14+.
class PasserellePermissionsReelle implements PasserellePermissions {
  const PasserellePermissionsReelle();

  Permission _permission(PermissionPhoto permission) =>
      permission == PermissionPhoto.appareil
      ? Permission.camera
      : Permission.photos;

  EtatPermissionPhoto _etat(PermissionStatus statut) => switch (statut) {
    PermissionStatus.granted => EtatPermissionPhoto.accordee,
    PermissionStatus.permanentlyDenied => EtatPermissionPhoto.refusDefinitif,
    PermissionStatus.restricted ||
    PermissionStatus.limited => EtatPermissionPhoto.restreinte,
    _ => EtatPermissionPhoto.refusee,
  };

  @override
  Future<EtatPermissionPhoto> verifier(PermissionPhoto permission) async {
    if (permission == PermissionPhoto.galerie &&
        defaultTargetPlatform == TargetPlatform.android) {
      return EtatPermissionPhoto.accordee;
    }
    try {
      return _etat(await _permission(permission).status);
    } on MissingPluginException {
      return EtatPermissionPhoto.indisponible;
    }
  }

  @override
  Future<EtatPermissionPhoto> demander(PermissionPhoto permission) async {
    try {
      return _etat(await _permission(permission).request());
    } on MissingPluginException {
      return EtatPermissionPhoto.indisponible;
    }
  }

  @override
  Future<void> ouvrirReglages() async {
    try {
      await openAppSettings();
    } catch (e) {
      AppLog.erreur('PhotoService', 'Ouverture des réglages impossible', e);
    }
  }
}

/// Résultat interne du traitement d'image (isolate).
class _PhotoTraitee {
  const _PhotoTraitee({
    required this.octets,
    required this.largeur,
    required this.hauteur,
  });

  final Uint8List octets;
  final int largeur;
  final int hauteur;
}

/// Service unique d'acquisition photo pour toute l'application : KYC
/// (selfie, pièces d'identité), justificatifs, pièces d'atelier, profil.
///
/// Garanties :
/// - permission demandée au moment de l'usage, après une explication
///   affichée par l'écran ([capturer.confirmerDemande]) ; refus simple,
///   refus définitif (bouton réglages) et restreint gérés sans crash ;
/// - caméra absente : [PhotoException] explicite, la galerie reste utilisable
///   (uses-feature android:required="false") ;
/// - application tuée par l'OS pendant une capture Android : la photo est
///   récupérée via `retrieveLostData` ;
/// - compression côté client (largeur max [largeurMaxPx], JPEG qualité
///   [qualiteJpeg]), contrôle de taille [tailleMaxOctets] ;
/// - métadonnées EXIF/GPS supprimées (décodage + réencodage complet) ;
/// - fichier temporaire du sélecteur supprimé après lecture.
class PhotoService {
  PhotoService({
    ImagePicker? selectionneur,
    PasserellePermissions? permissions,
    int? tailleMax,
  }) : _selectionneur = selectionneur ?? ImagePicker(),
       _permissions = permissions ?? const PasserellePermissionsReelle(),
       _tailleMax = tailleMax ?? tailleMaxOctets;

  static final PhotoService instance = PhotoService();

  /// Largeur maximale à l'envoi (compromis lisibilité / données mobiles 3G).
  static const int largeurMaxPx = 1600;

  /// Qualité JPEG à l'envoi.
  static const int qualiteJpeg = 80;

  /// Taille maximale acceptée par les buckets d'upload de l'application
  /// (aligné sur la limite avatars de AuthService : 5 Mo).
  static const int tailleMaxOctets = 5 * 1024 * 1024;

  final ImagePicker _selectionneur;
  final PasserellePermissions _permissions;
  final int _tailleMax;

  /// Acquiert une photo. Retourne null si l'utilisateur annule (ou refuse
  /// l'explication précédant la demande de permission).
  ///
  /// [confirmerDemande] est appelé par le service AVANT la demande système
  /// quand la permission est simplement refusée : l'écran y affiche son
  /// explication ; retourner false annule la capture.
  Future<PhotoPreparee?> capturer({
    required SourcePhoto source,
    CameraDevice appareil = CameraDevice.rear,
    Future<bool> Function()? confirmerDemande,
  }) async {
    if (!kIsWeb && source == SourcePhoto.appareil) {
      if (!_selectionneur.supportsImageSource(ImageSource.camera)) {
        throw const PhotoException(
          'CAMERA_INDISPONIBLE',
          "Cet appareil n'a pas d'appareil photo utilisable. "
              'Choisissez une photo dans la galerie.',
        );
      }
      try {
        await _assurerPermissionAppareil(confirmerDemande);
      } on _PhotoAnnulee {
        return null;
      }
    }
    return _acquerir(source, appareil: appareil);
  }

  /// Ouvre les réglages système (refus définitif de permission).
  Future<void> ouvrirReglages() => _permissions.ouvrirReglages();

  Future<void> _assurerPermissionAppareil(
    Future<bool> Function()? confirmerDemande,
  ) async {
    var etat = await _permissions.verifier(PermissionPhoto.appareil);
    if (etat == EtatPermissionPhoto.accordee) return;
    if (etat == EtatPermissionPhoto.indisponible) return;
    if (etat == EtatPermissionPhoto.refusee) {
      if (confirmerDemande != null && !await confirmerDemande()) {
        throw const _PhotoAnnulee();
      }
      etat = await _permissions.demander(PermissionPhoto.appareil);
      if (etat == EtatPermissionPhoto.accordee) return;
      if (etat == EtatPermissionPhoto.indisponible) return;
    }
    throw PhotoPermissionException(etat);
  }

  Future<PhotoPreparee?> _acquerir(
    SourcePhoto source, {
    required CameraDevice appareil,
  }) async {
    XFile? fichier;
    try {
      fichier = await _selectionneur.pickImage(
        source: source == SourcePhoto.appareil
            ? ImageSource.camera
            : ImageSource.gallery,
        preferredCameraDevice: appareil,
        maxWidth: largeurMaxPx.toDouble(),
        imageQuality: qualiteJpeg,
      );
    } on PlatformException catch (e) {
      if (e.code == 'activity_destroyed') {
        // L'OS a tué l'activité pendant la capture (mémoire faible) : la
        // photo prise juste avant est récupérable.
        final recuperee = await _recupererPhotoPerdue();
        if (recuperee == null) {
          throw const PhotoException(
            'CAPTURE_INTERROMPUE',
            "L'application a été interrompue pendant la capture. "
                'Reprenez la photo.',
          );
        }
        fichier = recuperee;
      } else if (e.code == 'camera_access_denied' ||
          e.code == 'photo_access_denied') {
        throw const PhotoPermissionException(EtatPermissionPhoto.refusee);
      } else {
        AppLog.erreur('PhotoService', 'Ouverture du sélecteur impossible', e);
        throw const PhotoException(
          'PICKER_INDISPONIBLE',
          "Impossible d'ouvrir l'appareil photo ou la galerie. Réessayez.",
        );
      }
    } catch (e) {
      AppLog.erreur('PhotoService', 'Ouverture du sélecteur impossible', e);
      throw const PhotoException(
        'PICKER_INDISPONIBLE',
        "Impossible d'ouvrir l'appareil photo ou la galerie. Réessayez.",
      );
    }
    if (fichier == null) return null;

    final Uint8List bruts;
    try {
      bruts = await fichier.readAsBytes();
    } catch (e) {
      AppLog.erreur('PhotoService', 'Lecture de la photo impossible', e);
      throw const PhotoException(
        'LECTURE_IMPOSSIBLE',
        'Impossible de lire la photo. Reprenez-la ou choisissez-en une autre.',
      );
    } finally {
      await _supprimerFichierTemporaire(fichier);
    }

    final traitee = await _traiterEnArrierePlan(bruts);
    return PhotoPreparee(
      octets: traitee.octets,
      largeur: traitee.largeur,
      hauteur: traitee.hauteur,
    );
  }

  Future<XFile?> _recupererPhotoPerdue() async {
    try {
      final reponse = await _selectionneur.retrieveLostData();
      if (reponse.exception != null) {
        AppLog.erreur(
          'PhotoService',
          'Capture interrompue (activité tuée)',
          reponse.exception,
        );
        return null;
      }
      return reponse.file;
    } catch (e) {
      AppLog.erreur('PhotoService', 'Récupération photo impossible', e);
      return null;
    }
  }

  Future<void> _supprimerFichierTemporaire(XFile fichier) async {
    if (kIsWeb || fichier.path.isEmpty) return;
    try {
      await File(fichier.path).delete();
    } catch (_) {
      // Meilleur effort : le cache système purgera le reste.
    }
  }

  Future<_PhotoTraitee> _traiterEnArrierePlan(Uint8List bruts) async {
    try {
      return await compute(_traiterOctets, (bruts, _tailleMax));
    } on PhotoException {
      rethrow;
    } catch (e) {
      AppLog.erreur('PhotoService', 'Préparation de la photo impossible', e);
      throw const PhotoException(
        'TRAITEMENT_IMPOSSIBLE',
        'Impossible de préparer cette photo. Reprenez-la ou choisissez-en '
            'une autre.',
      );
    }
  }
}

/// Traitement lourd exécuté hors du thread d'interface (via `compute`) :
/// décodage, orientation EXIF « cuite » dans les pixels, redimensionnement
/// puis réencodage JPEG — le fichier obtenu ne contient plus aucune
/// métadonnée (position, appareil, date de prise de vue).
_PhotoTraitee _traiterOctets((Uint8List, int) entree) {
  final (bruts, tailleMax) = entree;
  final decode = img.decodeImage(bruts);
  if (decode == null) {
    throw const PhotoException(
      'FORMAT_INVALIDE',
      'Format de fichier non reconnu : choisissez une photo '
          '(JPEG, PNG ou WebP).',
    );
  }
  final orientee = img.bakeOrientation(decode);
  final finale = orientee.width > PhotoService.largeurMaxPx
      ? img.copyResize(orientee, width: PhotoService.largeurMaxPx)
      : orientee;
  final octets = Uint8List.fromList(
    img.encodeJpg(finale, quality: PhotoService.qualiteJpeg),
  );
  if (octets.length > tailleMax) {
    throw const PhotoException(
      'FICHIER_TROP_LOURD',
      'Photo trop volumineuse même après compression. Reprenez-la ou '
          'choisissez-en une plus petite.',
    );
  }
  return _PhotoTraitee(
    octets: octets,
    largeur: finale.width,
    hauteur: finale.height,
  );
}

/// Annulation interne : l'utilisateur a refusé l'explication précédant la
/// demande de permission — [PhotoService.capturer] la convertit en null.
class _PhotoAnnulee implements Exception {
  const _PhotoAnnulee();
}
