-- ============================================================================
-- MONTOTEM — 20261108000000 : JOURNAL D'AUDIT ADMIN (miroir F-24)
-- ============================================================================
-- La table admin_audit_log était jusqu'ici créée uniquement par le script
-- manuel F-24 (supabase/scripts/F-24_rbac_audit_admin.sql) exécuté en
-- production via l'éditeur SQL. Or les migrations suivantes (référentiel
-- véhicules 20261108000001, outillage, r6/r7, partenaires…) créent des
-- déclencheurs et des RPC qui écrivent dans cette table : en base FRAÎCHE
-- (ci.yml, supabase db reset) elle n'existait pas -> SQLSTATE 42P01.
--
-- Ce fichier miroir est strictement idempotent (create table if not exists,
-- drop/create policy, revoke/grant) : l'exécuter sur une base où F-24 est
-- déjà passé est un no-op qui conserve la structure existante.
--
-- Sécurité (règles audit) :
--   - RLS activée : lecture réservée à is_admin() ;
--   - aucune écriture directe anon/authenticated (revoke) : tout passe par
--     les déclencheurs security definer ou le RPC journaliser_action_admin ;
--   - admin_id nullable = action système (migration / éditeur SQL).
-- ============================================================================

begin;

set local search_path = public, extensions;

-- ---------------------------------------------------------------------------
-- 1. Table du journal d'audit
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
-- 2. RPC d'audit manuel (admin uniquement) — pour les écrans Dart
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

commit;
