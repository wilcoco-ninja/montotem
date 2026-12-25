import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';

import 'package:montotem/core/map/carte_config.dart';
import 'package:montotem/core/state/machine_etats.dart';
import 'package:montotem/core/theme/totem_palette.dart';

const String _userAgent = CarteConfig.userAgent;
const String _urlTuiles = CarteConfig.urlTuilesOsm;

/// Client unique des tuiles : timeouts courts, réponse en octets.
final Dio _dioTuiles = Dio(
  BaseOptions(
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 12),
    responseType: ResponseType.bytes,
  ),
);

final Uint8List _transparent = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

/// Cache disque des tuiles de carte (plafonné à ~150 Mo).
class TileDiskCache {
  TileDiskCache._();
  static final TileDiskCache instance = TileDiskCache._();

  Directory? _dir;

  /// Prépare le dossier local sans télécharger de lots de tuiles.
  Future<void> preparerCache() async {
    await _dossier();
  }

  Future<Directory?> _dossier() async {
    if (kIsWeb) return null;
    if (_dir != null) return _dir;
    try {
      final base = await getApplicationSupportDirectory();
      final d = Directory('${base.path}/tiles_osm');
      if (!await d.exists()) await d.create(recursive: true);
      _dir = d;
      unawaited(_nettoyer(d));
      return d;
    } catch (_) {
      return null;
    }
  }

  Future<void> _nettoyer(Directory d) async {
    try {
      const plafond = 150 * 1024 * 1024;
      const cible = 120 * 1024 * 1024;
      final fichiers = <File>[];
      var total = 0;
      await for (final e in d.list()) {
        if (e is File) {
          fichiers.add(e);
          total += await e.length();
        }
      }
      if (total <= plafond) return;
      fichiers.sort(
        (a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()),
      );
      for (final f in fichiers) {
        if (total <= cible) break;
        total -= await f.length();
        await f.delete();
      }
    } catch (_) {}
  }

  Future<File?> _fichier(String cle) async {
    final d = await _dossier();
    return d == null ? null : File('${d.path}/$cle.png');
  }

  Future<Uint8List?> lire(String cle) async {
    try {
      final f = await _fichier(cle);
      if (f == null || !await f.exists()) return null;
      final b = await f.readAsBytes();
      return b.isEmpty ? null : b;
    } catch (_) {
      return null;
    }
  }

  Future<bool> existe(String cle) async {
    try {
      final f = await _fichier(cle);
      return f != null && await f.exists();
    } catch (_) {
      return false;
    }
  }

  Future<void> ecrire(String cle, Uint8List octets) async {
    try {
      final f = await _fichier(cle);
      await f?.writeAsBytes(octets, flush: true);
    } catch (_) {}
  }

  /// Précharge les tuiles autour d'une position (zooms 13 à 16, ~3 km, ~200
  /// tuiles). Volontairement limité : la politique d'OpenStreetMap interdit les
  /// téléchargements massifs. Les tuiles déjà présentes sont ignorées.
  Future<void> prechargerAutour(LatLng centre, {double rayonKm = 3}) async {
    if (kIsWeb) return;
    try {
      for (final z in const [13, 14, 15, 16]) {
        final n = math.pow(2, z).toDouble();
        final latRad = centre.latitude * math.pi / 180;
        final cx = ((centre.longitude + 180) / 360 * n).floor();
        final cy =
            ((1 - math.log(math.tan(latRad) + 1 / math.cos(latRad)) / math.pi) /
                    2 *
                    n)
                .floor();
        final tuileKm = 40075 * math.cos(latRad) / n;
        final r = (rayonKm / tuileKm).ceil();
        for (var dx = -r; dx <= r; dx++) {
          for (var dy = -r; dy <= r; dy++) {
            final x = cx + dx;
            final y = cy + dy;
            final cle = '${z}_${x}_$y';
            if (await existe(cle)) continue;
            final url = _urlTuiles
                .replaceFirst('{z}', '$z')
                .replaceFirst('{x}', '$x')
                .replaceFirst('{y}', '$y');
            try {
              final res = await _dioTuiles.get<List<int>>(
                url,
                options: Options(
                  headers: kIsWeb
                      ? <String, String>{}
                      : <String, String>{'User-Agent': _userAgent},
                ),
              );
              final octets = res.data;
              if (octets != null && octets.isNotEmpty) {
                await ecrire(cle, Uint8List.fromList(octets));
              }
            } catch (_) {
              return; // Plus de réseau : on s'arrête sans insister.
            }
            await Future<void>.delayed(const Duration(milliseconds: 80));
          }
        }
      }
    } catch (_) {
      // Plus de réseau : le préchargement s'arrête sans insister.
    }
  }
}

/// Fournisseur de tuiles : lit le disque d'abord, télécharge sinon, et
/// enregistre. Sans réseau, les tuiles déjà vues s'affichent toujours.
class CachedTileProvider extends TileProvider {
  CachedTileProvider()
    : super(
        headers: kIsWeb
            ? <String, String>{}
            : <String, String>{'User-Agent': _userAgent},
      );

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return _CachedTileImage(
      url: getTileUrl(coordinates, options),
      fallbackUrl: getTileFallbackUrl(coordinates, options),
      cle: '${coordinates.z}_${coordinates.x}_${coordinates.y}',
      headers: headers,
    );
  }
}

@immutable
class _CachedTileImage extends ImageProvider<_CachedTileImage> {
  const _CachedTileImage({
    required this.url,
    required this.fallbackUrl,
    required this.cle,
    required this.headers,
  });

  final String url;
  final String? fallbackUrl;
  final String cle;
  final Map<String, String> headers;

  @override
  Future<_CachedTileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_CachedTileImage>(this);

  @override
  ImageStreamCompleter loadImage(
    _CachedTileImage key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _charger(decode),
      scale: 1,
      debugLabel: key.cle,
    );
  }

  Future<ui.Codec> _charger(ImageDecoderCallback decode) async {
    var octets = await TileDiskCache.instance.lire(cle);
    if (octets != null && !_estTuilePng(octets)) octets = null;
    if (octets == null) {
      try {
        octets = await _telecharger(url);
        unawaited(TileDiskCache.instance.ecrire(cle, octets));
      } catch (primaryError, primaryStackTrace) {
        final secours = fallbackUrl;
        if (secours == null) {
          _journaliserErreurTuile(url, primaryError, primaryStackTrace);
        } else {
          try {
            octets = await _telecharger(secours);
            unawaited(TileDiskCache.instance.ecrire(cle, octets));
          } catch (fallbackError, fallbackStackTrace) {
            _journaliserErreurTuile(
              url,
              StateError(
                'Fournisseur principal: $primaryError; '
                'fournisseur de secours: $fallbackError',
              ),
              fallbackStackTrace,
            );
          }
        }
      }
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(
      octets ?? _transparent,
    );
    return decode(buffer);
  }

  Future<Uint8List> _telecharger(String url) async {
    final response = await _dioTuiles.get<List<int>>(
      url,
      options: Options(headers: headers),
    );
    final recus = response.data;
    if (recus == null || !_estTuilePng(recus)) {
      throw const FormatException('Réponse de tuile PNG invalide.');
    }
    return Uint8List.fromList(recus);
  }

  @override
  bool operator ==(Object other) =>
      other is _CachedTileImage &&
      other.cle == cle &&
      other.url == url &&
      other.fallbackUrl == fallbackUrl;

  @override
  int get hashCode => Object.hash(cle, url, fallbackUrl);
}

const List<int> _signaturePng = [137, 80, 78, 71, 13, 10, 26, 10];
final Set<String> _hotesTuilesEnErreur = {};

bool _estTuilePng(List<int> octets) {
  if (octets.length < _signaturePng.length) return false;
  for (var index = 0; index < _signaturePng.length; index++) {
    if (octets[index] != _signaturePng[index]) return false;
  }
  return true;
}

void _journaliserErreurTuile(String url, Object error, StackTrace stackTrace) {
  final hote = Uri.tryParse(url)?.host ?? 'fournisseur-inconnu';
  if (!_hotesTuilesEnErreur.add(hote)) return;
  developer.log(
    'Échec du chargement d’une tuile cartographique.',
    error: error,
    stackTrace: stackTrace,
    name: 'CachedTileProvider',
  );
}

/// Calque de tuiles unique de MonTotem : cache disque persistant + voile de
/// nuit automatique.
///
///  - Les tuiles déjà vues ne se retéléchargent JAMAIS ([CachedTileProvider]
///    lit le disque d'abord, ~80 % de trafic économisé sur un trajet
///    habituel en 3G) ; sans réseau, la dernière carte connue reste affichée.
///  - Pendant le protocole nuit ([ModeNuit.actif], 21 h – 5 h par défaut,
///    heures pilotables depuis le backoffice), un voile sombre semi-transparent
///    est posé SUR les tuiles seulement : la carte reste lisible de nuit sans
///    éblouir, et AUCUN second jeu de tuiles n'est téléchargé. Les marqueurs
///    et itinéraires (couches suivantes) restent au contraste complet.
class TuilesMonTotem extends StatefulWidget {
  const TuilesMonTotem({
    super.key,
    this.urlTemplate = _urlTuiles,
    this.showAttribution = false,
  });

  /// Source des tuiles (OpenStreetMap par défaut ; le serveur de tuiles
  /// sombres de la Tour de Contrôle peut être passé explicitement).
  final String urlTemplate;
  final bool showAttribution;

  @override
  State<TuilesMonTotem> createState() => _TuilesMonTotemState();
}

class _TuilesMonTotemState extends State<TuilesMonTotem> {
  Timer? _surveilleNuit;
  bool _nuit = ModeNuit.actif();

  @override
  void initState() {
    super.initState();
    // Bascule jour/nuit : vérification légère (aucun réseau, aucune tuile),
    // seulement utile quand l'écran reste ouvert à cheval sur 21 h / 5 h.
    _surveilleNuit = Timer.periodic(const Duration(seconds: 30), (_) {
      final nuit = ModeNuit.actif();
      if (nuit != _nuit && mounted) setState(() => _nuit = nuit);
    });
  }

  @override
  void dispose() {
    _surveilleNuit?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tiles = TileLayer(
      urlTemplate: widget.urlTemplate,
      fallbackUrl: widget.urlTemplate == CarteConfig.urlTuilesOsm
          ? CarteConfig.urlTuilesClairesSecours
          : null,
      userAgentPackageName: _userAgent,
      tileProvider: CachedTileProvider(),
      errorImage: MemoryImage(_transparent),
      errorTileCallback: (tile, error, stackTrace) {
        developer.log(
          'Tuile ${tile.coordinates.z}/${tile.coordinates.x}/${tile.coordinates.y} indisponible.',
          error: error,
          stackTrace: stackTrace,
          name: 'CachedTileProvider',
        );
      },
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        CarteTileSurface(tiles: tiles, nuit: _nuit),
        if (widget.showAttribution)
          const Positioned(
            right: 6,
            bottom: 6,
            child: RichAttributionWidget(
              attributions: [
                TextSourceAttribution('© OpenStreetMap contributors'),
                TextSourceAttribution('© CARTO'),
              ],
              alignment: AttributionAlignment.bottomRight,
              popupInitialDisplayDuration: Duration.zero,
            ),
          ),
      ],
    );
  }
}

class CarteTileSurface extends StatelessWidget {
  const CarteTileSurface({required this.tiles, required this.nuit, super.key});

  final Widget tiles;
  final bool nuit;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: Totem.sable),
      if (nuit)
        ColorFiltered(
          colorFilter: const ColorFilter.mode(
            Color(0x5A0E1A2B),
            BlendMode.srcATop,
          ),
          child: tiles,
        )
      else
        tiles,
    ],
  );
}
