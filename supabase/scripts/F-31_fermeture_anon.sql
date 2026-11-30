-- ============================================================================
-- MonTotem — F-31 : FERMETURE DES EXECUTES PUBLIC/ANON (default-deny)
-- ============================================================================
-- Intention : en PostgreSQL, toute fonction reçoit EXECUTE pour PUBLIC par
-- défaut. Toutes les fonctions SECURITY DEFINER du schéma public étaient donc
-- exécutables par anon en production, y compris les RPC admin (protégées par
-- leur contrôle is_admin interne, mais exposées inutilement) et les helpers
-- internes (préfixe _). Ce script applique le principe du moindre privilège :
--
--   1. revoke public + anon sur TOUTES les fonctions security definer ;
--   2. liste blanche explicite : les 6 fonctions publiques par conception
--      (parcours pré-connexion : urgences, SOS, carte visiteur) ;
--   3. les grants authenticated existants sont PRÉSERVÉS (jamais révoqués) ;
--   4. les appels internes (triggers, fonctions, policies RLS) ne dépendent
--      pas des grants : aucun impact sur la logique existante.
--
-- Idempotent : revoke/grant sont des opérations idempotentes, rejouable.
-- Retour arrière : correction en avant (grant ciblé dans un nouveau script).
--
-- AVANT exécution : relever la signature live de providers_map_public
-- (RPC des visiteurs sur la carte, absente du dépôt) avec :
--   select p.oid::regprocedure from pg_proc p
--    join pg_namespace n on n.oid = p.pronamespace
--   where n.nspname = 'public' and p.proname = 'providers_map_public';
-- puis décommenter/compléter la ligne blanche correspondante plus bas.
-- ============================================================================

begin;

-- ---------------------------------------------------------------------------
-- 1. Balayage : revoke public + anon sur TOUTES les fonctions security definer
-- ---------------------------------------------------------------------------
do $$
declare r record;
begin
  for r in
    select p.oid::regprocedure as sig
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.prosecdef
  loop
    execute format('revoke all on function %s from public, anon', r.sig);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 2. Liste blanche : fonctions publiques par conception
-- ---------------------------------------------------------------------------
grant execute on function public.get_emergency_numbers()
  to anon, authenticated;
grant execute on function public.sos_pannes_pour_vehicule(text)
  to anon, authenticated;
grant execute on function public.sos_match_providers(
  text, text, double precision, double precision, numeric, integer)
  to anon, authenticated;
grant execute on function public.providers_nearest(
  double precision, double precision, text, text, numeric, integer)
  to anon, authenticated;
grant execute on function public.provider_vehicle_map()
  to anon, authenticated;
grant execute on function public.provider_public_catalog(uuid)
  to anon, authenticated;

-- providers_map_public : RPC des visiteurs sur la carte (absente du dépôt).
-- Décommenter après avoir complété la signature relevée sur la base :
-- grant execute on function public.providers_map_public(
--   <signature relevée sur la base>)
--   to anon, authenticated;

commit;

-- ---------------------------------------------------------------------------
-- Contrôles (à exécuter après le script) :
-- select p.proname from pg_proc p
--  join pg_namespace n on n.oid = p.pronamespace
--  where n.nspname = 'public' and p.prosecdef
--    and exists (select 1 from aclexplode(p.proacl) a
--                where a.grantee = (select oid from pg_roles
--                                   where rolname = 'anon'));
--   attendu : uniquement les fonctions de la liste blanche.
--
-- Tests négatifs : supabase/tests/rls_isolation_test.sql (section F-31) —
-- anon ne peut exécuter que la liste blanche ; admin_dashboard_stats,
-- admin_rides et sos_details doivent lever insufficient_privilege.
-- ---------------------------------------------------------------------------
