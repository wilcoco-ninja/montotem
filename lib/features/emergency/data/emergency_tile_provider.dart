// Compatibilité : le cache de tuiles vit désormais dans le cœur partagé
// (utilisé par TOUTES les cartes de l'application — client, chauffeur,
// prestataire, admin, urgence). Cet emplacement reste exporté pour les
// anciens imports (emergency_preparation, écrans d'urgence).
export 'package:montotem/core/map/tuiles_osm.dart'
    show CachedTileProvider, TileDiskCache;
