-- ============================================================================
-- MonTotem — F-32 : DIVERTISSEMENT D'ATTENTE + VÉRIFICATION DU CONDUCTEUR
-- ============================================================================
-- Item 4 de la série UX. Deux volets :
--
--   A. SONDAGES COMMUNAUTAIRES (mini-sondages interactifs pendant l'attente)
--      3 tables (sondage, options, votes) + 2 RPC (lire le sondage actif,
--      voter / changer de vote). Un utilisateur = un vote par sondage,
--      modifiable. Les compteurs ne sont lisibles QUE par les RPC
--      (aucun grant direct sur les votes). Anon : rien.
--
--   B. CODE DE SÉCURITÉ + VÉRIFICATION DU CONDUCTEUR (item 4, transition
--      à moins de 100 m) :
--      - colonnes otp_code / otp_expires_at sur rides (additives) ;
--      - trigger : le code à 6 chiffres est généré côté serveur au moment
--        où la course passe de 'requested' à 'accepted' — jamais transmis
--        au client par un autre chemin que ride_build_json, jamais lisible
--        en direct ;
--      - ride_build_json enrichi de 4 clés : provider_photo (avatar du
--        conducteur), provider_plaque (véhicule déclaré le plus récent),
--        otp_code + otp_expires_at (client, conducteur et admin uniquement,
--        course active). Les signatures et champs existants sont conservés
--        à l'identique (version « rides_tracking » 20261108000027).
--
-- Idempotent. Exécution : Supabase SQL Editor.
-- ============================================================================

begin;

-- ---------------------------------------------------------------------------
-- A.1 — Tables des sondages communautaires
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
-- A.2 — RLS : lecture des sondages pour les connectés, votes JAMAIS en direct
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
-- A.3 — RPC : sondage actuel (question + options + compteurs + mon vote)
-- ---------------------------------------------------------------------------
create or replace function public.sondage_actuel()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $func$
declare
  v_uid uuid := auth.uid();
  v_s   public.fun_sondage%rowtype;
begin
  if v_uid is null then
    return null;
  end if;

  -- Dernier sondage actif (l'admin en clôt un en passant actif = false).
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
-- A.4 — RPC : voter (ou changer de vote). Renvoie le sondage à jour.
-- ---------------------------------------------------------------------------
create or replace function public.sondage_voter(p_sondage uuid, p_option uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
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
-- A.5 — Amorce : un sondage actif + un sondage en réserve (idempotent)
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
end $seed$;

-- ---------------------------------------------------------------------------
-- B.1 — Colonnes du code de sécurité sur rides (additives, idempotent)
-- ---------------------------------------------------------------------------
alter table public.rides add column if not exists otp_code      text;
alter table public.rides add column if not exists otp_expires_at timestamptz;

-- ---------------------------------------------------------------------------
-- B.2 — Trigger : code à 6 chiffres généré à l'ACCEPTATION, côté serveur.
--       Le client ne l'affiche qu'à partir de ride_build_json (B.3) —
--       il n'est jamais lisible en direct sur la table.
-- ---------------------------------------------------------------------------
create or replace function public.ride_genere_otp()
returns trigger
language plpgsql
security definer
set search_path = public
as $func$
begin
  if new.status = 'accepted' and old.status = 'requested'
     and coalesce(new.otp_code, '') = '' then
    new.otp_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
    new.otp_expires_at := now() + interval '3 hours';
  end if;
  -- Course annulée : le code n'a plus de raison d'exister.
  if new.status = 'cancelled' then
    new.otp_code := null;
    new.otp_expires_at := null;
  end if;
  return new;
end;
$func$;

drop trigger if exists trg_rides_otp on public.rides;
create trigger trg_rides_otp
  before update of status on public.rides
  for each row execute function public.ride_genere_otp();

-- ---------------------------------------------------------------------------
-- B.3 — ride_build_json enrichi (photo, plaque, code de sécurité).
--       Reprend à l'identique la version « rides_tracking » (20261108000027)
--       et ajoute 4 clés. Signature inchangée : my_rides, ride_details et
--       l'historique continuent de fonctionner sans modification.
-- ---------------------------------------------------------------------------
create or replace function public.ride_build_json(
  r        public.rides,
  p_viewer uuid,
  p_admin  boolean
) returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_reveal      boolean := p_admin or r.status in ('accepted', 'arrived', 'in_progress', 'completed');
  v_is_client   boolean := (p_viewer = r.client_id);
  v_is_provider boolean := (p_viewer = r.provider_id);
  v_cl    public.profiles%rowtype;
  v_pf    public.profiles%rowtype;
  v_pv    public.providers%rowtype;
  v_cname text;
  v_pname text;
  v_momo  jsonb := null;
  v_photo  text;
  v_plaque text;
begin
  select * into v_cl from public.profiles  where id = r.client_id;
  select * into v_pf from public.profiles  where id = r.provider_id;
  select * into v_pv from public.providers where id = r.provider_id;

  v_cname := coalesce(
    nullif(btrim(coalesce(v_cl.first_name, '') || ' ' || coalesce(v_cl.last_name, '')), ''),
    'Client');
  v_pname := coalesce(
    nullif(btrim(v_pv.business_name), ''),
    nullif(btrim(coalesce(v_pf.first_name, '') || ' ' || coalesce(v_pf.last_name, '')), ''),
    'Conducteur');

  -- Numéro MoMo du conducteur : uniquement pour le client, après acceptation,
  -- et seulement s'il correspond à l'opérateur choisi.
  if v_reveal
     and r.payment_method <> 'cash'
     and v_pv.momo_numero is not null
     and v_pv.momo_operateur = r.payment_method
     and (p_admin or v_is_client) then
    v_momo := jsonb_build_object(
      'operateur', v_pv.momo_operateur,
      'numero',    v_pv.momo_numero,
      'titulaire', v_pv.momo_titulaire);
  end if;

  -- Vérification (item 4) : photo de profil + plaque du véhicule déclaré le
  -- plus récent, révélées au client (ou à l'admin) après acceptation.
  if v_reveal and (p_admin or v_is_client) then
    v_photo := v_pf.photo_profil_url;
    select v.plaque into v_plaque
      from public.vehicles v
     where v.owner_id = r.provider_id
     order by v.created_at desc
     limit 1;
  end if;

  return jsonb_build_object(
    'id',              r.id,
    'status',          r.status,
    'service_kind',    r.service_kind,
    'payment_method',  r.payment_method,
    'client_id',       r.client_id,
    'provider_id',     r.provider_id,
    'fare_fcfa',       r.fare_fcfa,
    'final_fare_fcfa', r.final_fare_fcfa,
    'commission_fcfa', case when p_admin or v_is_provider then r.commission_fcfa else null end,
    'distance_m',      r.distance_m,
    'pickup_lat',      st_y(r.pickup::geometry),
    'pickup_lng',      st_x(r.pickup::geometry),
    'dropoff_lat',     st_y(r.dropoff::geometry),
    'dropoff_lng',     st_x(r.dropoff::geometry),
    'pickup_address',  r.pickup_address,
    'dropoff_address', r.dropoff_address,
    'provider_lat',    r.provider_lat,
    'provider_lng',    r.provider_lng,
    'provider_pos_at', r.provider_pos_at,
    'accepted_at',     r.accepted_at,
    'arrived_at',      r.arrived_at,
    'started_at',      r.started_at,
    'completed_at',    r.completed_at,
    'cancelled_at',    r.cancelled_at,
    'cancel_reason',   r.cancel_reason,
    'created_at',      r.created_at,
    'client_name',     v_cname,
    'provider_name',   case when r.provider_id is null then null else v_pname end,
    'client_phone',    case when v_reveal and (p_admin or v_is_provider) then v_cl.phone else null end,
    'provider_phone',  case when v_reveal and (p_admin or v_is_client)   then v_pf.phone else null end,
    'provider_momo',   v_momo,
    'provider_photo',  case when v_reveal and (p_admin or v_is_client) then v_photo else null end,
    'provider_plaque', case when v_reveal and (p_admin or v_is_client) then v_plaque else null end,
    'otp_code',        case when v_reveal and (p_admin or v_is_client or v_is_provider) then r.otp_code else null end,
    'otp_expires_at',  case when v_reveal and (p_admin or v_is_client or v_is_provider) then r.otp_expires_at else null end
  );
end;
$$;

commit;

-- ╌╌ Contrôles (à exécuter après le script) ╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌
-- select public.sondage_actuel();
--   attendu : le sondage actif avec ses 3 options et voix = 0.
-- select id, otp_code, otp_expires_at from public.rides where status = 'accepted' limit 5;
--   attendu : des codes à 6 chiffres sur les courses acceptées APRÈS le script
--   (les courses déjà acceptées avant n'en ont pas : demander au conducteur
--   d'annuler/reprendre, ou insérer un code à la main pour les tests).
-- select jsonb_build_object('photo', 'provider_photo', 'plaque', 'x') ;
--   (vérification manuelle : ride_details d'une course acceptée doit
--   contenir provider_photo / provider_plaque / otp_code côté client.)
