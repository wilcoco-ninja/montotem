-- ============================================================================
-- 20261107000003 — JOURNAL D'AUDIT ADMIN + RBAC PROVIDER_KIND (conversion F-24)
-- ============================================================================
-- Conversion versionnée de supabase/scripts/F-24_rbac_audit_admin.sql, exécuté
-- en production via SQL Editor avant la série r6/r7 (les migrations
-- 202611080000xx insèrent dans admin_audit_log : cette table doit donc exister
-- AVANT elles sur une base reconstruite). Idempotent.
-- Contenu : contrainte providers_provider_kind_check à 10 kinds, table
-- admin_audit_log (RLS admin, écriture triggers/RPC only), RPC
-- journaliser_action_admin, déclencheurs d'audit app_config / admin_roles /
-- providers.
-- ============================================================================

begin;

-- ---------------------------------------------------------------------------
-- 1. Contrainte provider_kind : les 10 kinds du trigger des métiers
-- ---------------------------------------------------------------------------
alter table public.providers
  drop constraint if exists providers_provider_kind_check;

alter table public.providers
  add constraint providers_provider_kind_check
  check (provider_kind in (
    'zemidjan',            -- moto 1 passager
    'tricycle_passenger',  -- cloboto 2-3 personnes
    'tricycle_fret',       -- kloboto colis
    'mecanicien',
    'vulcanisateur',
    'electricien',
    'garage',
    'station',
    'remorquage',          -- Dépanneuse / Remorquage (F-19)
    'lavage'               -- Lavage auto & moto (F-19)
  ));

-- ---------------------------------------------------------------------------
-- 2. Table du journal d'audit
-- ---------------------------------------------------------------------------
create table if not exists public.admin_audit_log (
  id         bigint generated always as identity primary key,
  -- NULL = action système (migration / éditeur SQL, hors session auth).
  admin_id   uuid default auth.uid()
             references public.profiles (id) on delete set null,
  action     text not null,
  cible      text,
  details    jsonb,
  created_at timestamptz not null default now()
);

create index if not exists admin_audit_log_admin_idx
  on public.admin_audit_log (admin_id, created_at desc);
create index if not exists admin_audit_log_action_idx
  on public.admin_audit_log (action, created_at desc);

alter table public.admin_audit_log enable row level security;

drop policy if exists admin_audit_log_select on public.admin_audit_log;
create policy admin_audit_log_select on public.admin_audit_log
  for select to authenticated
  using (public.is_admin());

-- Aucune écriture directe : tout passe par les déclencheurs ou le RPC.
revoke insert, update, delete on public.admin_audit_log
  from authenticated, anon;
grant select on public.admin_audit_log to authenticated;

-- ---------------------------------------------------------------------------
-- 3. RPC d'audit manuel (admin uniquement) — pour les écrans Dart
-- ---------------------------------------------------------------------------
create or replace function public.journaliser_action_admin(
  p_action  text,
  p_cible   text default null,
  p_details jsonb default null
)
returns void
language plpgsql
security definer
set search_path = public
as $func$
begin
  if not public.is_admin() then
    raise exception 'RESERVE_ADMIN' using errcode = '42501';
  end if;
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (auth.uid(), p_action, p_cible, p_details);
end;
$func$;
revoke all on function public.journaliser_action_admin(text, text, jsonb)
  from public, anon;
grant execute on function public.journaliser_action_admin(text, text, jsonb)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Déclencheurs automatiques d'audit
-- ---------------------------------------------------------------------------
-- a) Tarifs / paramètres métier (app_config)
create or replace function public.audit_app_config_change()
returns trigger
language plpgsql
security definer
set search_path = public
as $func$
begin
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    auth.uid(),
    case tg_op when 'INSERT' then 'CONFIG_CREEE'
               when 'UPDATE' then 'CONFIG_MODIFIEE'
               else 'CONFIG_SUPPRIMEE' end,
    coalesce(new.key, old.key),
    jsonb_build_object(
      'ancien', case when tg_op = 'DELETE' then null else to_jsonb(old) end,
      'nouveau', case when tg_op = 'DELETE' then null else to_jsonb(new) end
    )
  );
  return coalesce(new, old);
end;
$func$;

drop trigger if exists trg_audit_app_config on public.app_config;
create trigger trg_audit_app_config
  after insert or update or delete on public.app_config
  for each row execute function public.audit_app_config_change();

-- b) Rôles admin (attribution / retrait)
create or replace function public.audit_admin_roles_change()
returns trigger
language plpgsql
security definer
set search_path = public
as $func$
begin
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    auth.uid(),
    case tg_op when 'INSERT' then 'ROLE_ADMIN_ATTRIBUE'
               when 'UPDATE' then 'ROLE_ADMIN_MODIFIE'
               else 'ROLE_ADMIN_RETIRE' end,
    coalesce(new.user_id::text, old.user_id::text),
    jsonb_build_object(
      'ancien', case when tg_op = 'DELETE' then null else to_jsonb(old) end,
      'nouveau', case when tg_op = 'DELETE' then null else to_jsonb(new) end
    )
  );
  return coalesce(new, old);
end;
$func$;

drop trigger if exists trg_audit_admin_roles on public.admin_roles;
create trigger trg_audit_admin_roles
  after insert or update or delete on public.admin_roles
  for each row execute function public.audit_admin_roles_change();

-- c) Validation des profils pro (identité, photos)
create or replace function public.audit_providers_validation()
returns trigger
language plpgsql
security definer
set search_path = public
as $func$
begin
  if (tg_op = 'UPDATE'
      and (new.statut_validation is distinct from old.statut_validation
           or new.validated_by is distinct from old.validated_by)) then
    insert into public.admin_audit_log (admin_id, action, cible, details)
    values (
      auth.uid(),
      case new.statut_validation
        when 'approved' then 'PRO_VALIDE'
        when 'rejected' then 'PRO_REJETE'
        else 'PRO_REMIS_EN_ATTENTE' end,
      new.id::text,
      jsonb_build_object(
        'ancien_statut', old.statut_validation,
        'nouveau_statut', new.statut_validation,
        'raison', new.rejection_reason
      )
    );
  end if;
  return coalesce(new, old);
end;
$func$;

drop trigger if exists trg_audit_providers_validation on public.providers;
create trigger trg_audit_providers_validation
  after update on public.providers
  for each row execute function public.audit_providers_validation();

commit;
