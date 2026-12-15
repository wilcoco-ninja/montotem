begin;

set local search_path = public, extensions;

create or replace function public.providers_guard_available()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.disponible and not coalesce(old.disponible, false) then
    if new.statut_validation is distinct from 'approved' then
      raise exception 'PRESTATAIRE_NON_VALIDE' using errcode = 'P0001';
    end if;
    if exists (
      select 1
        from public.profiles p
       where p.id = new.id
         and p.is_suspended
    ) then
      raise exception 'COMPTE_SUSPENDU' using errcode = 'P0001';
    end if;
    if exists (
      select 1
        from public.wallets w
       where w.provider_id = new.id
         and w.blocked
    ) then
      raise exception 'WALLET_BLOQUE' using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_providers_guard_available on public.providers;
create trigger trg_providers_guard_available
  before update of disponible on public.providers
  for each row execute function public.providers_guard_available();

create or replace function public.guard_blocked_provider()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_accepting boolean;
begin
  v_accepting := tg_op = 'INSERT';
  if tg_op = 'UPDATE' then
    v_accepting := old.status is distinct from new.status
      or old.provider_id is distinct from new.provider_id;
  end if;

  if v_accepting
     and new.status = 'accepted'
     and new.provider_id is not null
     and exists (
       select 1
         from public.wallets w
        where w.provider_id = new.provider_id
          and w.blocked
     ) then
    raise exception 'WALLET_BLOQUE' using errcode = 'P0001';
  end if;
  if v_accepting
     and new.status = 'accepted'
     and new.provider_id is not null
     and exists (
       select 1
         from public.profiles p
        where p.id = new.provider_id
          and p.is_suspended
     ) then
    raise exception 'COMPTE_SUSPENDU' using errcode = 'P0001';
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_rides_guard_blocked on public.rides;
create trigger trg_rides_guard_blocked
  before insert or update of status, provider_id on public.rides
  for each row execute function public.guard_blocked_provider();

do $migration$
begin
  if to_regclass('public.missions') is not null then
    drop trigger if exists trg_missions_guard_blocked on public.missions;
    create trigger trg_missions_guard_blocked
      before insert or update of status, provider_id on public.missions
      for each row execute function public.guard_blocked_provider();
  end if;
end;
$migration$;

create or replace function public.wallets_after_block_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.blocked and not old.blocked then
    update public.providers
       set disponible = false
     where id = new.provider_id;
    perform public.safe_notify(
      new.provider_id,
      'wallet_blocked',
      'Compte bloqué',
      'Votre solde est inférieur au seuil autorisé. Rechargez votre wallet pour reprendre les courses.',
      jsonb_build_object('balance_fcfa', new.balance_fcfa)
    );
  elsif old.blocked and not new.blocked then
    perform public.safe_notify(
      new.provider_id,
      'wallet_unblocked',
      'Compte débloqué',
      'Votre wallet est de nouveau à jour. Vous pouvez reprendre les courses.',
      jsonb_build_object('balance_fcfa', new.balance_fcfa)
    );
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_wallets_after_block_change on public.wallets;
create trigger trg_wallets_after_block_change
  after update of blocked on public.wallets
  for each row execute function public.wallets_after_block_change();

create or replace function public.definir_disponibilite(
  p_disponible boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_statut text;
begin
  if v_uid is null then
    raise exception 'NON_AUTHENTIFIE' using errcode = '42501';
  end if;
  if p_disponible is null then
    raise exception 'DISPONIBILITE_INVALIDE' using errcode = '22023';
  end if;

  select p.statut_validation
    into v_statut
    from public.providers p
   where p.id = v_uid
   for update;
  if not found then
    raise exception 'PROVIDER_INCONNU' using errcode = '22023';
  end if;

  if p_disponible then
    if v_statut is distinct from 'approved' then
      raise exception 'PRESTATAIRE_NON_VALIDE' using errcode = 'P0001';
    end if;
    if exists (
      select 1
        from public.profiles p
       where p.id = v_uid
         and p.is_suspended
    ) then
      raise exception 'COMPTE_SUSPENDU' using errcode = 'P0001';
    end if;
    if exists (
      select 1
        from public.wallets w
       where w.provider_id = v_uid
         and w.blocked
    ) then
      raise exception 'WALLET_BLOQUE' using errcode = 'P0001';
    end if;
  end if;

  update public.providers
     set disponible = p_disponible
   where id = v_uid;
end;
$function$;

revoke all on function public.definir_disponibilite(boolean)
  from public, anon, authenticated;
grant execute on function public.definir_disponibilite(boolean)
  to authenticated;

alter table public.app_config enable row level security;
drop policy if exists app_config_read on public.app_config;
create policy app_config_read on public.app_config
  for select to authenticated
  using (true);
revoke select on public.app_config from public, anon;
grant select on public.app_config to authenticated;

alter table public.mission_events
  alter column mission_id drop not null;
alter table public.mission_events
  add column if not exists sos_intervention_id uuid
  references public.sos_interventions (id) on delete cascade;
create index if not exists idx_mission_events_sos
  on public.mission_events (sos_intervention_id, created_at);

create table if not exists public.sos_reviews (
  id              uuid primary key default gen_random_uuid(),
  intervention_id uuid not null unique
    references public.sos_interventions (id) on delete cascade,
  client_id       uuid not null
    references public.profiles (id) on delete cascade,
  prestataire_id  uuid not null
    references public.providers (id) on delete cascade,
  stars           integer not null check (stars between 1 and 5),
  comment         text,
  created_at      timestamptz not null default now()
);

create index if not exists idx_sos_reviews_prestataire
  on public.sos_reviews (prestataire_id, created_at desc);
alter table public.sos_reviews enable row level security;
revoke all on public.sos_reviews
  from public, anon, authenticated;
grant select on public.sos_reviews to authenticated;
drop policy if exists sos_reviews_lecture on public.sos_reviews;
create policy sos_reviews_lecture on public.sos_reviews
  for select to authenticated
  using (
    public.is_admin()
    or client_id = (select auth.uid())
    or prestataire_id = (select auth.uid())
  );

alter table public.sos_interventions enable row level security;
revoke insert, update, delete, truncate on public.sos_interventions
  from public, anon, authenticated;
grant select, insert on public.sos_interventions to authenticated;

drop policy if exists sos_interventions_proprietaire
  on public.sos_interventions;
create policy sos_interventions_proprietaire
  on public.sos_interventions
  for insert to authenticated
  with check (client_id = (select auth.uid()));

drop policy if exists sos_interventions_lecture
  on public.sos_interventions;
create policy sos_interventions_lecture
  on public.sos_interventions
  for select to authenticated
  using (client_id = (select auth.uid()));

drop policy if exists sos_interventions_prestataire
  on public.sos_interventions;
create policy sos_interventions_prestataire
  on public.sos_interventions
  for select to authenticated
  using (prestataire_id = (select auth.uid()));

drop policy if exists sos_interventions_annulation
  on public.sos_interventions;
drop policy if exists sos_interventions_admin
  on public.sos_interventions;
create policy sos_interventions_admin
  on public.sos_interventions
  for select to authenticated
  using (public.is_admin());

alter table public.provider_skill_codes enable row level security;
drop policy if exists provider_skill_codes_admin
  on public.provider_skill_codes;
create policy provider_skill_codes_admin
  on public.provider_skill_codes
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

alter table public.mission_events enable row level security;
revoke insert, update, delete, truncate on public.mission_events
  from public, anon, authenticated;
drop policy if exists mission_events_select on public.mission_events;
create policy mission_events_select on public.mission_events
  for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1
        from public.missions m
       where m.id = public.mission_events.mission_id
         and (m.client_id = (select auth.uid())
              or m.provider_id = (select auth.uid()))
    )
    or exists (
      select 1
        from public.sos_interventions si
       where si.id = public.mission_events.sos_intervention_id
         and (si.client_id = (select auth.uid())
              or si.prestataire_id = (select auth.uid()))
    )
  );

do $migration$
declare
  v_table text;
  v_policy text;
begin
  for v_table, v_policy in
    select * from (values
      ('sos_niveaux_securite', 'sos_niveaux_lecture'),
      ('sos_vehicules', 'sos_vehicules_lecture'),
      ('sos_habilitations', 'sos_habilitations_lecture'),
      ('sos_competences', 'sos_competences_lecture'),
      ('sos_services', 'sos_services_lecture'),
      ('sos_pannes', 'sos_pannes_lecture'),
      ('sos_panne_vehicules', 'sos_panne_vehicules_lecture'),
      ('sos_panne_competences', 'sos_panne_comp_lecture'),
      ('sos_panne_services', 'sos_panne_services_lecture')
    ) as policies(table_name, policy_name)
  loop
    if to_regclass('public.' || v_table) is not null then
      execute format(
        'alter table public.%I enable row level security',
        v_table
      );
      execute format(
        'drop policy if exists %I on public.%I',
        v_policy,
        v_table
      );
      execute format(
        'create policy %I on public.%I for select using (true)',
        v_policy,
        v_table
      );
    end if;
  end loop;
end;
$migration$;

commit;
