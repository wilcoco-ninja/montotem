begin;

-- PostgreSQL ne permet pas à CREATE OR REPLACE de changer les colonnes OUT.
-- Recréer la fonction permet de remplacer proprement un contrat antérieur.
drop function if exists public.providers_map_public();

create or replace function public.providers_map_public()
returns table (
  metier        text,
  latitude      double precision,
  longitude     double precision,
  disponible    boolean,
  verifie       boolean,
  provider_kind text
)
language sql
stable
security definer
set search_path = public
as $$
  select
    p.metier,
    round(p.latitude::numeric, 2)::double precision,
    round(p.longitude::numeric, 2)::double precision,
    p.disponible,
    true,
    p.provider_kind
  from public.providers as p
  join public.profiles as pf on pf.id = p.id
  where p.statut_validation = 'approved'
    and not pf.is_suspended
    and p.latitude is not null
    and p.longitude is not null
    and public.pro_est_visible(p.id, 1)
  limit 100;
$$;

revoke all on function public.providers_map_public()
  from public, anon, authenticated;
grant execute on function public.providers_map_public()
  to anon, authenticated;

commit;

-- Rollback (manual):
-- Warning: restore the pre-existing implementation only after reviewing its
-- privacy behavior; this migration replaces an unversioned function contract.
-- begin;
-- drop function if exists public.providers_map_public();
-- commit;
-- On deployments with a pre-existing unversioned implementation, restore its
-- exact definition and ACL from the pre-deployment snapshot instead of dropping.
