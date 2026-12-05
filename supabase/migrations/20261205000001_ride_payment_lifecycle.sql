-- ============================================================================
-- 20261205000001 — CYCLE DE VIE PAIEMENT DES COURSES (Lot A1)
-- Machine a etats stricte + double confirmation conducteur/client
-- ============================================================================
-- Nouvelle chaine d'etats de public.rides :
--   requested -> accepted -> en_route_pickup -> in_progress
--             -> awaiting_payment -> completed
--   + cancelled (annulation) et disputed (litige, lot B) hors chaine.
--
-- DECISIONS DE NOMMAGE (conflits avec l'existant tranches et documentes) :
--   1. arrived_at EXISTE DEJA sur rides (arrivee au point de depart, posee par
--      ride_action 'arrived'). Il est CONSERVE tel quel. L'arrivee a
--      DESTINATION (declencheur de la facture) est une NOUVELLE colonne :
--      destination_arrived_at.
--   2. payment_method EXISTE DEJA (cash/mtn/moov/celtiis ; contrat
--      create_ride + ride_action + RideModel Dart). Il est CONSERVE : c'est le
--      mode choisi a la commande. La methode reellement encaissee par le
--      conducteur est une NOUVELLE colonne paid_method (cash|momo|null) —
--      l'equivalent du « payment_method CASH|MOMO|NULL » de la spec.
--   3. L'etat initial 'requested' est CONSERVE (create_ride l'ecrit et la
--      garde rides_guard_one_active le filtre) : la chaine stricte demarre a
--      l'acceptation. 'disputed' est ajoute a la contrainte des maintenant
--      (transitions : lot B).
--   4. Donnees existantes migrées : status 'arrived' -> 'en_route_pickup'
--      (phase prise en charge au depart), 'verifying' -> 'awaiting_payment'
--      (fin de course en attente de confirmation/paiement).
--   5. fare_quoted : verrouille a l'acceptation (copie de fare_fcfa) et au
--      passage awaiting_payment ; la hausse eventuelle reste encadree par
--      ride_action 'complete' (+50 % max, inchange).
--   6. Code OTP a 6 chiffres : ride_confirm_otp opere desormais depuis
--      'awaiting_payment' ; un code correct vaut DOUBLE confirmation (le code
--      n'est detenu que par le client, qui le remet au conducteur) — le flux
--      Dart existant « Terminer la course » reste fonctionnel sans regression.
--   7. Delai de grace : cle app_config 'paiement_grace_min' (minutes, repli
--      10). Cloture automatique si momo_paid_at IS NOT NULL et grace ecoulee,
--      meme sans confirmation client.
--
-- Contenu :
--   1. Colonnes de suivi/paiement + fare_quoted (retro-rempli).
--   2. Recalage de la contrainte de statut + migration des donnees.
--   3. ride_action (accept/en_route/arrived/start/complete/cancel).
--   4. ride_confirm_otp (depuis awaiting_payment, double confirmation).
--   5. ride_build_json (nouveaux statuts + nouvelles colonnes exposees).
--   6. rides_guard_one_active (statuts actifs + awaiting_payment > 2 h).
--   7. update_ride_provider_position (statuts actifs de prise en charge).
--   8. create_ride (gardes sur les nouveaux statuts).
--   9. clore_ride_si_paye : cloture automatique security definer.
--  10. RPC : driver_mark_arrived, driver_confirm_payment, client_confirm_payment.
--  11. Semis app_config 'paiement_grace_min'.
--  12. Droits d'execution + controles finaux.
--
-- Prerequis : 017, 20261108000027 (r7-tracking), 20261123000001 (script16),
-- 20261124000001 (f32 — version courante de ride_build_json),
-- 20261204000002 (app_config). Idempotent.
-- Dart : ride_model.dart, machine_etats.dart (labels des nouveaux etats).
-- ============================================================================

begin;

set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. Colonnes de suivi & paiement
-- -----------------------------------------------------------------------------
alter table public.rides add column if not exists fare_quoted             integer;
alter table public.rides add column if not exists destination_arrived_at  timestamptz;
alter table public.rides add column if not exists paid_method             text;
alter table public.rides add column if not exists momo_payment_id         text;
alter table public.rides add column if not exists momo_paid_at            timestamptz;
alter table public.rides add column if not exists driver_confirmed_paid_at timestamptz;
alter table public.rides add column if not exists client_confirmed_paid_at timestamptz;

-- fare_quoted : retro-rempli depuis fare_fcfa (montant verrouille a la commande).
update public.rides set fare_quoted = fare_fcfa where fare_quoted is null;

-- Contraintes nommees, posees seulement si absentes (idempotence).
do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conrelid = 'public.rides'::regclass and conname = 'rides_fare_quoted_range'
  ) then
    alter table public.rides
      add constraint rides_fare_quoted_range
      check (fare_quoted is null or fare_quoted between 100 and 500000);
  end if;

  if not exists (
    select 1 from pg_constraint
     where conrelid = 'public.rides'::regclass and conname = 'rides_paid_method_check'
  ) then
    alter table public.rides
      add constraint rides_paid_method_check
      check (paid_method in ('cash', 'momo'));
  end if;
end $$;

-- -----------------------------------------------------------------------------
-- 2. Contrainte de statut : drop -> migration des donnees -> recreate
--    (motif script16 : la contrainte porte un nom non garanti, on boucle sur
--    toutes les contraintes check visant la colonne status)
-- -----------------------------------------------------------------------------
do $$
declare
  c record;
begin
  for c in
    select conname
      from pg_constraint
     where conrelid = 'public.rides'::regclass
       and contype = 'c'
       and pg_get_constraintdef(oid) ilike '%status%'
  loop
    execute format('alter table public.rides drop constraint %I', c.conname);
  end loop;
end $$;

-- Migration des donnees (apres drop, avant la nouvelle contrainte) :
--   'arrived'   (conducteur au point de depart) -> 'en_route_pickup'
--   'verifying' (fin de course en attente)      -> 'awaiting_payment'
update public.rides set status = 'en_route_pickup'  where status = 'arrived';
update public.rides set status = 'awaiting_payment' where status = 'verifying';

alter table public.rides
  add constraint rides_status_check check (status in
    ('requested','accepted','en_route_pickup','in_progress',
     'awaiting_payment','completed','cancelled','disputed'));

-- -----------------------------------------------------------------------------
-- 3. ride_action : la chaine stricte, avec le nouvel intermediaire 'en_route'
--    (accept = ACCEPTED, arrived = EN_ROUTE_PICKUP, start = IN_PROGRESS,
--    complete = AWAITING_PAYMENT)
-- -----------------------------------------------------------------------------
create or replace function public.ride_action(
  p_ride   uuid,
  p_action text,
  p_fare   integer default null,
  p_reason text    default null
) returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid   uuid := auth.uid();
  v_r     public.rides%rowtype;
  v_pv    public.providers%rowtype;
  v_dist  double precision;
  v_final integer;
  v_other uuid;
  v_code  text;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE' using errcode = '28000';
  end if;

  select * into v_r from public.rides where id = p_ride for update;
  if not found then
    raise exception 'INTROUVABLE' using errcode = 'P0002';
  end if;

  if p_action = 'accept' then
    if v_r.status <> 'requested' or v_r.provider_id is not null then
      raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
    end if;
    if v_r.client_id = v_uid then
      raise exception 'INTERDIT' using errcode = '42501';
    end if;

    select * into v_pv from public.providers pv
     where pv.id = v_uid
       and pv.statut_validation = 'approved'
       and pv.fin_abonnement > now();
    if not found then
      raise exception 'PRESTATAIRE_NON_ACTIF' using errcode = 'P0001';
    end if;
    if v_pv.provider_kind is distinct from v_r.service_kind then
      raise exception 'SERVICE_INCOMPATIBLE' using errcode = 'P0001';
    end if;

    -- Course payee en Mobile Money : le conducteur doit pouvoir etre paye.
    if v_r.payment_method <> 'cash'
       and (v_pv.momo_numero is null
            or v_pv.momo_operateur is distinct from v_r.payment_method) then
      raise exception 'MOMO_NON_CONFIGURE' using errcode = 'P0001';
    end if;

    -- Les gardes " wallet bloque " et " compte suspendu " sont portees par le
    -- trigger trg_rides_guard_blocked.
    update public.rides
       set provider_id = v_uid, status = 'accepted', accepted_at = now(),
           fare_quoted = coalesce(fare_quoted, fare_fcfa)
     where id = v_r.id;

    perform public.safe_notify(v_r.client_id, 'ride_accepted', 'Conducteur en route',
      'Votre course a ete acceptee. Suivez son arrivee en direct.',
      jsonb_build_object('ride_id', v_r.id));
    return 'accepted';

  elsif p_action = 'en_route' then
    -- Nouveau : le conducteur part chercher le client (ACCEPTED -> EN_ROUTE_PICKUP).
    if v_r.provider_id is distinct from v_uid then
      raise exception 'INTERDIT' using errcode = '42501';
    end if;
    if v_r.status <> 'accepted' then
      raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
    end if;

    update public.rides set status = 'en_route_pickup' where id = v_r.id;
    perform public.safe_notify(v_r.client_id, 'ride_started', 'Conducteur en approche',
      'Votre conducteur prend la route vers vous.',
      jsonb_build_object('ride_id', v_r.id));
    return 'en_route_pickup';

  elsif p_action in ('arrived', 'start', 'complete') then
    if v_r.provider_id is distinct from v_uid then
      raise exception 'INTERDIT' using errcode = '42501';
    end if;

    if p_action = 'arrived' then
      -- Arrivee au POINT DE DEPART (position verifiee) : la phase de prise en
      -- charge se termine sur 'en_route_pickup' ; arrived_at garde son sens
      -- historique (arrivee au depart).
      if v_r.status not in ('accepted', 'en_route_pickup') then
        raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
      end if;
      if v_r.provider_lat is null or v_r.provider_lng is null
         or v_r.provider_pos_at is null
         or v_r.provider_pos_at < now() - interval '5 minutes' then
        raise exception 'POSITION_INCONNUE' using errcode = 'P0001';
      end if;
      v_dist := st_distance(
        st_setsrid(st_makepoint(v_r.provider_lng, v_r.provider_lat), 4326)::geography,
        v_r.pickup);
      if v_dist > 500 then
        raise exception 'TROP_LOIN' using errcode = 'P0001';
      end if;

      update public.rides
         set status = 'en_route_pickup', arrived_at = now()
       where id = v_r.id;
      perform public.safe_notify(v_r.client_id, 'ride_arrived', 'Conducteur arrive',
        'Votre conducteur est sur place.', jsonb_build_object('ride_id', v_r.id));
      return 'en_route_pickup';

    elsif p_action = 'start' then
      if v_r.status not in ('accepted', 'en_route_pickup') then
        raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
      end if;
      update public.rides set status = 'in_progress', started_at = now() where id = v_r.id;
      perform public.safe_notify(v_r.client_id, 'ride_started', 'Course demarree',
        'Bonne route !', jsonb_build_object('ride_id', v_r.id));
      return 'in_progress';

    else
      -- Fin de course : IN_PROGRESS -> AWAITING_PAYMENT (facture envoyee au
      -- client). 1re fin (depuis in_progress) ou regeneration du code
      -- (depuis awaiting_payment : code expire ou epuise).
      if v_r.status not in ('in_progress', 'awaiting_payment') then
        raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
      end if;

      -- Baisse libre ; hausse limitee a +50 % du prix convenu.
      v_final := coalesce(p_fare, v_r.fare_fcfa);
      if v_final < 100 or v_final > 500000 or v_final > (v_r.fare_fcfa * 3 / 2) then
        raise exception 'TARIF_INVALIDE' using errcode = '22023';
      end if;

      -- Code a 6 chiffres : lisible uniquement par le client dans
      -- ride_build_json (table ride_otp imprenable en direct).
      v_code := lpad(floor(random() * 1000000)::integer::text, 6, '0');

      update public.rides
         set status = 'awaiting_payment', final_fare_fcfa = v_final,
             destination_arrived_at = now(),
             fare_quoted = coalesce(fare_quoted, fare_fcfa)
       where id = v_r.id;

      insert into public.ride_otp (ride_id, code, expires_at, attempts)
      values (v_r.id, v_code, now() + interval '15 minutes', 0)
      on conflict (ride_id) do update
        set code = excluded.code,
            expires_at = excluded.expires_at,
            attempts = 0,
            updated_at = now();

      perform public.safe_notify(v_r.client_id, 'ride_completed', 'Fin de course',
        'Montant : ' || v_final || ' FCFA. Reglez en especes ou Mobile Money, '
        'puis validez le paiement dans l''application (code a 6 chiffres disponible).',
        jsonb_build_object('ride_id', v_r.id));
      return 'awaiting_payment';
    end if;

  elsif p_action = 'cancel' then
    if v_uid not in (v_r.client_id, coalesce(v_r.provider_id, v_r.client_id)) then
      raise exception 'INTERDIT' using errcode = '42501';
    end if;
    -- Passé le depart (in_progress), la fin passe par le paiement/litige
    -- (regles d'annulation et penalites : lot B).
    if v_r.status in ('in_progress', 'awaiting_payment', 'completed',
                      'cancelled', 'disputed') then
      raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
    end if;

    update public.rides
       set status = 'cancelled', cancelled_at = now(), cancelled_by = v_uid,
           cancel_reason = left(nullif(btrim(p_reason), ''), 300)
     where id = v_r.id;

    v_other := case when v_uid = v_r.client_id then v_r.provider_id else v_r.client_id end;
    if v_other is not null then
      perform public.safe_notify(v_other, 'ride_cancelled', 'Course annulee',
        'La course a ete annulee.', jsonb_build_object('ride_id', v_r.id));
    end if;
    return 'cancelled';
  end if;

  raise exception 'ACTION_INVALIDE' using errcode = '22023';
end;
$$;

-- -----------------------------------------------------------------------------
-- 4. ride_confirm_otp : confirmation de fin depuis AWAITING_PAYMENT.
--    Le code n'est detenu que par le client : un code correct vaut la
--    confirmation client ET conducteur de la fin de course -> cloture.
-- -----------------------------------------------------------------------------
create or replace function public.ride_confirm_otp(
  p_ride uuid,
  p_code text
) returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v_r   public.rides%rowtype;
  v_otp public.ride_otp%rowtype;
  v_code text;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE' using errcode = '28000';
  end if;

  v_code := btrim(coalesce(p_code, ''));
  if v_code !~ '^[0-9]{6}$' then
    raise exception 'OTP_INVALIDE' using errcode = '22023';
  end if;

  select * into v_r from public.rides where id = p_ride for update;
  if not found or v_r.provider_id is distinct from v_uid then
    raise exception 'INTERDIT' using errcode = '42501';
  end if;
  if v_r.status <> 'awaiting_payment' then
    raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
  end if;

  select * into v_otp from public.ride_otp where ride_id = v_r.id for update;
  if not found then
    raise exception 'OTP_INTROUVABLE' using errcode = 'P0002';
  end if;
  if v_otp.expires_at < now() then
    delete from public.ride_otp where ride_id = v_r.id;
    raise exception 'OTP_EXPIRE' using errcode = 'P0001';
  end if;
  if v_otp.attempts >= 5 then
    delete from public.ride_otp where ride_id = v_r.id;
    raise exception 'OTP_EPUISE' using errcode = 'P0001';
  end if;
  if v_otp.code <> v_code then
    update public.ride_otp
       set attempts = attempts + 1, updated_at = now()
     where ride_id = v_r.id;
    raise exception 'OTP_INVALIDE' using errcode = 'P0001';
  end if;

  -- Double confirmation : le client a remis son code, le conducteur l'a
  -- saisi — les deux parties valident la fin de course.
  update public.rides
     set driver_confirmed_paid_at = coalesce(driver_confirmed_paid_at, now()),
         client_confirmed_paid_at = coalesce(client_confirmed_paid_at, now())
   where id = v_r.id;

  delete from public.ride_otp where ride_id = v_r.id;

  perform public.clore_ride_si_paye(v_r.id);

  perform public.safe_notify(v_r.client_id, 'ride_completed', 'Course terminee',
    'Montant : ' || coalesce(v_r.final_fare_fcfa, v_r.fare_fcfa) ||
    ' FCFA. Merci de votre fidelite.',
    jsonb_build_object('ride_id', v_r.id));
  return 'completed';
end;
$$;

-- -----------------------------------------------------------------------------
-- 5. ride_build_json : nouveaux statuts + colonnes du cycle de paiement
--    (base : version fusionnee F-32 de 20261124000001, cles conservees)
-- -----------------------------------------------------------------------------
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
  v_reveal      boolean := p_admin or r.status in
    ('accepted', 'en_route_pickup', 'in_progress', 'awaiting_payment', 'completed');
  v_is_client   boolean := (p_viewer = r.client_id);
  v_is_provider boolean := (p_viewer = r.provider_id);
  v_cl    public.profiles%rowtype;
  v_pf    public.profiles%rowtype;
  v_pv    public.providers%rowtype;
  v_cname text;
  v_pname text;
  v_momo  jsonb := null;
  v_otp   public.ride_otp%rowtype;
  v_otp_code  text := null;
  v_otp_expires timestamptz := null;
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

  -- Numero MoMo du conducteur : uniquement pour le client, apres acceptation,
  -- et seulement s'il correspond a l'operateur choisi.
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

  -- Code de fin de course : client (ou admin) uniquement, statut
  -- awaiting_payment (ex-verifying).
  if r.status = 'awaiting_payment' and (p_admin or v_is_client) then
    select * into v_otp from public.ride_otp where ride_id = r.id;
    if found and v_otp.expires_at > now() then
      v_otp_code    := v_otp.code;
      v_otp_expires := v_otp.expires_at;
    end if;
  end if;

  -- Verification (item 4) : photo de profil + plaque du vehicule declare le
  -- plus recent, revelees au client (ou a l'admin) apres acceptation.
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
    'paid_method',     r.paid_method,
    'client_id',       r.client_id,
    'provider_id',     r.provider_id,
    'fare_fcfa',       r.fare_fcfa,
    'fare_quoted',     r.fare_quoted,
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
    'accepted_at',            r.accepted_at,
    'arrived_at',             r.arrived_at,
    'started_at',             r.started_at,
    'destination_arrived_at', r.destination_arrived_at,
    'momo_payment_id',        r.momo_payment_id,
    'momo_paid_at',           r.momo_paid_at,
    'driver_confirmed_paid_at', r.driver_confirmed_paid_at,
    'client_confirmed_paid_at', r.client_confirmed_paid_at,
    'completed_at',    r.completed_at,
    'cancelled_at',    r.cancelled_at,
    'cancel_reason',   r.cancel_reason,
    'otp_code',        v_otp_code,
    'otp_expires_at',  v_otp_expires,
    'created_at',      r.created_at,
    'client_name',     v_cname,
    'provider_name',   case when r.provider_id is null then null else v_pname end,
    'client_phone',    case when v_reveal and (p_admin or v_is_provider) then v_cl.phone else null end,
    'provider_phone',  case when v_reveal and (p_admin or v_is_client)   then v_pf.phone else null end,
    'provider_momo',   v_momo,
    'provider_photo',  case when v_reveal and (p_admin or v_is_client) then v_photo else null end,
    'provider_plaque', case when v_reveal and (p_admin or v_is_client) then v_plaque else null end
  );
end;
$$;

-- -----------------------------------------------------------------------------
-- 6. Une seule course ouverte par client (statuts actifs + awaiting_payment) ;
--    les courses en attente de paiement depuis plus de 2 h sont annulees.
-- -----------------------------------------------------------------------------
create or replace function public.rides_guard_one_active()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  update public.rides
     set status = 'cancelled', cancelled_at = now(),
         cancel_reason = 'Delai de confirmation depasse'
   where client_id = new.client_id
     and status = 'awaiting_payment'
     and destination_arrived_at < now() - interval '2 hours';

  if exists (
    select 1 from public.rides r
     where r.client_id = new.client_id
       and r.status in ('requested', 'accepted', 'en_route_pickup',
                        'in_progress', 'awaiting_payment')
  ) then
    raise exception 'COURSE_EN_COURS' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_rides_one_active on public.rides;
create trigger trg_rides_one_active
  before insert on public.rides
  for each row
  execute function public.rides_guard_one_active();

-- -----------------------------------------------------------------------------
-- 7. Position GPS du conducteur : phases de prise en charge et de trajet
-- -----------------------------------------------------------------------------
create or replace function public.update_ride_provider_position(
  p_ride uuid,
  p_lat  double precision,
  p_lng  double precision
) returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v_r   public.rides%rowtype;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE' using errcode = '28000';
  end if;
  if p_lat is null or p_lng is null
     or p_lat not between -90 and 90 or p_lng not between -180 and 180 then
    raise exception 'POSITION_INCONNUE' using errcode = '22023';
  end if;

  select * into v_r from public.rides
   where id = p_ride and provider_id = v_uid
   for update;
  if not found then
    raise exception 'INTROUVABLE' using errcode = 'P0002';
  end if;

  if v_r.status not in ('accepted', 'en_route_pickup', 'in_progress') then
    return v_r.status;
  end if;

  update public.rides
     set provider_lat = p_lat, provider_lng = p_lng, provider_pos_at = now()
   where id = v_r.id;

  return v_r.status;
end;
$$;

-- -----------------------------------------------------------------------------
-- 8. create_ride : gardes alignees sur les nouveaux statuts
-- -----------------------------------------------------------------------------
create or replace function public.create_ride(
  p_service_kind    text,
  p_pickup_lat      double precision,
  p_pickup_lng      double precision,
  p_dropoff_lat     double precision,
  p_dropoff_lng     double precision,
  p_fare_fcfa       integer,
  p_payment_method  text default 'cash',
  p_pickup_address  text default null,
  p_dropoff_address text default null
) returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid    uuid := auth.uid();
  v_pickup geography;
  v_drop   geography;
  v_id     uuid;
  v_p      record;
  v_label  text;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE' using errcode = '28000';
  end if;
  if p_service_kind not in ('zemidjan', 'tricycle_fret') then
    raise exception 'SERVICE_INVALIDE' using errcode = '22023';
  end if;
  if p_payment_method not in ('cash', 'mtn', 'moov', 'celtiis') then
    raise exception 'PAIEMENT_INVALIDE' using errcode = '22023';
  end if;
  if p_fare_fcfa is null or p_fare_fcfa < 100 or p_fare_fcfa > 500000 then
    raise exception 'TARIF_INVALIDE' using errcode = '22023';
  end if;
  if p_pickup_lat is null or p_pickup_lng is null
     or p_dropoff_lat is null or p_dropoff_lng is null
     or p_pickup_lat not between -90 and 90 or p_dropoff_lat not between -90 and 90
     or p_pickup_lng not between -180 and 180 or p_dropoff_lng not between -180 and 180 then
    raise exception 'POSITION_INVALIDE' using errcode = '22023';
  end if;

  -- Les demandes restées sans conducteur plus de 30 minutes expirent.
  update public.rides
     set status = 'cancelled', cancelled_at = now(),
         cancel_reason = 'Aucun conducteur disponible'
   where client_id = v_uid and status = 'requested'
     and created_at < now() - interval '30 minutes';

  if exists (
    select 1 from public.rides r
     where r.client_id = v_uid
       and r.status in ('requested', 'accepted', 'en_route_pickup',
                        'in_progress', 'awaiting_payment')
  ) then
    raise exception 'COURSE_EN_COURS' using errcode = 'P0001';
  end if;

  v_pickup := st_setsrid(st_makepoint(p_pickup_lng,  p_pickup_lat),  4326)::geography;
  v_drop   := st_setsrid(st_makepoint(p_dropoff_lng, p_dropoff_lat), 4326)::geography;

  insert into public.rides
    (client_id, service_kind, pickup, dropoff, pickup_address, dropoff_address,
     distance_m, fare_fcfa, payment_method)
  values
    (v_uid, p_service_kind, v_pickup, v_drop,
     left(nullif(btrim(p_pickup_address), ''), 300),
     left(nullif(btrim(p_dropoff_address), ''), 300),
     round(st_distance(v_pickup, v_drop))::integer, p_fare_fcfa, p_payment_method)
  returning id into v_id;

  v_label := case p_service_kind when 'zemidjan' then 'Zémidjan' else 'Tricycle Fret' end;

  -- Alerte des 20 conducteurs disponibles les plus proches (5 km).
  for v_p in
    select pv.id
      from public.providers pv
      join public.profiles  pf on pf.id = pv.id
     where pv.provider_kind = p_service_kind
       and pv.statut_validation = 'approved'
       and pv.disponible
       and not pf.is_suspended
       and pv.id <> v_uid
       and pv.location is not null
       and st_dwithin(pv.location, v_pickup, 5000)
       and not exists (
         select 1 from public.wallets w
          where w.provider_id = pv.id and w.blocked)
     order by st_distance(pv.location, v_pickup)
     limit 20
  loop
    perform public.safe_notify(v_p.id, 'ride_requested', 'Nouvelle course',
      v_label || ' · ' || p_fare_fcfa || ' FCFA',
      jsonb_build_object('ride_id', v_id));
  end loop;

  return v_id;
end;
$$;

-- -----------------------------------------------------------------------------
-- 9. clore_ride_si_paye : cloture automatique d'une course AWAITING_PAYMENT.
--    Complete si :
--      - double confirmation (driver_confirmed_paid_at ET client_confirmed_paid_at),
--      - OU momo_paid_at renseigne et delai de grace app_config ecoule
--        (cle 'paiement_grace_min', repli 10 minutes).
--    Le trigger trg_rides_apply_commission debite la commission au passage
--    completed, quel que soit l'appelant.
-- -----------------------------------------------------------------------------
create or replace function public.clore_ride_si_paye(p_ride uuid)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_r     public.rides%rowtype;
  v_grace integer;
  v_montant integer;
begin
  select * into v_r from public.rides where id = p_ride for update;
  if not found or v_r.status <> 'awaiting_payment' then
    return false;
  end if;

  if v_r.driver_confirmed_paid_at is not null
     and v_r.client_confirmed_paid_at is not null then
    null; -- double confirmation : cloture immediate
  elsif v_r.momo_paid_at is not null then
    select coalesce(
      (select c.value_int from public.app_config c where c.key = 'paiement_grace_min'),
      10)
      into v_grace;
    if v_grace is null or v_grace < 0 then
      v_grace := 10;
    end if;
    if now() < v_r.momo_paid_at + make_interval(mins => v_grace) then
      return false; -- grace en cours : le client peut encore confirmer
    end if;
  else
    return false; -- cash sans double confirmation : on attend
  end if;

  v_montant := coalesce(v_r.final_fare_fcfa, v_r.fare_fcfa, 0);

  update public.rides
     set status = 'completed', completed_at = now()
   where id = v_r.id;

  perform public.safe_notify(v_r.client_id, 'ride_completed', 'Course terminee',
    'Montant : ' || v_montant || ' FCFA. Merci de votre fidelite.',
    jsonb_build_object('ride_id', v_r.id));
  if v_r.provider_id is not null then
    perform public.safe_notify(v_r.provider_id, 'ride_completed', 'Paiement encaisse',
      'Course terminee. Montant : ' || v_montant || ' FCFA.',
      jsonb_build_object('ride_id', v_r.id));
  end if;
  return true;
end;
$$;

-- -----------------------------------------------------------------------------
-- 10. RPC du cycle de paiement (apps conducteur & client)
-- -----------------------------------------------------------------------------
-- 10.a Conducteur arrive a DESTINATION : AWAITING_PAYMENT + facture.
create or replace function public.driver_mark_arrived(p_ride uuid)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid   uuid := auth.uid();
  v_r     public.rides%rowtype;
  v_final integer;
  v_code  text;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE' using errcode = '28000';
  end if;

  select * into v_r from public.rides where id = p_ride for update;
  if not found then
    raise exception 'INTROUVABLE' using errcode = 'P0002';
  end if;
  if v_r.provider_id is distinct from v_uid then
    raise exception 'INTERDIT' using errcode = '42501';
  end if;
  if v_r.status <> 'in_progress' then
    raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
  end if;

  -- Facture : le montant final est pose (baisse libre, pas de hausse ici) ;
  -- l'arrivee a destination declenche l'envoi cote client.
  v_final := coalesce(v_r.final_fare_fcfa, v_r.fare_fcfa);
  if v_final < 100 or v_final > 500000 then
    raise exception 'TARIF_INVALIDE' using errcode = '22023';
  end if;

  -- Code a 6 chiffres regenere : ride_confirm_otp reste utilisable quel que
  -- soit le chemin (ride_action 'complete' ou driver_mark_arrived).
  v_code := lpad(floor(random() * 1000000)::integer::text, 6, '0');

  update public.rides
     set status = 'awaiting_payment', final_fare_fcfa = v_final,
         destination_arrived_at = now(),
         fare_quoted = coalesce(fare_quoted, fare_fcfa)
   where id = v_r.id;

  insert into public.ride_otp (ride_id, code, expires_at, attempts)
  values (v_r.id, v_code, now() + interval '15 minutes', 0)
  on conflict (ride_id) do update
    set code = excluded.code,
        expires_at = excluded.expires_at,
        attempts = 0,
        updated_at = now();

  perform public.safe_notify(v_r.client_id, 'ride_completed', 'Fin de course',
    'Montant : ' || v_final || ' FCFA. Reglez en especes ou Mobile Money, '
    'puis validez le paiement dans l''application.',
    jsonb_build_object('ride_id', v_r.id));
  return 'awaiting_payment';
end;
$$;

-- 10.b Conducteur : confirmation d'encaissement (cash ou momo).
create or replace function public.driver_confirm_payment(p_ride uuid, p_method text)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v_r   public.rides%rowtype;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE' using errcode = '28000';
  end if;
  if p_method not in ('cash', 'momo') then
    raise exception 'METHODE_INVALIDE' using errcode = '22023';
  end if;

  select * into v_r from public.rides where id = p_ride for update;
  if not found then
    raise exception 'INTROUVABLE' using errcode = 'P0002';
  end if;
  if v_r.provider_id is distinct from v_uid then
    raise exception 'INTERDIT' using errcode = '42501';
  end if;
  if v_r.status <> 'awaiting_payment' then
    raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
  end if;

  update public.rides
     set paid_method = p_method,
         driver_confirmed_paid_at = coalesce(driver_confirmed_paid_at, now()),
         momo_paid_at = case when p_method = 'momo'
                             then coalesce(momo_paid_at, now())
                             else momo_paid_at end,
         fare_quoted = coalesce(fare_quoted, fare_fcfa)
   where id = v_r.id;

  if public.clore_ride_si_paye(v_r.id) then
    return 'completed';
  end if;
  return 'awaiting_payment';
end;
$$;

-- 10.c Client : confirmation du paiement effectue.
create or replace function public.client_confirm_payment(p_ride uuid)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v_r   public.rides%rowtype;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE' using errcode = '28000';
  end if;

  select * into v_r from public.rides where id = p_ride for update;
  if not found then
    raise exception 'INTROUVABLE' using errcode = 'P0002';
  end if;
  if v_r.client_id is distinct from v_uid then
    raise exception 'INTERDIT' using errcode = '42501';
  end if;
  if v_r.status <> 'awaiting_payment' then
    raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
  end if;

  update public.rides
     set client_confirmed_paid_at = coalesce(client_confirmed_paid_at, now()),
         fare_quoted = coalesce(fare_quoted, fare_fcfa)
   where id = v_r.id;

  if public.clore_ride_si_paye(v_r.id) then
    return 'completed';
  end if;
  return 'awaiting_payment';
end;
$$;

-- -----------------------------------------------------------------------------
-- 11. Semis app_config : delai de grace apres momo_paid_at (jamais d'ecrasement)
-- -----------------------------------------------------------------------------
insert into public.app_config (key, value_int, note)
values ('paiement_grace_min', 10,
        'Delai de grace (minutes) apres momo_paid_at avant cloture automatique '
        'd''une course en attente de paiement')
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- 12. Droits d'execution
-- -----------------------------------------------------------------------------
do $$
declare
  r record;
begin
  for r in
    select p.oid::regprocedure as sig
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('ride_action', 'ride_confirm_otp', 'create_ride',
                         'update_ride_provider_position', 'driver_mark_arrived',
                         'driver_confirm_payment', 'client_confirm_payment')
  loop
    execute format('revoke all on function %s from public, anon', r.sig);
    execute format('grant execute on function %s to authenticated', r.sig);
  end loop;

  for r in
    select p.oid::regprocedure as sig
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('ride_build_json', 'clore_ride_si_paye')
  loop
    execute format('revoke all on function %s from public, anon, authenticated', r.sig);
  end loop;
end $$;

-- -----------------------------------------------------------------------------
-- 13. Controles finaux
-- -----------------------------------------------------------------------------
do $$
begin
  if to_regprocedure('public.clore_ride_si_paye(uuid)') is null
     or to_regprocedure('public.driver_mark_arrived(uuid)') is null
     or to_regprocedure('public.driver_confirm_payment(uuid, text)') is null
     or to_regprocedure('public.client_confirm_payment(uuid)') is null then
    raise exception 'MIGRATION_INCOMPLETE : RPC du cycle de paiement absents';
  end if;

  if not exists (
    select 1 from pg_constraint
     where conrelid = 'public.rides'::regclass
       and conname = 'rides_status_check'
       and position('awaiting_payment' in pg_get_constraintdef(oid)) > 0
       and position('disputed' in pg_get_constraintdef(oid)) > 0
  ) then
    raise exception 'MIGRATION_INCOMPLETE : contrainte de statut non recallee';
  end if;

  if exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'rides'
       and column_name in ('fare_quoted', 'destination_arrived_at', 'paid_method',
                           'momo_payment_id', 'momo_paid_at',
                           'driver_confirmed_paid_at', 'client_confirmed_paid_at')
     having count(*) <> 7
  ) then
    raise exception 'MIGRATION_INCOMPLETE : colonnes de paiement absentes';
  end if;

  if exists (select 1 from public.rides where status in ('arrived', 'verifying')) then
    raise exception 'MIGRATION_INCOMPLETE : anciens statuts non migrés';
  end if;
end $$;

commit;
