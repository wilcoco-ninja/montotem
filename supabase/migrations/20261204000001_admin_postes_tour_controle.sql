-- ============================================================================
-- 20261204000001 — SOCLE ADMIN COMPLET : postes (Rôles & Postes) + Tour de
-- Contrôle. Idempotent, transactionnel.
-- ============================================================================
-- Corrige deux écrans admin livrés contre un schéma inexistant :
--
--  1. admin_roles_screen.dart interrogeait profiles.admin_role /
--     is_super_admin / is_admin : ces colonnes N'EXISTENT PAS. Les postes
--     vivent dans public.admin_roles (user_id, level, granted_by). De plus
--     AUCUNE politique RLS d'écriture ni RPC ne permettait de créer,
--     modifier ou révoquer un poste -> l'écran restait bloqué sur
--     « Réessayer ». Cette migration :
--       - élargit admin_roles.level aux 5 postes de l'interface
--         (super_admin, finance, validator, supervisor, support) ;
--       - crée 3 RPC security definer réservées au super_admin :
--         admin_attribuer_poste / admin_modifier_poste / admin_retirer_poste
--         (garde-fous anti-lockout : jamais soi-même, jamais le dernier
--         super_admin). Le déclencheur d'audit ROLE_ADMIN_* journalise
--         automatiquement chaque changement.
--
--  2. La Tour de Contrôle dépend de tables et RPC que cette migration
--     garantit (create table if not exists / drop+create idempotent) :
--       - mission_events, mission_payments, mission_messages (016),
--       - provider_reports (018) + RPC admin_resolve_report,
--       - RPC admin_finance_summary + admin_dashboard_stats (041),
--       - table admin_audit_log + déclencheurs d'audit (F-24).
-- ============================================================================

begin;

set local search_path = public, extensions;

-- ---------------------------------------------------------------------------
-- 1. Postes : contrainte élargie aux 5 niveaux de l'interface
-- ---------------------------------------------------------------------------
alter table public.admin_roles
  drop constraint if exists admin_roles_level_check;

alter table public.admin_roles
  add constraint admin_roles_level_check
  check (level in ('super_admin', 'finance', 'validator', 'supervisor', 'support'));

-- Filet de sécurité : ces deux helpers doivent toujours exister.
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public, extensions
as $$
  select exists(select 1 from public.profiles
                where id = auth.uid() and role = 'admin')
      or exists(select 1 from public.admin_roles
                where user_id = auth.uid());
$$;

create or replace function public.is_super_admin() returns boolean
language sql stable security definer set search_path = public, extensions
as $$
  select exists(select 1 from public.admin_roles
                where user_id = auth.uid() and level = 'super_admin');
$$;

grant execute on function public.is_admin() to authenticated;
grant execute on function public.is_super_admin() to authenticated;

-- ---------------------------------------------------------------------------
-- 2. RPC de gestion des postes (super_admin uniquement)
-- ---------------------------------------------------------------------------

-- Qui peut gérer les postes ? Le super_admin désigné, OU le compte
-- « bootstrap » : le premier admin promu manuellement (profiles.role='admin')
-- qui n'a encore aucune ligne dans admin_roles — aucune RPC n'existait avant
-- cette migration pour lui en créer une. Sans ce pont, le propriétaire serait
-- bloqué par son propre garde-fou.
create or replace function public.admin_peut_gerer_postes() returns boolean
language sql stable security definer set search_path = public, extensions
as $$
  select public.is_super_admin()
      or (
        exists (select 1 from public.profiles
                 where id = auth.uid() and role = 'admin')
        and not exists (select 1 from public.admin_roles
                         where user_id = auth.uid())
      );
$$;

grant execute on function public.admin_peut_gerer_postes() to authenticated;

-- Attribuer un poste à un compte existant (recherche par e-mail).
create or replace function public.admin_attribuer_poste(
  p_email text,
  p_level text
) returns uuid
language plpgsql security definer set search_path = public, extensions
as $func$
declare
  v_uid   uuid;
  v_email text := lower(btrim(p_email));
begin
  if not public.admin_peut_gerer_postes() then
    raise exception 'SEUL_LE_SUPER_ADMIN_PEUT_GERER_LES_POSTES'
      using errcode = '42501';
  end if;
  if p_level not in ('super_admin', 'finance', 'validator', 'supervisor', 'support') then
    raise exception 'POSTE_INVALIDE' using errcode = '22023';
  end if;
  if v_email is null or v_email = '' then
    raise exception 'EMAIL_REQUIS' using errcode = '22023';
  end if;

  select id into v_uid from public.profiles where lower(email) = v_email;
  if v_uid is null then
    raise exception 'COMPTE_INTROUVABLE : aucun profil MonTotem avec cet e-mail'
      using errcode = 'P0002';
  end if;

  insert into public.admin_roles (user_id, level, granted_by)
  values (v_uid, p_level, auth.uid())
  on conflict (user_id) do update
    set level      = excluded.level,
        granted_by = excluded.granted_by;

  update public.profiles set role = 'admin', updated_at = now()
   where id = v_uid;

  return v_uid;
end;
$func$;

-- Modifier un poste (niveau) et la fiche de l'agent (prénom, nom, téléphone).
create or replace function public.admin_modifier_poste(
  p_user_id uuid,
  p_level   text,
  p_prenom  text default null,
  p_nom     text default null,
  p_tel     text default null
) returns void
language plpgsql security definer set search_path = public, extensions
as $func$
begin
  if not public.admin_peut_gerer_postes() then
    raise exception 'SEUL_LE_SUPER_ADMIN_PEUT_GERER_LES_POSTES'
      using errcode = '42501';
  end if;
  if p_level not in ('super_admin', 'finance', 'validator', 'supervisor', 'support') then
    raise exception 'POSTE_INVALIDE' using errcode = '22023';
  end if;

  -- Garde-fou : ne pas retirer le dernier super_admin.
  if p_level <> 'super_admin'
     and exists (select 1 from public.admin_roles
                  where user_id = p_user_id and level = 'super_admin')
     and (select count(*) from public.admin_roles where level = 'super_admin') <= 1 then
    raise exception 'DERNIER_SUPER_ADMIN : attribuez d''abord un autre super_admin'
      using errcode = 'P0001';
  end if;

  insert into public.admin_roles (user_id, level, granted_by)
  values (p_user_id, p_level, auth.uid())
  on conflict (user_id) do update
    set level      = excluded.level,
        granted_by = excluded.granted_by;

  update public.profiles
     set updated_at = now(),
         first_name = coalesce(nullif(btrim(p_prenom), ''), first_name),
         last_name  = coalesce(nullif(btrim(p_nom), ''), last_name),
         phone      = coalesce(nullif(btrim(p_tel), ''), phone)
   where id = p_user_id;

  if not found then
    raise exception 'PROFIL_INTROUVABLE' using errcode = 'P0002';
  end if;
end;
$func$;

-- Retirer un poste (révocation de l'accès console admin).
create or replace function public.admin_retirer_poste(p_user_id uuid)
returns void
language plpgsql security definer set search_path = public, extensions
as $func$
begin
  if not public.admin_peut_gerer_postes() then
    raise exception 'SEUL_LE_SUPER_ADMIN_PEUT_GERER_LES_POSTES'
      using errcode = '42501';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'AUTO_REVOCATION_INTERDITE' using errcode = 'P0001';
  end if;

  -- Garde-fou : ne pas retirer le dernier super_admin.
  if exists (select 1 from public.admin_roles
              where user_id = p_user_id and level = 'super_admin')
     and (select count(*) from public.admin_roles where level = 'super_admin') <= 1 then
    raise exception 'DERNIER_SUPER_ADMIN : attribuez d''abord un autre super_admin'
      using errcode = 'P0001';
  end if;

  delete from public.admin_roles where user_id = p_user_id;

  -- Rétrograde le rôle seulement s'il ne reste aucun poste pour ce compte.
  if not exists (select 1 from public.admin_roles where user_id = p_user_id) then
    update public.profiles set role = 'client', updated_at = now()
     where id = p_user_id and role = 'admin';
  end if;
end;
$func$;

revoke all on function
  public.admin_attribuer_poste(text, text),
  public.admin_modifier_poste(uuid, text, text, text, text),
  public.admin_retirer_poste(uuid)
  from public, anon;
grant execute on function
  public.admin_attribuer_poste(text, text),
  public.admin_modifier_poste(uuid, text, text, text, text),
  public.admin_retirer_poste(uuid)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Socle Tour de Contrôle : sous-tables de mission (create if not exists)
-- ---------------------------------------------------------------------------
create table if not exists public.mission_events (
  id         bigint generated always as identity primary key,
  mission_id uuid not null references public.missions(id) on delete cascade,
  actor_id   uuid references public.profiles(id) on delete set null,
  kind       text not null,
  payload    jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists idx_mission_events_mission
  on public.mission_events (mission_id, created_at);

create table if not exists public.mission_payments (
  id            uuid primary key default gen_random_uuid(),
  mission_id    uuid not null references public.missions(id) on delete cascade,
  kind          text not null check (kind in ('trajet','reparation')),
  amount_fcfa   integer not null check (amount_fcfa > 0),
  operateur     text not null check (operateur in ('mtn','moov','celtiis','especes')),
  payer_phone   text,
  reference     text,
  confirmed_at  timestamptz,
  rejected_at   timestamptz,
  reject_reason text,
  created_at    timestamptz not null default now()
);
create index if not exists idx_mission_payments_mission
  on public.mission_payments (mission_id, created_at);

create table if not exists public.mission_messages (
  id         uuid primary key default gen_random_uuid(),
  mission_id uuid not null references public.missions(id) on delete cascade,
  sender_id  uuid not null references public.profiles(id) on delete cascade,
  body       text not null check (char_length(btrim(body)) between 1 and 500),
  created_at timestamptz not null default now()
);
create index if not exists idx_mission_messages_mission
  on public.mission_messages (mission_id, created_at);

create table if not exists public.provider_reports (
  id          uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  provider_id uuid not null references public.providers(id) on delete cascade,
  mission_id  uuid references public.missions(id) on delete set null,
  motif       text not null,
  details     text,
  status      text not null default 'open'
              check (status in ('open','reviewing','resolved','dismissed')),
  admin_note  text,
  resolved_by uuid references public.profiles(id),
  resolved_at timestamptz,
  created_at  timestamptz not null default now()
);
create index if not exists idx_reports_status
  on public.provider_reports (status, created_at desc);
create index if not exists idx_reports_provider
  on public.provider_reports (provider_id, created_at desc);

-- RLS : lecture console admin (politiques dédiées, sans toucher à 050).
alter table public.mission_events    enable row level security;
alter table public.mission_payments  enable row level security;
alter table public.mission_messages  enable row level security;
alter table public.provider_reports  enable row level security;

drop policy if exists mc_events_admin_select on public.mission_events;
create policy mc_events_admin_select on public.mission_events
  for select to authenticated using (public.is_admin());

drop policy if exists mc_payments_admin_select on public.mission_payments;
create policy mc_payments_admin_select on public.mission_payments
  for select to authenticated using (public.is_admin());

drop policy if exists mc_messages_admin_select on public.mission_messages;
create policy mc_messages_admin_select on public.mission_messages
  for select to authenticated using (public.is_admin());

drop policy if exists mc_reports_admin_select on public.provider_reports;
create policy mc_reports_admin_select on public.provider_reports
  for select to authenticated using (public.is_admin());

grant select on public.mission_events, public.mission_payments,
  public.mission_messages, public.provider_reports to authenticated;

-- ---------------------------------------------------------------------------
-- 4. RPC finances + signalements (041, recréées idem potentes)
-- ---------------------------------------------------------------------------
drop function if exists public.admin_finance_summary(integer);
drop function if exists public.admin_resolve_report(uuid, text, text, boolean);
drop function if exists public.admin_dashboard_stats();

create or replace function public.admin_dashboard_stats()
returns jsonb
language plpgsql stable security definer set search_path = public, extensions
as $$
begin
  if not public.is_admin() then
    raise exception 'INTERDIT' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'total_users',        (select count(*) from public.profiles where role <> 'admin'),
    'total_providers',    (select count(*) from public.providers where statut_validation = 'approved'),
    'pending_providers',  (select count(*) from public.providers where statut_validation = 'pending'),
    'pending_payments',   (select count(*) from public.wallet_topup_requests
                            where statut = 'awaiting_validation'),
    'active_requests',    (select count(*) from public.missions
                            where status in ('pending','accepted','arrived','working'))
                          + (select count(*) from public.rides
                            where status in ('requested','accepted','arrived','in_progress')),
    'completed_requests', (select count(*) from public.missions where status = 'completed')
                          + (select count(*) from public.rides where status = 'completed'),
    'open_reports',       (select count(*) from public.provider_reports
                            where status in ('open','reviewing')),
    'revenue_30d_fcfa',   coalesce((
        select -sum(amount_fcfa) from public.wallet_transactions
         where kind in ('commission_cash','commission_momo','commission_travel')
           and created_at > now() - interval '30 days'), 0)
  );
end;
$$;
grant execute on function public.admin_dashboard_stats() to authenticated;

create or replace function public.admin_finance_summary(p_days integer default 30)
returns jsonb
language plpgsql stable security definer set search_path = public, extensions
as $$
declare
  v_days  integer := greatest(1, least(coalesce(p_days, 30), 365));
  v_from  timestamptz := now() - make_interval(days => v_days);
  v_out   jsonb;
begin
  if not public.is_admin() then
    raise exception 'INTERDIT' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'series', coalesce((
      select jsonb_agg(jsonb_build_object(
        'day', to_char(d, 'DD/MM'), 'income', coalesce(s, 0)) order by d)
        from (
          select date_trunc('day', g)::date as d,
                 (select coalesce(-sum(amount_fcfa), 0)
                    from public.wallet_transactions t
                   where t.kind in ('commission_cash','commission_momo','commission_travel')
                     and t.created_at::date = g::date) as s
            from generate_series(v_from::date, now()::date, interval '1 day') g
        ) x
    ), '[]'::jsonb),
    'commission_ride_zemidjan',           coalesce((select -sum(amount_fcfa)
        from public.wallet_transactions
       where kind in ('commission_cash','commission_momo')
         and note like '%ride_zemidjan%'
         and created_at > v_from), 0),
    'commission_ride_tricycle_passenger', coalesce((select -sum(amount_fcfa)
        from public.wallet_transactions
       where kind in ('commission_cash','commission_momo')
         and note like '%ride_tricycle_passenger%'
         and created_at > v_from), 0),
    'commission_ride_tricycle_fret',      coalesce((select -sum(amount_fcfa)
        from public.wallet_transactions
       where kind in ('commission_cash','commission_momo')
         and note like '%ride_tricycle_fret%'
         and created_at > v_from), 0),
    'commission_mission_total',           coalesce((select -sum(amount_fcfa)
        from public.wallet_transactions
       where kind = 'commission_travel'
         and created_at > v_from), 0),
    'rides_completed',   (select count(*) from public.rides
                          where status = 'completed' and completed_at > v_from),
    'rides_volume_fcfa', coalesce((select sum(final_fare_fcfa) from public.rides
                                  where status = 'completed' and completed_at > v_from), 0),
    'missions_completed',(select count(*) from public.missions
                          where status = 'completed' and work_ended_at > v_from),
    'missions_total',    (select count(*) from public.missions where created_at > v_from),
    'wallet_debt_fcfa',  coalesce((select sum(-balance_fcfa) from public.wallets
                                    where balance_fcfa < 0), 0),
    'providers_blocked', (select count(*) from public.wallets where blocked)
  ) into v_out;
  return v_out;
end;
$$;
grant execute on function public.admin_finance_summary(integer) to authenticated;

create or replace function public.admin_resolve_report(
  p_report uuid, p_status text, p_note text default null, p_suspend boolean default false
) returns void
language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_r public.provider_reports%rowtype;
begin
  if not public.is_admin() then
    raise exception 'INTERDIT' using errcode = '42501';
  end if;
  if p_status not in ('reviewing','resolved','dismissed') then
    raise exception 'STATUT_INVALIDE' using errcode = '22023';
  end if;
  select * into v_r from public.provider_reports where id = p_report for update;
  if not found then
    raise exception 'INTROUVABLE' using errcode = 'P0002';
  end if;
  update public.provider_reports
     set status = p_status,
         admin_note = left(nullif(btrim(p_note), ''), 1000),
         resolved_by = case when p_status = 'resolved' then auth.uid() else resolved_by end,
         resolved_at = case when p_status = 'resolved' then now() else resolved_at end
   where id = p_report;
  if p_suspend then
    update public.profiles set is_suspended = true where id = v_r.provider_id;
  end if;
end;
$$;
grant execute on function public.admin_resolve_report(uuid, text, text, boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- 5. Journal d'audit (F-24) + déclencheurs, idempotents
-- ---------------------------------------------------------------------------
create table if not exists public.admin_audit_log (
  id         bigint generated always as identity primary key,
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

commit;

-- ---------------------------------------------------------------------------
-- Contrôles (à exécuter séparément dans l'éditeur SQL)
-- ---------------------------------------------------------------------------
-- select proname from pg_proc where proname in
--   ('admin_attribuer_poste','admin_modifier_poste','admin_retirer_poste',
--    'admin_finance_summary','admin_resolve_report','admin_dashboard_stats');
-- select conname from pg_constraint
--  where conrelid = 'public.admin_roles'::regclass and conname = 'admin_roles_level_check';
-- select count(*) from public.admin_audit_log;
