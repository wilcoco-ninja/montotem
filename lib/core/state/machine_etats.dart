import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/app_colors.dart';

/// Machine à états synchronisée du suivi — source unique des 8 états
/// canoniques partagés par les interfaces **Client** et **Travailleur**.
///
/// Un seul état par course/mission vit dans PostgreSQL ; les deux côtés le
/// reçoivent par Supabase Realtime et le traduisent TOUS LES DEUX ici :
///
///   Client « Recherche → En route → Arrivé → En course → Terminée »
///   Conducteur « En route → Arrivé → En course → Terminée »
///   Client « Demande envoyée → Dépanneur en route → … → Terminé »
///   Dépanneur « Acceptée → Arrivé → En cours → Terminé »
///
/// Les mappages [EtatMission.depuisCourse] / [EtatMission.depuisMission]
/// partent des valeurs brutes de la base (jamais des libellés), les
/// transitions autorisées sont validables par [MachineEtats.transitionValide],
/// et [ModeNuit] centralise le protocole nuit 21 h – 5 h.
enum EtatMission {
  /// Rien en cours (écran d'accueil, service hors ligne, annulé).
  idle,

  /// QCM client en cours (2 clics max pour qualifier la demande).
  qualification,

  /// Demande publiée : recherche d'un prestataire/conducteur.
  recherche,

  /// Prestataire accepté et en route vers le client.
  enRoute,

  /// Prestataire arrivé sur place.
  arrive,

  /// Course / travail en cours.
  enCours,

  /// Mission terminée (paiement, avis).
  termine,

  /// SOS déclenché : partage de position en direct + contacts d'urgence.
  alerteSos;

  /// Libellé canonique français (affichage, jamais de comparaison dessus).
  String get libelle => switch (this) {
    EtatMission.idle => 'Disponible',
    EtatMission.qualification => 'Qualification de la demande',
    EtatMission.recherche => 'Recherche en cours',
    EtatMission.enRoute => 'En route',
    EtatMission.arrive => 'Arrivé',
    EtatMission.enCours => 'En cours',
    EtatMission.termine => 'Terminé',
    EtatMission.alerteSos => 'Alerte SOS',
  };

  /// Icône canonique (pastilles, bandeaux, notifications).
  IconData get icone => switch (this) {
    EtatMission.idle => Icons.power_off_rounded,
    EtatMission.qualification => Icons.quiz_rounded,
    EtatMission.recherche => Icons.search_rounded,
    EtatMission.enRoute => Icons.navigation_rounded,
    EtatMission.arrive => Icons.place_rounded,
    EtatMission.enCours => Icons.play_circle_rounded,
    EtatMission.termine => Icons.task_alt_rounded,
    EtatMission.alerteSos => Icons.emergency_rounded,
  };

  /// Couleur sémantique du thème (jamais de couleur codée en dur).
  Color get couleur => switch (this) {
    EtatMission.idle => AppColors.textTertiaryLight,
    EtatMission.qualification => AppColors.navy,
    EtatMission.recherche => AppColors.navy,
    EtatMission.enRoute => AppColors.amber,
    EtatMission.arrive => AppColors.amber,
    EtatMission.enCours => AppColors.amber,
    EtatMission.termine => AppColors.success,
    EtatMission.alerteSos => AppColors.emergency,
  };

  /// Le suivi terrain est actif : écran allumé, carte suivie, realtime,
  /// suivi de premier plan. Client ET travailleur en dérivent la même règle.
  bool get actif => switch (this) {
    EtatMission.recherche ||
    EtatMission.enRoute ||
    EtatMission.arrive ||
    EtatMission.enCours ||
    EtatMission.alerteSos => true,
    EtatMission.idle ||
    EtatMission.qualification ||
    EtatMission.termine => false,
  };

  /// Étape 0–4 du stepper CLIENT d'une course
  /// (Recherche, En route, Arrivé, En course, Terminée) ; -1 si hors suivi.
  int get etapeCourse => switch (this) {
    EtatMission.idle => -1,
    EtatMission.qualification => -1,
    EtatMission.recherche => 0,
    EtatMission.enRoute => 1,
    EtatMission.arrive => 2,
    EtatMission.enCours => 3,
    EtatMission.termine => 4,
    EtatMission.alerteSos => 3,
  };

  /// Étape 0–4 du stepper CLIENT d'une demande de dépannage
  /// (Demande envoyée, Dépanneur en route, Arrivé, Réparation, Terminé).
  int get etapeMission => switch (this) {
    EtatMission.idle => -1,
    EtatMission.qualification => -1,
    EtatMission.recherche => 0,
    EtatMission.enRoute => 1,
    EtatMission.arrive => 2,
    EtatMission.enCours => 3,
    EtatMission.termine => 4,
    EtatMission.alerteSos => 3,
  };

  /// Transitions autorisées depuis cet état (l'annulation ramène à [idle]
  /// depuis tout état actif ; [alerteSos] se superpose au suivi).
  Set<EtatMission> get transitions => switch (this) {
    EtatMission.idle => {qualification, recherche, alerteSos},
    EtatMission.qualification => {recherche, idle, alerteSos},
    EtatMission.recherche => {enRoute, idle, alerteSos},
    EtatMission.enRoute => {arrive, idle, alerteSos},
    EtatMission.arrive => {enCours, enRoute, idle, alerteSos},
    EtatMission.enCours => {termine, arrive, idle, alerteSos},
    EtatMission.termine => {idle},
    EtatMission.alerteSos => {idle, recherche, enRoute, arrive, enCours},
  };

  /// Traduction de l'état brut PostgreSQL d'une course (rides.status).
  /// Statuts du cycle de vie paiement (migration 20261205000001) :
  /// en_route_pickup = prise en charge au depart, awaiting_payment = fin de
  /// course en attente de paiement, disputed = litige.
  static EtatMission depuisCourse(String valeur) => switch (valeur) {
    'requested' => recherche,
    'accepted' => enRoute,
    'arrived' || 'en_route_pickup' => arrive,
    'in_progress' || 'verifying' || 'awaiting_payment' || 'disputed' => enCours,
    'completed' => termine,
    'cancelled' => idle,
    _ => recherche,
  };

  /// Traduction de l'état brut PostgreSQL d'une mission (missions.status).
  static EtatMission depuisMission(String valeur) => switch (valeur) {
    'pending' => recherche,
    'accepted' => enRoute,
    'arrived' => arrive,
    'working' => enCours,
    'completed' => termine,
    'cancelled' || 'refused' => idle,
    _ => recherche,
  };
}

/// Garde-fou de la machine : une transition non listée est un bug de
/// synchronisation (realtime perdu, doublon d'événement) — les écrans
/// peuvent l'ignorer ou la journaliser au lieu de diverger.
abstract final class MachineEtats {
  /// Transition autorisée ? Rester sur place est toujours valide.
  static bool transitionValide(EtatMission de, EtatMission vers) =>
      de == vers || de.transitions.contains(vers);
}

/// Protocole nuit (21 h 00 – 05 h 00 par défaut) : référence unique pour le
/// bandeau de sécurité, le partage de position en direct et la priorisation
/// des prestataires vérifiés.
///
/// Les heures sont pilotables depuis le backoffice (app_config, clés
/// `nuit_debut_heure` / `nuit_fin_heure`, audit trail automatique) : elles
/// sont chargées au démarrage de l'application puis appliquées via [regler].
abstract final class ModeNuit {
  static int _debut = 21;
  static int _fin = 5;

  /// Heure de début du protocole (par défaut 21).
  static int get debut => _debut;

  /// Heure de fin du protocole (par défaut 5).
  static int get fin => _fin;

  /// Applique les règles du backoffice. Silencieusement ignoré si la
  /// fenêtre est incohérente (heures hors 0-23 ou fenêtre nulle) : le
  /// protocole ne doit jamais être cassé par une erreur de saisie.
  static void regler(int debut, int fin) {
    if (debut < 0 || debut > 23 || fin < 0 || fin > 23) return;
    if (debut == fin) return;
    _debut = debut;
    _fin = fin;
  }

  /// L'heure locale est-elle dans le protocole nuit ? La fenêtre couvre
  /// normalement minuit (début > fin) mais une fenêtre intra-journalière
  /// (début < fin) reste correcte.
  static bool actif([DateTime? moment]) {
    final h = (moment ?? DateTime.now()).hour;
    return _debut > _fin
        ? (h >= _debut || h < _fin)
        : (h >= _debut && h < _fin);
  }
}
