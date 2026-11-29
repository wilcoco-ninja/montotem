-- ============================================================================
-- MonTotem — Phase 4 : tests du cycle SOS complet (à exécuter dans le
-- SQL Editor du projet live, en étant déconnecté de tout compte).
--
-- Principe : on simule deux comptes via set local role authenticated +
-- set local request.jwt.claims. Remplacez <UUID_CLIENT_A>, <UUID_CLIENT_B>
-- et <UUID_PRESTATAIRE> par les IDs réels (profiles/providers) de vos
-- comptes de test. Un prestataire "approved" est nécessaire.
--
-- Chaque SELECT attendu est indiqué en commentaire. Un échec = le cycle
-- ou la RLS ne fonctionnent pas : ne pas déployer.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 0. Préparation (une fois) : récupérer des IDs de test
-- ---------------------------------------------------------------------------
-- select id, role from profiles order by created_at desc limit 5;
-- select id, statut_validation from providers where statut_validation = 'approved' limit 3;

begin;

-- ===========================================================================
-- TEST 1 — Création d'une demande (client A)
-- ===========================================================================
set local role authenticated;
set local request.jwt.claims = '{"sub": "<UUID_CLIENT_A>"}';

-- Matching (doit renvoyer le prestataire de test avec son devis)
select id, nom, devis from sos_match_providers('ZEM_MOTO', 'CREVAISON_PNEU', 6.3703, 2.3912, 15, 20);

-- Création de la demande (remplacez <UUID_PRESTATAIRE> par l'id du matching)
select sos_demander_intervention(
  'ZEM_MOTO', 'CREVAISON_PNEU', 6.3703, 2.3912, '<UUID_PRESTATAIRE>',
  'DANGER', 'Devant la pharmacie Sainte Rita'
) as intervention_id;
-- Attendu : un uuid. Noter : <ID_INT>.

-- ===========================================================================
-- TEST 2 — Machine à états : transitions invalides refusées
-- ===========================================================================
-- 2a. Le client ne peut pas "payer" une demande encore ENVOYEE :
select sos_payer_intervention('<ID_INT>', 'cash');
-- Attendu : ERREUR TRANSITION_INVALIDE.

-- 2b. Un autre prestataire ne peut pas accepter (demande non adressée) :
set local request.jwt.claims = '{"sub": "<UUID_PRESTATAIRE_2>"}';
select sos_repondre_intervention('<ID_INT>', true);
-- Attendu : ERREUR PAS_DESTINATAIRE.

-- ===========================================================================
-- TEST 3 — Cycle complet par le bon prestataire
-- ===========================================================================
set local request.jwt.claims = '{"sub": "<UUID_PRESTATAIRE>"}';
select sos_repondre_intervention('<ID_INT>', true);   -- → ACCEPTEE
select sos_demarrer_intervention('<ID_INT>');          -- → EN_COURS
select sos_terminer_intervention('<ID_INT>');          -- → TERMINEE

-- Transition invalide : re-terminer doit échouer
select sos_terminer_intervention('<ID_INT>');
-- Attendu : ERREUR TRANSITION_INVALIDE.

-- ===========================================================================
-- TEST 4 — Paiement + avis (client A uniquement)
-- ===========================================================================
set local request.jwt.claims = '{"sub": "<UUID_CLIENT_A>"}';

-- Méthode invalide refusée :
select sos_payer_intervention('<ID_INT>', 'paypal');
-- Attendu : ERREUR METHODE_INVALIDE.

select sos_payer_intervention('<ID_INT>', 'mtn');      -- → PAYEE
select sos_noter_intervention('<ID_INT>', 5, 'Rapide et pro'); -- → NOTEE

-- Second avis refusé (unicité) :
select sos_noter_intervention('<ID_INT>', 1, 'encore');
-- Attendu : OK mais pas de doublon (upsert) — vérifier :

select stars, comment from sos_reviews where intervention_id = '<ID_INT>';
-- Attendu : 1 seule ligne, stars = 5.

-- ===========================================================================
-- TEST 5 — Journal (mission_events) : chaque transition y figure
-- ===========================================================================
select kind, created_at from mission_events
where sos_intervention_id = '<ID_INT>' order by created_at;
-- Attendu : SOS_ACCEPTEE, SOS_EN_COURS, SOS_TERMINEE, SOS_PAYEE, SOS_NOTEE.

-- ===========================================================================
-- TEST 6 — RLS : le client B ne voit jamais l'intervention du client A
-- ===========================================================================
set local request.jwt.claims = '{"sub": "<UUID_CLIENT_B>"}';

select count(*) from sos_interventions where id = '<ID_INT>';
-- Attendu : 0.

select sos_details('<ID_INT>');
-- Attendu : ERREUR NON_AUTORISE.

select count(*) from mission_events where sos_intervention_id = '<ID_INT>';
-- Attendu : 0 (journal invisible pour un tiers).

-- Le client B ne peut pas écrire dans le journal :
insert into mission_events (mission_id, sos_intervention_id, kind)
values (null, '<ID_INT>', 'FALSIFICATION');
-- Attendu : ERREUR permission denied (grant retiré).

-- Écriture directe du prestataire sur le statut : interdite (RPC obligatoire)
set local request.jwt.claims = '{"sub": "<UUID_PRESTATAIRE>"}';
update sos_interventions set statut = 'PAYEE' where id = '<ID_INT>';
-- Attendu : 0 ligne modifiée (policy retirée), statut inchangé = NOTEE.

rollback; -- aucun état résiduel
