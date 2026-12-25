/// Configuration carte & routage — source unique de vérité.
///
/// Tout ce qui touche au réseau cartographique (tuiles OpenStreetMap, tuiles
/// sombres de la console admin, moteur OSRM) est déclaré ICI et nulle part
/// ailleurs : changer de fournisseur ou d'identifiant se fait en un seul
/// endroit, sur les quatre applications (client, chauffeur, prestataire,
/// admin).
abstract final class CarteConfig {
  /// User-Agent explicite déclaré aux serveurs de tuiles et à OSRM.
  /// Politique d'usage d'OpenStreetMap : un User-Agent identifiant
  /// l'application est obligatoire.
  static const String userAgent = 'bj.montotem.app';

  /// Tuiles raster OpenStreetMap (gratuites, sans clé).
  static const String urlTuilesOsm =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  /// Tuiles sombres (console admin — Tour de Contrôle), fournisseur CARTO.
  static const String urlTuilesSombres =
      'https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png';

  /// Tuiles claires CARTO en secours des tuiles OpenStreetMap.
  static const String urlTuilesClairesSecours =
      'https://{s}.basemaps.cartocdn.com/light_all/{z}/{x}/{y}{r}.png';

  /// Moteur de routage OSRM (gratuit, sans clé). Le calcul d'itinéraire
  /// bascule seul en ligne droite si ce service ne répond pas (3G faible).
  static const String osrmBaseUrl = 'https://router.project-osrm.org/route/v1';
}
