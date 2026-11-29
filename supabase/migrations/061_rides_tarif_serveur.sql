-- ============================================================================
-- 061 — C2 : tarification des courses calculée et validée côté serveur
--
-- Avant : create_ride recevait p_fare_fcfa du client (bornes 100..500 000
-- uniquement) : un client malveillant pouvait déclarer un prix libre.
--
-- Après : create_ride ne reçoit que départ, arrivée, type de service et
-- moyen de paiement. La distance est mesurée par PostGIS et le prix calculé
-- depuis la grille de app_config (048) :
--   zemidjan           -> ride_zemidjan_base_fcfa   / ride_zemidjan_per_km_fcfa
--   tricycle_passenger -> ride_cloboto_base_fcfa    / ride_cloboto_per_km_fcfa
--   tricycle_fret      -> ride_kloboto_base_fcfa    / ride_kloboto_per_km_fcfa
--
-- ride_action('complete') : le prix final saisi par le conducteur ne peut
-- plus descendre sous le tarif serveur (trou de commission) ; la tolérance
-- haute existante de 150 % (extras, détour) est conservée.
--
-- Les écritures directes sur rides sont retirées à authenticated : toute
-- modification passe par les RPC (create_ride, ride_action,
-- update_ride_provider_position).
--
-- Dart : lib/features/rides/data/ride_service.dart (plus de tarifFcfa envoyé).
-- Dépend de : 017, 037, 048, 043. Idempotent, non destructif de données.
-- ============================================================================

begin;

set local search_path to public, extensions;

-- ---------------------------------------------------------------------------
-- 1. Ancienne signature (avec prix client) supprimée
-- ---------------------------------------------------------------------------
drop function if exists public.create_ride(
  text, double precision, double precision, double precision, double precision,
  integer, text, text, text
);

-- ---------------------------------------------------------------------------
-- 2. create_ride : prix calculé depuis app_config, jamais reçu du client
-- ---------------------------------------------------------------------------
create or replace function public.create_ride(
  p_service_kind    text,
  p_pickup_lat      double precision,
  p_pickup_lng      double precision,
  p_dropoff_lat     double precision,
  p_dropoff_lng     double precision,
  p_payment_method  text default 'cash',
  p_pickup_address  text default null,
  p_dropoff_address text default null
) returns uuid
language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_uid    uuid := auth.uid();
  v_pickup geography;
  v_drop   geography;
  v_id     uuid;
  v_p      record;
  v_label  text;
  v_dist_m integer;
  v_fare   integer;
  v_base   integer;
  v_perkm  integer;
begin
  if v_uid is null then raise exception 'NON_CONNECTE' using errcode = '28000'; end if;
  if p_service_kind not in ('zemidjan','tricycle_passenger','tricycle_fret') then
    raise exception 'SERVICE_INVALIDE' using errcode = '22023';
  end if;
  if p_payment_method not in ('cash','mtn','moov','celtiis') then
    raise exception 'PAIEMENT_INVALIDE' using errcode = '22023';
  end if;
  if p_pickup_lat is null or p_pickup_lng is null
     or p_dropoff_lat is null or p_dropoff_lng is null
     or p_pickup_lat not between -90 and 90 or p_dropoff_lat not between -90 and 90
     or p_pickup_lng not between -180 and 180 or p_dropoff_lng not between -180 and 180 then
    raise exception 'POSITION_INVALIDE' using errcode = '22023';
  end if;

  update public.rides
     set status = 'cancelled', cancelled_at = now(),
         cancel_reason = 'Aucun conducteur disponible'
   where client_id = v_uid and status = 'requested'
     and created_at < now() - interval '30 minutes';

  if exists (select 1 from public.rides
              where client_id = v_uid
                and status in ('requested','accepted','arrived','in_progress')) then
    raise exception 'COURSE_EN_COURS' using errcode = 'P0001';
  end if;

  v_pickup := st_setsrid(st_makepoint(p_pickup_lng, p_pickup_lat), 4326)::geography;
  v_drop   := st_setsrid(st_makepoint(p_dropoff_lng, p_dropoff_lat), 4326)::geography;
  v_dist_m := round(st_distance(v_pickup, v_drop))::integer;

  -- Grille tarifaire serveur. Mapping service_kind -> clés app_config (048),
  -- identique au client (lib/features/rides/domain/ride_tariff.dart).
  select c.value_int into v_base
    from public.app_config c
   where c.key = (case p_service_kind
                    when 'zemidjan'           then 'ride_zemidjan_base_fcfa'
                    when 'tricycle_passenger' then 'ride_cloboto_base_fcfa'
                    else 'ride_kloboto_base_fcfa'
                  end);
  select c.value_int into v_perkm
    from public.app_config c
   where c.key = (case p_service_kind
                    when 'zemidjan'           then 'ride_zemidjan_per_km_fcfa'
                    when 'tricycle_passenger' then 'ride_cloboto_per_km_fcfa'
                    else 'ride_kloboto_per_km_fcfa'
                  end);
  if v_base is null or v_perkm is null then
    raise exception 'TARIF_NON_CONFIGURE' using errcode = '22023';
  end if;

  v_fare := v_base + round((v_dist_m / 1000.0) * v_perkm)::integer;
  v_fare := least(greatest(v_fare, 100), 500000);

  insert into public.rides
    (client_id, service_kind, pickup, dropoff, pickup_address, dropoff_address,
     distance_m, fare_fcfa, payment_method)
  values
    (v_uid, p_service_kind, v_pickup, v_drop,
     left(nullif(btrim(p_pickup_address),''),300),
     left(nullif(btrim(p_dropoff_address),''),300),
     v_dist_m, v_fare, p_payment_method)
  returning id into v_id;

  v_label := case p_service_kind
    when 'zemidjan' then 'Zémidjan'
    when 'tricycle_passenger' then 'Kloboto Passager'
    when 'tricycle_fret' then 'Kloboto Colis'
  end;

  for v_p in
    select pv.id from public.providers pv
      join public.profiles pf on pf.id = pv.id
     where pv.provider_kind = p_service_kind
       and pv.statut_validation = 'approved'
       and pv.disponible = true
       and not pf.is_suspended
       and pv.id <> v_uid
       and pv.location is not null
       and st_dwithin(pv.location, v_pickup, 5000)
       and not exists (select 1 from public.wallets w
                        where w.provider_id = pv.id and w.blocked)
     order by st_distance(pv.location, v_pickup)
     limit 20
  loop
    perform public.safe_notify(v_p.id, 'ride_requested', 'Nouvelle course',
      v_label || ' · ' || v_fare || ' FCFA',
      jsonb_build_object('ride_id', v_id));
  end loop;

  return v_id;
end;
$$;

revoke all on function public.create_ride(
  text, double precision, double precision, double precision, double precision,
  text, text, text
) from public, anon;
grant execute on function public.create_ride(
  text, double precision, double precision, double precision, double precision,
  text, text, text
) to authenticated;

-- ---------------------------------------------------------------------------
-- 3. ride_action : borne basse du prix final = tarif serveur
-- ---------------------------------------------------------------------------
create or replace function public.ride_action(
  p_ride uuid, p_action text, p_fare integer default null, p_reason text default null
) returns text
language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_uid   uuid := auth.uid();
  v_r     public.rides%rowtype;
  v_pv    public.providers%rowtype;
  v_final integer;
  v_other uuid;
begin
  if v_uid is null then raise exception 'NON_CONNECTE' using errcode = '28000'; end if;
  select * into v_r from public.rides where id = p_ride for update;
  if not found then raise exception 'INTROUVABLE' using errcode = 'P0002'; end if;

  if p_action = 'accept' then
    if v_r.status <> 'requested' or v_r.provider_id is not null then
      raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
    end if;
    if v_r.client_id = v_uid then
      raise exception 'INTERDIT' using errcode = '42501';
    end if;
    select * into v_pv from public.providers
     where id = v_uid and statut_validation = 'approved';
    if not found then
      raise exception 'PRESTATAIRE_NON_ACTIF' using errcode = 'P0001';
    end if;
    if v_pv.provider_kind <> v_r.service_kind then
      raise exception 'SERVICE_INCOMPATIBLE' using errcode = 'P0001';
    end if;
    if v_r.payment_method <> 'cash'
       and (v_pv.momo_numero is null
            or v_pv.momo_operateur is distinct from v_r.payment_method) then
      raise exception 'MOMO_NON_CONFIGURE' using errcode = 'P0001';
    end if;
    update public.rides
       set provider_id = v_uid, status = 'accepted', accepted_at = now()
     where id = v_r.id;
    perform public.safe_notify(v_r.client_id, 'ride_accepted',
      'Conducteur en route', 'Votre course est acceptée.',
      jsonb_build_object('ride_id', v_r.id));
    return 'accepted';

  elsif p_action in ('arrived','start','complete') then
    if v_r.provider_id is distinct from v_uid then
      raise exception 'INTERDIT' using errcode = '42501';
    end if;

    if p_action = 'arrived' then
      if v_r.status <> 'accepted' then
        raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
      end if;
      update public.rides set status = 'arrived', arrived_at = now() where id = v_r.id;
      perform public.safe_notify(v_r.client_id, 'ride_arrived',
        'Conducteur arrivé', 'Votre conducteur est sur place.',
        jsonb_build_object('ride_id', v_r.id));
      return 'arrived';

    elsif p_action = 'start' then
      if v_r.status <> 'arrived' then
        raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
      end if;
      update public.rides set status = 'in_progress', started_at = now() where id = v_r.id;
      perform public.safe_notify(v_r.client_id, 'ride_started',
        'Course démarrée', 'Bonne route !',
        jsonb_build_object('ride_id', v_r.id));
      return 'in_progress';

    else
      if v_r.status <> 'in_progress' then
        raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
      end if;
      v_final := coalesce(p_fare, v_r.fare_fcfa);
      if v_final < v_r.fare_fcfa or v_final > (v_r.fare_fcfa * 3 / 2) then
        raise exception 'TARIF_INVALIDE' using errcode = '22023';
      end if;
      update public.rides
         set status = 'completed', final_fare_fcfa = v_final
       where id = v_r.id;
      perform public.safe_notify(v_r.client_id, 'ride_completed',
        'Course terminée', 'Montant : ' || v_final || ' FCFA.',
        jsonb_build_object('ride_id', v_r.id));
      return 'completed';
    end if;

  elsif p_action = 'cancel' then
    if v_uid not in (v_r.client_id, coalesce(v_r.provider_id, v_r.client_id)) then
      raise exception 'INTERDIT' using errcode = '42501';
    end if;
    if v_r.status in ('completed','cancelled','in_progress') then
      raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
    end if;
    update public.rides
       set status = 'cancelled', cancelled_at = now(), cancelled_by = v_uid,
           cancel_reason = left(nullif(btrim(p_reason),''),300)
     where id = v_r.id;
    v_other := case when v_uid = v_r.client_id then v_r.provider_id else v_r.client_id end;
    if v_other is not null then
      perform public.safe_notify(v_other, 'ride_cancelled',
        'Course annulée', 'La course a été annulée.',
        jsonb_build_object('ride_id', v_r.id));
    end if;
    return 'cancelled';
  end if;
  raise exception 'ACTION_INVALIDE' using errcode = '22023';
end;
$$;

revoke all on function public.ride_action(uuid, text, integer, text) from public, anon;
grant execute on function public.ride_action(uuid, text, integer, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Aucune écriture directe sur rides pour les rôles applicatifs
-- ---------------------------------------------------------------------------
revoke insert, update, delete, truncate on public.rides from anon, authenticated;

commit;
