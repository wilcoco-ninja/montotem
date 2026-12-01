/// Routes de l'espace prestataire partagées par plusieurs écrans.
///
/// Si votre routeur déclare le portefeuille sous un autre chemin, ne modifiez
/// que cette constante.
abstract final class ProviderRoutes {
  static const String home = '/provider/home';
  static const String profile = '/provider/profile';
  static const String wallet = '/provider/wallet';
  static const String earnings = '/provider/earnings';

  /// Étagère atelier : stock de pièces visible du client
  /// (feature `atelier`, migration 20261107000001).
  static const String atelier = '/provider/atelier';
}
