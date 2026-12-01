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

  /// Mon dossier pro : métiers, compétences et justificatifs
  /// (phase R3, migrations 20261108000005/06 — flag `pro.documents.enabled`).
  static const String metiers = '/provider/metiers';

  /// Ajout d'un justificatif (photo, galerie ou document).
  static const String justificatif = '/provider/justificatif';

  /// Mon lieu de travail : fixe et/ou mobile
  /// (phase Lieux & Outillage + R6 E — flag `pro.lieux_outillage.enabled`).
  static const String lieu = '/provider/lieu';

  /// Mon stock de pièces : étagère PRIVÉE (phase R6 E — flag
  /// `pro.profil_etendu.enabled`, jamais visible des clients).
  static const String stock = '/provider/stock';

  /// Mon dossier d'inscription : états, confirmation du contact, soumission
  /// (phase R7 A+B — flag `pro.onboarding_v2.enabled`, machine à états
  /// SERVEUR).
  static const String dossier = '/provider/dossier';
}
