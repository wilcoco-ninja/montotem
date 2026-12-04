import 'dart:convert';

import 'package:latlong2/latlong.dart';

import 'package:montotem/core/storage/local_cache.dart';

/// Résilience hors-ligne des missions (atelier / garage / boutique).
///
/// Dès qu'il y a du réseau, chaque écran de mission range ici :
///  - l'ITINÉRAIRE complet calculé par OSRM (tracé) ;
///  - le POINT EXACT du client (ajusté manuellement au besoin) ;
///  - le CONTACT du lieu de travail (atelier, garage ou boutique) :
///    nom, téléphone, coordonnées GPS.
///
/// Si la connexion coupe (d'un côté ou des deux), l'écran relit ce cache :
/// le prestataire continue de suivre son itinéraire localement, et même
/// avec un signal minimal l'utilisateur peut suivre le trajet, APPELER
/// (`tel:`) ou ÉCRIRE (message mis en file outbox, synchronisé au retour
/// du réseau).
///
/// Stockage : [LocalCache] (Hive, vidée à la déconnexion — aucune donnée
/// d'un compte ne reste lisible par le suivant sur le même téléphone).
/// Toute erreur est silencieuse : ce cache ne doit jamais faire échouer
/// l'application.
class ResilienceMission {
  ResilienceMission._();

  // ---------------------------------------------------------------------------
  // Clés
  // ---------------------------------------------------------------------------

  /// Itinéraire en cache pour une mission/course donnée.
  static String cleItineraire(String missionId) => 'resil-route-$missionId';

  /// Contact (client ou prestataire) en cache pour une mission/course.
  static String cleContact(String missionId) => 'resil-contact-$missionId';

  /// Lieu de travail du prestataire connecté (atelier / garage / boutique).
  static String cleAtelier(String uid) => 'resil-atelier-$uid';

  // ---------------------------------------------------------------------------
  // Itinéraire
  // ---------------------------------------------------------------------------

  /// Enregistre le tracé OSRM d'une mission (à chaque calcul réussi).
  static Future<void> sauverItineraire(
    String missionId,
    List<LatLng> points,
  ) async {
    if (points.length < 2) return;
    try {
      await LocalCache.instance.ecrire(
        cleItineraire(missionId),
        jsonEncode([
          for (final p in points) [p.latitude, p.longitude],
        ]),
      );
    } catch (_) {
      // Cache indisponible : l'écran garde son itinéraire en mémoire.
    }
  }

  /// Relit le tracé en cache (mode hors ligne / signal minimal).
  static List<LatLng>? lireItineraire(String missionId) {
    final brut = LocalCache.instance.lire(cleItineraire(missionId));
    if (brut == null) return null;
    try {
      final liste = jsonDecode(brut) as List;
      final points = [
        for (final e in liste)
          LatLng((e[0] as num).toDouble(), (e[1] as num).toDouble()),
      ];
      return points.length >= 2 ? points : null;
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Contact de mission (client ↔ prestataire, appel + message hors ligne)
  // ---------------------------------------------------------------------------

  /// Enregistre le contact d'une mission : nom, téléphone et point exact
  /// (lat/lng) — celui du client côté prestataire, celui du prestataire
  /// côté client, ou le lieu fixe (atelier / garage / boutique).
  static Future<void> sauverContact(
    String missionId, {
    String? nom,
    String? telephone,
    double? latitude,
    double? longitude,
  }) async {
    try {
      await LocalCache.instance.ecrire(
        cleContact(missionId),
        jsonEncode({
          if (nom != null) 'nom': nom,
          if (telephone != null) 'tel': telephone,
          if (latitude != null) 'lat': latitude,
          if (longitude != null) 'lng': longitude,
        }),
      );
    } catch (_) {}
  }

  /// Relit le contact en cache (appel `tel:` et écriture hors ligne).
  static ContactMission? lireContact(String missionId) {
    final brut = LocalCache.instance.lire(cleContact(missionId));
    if (brut == null) return null;
    try {
      final j = jsonDecode(brut) as Map<String, dynamic>;
      return ContactMission(
        nom: j['nom'] as String?,
        telephone: j['tel'] as String?,
        latitude: (j['lat'] as num?)?.toDouble(),
        longitude: (j['lng'] as num?)?.toDouble(),
      );
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Lieu de travail du prestataire (atelier / garage / boutique)
  // ---------------------------------------------------------------------------

  /// Enregistre le lieu fixe du prestataire (déclaré via « Mon lieu de
  /// travail ») : le client et le prestataire peuvent le retrouver hors ligne.
  static Future<void> sauverAtelier(
    String uid, {
    required String nom,
    String? telephone,
    double? latitude,
    double? longitude,
  }) => sauverContact(
    cleAtelier(uid),
    nom: nom,
    telephone: telephone,
    latitude: latitude,
    longitude: longitude,
  );

  /// Relit le lieu de travail en cache.
  static ContactMission? lireAtelier(String uid) =>
      lireContact(cleAtelier(uid));
}

/// Contact en cache : assez pour APPELER (téléphone), ÉCRIRE (outbox) et
/// naviguer vers le point (coordonnées), même sans réseau.
class ContactMission {
  const ContactMission({
    this.nom,
    this.telephone,
    this.latitude,
    this.longitude,
  });

  final String? nom;
  final String? telephone;
  final double? latitude;
  final double? longitude;

  /// Point navigable, ou null si inconnu.
  LatLng? get point =>
      latitude == null || longitude == null
          ? null
          : LatLng(latitude!, longitude!);
}
