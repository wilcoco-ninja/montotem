-- ============================================================================
-- 20261203000003 — Socle fun_sondage (prérequis de 20261203000002)
--
--   En production, la migration 20261203000002 (policies admin + RPC
--   d'administration des sondages) échoue avec 42P01 si le référentiel
--   fun_sondage n'existe pas : la migration F-32 (20261124000001) qui le
--   crée n'y a jamais été appliquée, et son volet B/C (OTP sur rides,
--   ride_build_json) dépend de 20261123000001 (table ride_otp).
--
--   Ce script crée UNIQUEMENT le socle sondages communautaires, sans aucune
--   dépendance rides/OTP, pour débloquer 20261203000002 en production :
--
--     A. Tables fun_sondage / fun_sondage_option / fun_sondage_vote
--     B. RLS + grants (lecture connectés, écritures uniquement via RPC)
--     C. RPC sondage_actuel() / sondage_voter(uuid, uuid) — appelées par
--        lib/features/fun/data/sondage_service.dart
--     D. Amorce idempotente (un sondage actif + un en réserve)
--
--   Idempotent : create table if not exists, drop if exists avant create
--   policy, fonctions supprimées toutes surcharges confondes (42P13).
--   Compatible avec F-32 : si F-32 est appliqué ensuite, ses create table
--   if not exists et ses RPC de même signature restent des no-op cohérents.
--   Transactionnel : tout ou rien.
-- ============================================================================

begin;

-- ---------------------------------------------------------------------------
-- A. Tables des sondages communautaires
-- ---------------------------------------------------------------------------
create table if not exists public.fun_sondage (
  id         uuid primary key default gen_random_uuid(),
  question   text not null check (length(btrim(question)) between 6 and 200),
  actif      boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.fun_sondage_option (
  id         uuid primary key default gen_random_uuid(),
  sondage_id uuid not null references public.fun_sondage (id) on delete cascade,
  libelle    text not null check (length(btrim(libelle)) between 1 and 80),
  position   smallint not null default 0
);

create index if not exists fun_sondage_option_sondage_idx
  on public.fun_sondage_option (sondage_id, position);

-- Un utilisateur = un vote par sondage (modifiable : upsert côté RPC).
create table if not exists public.fun_sondage_vote (
  sondage_id uuid not null references public.fun_sondage (id) on delete cascade,
  user_id    uuid not null references public.profiles (id) on delete cascade,
  option_id  uuid not null references public.fun_sondage_option (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (sondage_id, user_id)
);

create index if not exists fun_sondage_vote_option_idx
  on public.fun_sondage_vote (option_id);

-- ---------------------------------------------------------------------------
-- B. RLS : lecture des sondages pour les connectés, votes JAMAIS en direct
-- ---------------------------------------------------------------------------
alter table public.fun_sondage         enable row level security;
alter table public.fun_sondage_option  enable row level security;
alter table public.fun_sondage_vote    enable row level security;

revoke all on public.fun_sondage         from anon, public;
revoke all on public.fun_sondage_option  from anon, public;
revoke all on public.fun_sondage_vote    from anon, public;

grant select on public.fun_sondage, public.fun_sondage_option to authenticated;

-- Aucune policy d'écriture : les votes passent uniquement par sondage_voter.
-- Aucune policy de lecture sur fun_sondage_vote : seuls les compteurs
-- agrégés par les RPC sont visibles (pas la liste des votants).

-- ---------------------------------------------------------------------------
-- C. RPC : sondage actuel (question + options + compteurs + mon vote)
-- ---------------------------------------------------------------------------
do $$
declare
  r record;
begin
  for r in
    select oid::regprocedure as fn
      from pg_proc
     where proname in ('sondage_actuel', 'sondage_voter')
       and pronamespace = 'public'::regnamespace
  loop
    execute format('drop function if exists %s', r.fn);
  end loop;
end
$$;

create or replace function public.sondage_actuel()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
as $func$
declare
  v_uid uuid := auth.uid();
  v_s   public.fun_sondage%rowtype;
begin
  if v_uid is null then
    return null;
  end if;

  -- Dernier sondage actif (l'admin en clôture un en passant actif = false).
  select * into v_s
    from public.fun_sondage
   where actif
   order by created_at desc
   limit 1;
  if not found then
    return null;
  end if;

  return jsonb_build_object(
    'id',       v_s.id,
    'question', v_s.question,
    'mon_vote', (
      select v.option_id
        from public.fun_sondage_vote v
       where v.sondage_id = v_s.id and v.user_id = v_uid
    ),
    'options', (
      select coalesce(jsonb_agg(jsonb_build_object(
                 'id',     o.id,
                 'libelle', o.libelle,
                 'voix',   (
                   select count(*) from public.fun_sondage_vote x
                    where x.option_id = o.id
                 )
               ) order by o.position, o.libelle), '[]'::jsonb)
        from public.fun_sondage_option o
       where o.sondage_id = v_s.id
    )
  );
end;
$func$;

-- ---------------------------------------------------------------------------
-- C (suite) — RPC : voter (ou changer de vote). Renvoie le sondage à jour.
-- ---------------------------------------------------------------------------
create or replace function public.sondage_voter(p_sondage uuid, p_option uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
as $func$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE' using errcode = '28000';
  end if;
  if not exists (
    select 1 from public.fun_sondage s
     where s.id = p_sondage and s.actif
  ) then
    raise exception 'SONDAGE_INTROUVABLE' using errcode = 'P0002';
  end if;
  if not exists (
    select 1 from public.fun_sondage_option o
     where o.id = p_option and o.sondage_id = p_sondage
  ) then
    raise exception 'OPTION_INVALIDE' using errcode = 'P0002';
  end if;

  insert into public.fun_sondage_vote (sondage_id, user_id, option_id)
  values (p_sondage, v_uid, p_option)
  on conflict (sondage_id, user_id)
  do update set option_id = excluded.option_id, created_at = now();

  return public.sondage_actuel();
end;
$func$;

revoke all on function public.sondage_actuel() from public, anon;
grant execute on function public.sondage_actuel() to authenticated;
revoke all on function public.sondage_voter(uuid, uuid) from public, anon;
grant execute on function public.sondage_voter(uuid, uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- D. Amorce : un sondage actif + un sondage en réserve (idempotent)
-- ---------------------------------------------------------------------------
do $seed$
declare
  v_id uuid;
begin
  if not exists (select 1 from public.fun_sondage where actif) then
    insert into public.fun_sondage (question, actif)
      values ('Le zémidjan le plus rapide de Cotonou, c''est lequel ?', true)
      returning id into v_id;
    insert into public.fun_sondage_option (sondage_id, libelle, position) values
      (v_id, 'Celui qui connaît les raccourcis', 0),
      (v_id, 'Celui qui roule doucement mais sûrement', 1),
      (v_id, 'Celui dont le moteur chante juste', 2);
  end if;

  if not exists (
    select 1 from public.fun_sondage
     where question like 'Quel est le meilleur accompa%'
  ) then
    insert into public.fun_sondage (question, actif)
      values ('Quel est le meilleur accompagnement pour un trajet long ?', false);
  end if;
end
$seed$;

commit;

-- ---------------------------------------------------------------------------
-- Contrôles (à exécuter après le commit) :
--   select tablename from pg_tables
--    where schemaname = 'public' and tablename like 'fun_sondage%';
--   select proname from pg_proc
--    where proname in ('sondage_actuel','sondage_voter');
--   select question, actif from public.fun_sondage order by created_at desc;
-- ---------------------------------------------------------------------------
