import 'dart:io' show Directory, File, Platform;

import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import 'package:montotem/core/services/photo_service.dart';

Uint8List _pngValide({int largeur = 8, int hauteur = 8}) => Uint8List.fromList(
  img.encodePng(img.Image(width: largeur, height: hauteur)),
);

/// Passerelle de permissions pilotée par les tests.
class _PasserelleFictive implements PasserellePermissions {
  _PasserelleFictive({
    this.statutInitial = EtatPermissionPhoto.refusee,
    this.statutApresDemande = EtatPermissionPhoto.accordee,
  });

  EtatPermissionPhoto statutInitial;
  EtatPermissionPhoto statutApresDemande;
  int verifications = 0;
  int demandes = 0;
  int ouverturesReglages = 0;

  @override
  Future<EtatPermissionPhoto> verifier(PermissionPhoto permission) async {
    verifications++;
    return statutInitial;
  }

  @override
  Future<EtatPermissionPhoto> demander(PermissionPhoto permission) async {
    demandes++;
    return statutApresDemande;
  }

  @override
  Future<void> ouvrirReglages() async {
    ouverturesReglages++;
  }
}

/// Sélecteur piloté par les tests (jamais d'appel au canal plateforme).
class _SelectionneurFictif extends ImagePicker {
  _SelectionneurFictif({
    this.fichier,
    this.perdue,
    this.erreur,
    this.cameraDisponible = true,
  });

  XFile? fichier;
  XFile? perdue;
  PlatformException? erreur;
  bool cameraDisponible;
  int recuperations = 0;

  @override
  bool supportsImageSource(ImageSource source) =>
      source == ImageSource.gallery || cameraDisponible;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    final e = erreur;
    if (e != null) throw e;
    return fichier;
  }

  @override
  Future<LostDataResponse> retrieveLostData() async {
    recuperations++;
    return LostDataResponse(file: perdue);
  }
}

PhotoService _service({
  required _SelectionneurFictif selectionneur,
  _PasserelleFictive? permissions,
  int? tailleMax,
}) => PhotoService(
  selectionneur: selectionneur,
  permissions: permissions ?? _PasserelleFictive(),
  tailleMax: tailleMax,
);

void main() {
  group('PhotoService — permissions', () {
    test('galerie : aucune permission demandée, capture directe', () async {
      final perms = _PasserelleFictive();
      final sel = _SelectionneurFictif(
        fichier: XFile.fromData(_pngValide(), name: 'photo.png'),
      );
      final photo = await _service(
        selectionneur: sel,
        permissions: perms,
      ).capturer(source: SourcePhoto.galerie);
      expect(photo, isNotNull);
      expect(perms.verifications, 0);
      expect(perms.demandes, 0);
    });

    test(
      'caméra accordée : aucune demande système, la photo est retournée',
      () async {
        final perms = _PasserelleFictive(
          statutInitial: EtatPermissionPhoto.accordee,
        );
        final sel = _SelectionneurFictif(
          fichier: XFile.fromData(_pngValide(), name: 'photo.png'),
        );
        final photo = await _service(
          selectionneur: sel,
          permissions: perms,
        ).capturer(source: SourcePhoto.appareil);
        expect(photo, isNotNull);
        expect(perms.verifications, 1);
        expect(perms.demandes, 0);
      },
    );

    test('caméra refusée puis accordée après explication et demande', () async {
      final perms = _PasserelleFictive(
        statutInitial: EtatPermissionPhoto.refusee,
        statutApresDemande: EtatPermissionPhoto.accordee,
      );
      final sel = _SelectionneurFictif(
        fichier: XFile.fromData(_pngValide(), name: 'photo.png'),
      );
      var explications = 0;
      final photo = await _service(selectionneur: sel, permissions: perms)
          .capturer(
            source: SourcePhoto.appareil,
            confirmerDemande: () async {
              explications++;
              return true;
            },
          );
      expect(photo, isNotNull);
      expect(explications, 1);
      expect(perms.demandes, 1);
    });

    test(
      'utilisateur refuse l\u2019explication : annulation, aucune demande',
      () async {
        final perms = _PasserelleFictive();
        final sel = _SelectionneurFictif(
          fichier: XFile.fromData(_pngValide(), name: 'photo.png'),
        );
        final photo = await _service(selectionneur: sel, permissions: perms)
            .capturer(
              source: SourcePhoto.appareil,
              confirmerDemande: () async => false,
            );
        expect(photo, isNull);
        expect(perms.demandes, 0);
        expect(sel.recuperations, 0);
      },
    );

    test('refus définitif : exception, aucune demande système', () async {
      final perms = _PasserelleFictive(
        statutInitial: EtatPermissionPhoto.refusDefinitif,
      );
      final sel = _SelectionneurFictif(
        fichier: XFile.fromData(_pngValide(), name: 'photo.png'),
      );
      await expectLater(
        _service(
          selectionneur: sel,
          permissions: perms,
        ).capturer(source: SourcePhoto.appareil),
        throwsA(
          isA<PhotoPermissionException>().having(
            (e) => e.etat,
            'etat',
            EtatPermissionPhoto.refusDefinitif,
          ),
        ),
      );
      expect(perms.demandes, 0);
    });

    test('permission restreinte : exception sans crash', () async {
      final perms = _PasserelleFictive(
        statutInitial: EtatPermissionPhoto.restreinte,
      );
      final sel = _SelectionneurFictif(
        fichier: XFile.fromData(_pngValide(), name: 'photo.png'),
      );
      await expectLater(
        _service(
          selectionneur: sel,
          permissions: perms,
        ).capturer(source: SourcePhoto.appareil),
        throwsA(
          isA<PhotoPermissionException>().having(
            (e) => e.etat,
            'etat',
            EtatPermissionPhoto.restreinte,
          ),
        ),
      );
    });

    test(
      'refus simple devenu refus définitif après demande : exception',
      () async {
        final perms = _PasserelleFictive(
          statutInitial: EtatPermissionPhoto.refusee,
          statutApresDemande: EtatPermissionPhoto.refusDefinitif,
        );
        final sel = _SelectionneurFictif(
          fichier: XFile.fromData(_pngValide(), name: 'photo.png'),
        );
        await expectLater(
          _service(selectionneur: sel, permissions: perms).capturer(
            source: SourcePhoto.appareil,
            confirmerDemande: () async => true,
          ),
          throwsA(isA<PhotoPermissionException>()),
        );
        expect(perms.demandes, 1);
      },
    );

    test('ouvrirReglages délègue à la passerelle', () async {
      final perms = _PasserelleFictive();
      final sel = _SelectionneurFictif();
      await _service(selectionneur: sel, permissions: perms).ouvrirReglages();
      expect(perms.ouverturesReglages, 1);
    });
  });

  group('PhotoService — matériel et erreurs', () {
    test('caméra absente : exception explicite, jamais de crash', () async {
      final perms = _PasserelleFictive(
        statutInitial: EtatPermissionPhoto.accordee,
      );
      final sel = _SelectionneurFictif(cameraDisponible: false);
      await expectLater(
        _service(
          selectionneur: sel,
          permissions: perms,
        ).capturer(source: SourcePhoto.appareil),
        throwsA(
          isA<PhotoException>().having(
            (e) => e.code,
            'code',
            'CAMERA_INDISPONIBLE',
          ),
        ),
      );
    });

    test('annulation utilisateur (sélecteur sans fichier) : null', () async {
      final perms = _PasserelleFictive(
        statutInitial: EtatPermissionPhoto.accordee,
      );
      final sel = _SelectionneurFictif();
      final photo = await _service(
        selectionneur: sel,
        permissions: perms,
      ).capturer(source: SourcePhoto.galerie);
      expect(photo, isNull);
    });

    test('activité détruite : photo récupérée via retrieveLostData', () async {
      final perms = _PasserelleFictive(
        statutInitial: EtatPermissionPhoto.accordee,
      );
      final sel = _SelectionneurFictif(
        erreur: PlatformException(
          code: 'activity_destroyed',
          message: 'process killed',
        ),
        perdue: XFile.fromData(_pngValide(), name: 'perdue.png'),
      );
      final photo = await _service(
        selectionneur: sel,
        permissions: perms,
      ).capturer(source: SourcePhoto.appareil);
      expect(photo, isNotNull);
      expect(sel.recuperations, 1);
    });

    test(
      'activité détruite sans photo récupérable : exception compréhensible',
      () async {
        final perms = _PasserelleFictive(
          statutInitial: EtatPermissionPhoto.accordee,
        );
        final sel = _SelectionneurFictif(
          erreur: PlatformException(
            code: 'activity_destroyed',
            message: 'process killed',
          ),
        );
        await expectLater(
          _service(
            selectionneur: sel,
            permissions: perms,
          ).capturer(source: SourcePhoto.appareil),
          throwsA(
            isA<PhotoException>().having(
              (e) => e.code,
              'code',
              'CAPTURE_INTERROMPUE',
            ),
          ),
        );
      },
    );

    test('données invalides : FORMAT_INVALIDE', () async {
      final perms = _PasserelleFictive();
      final sel = _SelectionneurFictif(
        fichier: XFile.fromData(
          Uint8List.fromList(List<int>.filled(64, 7)),
          name: 'corrompu.png',
        ),
      );
      await expectLater(
        _service(
          selectionneur: sel,
          permissions: perms,
        ).capturer(source: SourcePhoto.galerie),
        throwsA(
          isA<PhotoException>().having(
            (e) => e.code,
            'code',
            'FORMAT_INVALIDE',
          ),
        ),
      );
    });

    test('fichier trop lourd après compression : FICHIER_TROP_LOURD', () async {
      final perms = _PasserelleFictive();
      final sel = _SelectionneurFictif(
        fichier: XFile.fromData(
          _pngValide(largeur: 1200, hauteur: 900),
          name: 'grosse.png',
        ),
      );
      await expectLater(
        _service(
          selectionneur: sel,
          permissions: perms,
          tailleMax: 4,
        ).capturer(source: SourcePhoto.galerie),
        throwsA(
          isA<PhotoException>().having(
            (e) => e.code,
            'code',
            'FICHIER_TROP_LOURD',
          ),
        ),
      );
    });
  });

  group('PhotoService — traitement d\u2019image', () {
    test('sortie JPEG sans métadonnées EXIF, dimensions conservées', () async {
      final sel = _SelectionneurFictif(
        fichier: XFile.fromData(_pngValide(largeur: 800, hauteur: 600)),
      );
      final photo = await _service(selectionneur: sel)
          .capturer(source: SourcePhoto.galerie);
      expect(photo, isNotNull);
      expect(photo!.mime, 'image/jpeg');
      expect(photo.octets[0], 0xFF);
      expect(photo.octets[1], 0xD8);
      final marqueurExif = 'Exif'.codeUnits;
      var contientExif = false;
      for (var i = 0; i + 4 <= photo.octets.length; i++) {
        if (photo.octets[i] == marqueurExif[0] &&
            photo.octets[i + 1] == marqueurExif[1] &&
            photo.octets[i + 2] == marqueurExif[2] &&
            photo.octets[i + 3] == marqueurExif[3]) {
          contientExif = true;
          break;
        }
      }
      expect(contientExif, isFalse);
      expect(photo.largeur, 800);
      expect(photo.hauteur, 600);
    });

    test('grande image réduite à 1600 px de large', () async {
      final sel = _SelectionneurFictif(
        fichier: XFile.fromData(_pngValide(largeur: 1800, hauteur: 60)),
      );
      final photo = await _service(selectionneur: sel)
          .capturer(source: SourcePhoto.galerie);
      expect(photo!.largeur, PhotoService.largeurMaxPx);
      expect(photo.hauteur, lessThanOrEqualTo(60));
      expect(photo.octets.length, lessThan(PhotoService.tailleMaxOctets));
    });

    test('fichier temporaire du sélecteur supprimé après lecture', () async {
      final dossier = await Directory.systemTemp.createTemp('photo_service');
      try {
        final chemin = '${dossier.path}${Platform.pathSeparator}capture.png';
        final fichierTemp = File(chemin)..writeAsBytesSync(_pngValide());
        expect(fichierTemp.existsSync(), isTrue);
        final sel = _SelectionneurFictif(fichier: XFile(chemin));
        final photo = await _service(selectionneur: sel)
            .capturer(source: SourcePhoto.galerie);
        expect(photo, isNotNull);
        expect(fichierTemp.existsSync(), isFalse);
      } finally {
        await dossier.delete(recursive: true);
      }
    });
  });
}
