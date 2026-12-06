-- ============================================================================
-- 20261205000002 — LOT A1 : HOTFIX + CRON DE CLÔTURE + NOTIFICATIONS
-- ============================================================================
-- Contexte : 20261205000001 est désormais APPLIQUÉE en production et donc
-- immuable (règle du dépôt). Cette migration converge l'état vers la cible,
-- quel que soit le contenu exact qui a été poussé :
--   1. HOTFIX ride_action : retrait de la référence à fin_abonnement
--      (colonne supprimée par 056). Sur une base où la version d'origine a
--      été poussée, chaque 'accept' échoue à l'exécution (42703) : ce
--      correctif est prioritaire.
--   2. HOTFIX create_ride : suppression de la surcharge à 9 arguments
--      (p_fare_fcfa, prix client) et version à 8 arguments fusionnant 061
--      (tarif serveur, tricycle_passenger) et les gardes Lot A1.
--   3. ride_confirm_otp : retrait de la notification dupliquée.
--   4. clore_ride_si_paye durcie : point d'émission UNIQUE de la notification
--      « Course terminée », idempotent (if found).
--   5. cloturer_courses_paiement() : clôture automatique des awaiting_payment
--      éligibles, lot par lot avec gestion d'erreur par course.
--   6. purger_courses_attente_paiement(p_heures) : passage en cancelled des
--      awaiting_payment de plus de 2 heures sans paiement finalisé.
--   7. Programmation pg_cron idempotente (*/2 minutes, convention 060).
--
-- Idempotent (create or replace, drop if exists). Dart : (aucun).
-- ============================================================================

begin;

set local search_path = public, extensions;

-- 1. HOTFIX ride_action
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

    select pv.* into v_pv
      from public.providers pv
      join public.profiles pf on pf.id = pv.id
     where pv.id = v_uid
       and pv.statut_validation = 'approved'
       and not pf.is_suspended;
    if not found then
      raise exception 'PRESTATAIRE_NON_ACTIF' using errcode = 'P0001';
    end if;
    if v_pv.provider_kind is distinct from v_r.service_kind then
      raise exception 'SERVICE_INCOMPATIBLE' using errcode = 'P0001';
    end if;

    if v_r.payment_method <> 'cash'
       and (v_pv.momo_numero is null
            or v_pv.momo_operateur is distinct from v_r.payment_method) then
      raise exception 'MOMO_NON_CONFIGURE' using errcode = 'P0001';
    end if;

    update public.rides
       set provider_id = v_uid, status = 'accepted', accepted_at = now(),
           fare_quoted = coalesce(fare_quoted, fare_fcfa)
     where id = v_r.id;

    perform public.safe_notify(v_r.client_id, 'ride_accepted', 'Conducteur en route',
      'Votre course a ete acceptee. Suivez son arrivee en direct.',
      jsonb_build_object('ride_id', v_r.id));
    return 'accepted';

  elsif p_action = 'en_route' then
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
      if v_r.status not in ('in_progress', 'awaiting_payment') then
        raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
      end if;

      v_final := coalesce(p_fare, v_r.fare_fcfa);
      if v_final < 100 or v_final > 500000 or v_final > (v_r.fare_fcfa * 3 / 2) then
        raise exception 'TARIF_INVALIDE' using errcode = '22023';
      end if;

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

revoke all on function public.ride_action(uuid, text, integer, text) from public, anon;
grant execute on function public.ride_action(uuid, text, integer, text) to authenticated;

-- 2. HOTFIX create_ride
drop function if exists public.create_ride(
  text, double precision, double precision, double precision, double precision,
  integer, text, text, text
);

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
  v_dist_m integer;
  v_fare   integer;
  v_base   integer;
  v_perkm  integer;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE' using errcode = '28000';
  end if;
  if p_service_kind not in ('zemidjan', 'tricycle_passenger', 'tricycle_fret') then
    raise exception 'SERVICE_INVALIDE' using errcode = '22023';
  end if;
  if p_payment_method not in ('cash', 'mtn', 'moov', 'celtiis') then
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

  if exists (
    select 1 from public.rides r
     where r.client_id = v_uid
       and r.status in ('requested', 'accepted', 'en_route_pickup',
                        'in_progress', 'awaiting_payment')
  ) then
    raise exception 'COURSE_EN_COURS' using errcode = 'P0001';
  end if;

  v_pickup := st_setsrid(st_makepoint(p_pickup_lng, p_pickup_lat), 4326)::geography;
  v_drop   := st_setsrid(st_makepoint(p_dropoff_lng, p_dropoff_lat), 4326)::geography;
  v_dist_m := round(st_distance(v_pickup, v_drop))::integer;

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

  v_fare := least(greatest(
    v_base + round((v_dist_m / 1000.0) * v_perkm)::integer, 100), 500000);

  insert into public.rides
    (client_id, service_kind, pickup, dropoff, pickup_address, dropoff_address,
     distance_m, fare_fcfa, payment_method)
  values
    (v_uid, p_service_kind, v_pickup, v_drop,
     left(nullif(btrim(p_pickup_address), ''), 300),
     left(nullif(btrim(p_dropoff_address), ''), 300),
     v_dist_m, v_fare, p_payment_method)
  returning id into v_id;

  v_label := case p_service_kind
    when 'zemidjan'           then 'Zémidjan'
    when 'tricycle_passenger' then 'Kloboto Passager'
    else                           'Kloboto Colis'
  end;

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

-- 3. ride_confirm_otp sans notification dupliquée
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

  update public.rides
     set driver_confirmed_paid_at = coalesce(driver_confirmed_paid_at, now()),
         client_confirmed_paid_at = coalesce(client_confirmed_paid_at, now())
   where id = v_r.id;

  delete from public.ride_otp where ride_id = v_r.id;

  perform public.clore_ride_si_paye(v_r.id);

  return 'completed';
end;
$$;

revoke all on function public.ride_confirm_otp(uuid, text) from public, anon;
grant execute on function public.ride_confirm_otp(uuid, text) to authenticated;

-- 4. clore_ride_si_paye durcie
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
    null;
  elsif v_r.momo_paid_at is not null then
    select coalesce(
      (select c.value_int from public.app_config c where c.key = 'paiement_grace_min'),
      10)
      into v_grace;
    if v_grace is null or v_grace < 0 then
      v_grace := 10;
    end if;
    if now() < v_r.momo_paid_at + make_interval(mins => v_grace) then
      return false;
    end if;
  else
    return false;
  end if;

  v_montant := coalesce(v_r.final_fare_fcfa, v_r.fare_fcfa, 0);

  update public.rides
     set status = 'completed', completed_at = now()
   where id = v_r.id
     and status = 'awaiting_payment';

  if found then
    perform public.safe_notify(v_r.client_id, 'ride_completed', 'Course terminee',
      'Montant : ' || v_montant || ' FCFA. Merci de votre fidelite.',
      jsonb_build_object('ride_id', v_r.id));
    if v_r.provider_id is not null then
      perform public.safe_notify(v_r.provider_id, 'ride_completed', 'Paiement encaisse',
        'Course terminee. Montant : ' || v_montant || ' FCFA.',
        jsonb_build_object('ride_id', v_r.id));
    end if;
  end if;

  return found;
end;
$$;

-- 5. Clôture automatique périodique
create or replace function public.cloturer_courses_paiement()
returns integer
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_grace integer;
  v_r     record;
  v_n     integer := 0;
begin
  select coalesce(
    (select c.value_int from public.app_config c where c.key = 'paiement_grace_min'),
    10)
    into v_grace;
  if v_grace is null or v_grace < 0 then
    v_grace := 10;
  end if;

  for v_r in
    select r.id
      from public.rides r
     where r.status = 'awaiting_payment'
       and (
         (r.driver_confirmed_paid_at is not null
          and r.client_confirmed_paid_at is not null)
         or (r.momo_paid_at is not null
             and now() >= r.momo_paid_at + make_interval(mins => v_grace))
       )
     order by r.destination_arrived_at nulls last
     limit 200
  loop
    begin
      if public.clore_ride_si_paye(v_r.id) then
        v_n := v_n + 1;
      end if;
    exception when others then
      raise warning 'cloturer_courses_paiement : course % non cloturee : %',
        v_r.id, sqlerrm;
    end;
  end loop;

  return v_n;
end;
$$;

-- 6. Purge des awaiting_payment trop anciens
create or replace function public.purger_courses_attente_paiement(
  p_heures integer default 2
)
returns integer
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_grace integer;
  v_r     record;
  v_n     integer := 0;
begin
  select coalesce(
    (select c.value_int from public.app_config c where c.key = 'paiement_grace_min'),
    10)
    into v_grace;
  if v_grace is null or v_grace < 0 then
    v_grace := 10;
  end if;

  for v_r in
    select r.id, r.client_id, r.provider_id,
           coalesce(r.final_fare_fcfa, r.fare_fcfa, 0) as montant
      from public.rides r
     where r.status = 'awaiting_payment'
       and coalesce(r.destination_arrived_at, r.updated_at, r.created_at)
             < now() - make_interval(hours => greatest(p_heures, 1))
       and not (
         r.momo_paid_at is not null
         and now() < r.momo_paid_at + make_interval(mins => v_grace)
       )
     order by coalesce(r.destination_arrived_at, r.updated_at, r.created_at)
     limit 200
  loop
    begin
      update public.rides
         set status = 'cancelled', cancelled_at = now(),
             cancelled_by = null,
             cancel_reason = 'Delai de confirmation depasse'
       where id = v_r.id
         and status = 'awaiting_payment';

      if found then
        v_n := v_n + 1;

        delete from public.ride_otp where ride_id = v_r.id;

        perform public.safe_notify(v_r.client_id, 'ride_cancelled',
          'Course annulee',
          'Le paiement de la course n''a pas ete confirme a temps : '
          'elle est annulee (montant concerne : ' || v_r.montant || ' FCFA).',
          jsonb_build_object('ride_id', v_r.id));

        if v_r.provider_id is not null then
          perform public.safe_notify(v_r.provider_id, 'ride_cancelled',
            'Course annulee',
            'Paiement non confirme dans le delai : la course est annulee, '
            'aucune commission ne sera prelevee.',
            jsonb_build_object('ride_id', v_r.id));
        end if;
      end if;
    exception when others then
      raise warning 'purger_courses_attente_paiement : course % non purgee : %',
        v_r.id, sqlerrm;
    end;
  end loop;

  return v_n;
end;
$$;

revoke all on function public.cloturer_courses_paiement()
  from public, anon, authenticated;
revoke all on function public.purger_courses_attente_paiement(integer)
  from public, anon, authenticated;

-- 7. Programmation pg_cron
do $$
declare r record;
begin
  for r in select jobid from cron.job
    where jobname in ('montotem_ride_paiement_cloture',
                      'montotem_ride_paiement_purge')
  loop
    perform cron.unschedule(r.jobid);
  end loop;

  perform cron.schedule('montotem_ride_paiement_cloture', '*/2 * * * *',
    'select public.cloturer_courses_paiement();');
  perform cron.schedule('montotem_ride_paiement_purge', '*/2 * * * *',
    'select public.purger_courses_attente_paiement();');
end $$;

commit;

select jobname, schedule, active
  from cron.job
 where jobname like 'montotem_ride_paiement%'
 order by jobname;
