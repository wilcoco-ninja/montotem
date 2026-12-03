-- ============================================================================
-- 062 — C5 : moindre privilège sur les droits d'écriture des rôles applicatifs
--
-- Audit statique des GRANT du dépôt (informations live à confirmer via
-- supabase/scripts/audit_grants.sql) :
--   1. subscription_plans : `grant insert, update to authenticated` (migration
--      10, ligne 168) est excessif — les policies RLS exigent déjà is_admin(),
--      mais le grant ne doit pas préexister à une éventuelle assouplissement.
--   2. ledger_entries : `grant select, insert to authenticated` (054_double_ledger)
--      permettait, combiné à la policy `ledger_ecriture_service`, à un
--      utilisateur d'insérer ses propres écritures de grand livre (le trigger
--      append-only ne bloque que UPDATE/DELETE). Le grand livre ne s'écrit
--      que par RPC security definer / service_role.
--
-- La lecture (SELECT) est conservée partout où une policy de lecture existe.
-- Les RPC security definer (owner = postgres) ne dépendent pas de ces grants.
--
-- Dart : aucun impact. Dépend de : 010, 054 (053/054/055). Idempotent.
-- ============================================================================

begin;

-- 1. Plans d'abonnement : gestion admin uniquement (via RPC/console
--    service_role). La table est créée par la migration 10_ qui s'applique
--    APRÈS 062 dans l'ordre lexicographique des fichiers : on ne révoque
--    que si la table existe déjà (base fraîche).
do $do$
begin
  if exists (
    select 1 from information_schema.tables
    where table_schema = 'public' and table_name = 'subscription_plans'
  ) then
    revoke insert, update, delete, truncate
      on public.subscription_plans from anon, authenticated;
  end if;
end
$do$;

-- 2. Grand livre : append-only côté serveur uniquement
revoke insert, update, delete, truncate on public.ledger_entries from anon, authenticated;

commit;
