begin;

insert into public.app_config (key, value_int, note)
values (
  'contact.phone.completed_window_hours',
  2,
  'Duree maximale apres la fin d''une demande pendant laquelle les participants peuvent consulter le telephone'
)
on conflict (key) do nothing;

alter function public.providers_nearby()
  rename to providers_nearby_before_phone_policy;
revoke all on function public.providers_nearby_before_phone_policy()
  from public, anon, authenticated;

alter function public.providers_in_bounds(
  double precision, double precision, double precision, double precision, integer
) rename to providers_in_bounds_before_phone_policy;
revoke all on function public.providers_in_bounds_before_phone_policy(
  double precision, double precision, double precision, double precision, integer
) from public, anon, authenticated;

create function public.providers_in_bounds(
  p_lat double precision,
  p_lng double precision,
  p_radius_km numeric default 15,
  p_limit integer default 150
) returns table (
  id uuid,
  nom text,
  metier text,
  latitude double precision,
  longitude double precision,
  photo_url text,
  business_name text,
  adresse text,
  verifie boolean,
  disponible boolean,
  note_moyenne numeric,
  clients_satisfaits integer,
  clients_insatisfaits integer,
  missions_completees integer,
  statut_mission text,
  vehicle_types text[],
  nb_avis integer
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if p_lat is null or p_lng is null
     or p_lat not between -90 and 90
     or p_lng not between -180 and 180
     or p_radius_km is null
     or p_radius_km <= 0
     or p_radius_km > 15 then
    raise exception 'COORDONNEES_INVALIDES' using errcode = '22023';
  end if;

  return query
  select p.id,
         coalesce(
           nullif(pg_catalog.btrim(
             coalesce(pr.first_name, '') || ' ' || coalesce(pr.last_name, '')
           ), ''),
           'Prestataire'
         ),
         p.metier,
         pg_catalog.round(p.latitude::numeric, 3)::double precision,
         pg_catalog.round(p.longitude::numeric, 3)::double precision,
         pr.photo_profil_url,
         p.business_name,
         p.ville,
         true,
         p.disponible,
         p.note_moyenne,
         p.clients_satisfaits,
         p.clients_insatisfaits,
         p.missions_completees,
         p.statut_mission,
         p.vehicle_types,
         (select pg_catalog.count(*)::integer
            from public.mission_reviews mr
           where mr.provider_id = p.id)
    from public.providers p
    join public.profiles pr on pr.id = p.id
   where p.statut_validation = 'approved'
     and p.disponible
     and not pr.is_suspended
     and coalesce(p.provider_kind, '') not in ('zemidjan', 'tricycle_fret')
     and public.pro_est_visible(p.id, 1)
     and extensions.st_dwithin(
       p.location,
       extensions.st_setsrid(
         extensions.st_makepoint(p_lng, p_lat),
         4326
       )::extensions.geography,
       p_radius_km * 1000
     )
   order by (p.palier = 'premium') desc nulls last, p.note_moyenne desc
   limit least(greatest(coalesce(p_limit, 150), 1), 150);
end;
$function$;
revoke all on function public.providers_in_bounds(
  double precision, double precision, numeric, integer
) from public, anon, authenticated;
grant execute on function public.providers_in_bounds(
  double precision, double precision, numeric, integer
) to authenticated;

create function public.providers_nearby(
  p_lat double precision,
  p_lng double precision,
  p_radius_km numeric default 15,
  p_limit integer default 150
) returns table (
  id uuid,
  nom text,
  metier text,
  latitude double precision,
  longitude double precision,
  photo_url text,
  business_name text,
  adresse text,
  verifie boolean,
  disponible boolean,
  note_moyenne numeric,
  clients_satisfaits integer,
  clients_insatisfaits integer,
  missions_completees integer,
  statut_mission text,
  vehicle_types text[],
  nb_avis integer
)
language sql
stable
security definer
set search_path = ''
as $function$
  select *
    from public.providers_in_bounds(p_lat, p_lng, p_radius_km, p_limit);
$function$;
revoke all on function public.providers_nearby(
  double precision, double precision, numeric, integer
) from public, anon, authenticated;
grant execute on function public.providers_nearby(
  double precision, double precision, numeric, integer
) to authenticated;

alter function public.providers_nearest(
  double precision, double precision, text, text, numeric, integer
) rename to providers_nearest_before_position_redaction;
revoke all on function public.providers_nearest_before_position_redaction(
  double precision, double precision, text, text, numeric, integer
) from public, anon, authenticated;
create function public.providers_nearest(
  p_lat double precision,
  p_lng double precision,
  p_kind text default null,
  p_vehicle text default null,
  p_radius_km numeric default 3,
  p_limit integer default 3
)
returns table (
  id uuid,
  nom text,
  metier text,
  provider_kind text,
  latitude double precision,
  longitude double precision,
  distance_m integer,
  eta_min integer,
  travel_fee_fcfa integer,
  note_moyenne numeric,
  disponible boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if p_lat is null or p_lng is null
     or p_lat not between -90 and 90
     or p_lng not between -180 and 180
     or p_radius_km is null
     or p_radius_km <= 0
     or p_radius_km > 25 then
    raise exception 'COORDONNEES_INVALIDES' using errcode = '22023';
  end if;

  return query
  select r.id,
         'Prestataire'::text,
         r.metier,
         r.provider_kind,
         pg_catalog.round(r.latitude::numeric, 3)::double precision,
         pg_catalog.round(r.longitude::numeric, 3)::double precision,
         r.distance_m,
         r.eta_min,
         r.travel_fee_fcfa,
         r.note_moyenne,
         r.disponible
    from public.providers_nearest_internal(
      p_lat,
      p_lng,
      p_kind,
      p_vehicle,
      p_radius_km,
      least(greatest(coalesce(p_limit, 3), 1), 40)
    ) r
    join public.providers p on p.id = r.id
   where p.statut_validation = 'approved'
     and p.disponible
     and public.pro_est_visible(p.id, 1)
   limit least(greatest(coalesce(p_limit, 3), 1), 40);
end;
$function$;
revoke all on function public.providers_nearest(
  double precision, double precision, text, text, numeric, integer
) from public, anon, authenticated;
grant execute on function public.providers_nearest(
  double precision, double precision, text, text, numeric, integer
) to authenticated;

alter function public.mission_build_json(public.missions, uuid, boolean)
  rename to mission_build_json_internal_after_contact;
revoke all on function public.mission_build_json_internal_after_contact(
  public.missions, uuid, boolean
) from public, anon, authenticated;
create function public.mission_build_json(
  m public.missions,
  p_viewer uuid,
  p_admin boolean
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_result jsonb;
  v_reveal_position boolean := p_viewer = m.client_id
    and m.status in ('accepted', 'arrived', 'working');
begin
  v_result := public.mission_build_json_internal_after_contact(
    m, p_viewer, p_admin
  );
  return v_result || pg_catalog.jsonb_build_object(
    'client_phone', null,
    'provider_phone', null,
    'provider_lat',
      case when v_reveal_position then v_result->'provider_lat'
           else 'null'::jsonb end,
    'provider_lng',
      case when v_reveal_position then v_result->'provider_lng'
           else 'null'::jsonb end,
    'provider_pos_at',
      case when v_reveal_position then v_result->'provider_pos_at'
           else 'null'::jsonb end
  );
end;
$function$;
revoke all on function public.mission_build_json(
  public.missions, uuid, boolean
) from public, anon, authenticated;

alter function public.ride_build_json(public.rides, uuid, boolean)
  rename to ride_build_json_internal_after_contact;
revoke all on function public.ride_build_json_internal_after_contact(
  public.rides, uuid, boolean
) from public, anon, authenticated;
create function public.ride_build_json(
  r public.rides,
  p_viewer uuid,
  p_admin boolean
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_result jsonb;
  v_reveal_position boolean := p_viewer = r.client_id
    and r.status in ('accepted', 'arrived', 'en_route_pickup', 'in_progress');
begin
  v_result := public.ride_build_json_internal_after_contact(
    r, p_viewer, p_admin
  );
  return v_result || pg_catalog.jsonb_build_object(
    'client_phone', null,
    'provider_phone', null,
    'provider_lat',
      case when v_reveal_position then v_result->'provider_lat'
           else 'null'::jsonb end,
    'provider_lng',
      case when v_reveal_position then v_result->'provider_lng'
           else 'null'::jsonb end,
    'provider_pos_at',
      case when v_reveal_position then v_result->'provider_pos_at'
           else 'null'::jsonb end
  );
end;
$function$;
revoke all on function public.ride_build_json(
  public.rides, uuid, boolean
) from public, anon, authenticated;

alter function public.sos_details(uuid)
  rename to sos_details_internal_after_contact;
revoke all on function public.sos_details_internal_after_contact(uuid)
  from public, anon, authenticated;
create function public.sos_details(p_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $function$
  select public.sos_details_internal_after_contact(p_id)
      || pg_catalog.jsonb_build_object('contact_phone', null);
$function$;
revoke all on function public.sos_details(uuid) from public, anon;
grant execute on function public.sos_details(uuid) to authenticated;

create table public.contact_phone_access_log (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid not null,
  request_type text not null check (request_type in ('mission', 'course', 'sos')),
  request_id uuid not null,
  accessed_at timestamptz not null default now()
);
create index contact_phone_access_log_request_idx
  on public.contact_phone_access_log (request_type, request_id, accessed_at);
alter table public.contact_phone_access_log enable row level security;
revoke all on public.contact_phone_access_log from public, anon, authenticated;

create function public.request_contact_phone(p_type text, p_id uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_other uuid;
  v_status text;
  v_finished_at timestamptz;
  v_window_hours integer;
  v_phone text;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE' using errcode = '42501';
  end if;
  if p_type is null or p_type not in ('mission', 'course', 'sos')
     or p_id is null then
    raise exception 'DEMANDE_INVALIDE' using errcode = '22023';
  end if;

  if p_type = 'mission' then
    select case when m.client_id = v_uid then m.provider_id
                when m.provider_id = v_uid then m.client_id end,
           m.status,
           m.work_ended_at
      into v_other, v_status, v_finished_at
      from public.missions m
     where m.id = p_id
       and v_uid in (m.client_id, m.provider_id)
     for share of m;
    if not found then
      raise exception 'DEMANDE_NON_AUTORISEE' using errcode = '42501';
    end if;
    if v_status not in ('accepted', 'arrived', 'working', 'completed') then
      raise exception 'CONTACT_NON_DISPONIBLE' using errcode = '42501';
    end if;
    if v_status = 'completed' then
      select c.value_int into v_window_hours
        from public.app_config c
       where c.key = 'contact.phone.completed_window_hours';
      if v_window_hours is null or v_window_hours not between 1 and 24
         or v_finished_at is null
         or v_finished_at + pg_catalog.make_interval(hours => v_window_hours)
              <= pg_catalog.now() then
        raise exception 'CONTACT_NON_DISPONIBLE' using errcode = '42501';
      end if;
    end if;
  elsif p_type = 'course' then
    select case when r.client_id = v_uid then r.provider_id
                when r.provider_id = v_uid then r.client_id end,
           r.status,
           coalesce(r.completed_at, r.destination_arrived_at)
      into v_other, v_status, v_finished_at
      from public.rides r
     where r.id = p_id
       and v_uid in (r.client_id, r.provider_id)
     for share of r;
    if not found then
      raise exception 'DEMANDE_NON_AUTORISEE' using errcode = '42501';
    end if;
    if v_status not in (
      'accepted', 'arrived', 'en_route_pickup', 'in_progress',
      'awaiting_payment', 'disputed', 'completed'
    ) then
      raise exception 'CONTACT_NON_DISPONIBLE' using errcode = '42501';
    end if;
    if v_status in ('awaiting_payment', 'disputed', 'completed') then
      select c.value_int into v_window_hours
        from public.app_config c
       where c.key = 'contact.phone.completed_window_hours';
      if v_window_hours is null or v_window_hours not between 1 and 24
         or v_finished_at is null
         or v_finished_at + pg_catalog.make_interval(hours => v_window_hours)
              <= pg_catalog.now() then
        raise exception 'CONTACT_NON_DISPONIBLE' using errcode = '42501';
      end if;
    end if;
  else
    select case when s.client_id = v_uid then s.prestataire_id
                when s.prestataire_id = v_uid then s.client_id end,
           s.statut,
           (select max(e.created_at)
              from public.mission_events e
             where e.sos_intervention_id = s.id
               and e.kind = 'SOS_TERMINEE')
      into v_other, v_status, v_finished_at
      from public.sos_interventions s
     where s.id = p_id
       and v_uid in (s.client_id, s.prestataire_id)
     for share of s;
    if not found then
      raise exception 'DEMANDE_NON_AUTORISEE' using errcode = '42501';
    end if;
    if v_status not in (
      'ACCEPTEE', 'ATTACHEE', 'EN_COURS', 'TERMINEE', 'PAYEE', 'NOTEE'
    ) then
      raise exception 'CONTACT_NON_DISPONIBLE' using errcode = '42501';
    end if;
    if v_status in ('TERMINEE', 'PAYEE', 'NOTEE') then
      select c.value_int into v_window_hours
        from public.app_config c
       where c.key = 'contact.phone.completed_window_hours';
      if v_window_hours is null or v_window_hours not between 1 and 24
         or v_finished_at is null
         or v_finished_at + pg_catalog.make_interval(hours => v_window_hours)
              <= pg_catalog.now() then
        raise exception 'CONTACT_NON_DISPONIBLE' using errcode = '42501';
      end if;
    end if;
  end if;

  if v_other is null or v_other = v_uid then
    raise exception 'CONTACT_NON_DISPONIBLE' using errcode = '42501';
  end if;

  select p.phone into v_phone
    from public.profiles p
   where p.id = v_other;

  insert into public.contact_phone_access_log (
    actor_id, request_type, request_id
  ) values (v_uid, p_type, p_id);

  return pg_catalog.jsonb_build_object('contact_phone', v_phone);
end;
$function$;
revoke all on function public.request_contact_phone(text, uuid)
  from public, anon;
grant execute on function public.request_contact_phone(text, uuid)
  to authenticated;

commit;

-- Rollback (manual; this restores the earlier discovery and contact behavior):
-- begin;
-- drop function if exists public.request_contact_phone(text, uuid);
-- drop table if exists public.contact_phone_access_log;
-- drop function if exists public.providers_nearby(
--   double precision, double precision, numeric, integer
-- );
-- alter function public.providers_nearby_before_phone_policy()
--   rename to providers_nearby;
-- grant execute on function public.providers_nearby() to authenticated;
-- drop function if exists public.providers_in_bounds(
--   double precision, double precision, numeric, integer
-- );
-- alter function public.providers_in_bounds_before_phone_policy(
--   double precision, double precision, double precision, double precision, integer
-- ) rename to providers_in_bounds;
-- grant execute on function public.providers_in_bounds(
--   double precision, double precision, double precision, double precision, integer
-- ) to authenticated;
-- drop function if exists public.providers_nearest(
--   double precision, double precision, text, text, numeric, integer
-- );
-- alter function public.providers_nearest_before_position_redaction(
--   double precision, double precision, text, text, numeric, integer
-- ) rename to providers_nearest;
-- grant execute on function public.providers_nearest(
--   double precision, double precision, text, text, numeric, integer
-- ) to authenticated;
-- drop function if exists public.mission_build_json(
--   public.missions, uuid, boolean
-- );
-- alter function public.mission_build_json_internal_after_contact(
--   public.missions, uuid, boolean
-- ) rename to mission_build_json;
-- drop function if exists public.ride_build_json(
--   public.rides, uuid, boolean
-- );
-- alter function public.ride_build_json_internal_after_contact(
--   public.rides, uuid, boolean
-- ) rename to ride_build_json;
-- drop function if exists public.sos_details(uuid);
-- alter function public.sos_details_internal_after_contact(uuid)
--   rename to sos_details;
-- delete from public.app_config
--  where key = 'contact.phone.completed_window_hours';
-- commit;
