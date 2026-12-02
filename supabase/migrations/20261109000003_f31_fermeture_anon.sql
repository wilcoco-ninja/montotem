-- ============================================================================
-- 20261109000003 — FERMETURE DES EXECUTES PUBLIC/ANON, default-deny (F-31)
-- ============================================================================
-- Conversion versionnée de supabase/scripts/F-31_fermeture_anon.sql, appliqué
-- en production. En PostgreSQL toute fonction reçoit EXECUTE pour PUBLIC par
-- défaut : ce balayage révoque public + anon sur TOUTES les fonctions security
-- definer du schéma public, puis liste blanche explicite des 7 fonctions
-- publiques par conception (parcours pré-connexion : urgences, SOS, carte
-- visiteur). Les grants authenticated existants sont préservés.
--
-- Adaptation de conversion : les grants de la liste blanche sont conditionnés
-- à l'existence de la fonction (to_regprocedure) — providers_map_public() est
-- encore définie uniquement dans la base de production (voir
-- docs/MIGRATIONS.md, actions manuelles) ; la migration doit donc rester
-- applicable sur une base reconstruite tant qu'elle n'est pas versionnée.
-- Place : en DERNIER (après toute migration créant des fonctions). Idempotent.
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
-- 2. Liste blanche : fonctions publiques par conception (grant si présente)
-- ---------------------------------------------------------------------------
do $$
declare r record;
begin
  for r in
    select sig from (values
      ('public.get_emergency_numbers()'),
      ('public.sos_pannes_pour_vehicule(text)'),
      ('public.sos_match_providers(text, text, double precision, double precision, numeric, integer)'),
      ('public.providers_nearest(double precision, double precision, text, text, numeric, integer)'),
      ('public.provider_vehicle_map()'),
      ('public.provider_public_catalog(uuid)'),
      ('public.providers_map_public()')
    ) as w(sig)
  loop
    if to_regprocedure(r.sig) is not null then
      execute format('grant execute on function %s to anon, authenticated', r.sig);
    end if;
  end loop;
end $$;

commit;

-- ---------------------------------------------------------------------------
-- Contrôles (après application) :
-- select p.proname from pg_proc p
--  join pg_namespace n on n.oid = p.pronamespace
--  where n.nspname = 'public' and p.prosecdef
--    and exists (select 1 from aclexplode(p.proacl) a
--                where a.grantee = (select oid from pg_roles
--                                   where rolname = 'anon'));
--   attendu : uniquement les fonctions de la liste blanche.
-- Tests : supabase/tests/rls_isolation_test.sql (section F-31).
-- ---------------------------------------------------------------------------
