import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/features/tracking/domain/prestataire_model.dart';

@immutable
class SosNearbyProvider {
  const SosNearbyProvider({
    required this.id,
    required this.metier,
    required this.position,
    required this.distanceMeters,
    required this.available,
    this.nom = 'Prestataire',
    this.noteMoyenne = 0,
    this.telephone,
  });

  final String id;
  final String nom;
  final String metier;
  final LatLng position;
  final int distanceMeters;
  final bool available;
  final double noteMoyenne;
  final String? telephone;
}

@immutable
class ProvidersNearestLookup {
  const ProvidersNearestLookup({
    required this.providers,
    this.fromCache = false,
    this.requestFailed = false,
    this.cachedAt,
  });

  final List<SosNearbyProvider> providers;
  final bool fromCache;
  final bool requestFailed;
  final DateTime? cachedAt;
}

class ProvidersNearestService {
  ProvidersNearestService({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  static const _readTimeout = Duration(seconds: 15);
  static const _cacheLifetime = Duration(hours: 4);
  static final Map<String, _CachedProviders> _cache = {};

  final SupabaseClient _client;

  Future<List<Prestataire>> chercher({
    required LatLng position,
    String? kind,
    String? vehicule,
    double rayonKm = 15,
    int limite = 3,
  }) async {
    final lookup = await chercherAvecEtat(
      position: position,
      kind: kind,
      vehicule: vehicule,
      rayonKm: rayonKm,
      limite: limite,
    );
    return lookup.providers
        .map(
          (provider) => Prestataire(
            id: provider.id,
            nom: provider.nom,
            metier: provider.metier,
            latitude: provider.position.latitude,
            longitude: provider.position.longitude,
            noteMoyenne: provider.noteMoyenne,
            disponible: provider.available,
            telephone: provider.telephone,
          ),
        )
        .toList(growable: false);
  }

  Future<ProvidersNearestLookup> chercherAvecEtat({
    required LatLng position,
    String? kind,
    String? vehicule,
    double rayonKm = 15,
    int limite = 20,
  }) async {
    if (!rayonKm.isFinite || rayonKm <= 0 || rayonKm > 25) {
      throw ArgumentError.value(rayonKm, 'rayonKm', 'Must be between 0 and 25');
    }
    if (limite < 1 || limite > 100) {
      throw ArgumentError.value(limite, 'limite', 'Must be between 1 and 100');
    }

    final userId = _client.auth.currentSession?.user.id;
    if (userId == null) {
      throw StateError(
        'Une session est nécessaire pour rechercher des dépanneurs.',
      );
    }

    final cacheKey = _cacheKey(
      userId: userId,
      position: position,
      kind: kind,
      vehicule: vehicule,
      rayonKm: rayonKm,
      limite: limite,
    );
    final cached = _validCache(_cache[cacheKey]);

    try {
      final response = await _client
          .rpc(
            'providers_nearest',
            params: {
              'p_lat': position.latitude,
              'p_lng': position.longitude,
              'p_radius_km': rayonKm,
              'p_limit': limite,
              'p_kind': kind,
              'p_vehicle': vehicule,
            },
          )
          .timeout(_readTimeout);

      if (response is! List) {
        throw const FormatException('Réponse providers_nearest invalide.');
      }

      final providers = response
          .map(_parseProvider)
          .whereType<SosNearbyProvider>()
          .toList(growable: false);

      if (providers.isNotEmpty) {
        final timestamp = DateTime.now();
        _cache[cacheKey] = _CachedProviders(
          providers: List.unmodifiable(providers),
          cachedAt: timestamp,
        );
        return ProvidersNearestLookup(
          providers: List.unmodifiable(providers),
          cachedAt: timestamp,
        );
      }

      if (cached != null) {
        return _asCached(cached);
      }
      return const ProvidersNearestLookup(providers: []);
    } catch (error, stackTrace) {
      developer.log(
        'Échec de la lecture des positions providers_nearest.',
        name: 'ProvidersNearestService',
        error: error,
        stackTrace: stackTrace,
      );
      if (cached != null) {
        return _asCached(cached, requestFailed: true);
      }
      rethrow;
    }
  }

  SosNearbyProvider? _parseProvider(dynamic row) {
    if (row is! Map) {
      throw const FormatException('Entrée providers_nearest invalide.');
    }
    final id = row['id'];
    final metier = row['metier'];
    final latitude = row['latitude'];
    final longitude = row['longitude'];
    final distanceMeters = row['distance_m'];
    if (id is! String ||
        id.isEmpty ||
        metier is! String ||
        latitude is! num ||
        longitude is! num ||
        distanceMeters is! num ||
        row['disponible'] is! bool) {
      throw const FormatException('Champs providers_nearest invalides.');
    }
    final lat = latitude.toDouble();
    final lng = longitude.toDouble();
    final distance = distanceMeters.round();
    if (!lat.isFinite ||
        lat < -90 ||
        lat > 90 ||
        !lng.isFinite ||
        lng < -180 ||
        lng > 180 ||
        distance < 0) {
      throw const FormatException('Coordonnées providers_nearest invalides.');
    }
    final nom = row['nom'];
    final rating = row['note_moyenne'];
    final telephone = row['telephone'];
    if ((nom != null && nom is! String) ||
        (rating != null && rating is! num) ||
        (telephone != null && telephone is! String)) {
      throw const FormatException('Métadonnées providers_nearest invalides.');
    }
    return SosNearbyProvider(
      id: id,
      nom: nom as String? ?? 'Prestataire',
      metier: metier,
      position: LatLng(lat, lng),
      distanceMeters: distance,
      available: row['disponible'] as bool,
      noteMoyenne: (rating as num?)?.toDouble() ?? 0,
      telephone: telephone as String?,
    );
  }

  String _cacheKey({
    required String userId,
    required LatLng position,
    required String? kind,
    required String? vehicule,
    required double rayonKm,
    required int limite,
  }) {
    return [
      userId,
      position.latitude.toStringAsFixed(2),
      position.longitude.toStringAsFixed(2),
      kind ?? '',
      vehicule ?? '',
      rayonKm.toStringAsFixed(1),
      '$limite',
    ].join(':');
  }

  _CachedProviders? _validCache(_CachedProviders? cached) {
    if (cached == null ||
        DateTime.now().difference(cached.cachedAt) > _cacheLifetime) {
      return null;
    }
    return cached;
  }

  ProvidersNearestLookup _asCached(
    _CachedProviders cached, {
    bool requestFailed = false,
  }) {
    return ProvidersNearestLookup(
      providers: cached.providers,
      fromCache: true,
      requestFailed: requestFailed,
      cachedAt: cached.cachedAt,
    );
  }
}

@immutable
class _CachedProviders {
  const _CachedProviders({required this.providers, required this.cachedAt});

  final List<SosNearbyProvider> providers;
  final DateTime cachedAt;
}
