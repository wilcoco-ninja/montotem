-- ============================================================================
-- 063 — Sécurité app_config + RPC admin_set_config + RPC definir_disponibilite
--
--   app_config (tarifs, kill switch paiements) n'avait NI RLS NI policy :
--   tout utilisateur authentifié pouvait modifier les tarifs et désactiver
--   les paiements. Cette migration verrouille la table et fournit les RPC
--   qui remplacent les écritures directes côté client.
--
--   1. RLS app_config : lecture pour tous les authentifiés, écriture admin.
--   2. admin_set_config(p_key, p_value_int, p_note) : upsert réservé admin
--      (remplace l'upsert direct de admin_tariffs_screen / admin_finance).
--   3. definir_disponibilite(p_disponible) : le prestataire/conducteur ne
--      peut changer que SON champ disponible (remplace l'update direct sur
--      providers).
--
-- Idempotent. À exécuter après 062.
-- ============================================================================
begin;

set local search_path = public, extensions;

-- ---------------------------------------------------------------------------
-- 0. Supprimer les versions antérieures de ces RPC (créées hors migrations,
--    via SQL Editor) : create or replace refuse de changer un type de retour
--    existant (SQLSTATE 42P13). On supprime TOUTES les surcharges existantes,
--    quelle que soit leur signature, puis on recrée la version du dépôt.
-- ---------------------------------------------------------------------------
do $$
declare
  r record;
begin
  for r in
    select oid::regprocedure as fn
      from pg_proc
     where proname in ('admin_set_config', 'definir_disponibilite')
       and pronamespace = 'public'::regnamespace
  loop
    execute format('drop function if exists %s', r.fn);
  end loop;
end
$$;

-- ---------------------------------------------------------------------------
-- 1. RLS sur app_config
-- ---------------------------------------------------------------------------
alter table public.app_config enable row level security;

drop policy if exists app_config_read on public.app_config;
create policy app_config_read on public.app_config
  for select to authenticated
  using (true);

drop policy if exists app_config_insert_admin on public.app_config;
create policy app_config_insert_admin on public.app_config
  for insert to authenticated
  with check (public.is_admin());

drop policy if exists app_config_update_admin on public.app_config;
create policy app_config_update_admin on public.app_config
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

-- anon n'a jamais à écrire (défense en profondeur, les policies suffisent
-- pour authenticated).
revoke insert, update, delete, truncate on public.app_config from anon;

-- ---------------------------------------------------------------------------
-- 2. RPC admin_set_config
-- ---------------------------------------------------------------------------
create or replace function public.admin_set_config(
  p_key       text,
  p_value_int integer,
  p_note      text default null
) returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not public.is_admin() then
    raise exception 'INTERDIT' using errcode = '42501';
  end if;
  if p_key is null or length(btrim(p_key)) = 0 then
    raise exception 'CLE_INVALIDE' using errcode = '22023';
  end if;

  insert into public.app_config (key, value_int, note, updated_at)
  values (btrim(p_key), p_value_int, p_note, now())
  on conflict (key) do update
    set value_int  = excluded.value_int,
        note       = coalesce(excluded.note, public.app_config.note),
        updated_at = now();
end;
$$;

revoke execute on function public.admin_set_config(text, integer, text)
  from anon, public;
grant execute on function public.admin_set_config(text, integer, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 3. RPC definir_disponibilite
-- ---------------------------------------------------------------------------
create or replace function public.definir_disponibilite(
  p_disponible boolean
) returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'NON_AUTHENTIFIE' using errcode = '42501';
  end if;

  update public.providers
     set disponible = p_disponible
   where id = (select auth.uid());

  if not found then
    raise exception 'PROVIDER_INCONNU' using errcode = '22023';
  end if;
end;
$$;

revoke execute on function public.definir_disponibilite(boolean)
  from anon, public;
grant execute on function public.definir_disponibilite(boolean)
  to authenticated;

commit;
