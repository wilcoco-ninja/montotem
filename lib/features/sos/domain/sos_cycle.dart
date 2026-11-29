import 'package:material_ui/material_ui.dart';

/// Cycle de vie complet d'une intervention SOS (validé côté serveur) :
/// demande → acceptation → suivi → fin → paiement → avis.
///
/// Cette machine à états MIROIR décrit ce que le serveur applique
/// (migration 063) : le client ne fait que refléter et proposer les
/// actions autorisées. Toute transition invalide est refusée par les RPC.
enum SosStatut {
  envoyee('ENVOYEE', 'Demande envoyée'),
  acceptee('ACCEPTEE', 'Acceptée par le dépanneur'),
  enCours('EN_COURS', 'Dépannage en cours'),
  terminee('TERMINEE', 'Dépannage terminé'),
  payee('PAYEE', 'Paiement déclaré'),
  notee('NOTEE', 'Avis envoyé — merci !'),
  annulee('ANNULEE', 'Annulée');

  const SosStatut(this.code, this.libelle);

  /// Valeur stockée en base.
  final String code;
  final String libelle;

  /// Lit un statut en base, valeurs héritées comprises :
  /// ENVOYE → envoyee, ATTACHEE → acceptee.
  static SosStatut fromCode(String? code) => switch (code) {
    'ACCEPTEE' || 'ATTACHEE' => SosStatut.acceptee,
    'EN_COURS' => SosStatut.enCours,
    'TERMINEE' => SosStatut.terminee,
    'PAYEE' => SosStatut.payee,
    'NOTEE' => SosStatut.notee,
    'ANNULEE' => SosStatut.annulee,
    _ => SosStatut.envoyee,
  };
}

/// Actions possibles sur une intervention, par acteur.
enum SosAction {
  accepter('Accepter la demande'),
  refuser('Refuser'),
  demarrer('Démarrer le dépannage'),
  terminer('Terminer le dépannage'),
  payer('Déclarer le paiement'),
  noter('Laisser un avis');

  const SosAction(this.libelle);
  final String libelle;
}

/// Machine à états miroir des RPC 063 — pure, testable sans Supabase.
abstract final class SosCycle {
  /// Progression du cycle pour la frise : demande (0), acceptation (1),
  /// suivi (2), fin (3), paiement (4), avis (5). -1 si annulée.
  static int progression(SosStatut statut) => switch (statut) {
    SosStatut.envoyee => 0,
    SosStatut.acceptee => 1,
    SosStatut.enCours => 2,
    SosStatut.terminee => 3,
    SosStatut.payee => 4,
    SosStatut.notee => 5,
    SosStatut.annulee => -1,
  };

  /// Actions autorisées pour l'acteur donné au statut donné. Le serveur
  /// revalide systématiquement : cette liste ne fait que guider l'UI.
  static List<SosAction> actions({
    required SosStatut statut,
    required bool estPrestataire,
  }) => switch (statut) {
    SosStatut.envoyee when estPrestataire => [
      SosAction.accepter,
      SosAction.refuser,
    ],
    SosStatut.acceptee when estPrestataire => [SosAction.demarrer],
    SosStatut.enCours when estPrestataire => [SosAction.terminer],
    SosStatut.terminee when !estPrestataire => [SosAction.payer],
    SosStatut.payee when !estPrestataire => [SosAction.noter],
    _ => const [],
  };

  /// true si le cycle est arrivé à son terme (avis laissé).
  static bool estCloture(SosStatut statut) => switch (statut) {
    SosStatut.notee || SosStatut.annulee => true,
    _ => false,
  };
}

/// Méthodes de paiement acceptées pour une intervention SOS.
enum SosMethodePaiement {
  cash('cash', 'Espèces'),
  mtn('mtn', 'MTN MoMo'),
  moov('moov', 'Moov Money'),
  celtiis('celtiis', 'Celtiis Cash');

  const SosMethodePaiement(this.code, this.libelle);

  /// Valeur acceptée par la RPC sos_payer_intervention.
  final String code;
  final String libelle;

  IconData get icone => switch (this) {
    SosMethodePaiement.cash => Icons.payments_rounded,
    _ => Icons.phone_android_rounded,
  };
}
