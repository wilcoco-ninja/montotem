-- Run after 20261213000001_provider_phone_after_acceptance.sql.
-- All fixtures and configuration changes are rolled back.
begin;

set local role postgres;
set local search_path = public, extensions;

update public.app_config
   set value_int = 2
 where key = 'contact.phone.completed_window_hours';

insert into auth.users (id, email, encrypted_password) values
  ('c1000000-0000-4000-8000-000000000001', 'phone-client@test.local', 'x'),
  ('c1000000-0000-4000-8000-000000000002', 'phone-provider@test.local', 'x'),
  ('c1000000-0000-4000-8000-000000000003', 'phone-third@test.local', 'x');

insert into public.profiles (id, role, phone, first_name, last_name) values
  ('c1000000-0000-4000-8000-000000000001', 'client', '+22990000101', 'Test', 'Client'),
  ('c1000000-0000-4000-8000-000000000002', 'provider', '+22990000102', 'Test', 'Provider'),
  ('c1000000-0000-4000-8000-000000000003', 'client', '+22990000103', 'Test', 'Third');

insert into public.providers (
  id, business_name, metier, provider_kind, latitude, longitude,
  statut_validation, disponible
) values (
  'c1000000-0000-4000-8000-000000000002', 'Test Provider', 'mecanicien',
  'mecanicien', 6.3703, 2.3912, 'approved', true
);

insert into public.missions (
  id, client_id, provider_id, vehicle_type, problem,
  client_lat, client_lng, provider_lat, provider_lng, provider_pos_at,
  status, work_ended_at
) values
  ('c2000000-0000-4000-8000-000000000001',
   'c1000000-0000-4000-8000-000000000001',
   'c1000000-0000-4000-8000-000000000002',
   'moto', 'Demande en attente', 6.37, 2.39, 6.371234, 2.391234, now(),
   'pending', null),
  ('c2000000-0000-4000-8000-000000000002',
   'c1000000-0000-4000-8000-000000000001',
   'c1000000-0000-4000-8000-000000000002',
   'moto', 'Demande acceptee', 6.37, 2.39, 6.371234, 2.391234, now(),
   'accepted', null),
  ('c2000000-0000-4000-8000-000000000004',
   'c1000000-0000-4000-8000-000000000001',
   'c1000000-0000-4000-8000-000000000002',
   'moto', 'Demande terminee recemment', 6.37, 2.39, 6.371234, 2.391234,
   now(),
   'completed', now() - interval '1 hour'),
  ('c2000000-0000-4000-8000-000000000003',
   'c1000000-0000-4000-8000-000000000001',
   'c1000000-0000-4000-8000-000000000002',
   'moto', 'Demande terminee', 6.37, 2.39, 6.371234, 2.391234, now(),
   'completed', now() - interval '3 hours');

insert into public.rides (
  id, client_id, provider_id, service_kind, status, pickup, dropoff,
  fare_fcfa, provider_lat, provider_lng, provider_pos_at, completed_at
) values
  ('c3000000-0000-4000-8000-000000000001',
   'c1000000-0000-4000-8000-000000000001',
   'c1000000-0000-4000-8000-000000000002',
   'zemidjan', 'accepted',
   st_setsrid(st_makepoint(2.39, 6.37), 4326)::geography,
   st_setsrid(st_makepoint(2.40, 6.38), 4326)::geography,
   500, 6.371234, 2.391234, now(), null),
  ('c3000000-0000-4000-8000-000000000002',
   'c1000000-0000-4000-8000-000000000001',
   'c1000000-0000-4000-8000-000000000002',
   'zemidjan', 'completed',
   st_setsrid(st_makepoint(2.39, 6.37), 4326)::geography,
   st_setsrid(st_makepoint(2.40, 6.38), 4326)::geography,
   500, 6.371234, 2.391234, now(), now() - interval '3 hours');

insert into public.sos_interventions (
  id, client_id, prestataire_id, vehicule_code, panne_code,
  gps_lat, gps_lng, statut
)
select 'c4000000-0000-4000-8000-000000000001',
       'c1000000-0000-4000-8000-000000000001',
       'c1000000-0000-4000-8000-000000000002',
       v.code, p.code, 6.37, 2.39, 'ACCEPTEE'
  from (select code from public.sos_vehicules order by code limit 1) v
 cross join (select code from public.sos_pannes order by code limit 1) p;

insert into public.sos_interventions (
  id, client_id, prestataire_id, vehicule_code, panne_code,
  gps_lat, gps_lng, statut, updated_at
)
select 'c4000000-0000-4000-8000-000000000002',
       'c1000000-0000-4000-8000-000000000001',
       'c1000000-0000-4000-8000-000000000002',
       v.code, p.code, 6.37, 2.39, 'TERMINEE', now() - interval '3 hours'
  from (select code from public.sos_vehicules order by code limit 1) v
 cross join (select code from public.sos_pannes order by code limit 1) p;

insert into public.mission_events (sos_intervention_id, kind, payload, created_at)
values (
  'c4000000-0000-4000-8000-000000000002',
  'SOS_TERMINEE',
  '{"statut":"TERMINEE"}'::jsonb,
  now() - interval '3 hours'
);

do $$
declare
  v_result jsonb;
begin
  if not exists (
    select 1 from public.sos_vehicules
  ) or not exists (
    select 1 from public.sos_pannes
  ) then
    raise exception 'ECHEC setup : le référentiel SOS est vide';
  end if;
  if has_function_privilege(
    'anon', 'public.request_contact_phone(text,uuid)', 'execute'
  ) then
    raise exception 'ECHEC : anon peut exécuter request_contact_phone';
  end if;
  if has_function_privilege(
    'anon', 'public.providers_in_bounds(double precision,double precision,numeric,integer)',
    'execute'
  ) then
    raise exception 'ECHEC : anon peut exécuter providers_in_bounds';
  end if;
  if has_function_privilege(
    'anon', 'public.providers_nearby(double precision,double precision,numeric,integer)',
    'execute'
  ) then
    raise exception 'ECHEC : anon peut exécuter providers_nearby';
  end if;
  if position(
    '150' in pg_get_functiondef(
      'public.providers_in_bounds(double precision,double precision,numeric,integer)'::regprocedure
    )
  ) = 0 then
    raise exception 'ECHEC : la limite de providers_in_bounds doit être 150';
  end if;

  select public.mission_build_json(m, m.client_id, false)
    into v_result
    from public.missions m
   where m.id = 'c2000000-0000-4000-8000-000000000002';
  if v_result->'client_phone' is distinct from 'null'::jsonb
     or v_result->'provider_phone' is distinct from 'null'::jsonb then
    raise exception 'ECHEC : mission_build_json expose un numéro';
  end if;

  select public.ride_build_json(r, r.client_id, false)
    into v_result
    from public.rides r
   where r.id = 'c3000000-0000-4000-8000-000000000001';
  if v_result->'client_phone' is distinct from 'null'::jsonb
     or v_result->'provider_phone' is distinct from 'null'::jsonb then
    raise exception 'ECHEC : ride_build_json expose un numéro';
  end if;
end
$$;

set local role authenticated;
set local "request.jwt.claim.sub" = 'c1000000-0000-4000-8000-000000000001';

do $$
declare
  v_result jsonb;
  v_rows integer;
  v_vehicule text;
  v_panne text;
begin
  if exists (
    select 1 from public.profiles
     where id = 'c1000000-0000-4000-8000-000000000002'
  ) then
    raise exception 'ECHEC : lecture directe du profil d''un tiers autorisée';
  end if;
  if not exists (
    select 1 from public.profiles
     where id = 'c1000000-0000-4000-8000-000000000001'
       and phone = '+22990000101'
  ) then
    raise exception 'ECHEC : le titulaire ne peut plus lire son propre numéro';
  end if;

  begin
    perform public.request_contact_phone(
      'mission', 'c2000000-0000-4000-8000-000000000001'
    );
    raise exception 'ECHEC : demande en attente a révélé un téléphone';
  exception when insufficient_privilege then
    null;
  end;

  begin
    perform public.request_contact_phone(
      'mission', 'c2000000-0000-4000-8000-000000000003'
    );
    raise exception 'ECHEC : demande hors fenêtre a révélé un téléphone';
  exception when insufficient_privilege then
    null;
  end;

  begin
    perform public.request_contact_phone(
      'course', 'c3000000-0000-4000-8000-000000000002'
    );
    raise exception 'ECHEC : course hors fenêtre a révélé un téléphone';
  exception when insufficient_privilege then
    null;
  end;

  begin
    perform public.request_contact_phone(
      'sos', 'c4000000-0000-4000-8000-000000000002'
    );
    raise exception 'ECHEC : SOS hors fenêtre a révélé un téléphone';
  exception when insufficient_privilege then
    null;
  end;

  v_result := public.request_contact_phone(
    'mission', 'c2000000-0000-4000-8000-000000000002'
  );
  if v_result <> '{"contact_phone":"+22990000102"}'::jsonb
     or (select count(*) from jsonb_object_keys(v_result)) <> 1 then
    raise exception 'ECHEC : la demande acceptée doit renvoyer uniquement le téléphone adverse';
  end if;
  v_result := public.mission_to_json(
    'c2000000-0000-4000-8000-000000000001'
  );
  if v_result->'provider_lat' is distinct from 'null'::jsonb
     or v_result->'provider_lng' is distinct from 'null'::jsonb then
    raise exception 'ECHEC : une mission en attente expose la position exacte';
  end if;
  v_result := public.mission_to_json(
    'c2000000-0000-4000-8000-000000000002'
  );
  if v_result->>'provider_lat' <> '6.371234'
     or v_result->>'provider_lng' <> '2.391234' then
    raise exception 'ECHEC : le client ne reçoit pas la position exacte après acceptation';
  end if;
  v_result := public.mission_to_json(
    'c2000000-0000-4000-8000-000000000003'
  );
  if v_result->'provider_lat' is distinct from 'null'::jsonb
     or v_result->'provider_lng' is distinct from 'null'::jsonb then
    raise exception 'ECHEC : une mission terminée expose encore la position exacte';
  end if;

  v_result := public.request_contact_phone(
    'mission', 'c2000000-0000-4000-8000-000000000004'
  );
  if v_result <> '{"contact_phone":"+22990000102"}'::jsonb then
    raise exception 'ECHEC : le contact doit rester disponible dans la fenêtre post-fin';
  end if;

  v_result := public.request_contact_phone(
    'course', 'c3000000-0000-4000-8000-000000000001'
  );
  if v_result <> '{"contact_phone":"+22990000102"}'::jsonb then
    raise exception 'ECHEC : la course acceptée ne renvoie pas le contact adverse';
  end if;
  v_result := public.ride_details('c3000000-0000-4000-8000-000000000001');
  if v_result->>'provider_lat' <> '6.371234'
     or v_result->>'provider_lng' <> '2.391234' then
    raise exception 'ECHEC : le client ne reçoit pas la position exacte de la course acceptée';
  end if;
  v_result := public.ride_details('c3000000-0000-4000-8000-000000000002');
  if v_result->'provider_lat' is distinct from 'null'::jsonb
     or v_result->'provider_lng' is distinct from 'null'::jsonb then
    raise exception 'ECHEC : une course terminée expose encore la position exacte';
  end if;

  v_result := public.request_contact_phone(
    'sos', 'c4000000-0000-4000-8000-000000000001'
  );
  if v_result <> '{"contact_phone":"+22990000102"}'::jsonb then
    raise exception 'ECHEC : le SOS accepté ne renvoie pas le contact adverse';
  end if;

  if exists (
    select 1
      from public.providers_in_bounds(6.37, 2.39, 15, 1000) p
     where to_jsonb(p) ?| array['telephone', 'phone', 'contact_phone']
        or not p.disponible
        or not p.verifie
        or p.latitude::numeric <> round(p.latitude::numeric, 3)
        or p.longitude::numeric <> round(p.longitude::numeric, 3)
  ) then
    raise exception 'ECHEC : providers_in_bounds expose un contact ou des positions non conformes';
  end if;
  select count(*) into v_rows
    from public.providers_in_bounds(6.37, 2.39, 15, 1000);
  if v_rows > 150 then
    raise exception 'ECHEC : providers_in_bounds dépasse 150 lignes';
  end if;

  begin
    perform * from public.providers_in_bounds(6.37, 2.39, 15.1, 150);
    raise exception 'ECHEC : rayon supérieur à 15 km accepté';
  exception when invalid_parameter_value then
    null;
  end;

  begin
    perform * from public.providers_in_bounds('NaN'::double precision, 2.39, 15, 20);
    raise exception 'ECHEC : coordonnée NaN acceptée';
  exception when invalid_parameter_value then
    null;
  end;

  if exists (
    select 1
      from public.providers_nearby(6.37, 2.39, 15, 1000) p
     where to_jsonb(p) ?| array['telephone', 'phone', 'contact_phone']
        or not p.disponible
        or not p.verifie
        or p.latitude::numeric <> round(p.latitude::numeric, 3)
        or p.longitude::numeric <> round(p.longitude::numeric, 3)
  ) then
    raise exception 'ECHEC : providers_nearby expose un contact ou des positions non conformes';
  end if;
  select count(*) into v_rows
    from public.providers_nearby(6.37, 2.39, 15, 1000);
  if v_rows > 150 then
    raise exception 'ECHEC : providers_nearby dépasse 150 lignes';
  end if;

  if exists (
    select 1 from public.providers_nearest(6.37, 2.39, null, null, 3, 1000) p
     where to_jsonb(p) ?| array['telephone', 'phone', 'contact_phone']
        or p.latitude::numeric <> round(p.latitude::numeric, 3)
        or p.longitude::numeric <> round(p.longitude::numeric, 3)
  ) then
    raise exception 'ECHEC : providers_nearest expose un contact ou des coordonnées exactes';
  end if;
  if exists (
    select 1 from public.providers_nearby(6.37, 2.39, 15, 1000) p
     where to_jsonb(p) ?| array['telephone', 'phone', 'contact_phone']
  ) then
    raise exception 'ECHEC : providers_nearby expose une colonne de contact';
  end if;
  if exists (
    select 1 from public.providers_map_public() p
     where to_jsonb(p) ?| array['telephone', 'phone', 'contact_phone']
  ) then
    raise exception 'ECHEC : providers_map_public expose une colonne de contact';
  end if;

  select vehicule_code, panne_code into v_vehicule, v_panne
    from public.sos_interventions
   where id = 'c4000000-0000-4000-8000-000000000001';
  v_result := public.sos_match_providers(
    v_vehicule, v_panne, 6.37, 2.39, 15, 1000
  );
  if exists (
    select 1
      from jsonb_array_elements(coalesce(v_result, '[]'::jsonb)) r
     where r ?| array['telephone', 'phone', 'contact_phone']
  ) then
    raise exception 'ECHEC : sos_match_providers expose un numéro';
  end if;
  v_result := public.sos_match_providers_v2(
    v_vehicule, v_panne, 6.37, 2.39, 15, 1000, false, 'BJ'
  );
  if exists (
    select 1
      from jsonb_array_elements(coalesce(v_result, '[]'::jsonb)) r
     where r ?| array['telephone', 'phone', 'contact_phone']
  ) then
    raise exception 'ECHEC : sos_match_providers_v2 expose un numéro';
  end if;

  v_result := public.provider_public_catalog(
    'c1000000-0000-4000-8000-000000000002'
  );
  if v_result is not null
     and v_result ?| array['phone', 'telephone', 'contact_phone'] then
    raise exception 'ECHEC : provider_public_catalog expose un numéro';
  end if;

  v_result := public.mission_to_json(
    'c2000000-0000-4000-8000-000000000002'
  );
  if v_result->'client_phone' is distinct from 'null'::jsonb
     or v_result->'provider_phone' is distinct from 'null'::jsonb then
    raise exception 'ECHEC : mission_to_json expose un numéro';
  end if;

  v_result := public.ride_details('c3000000-0000-4000-8000-000000000001');
  if v_result->'client_phone' is distinct from 'null'::jsonb
     or v_result->'provider_phone' is distinct from 'null'::jsonb then
    raise exception 'ECHEC : ride_details expose un numéro';
  end if;

  v_result := public.sos_details('c4000000-0000-4000-8000-000000000001');
  if v_result->'contact_phone' is distinct from 'null'::jsonb then
    raise exception 'ECHEC : sos_details expose un numéro';
  end if;
  if exists (
    select 1
      from jsonb_array_elements(public.my_missions()) as rows(item)
     where item->>'client_phone' is not null
        or item->>'provider_phone' is not null
  ) then
    raise exception 'ECHEC : my_missions expose un numéro';
  end if;
end
$$;

set local "request.jwt.claim.sub" = 'c1000000-0000-4000-8000-000000000002';
do $$
declare
  v_result jsonb;
begin
  v_result := public.request_contact_phone(
    'mission', 'c2000000-0000-4000-8000-000000000002'
  );
  if v_result <> '{"contact_phone":"+22990000101"}'::jsonb then
    raise exception 'ECHEC : le prestataire doit uniquement recevoir le numéro du client';
  end if;
end
$$;

set local "request.jwt.claim.sub" = 'c1000000-0000-4000-8000-000000000003';
do $$
declare
  v_result jsonb;
begin
  if exists (
    select 1 from public.profiles
     where id = 'c1000000-0000-4000-8000-000000000002'
  ) then
    raise exception 'ECHEC : un compte sans demande lit directement le profil prestataire';
  end if;
  if exists (
    select 1 from public.providers
     where id = 'c1000000-0000-4000-8000-000000000002'
  ) then
    raise exception 'ECHEC : un compte sans demande lit directement le profil prestataire';
  end if;
  if exists (
    select 1 from public.providers_in_bounds(6.37, 2.39, 15, 1000) p
     where to_jsonb(p) ?| array['telephone', 'phone', 'contact_phone']
  ) or exists (
    select 1 from public.providers_nearby(6.37, 2.39, 15, 1000) p
     where to_jsonb(p) ?| array['telephone', 'phone', 'contact_phone']
  ) or exists (
    select 1
      from public.providers_nearest(6.37, 2.39, null, null, 3, 1000) p
     where to_jsonb(p) ?| array['telephone', 'phone', 'contact_phone']
  ) then
    raise exception 'ECHEC : une RPC de découverte expose un numéro sans demande';
  end if;
  v_result := public.provider_public_catalog(
    'c1000000-0000-4000-8000-000000000002'
  );
  if v_result is not null
     and v_result ?| array['phone', 'telephone', 'contact_phone'] then
    raise exception 'ECHEC : le catalogue expose un numéro sans demande';
  end if;
  begin
    perform public.request_contact_phone(
      'mission', 'c2000000-0000-4000-8000-000000000002'
    );
    raise exception 'ECHEC : tiers a obtenu le téléphone d''une demande';
  exception when insufficient_privilege then
    null;
  end;
end
$$;

set local role postgres;
do $$
begin
  if not exists (
    select 1 from public.contact_phone_access_log
     where actor_id = 'c1000000-0000-4000-8000-000000000001'
       and request_type = 'mission'
       and request_id = 'c2000000-0000-4000-8000-000000000002'
       and accessed_at is not null
  ) then
    raise exception 'ECHEC : consultation du téléphone non journalisée';
  end if;
  if has_table_privilege(
    'authenticated', 'public.contact_phone_access_log', 'select'
  ) then
    raise exception 'ECHEC : le journal de contact est lisible par authenticated';
  end if;
end
$$;

rollback;

select 'OK — téléphones de découverte absents, coordonnées bornées, contact uniquement pour participants après acceptation, fenêtre configurable et journal sans numéro' as controle;
