begin;

-- The SOS assistant requires authentication. Keep matching available to
-- authenticated clients while redacting contact and identity data below.
revoke all on function public.sos_match_providers(
  text, text, double precision, double precision, numeric, integer
) from public, anon;
grant execute on function public.sos_match_providers(
  text, text, double precision, double precision, numeric, integer
) to authenticated;

revoke all on function public.providers_nearest(
  double precision, double precision, text, text, numeric, integer
) from public, anon;
grant execute on function public.providers_nearest(
  double precision, double precision, text, text, numeric, integer
) to authenticated;

-- Keep the sector fallback useful without exposing a provider's identity or
-- phone before an intervention is accepted.
alter function public.providers_nearest(
  double precision, double precision, text, text, numeric, integer
) rename to providers_nearest_internal;
revoke all on function public.providers_nearest_internal(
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
  telephone text,
  note_moyenne numeric,
  disponible boolean
)
language sql
stable
security definer
set search_path = ''
as $function$
  select
    r.id,
    'Prestataire'::text,
    r.metier,
    r.provider_kind,
    r.latitude,
    r.longitude,
    r.distance_m,
    r.eta_min,
    r.travel_fee_fcfa,
    null::text,
    r.note_moyenne,
    r.disponible
  from public.providers_nearest_internal(
    p_lat, p_lng, p_kind, p_vehicle, p_radius_km, p_limit
  ) as r;
$function$;
revoke all on function public.providers_nearest(
  double precision, double precision, text, text, numeric, integer
) from public, anon;
grant execute on function public.providers_nearest(
  double precision, double precision, text, text, numeric, integer
) to authenticated;

-- Guest map points use a 0.01-degree grid (roughly 1.1 km in Benin). Return
-- categories only: no row UUID, name, contact, address, or business identity.
-- The fixed cap prevents an unbounded public listing; no client argument can
-- raise it. Visibility is evaluated at level 1, while approval remains an
-- independent requirement.
drop function if exists public.providers_map_public();

create function public.providers_map_public()
returns table (
  metier        text,
  latitude      double precision,
  longitude     double precision,
  disponible    boolean,
  verifie       boolean,
  provider_kind text
)
language sql
stable
security definer
set search_path = public, extensions
as $$
  select
    p.metier,
    round(p.latitude::numeric, 2)::double precision,
    round(p.longitude::numeric, 2)::double precision,
    p.disponible,
    true,
    p.provider_kind
  from public.providers as p
  join public.profiles as pf on pf.id = p.id
  where p.statut_validation = 'approved'
    and not pf.is_suspended
    and p.latitude is not null
    and p.longitude is not null
    and public.pro_est_visible(p.id, 1)
  limit 100;
$$;

revoke all on function public.providers_map_public()
  from public, anon, authenticated;
grant execute on function public.providers_map_public()
  to anon, authenticated;

-- The map's optional vehicle filter is only useful for signed-in provider
-- records; it returns stable provider UUIDs and is not needed by guests.
revoke all on function public.provider_vehicle_map() from public, anon;
grant execute on function public.provider_vehicle_map() to authenticated;

-- A provider's catalog is no longer an anonymous endpoint. Keep its existing
-- response except for payment capability and document-category metadata.
alter function public.provider_public_catalog(uuid)
  rename to provider_public_catalog_internal;
revoke all on function public.provider_public_catalog_internal(uuid)
  from public, anon, authenticated;

create function public.provider_public_catalog(p_provider uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $function$
  select case
    when public.pro_est_visible(p_provider, 1) then
      public.provider_public_catalog_internal(p_provider)
        - array[
          'accepte_mobile_money', 'momo_numero', 'momo_operateur',
          'mobile_money', 'id_document_type', 'document_category'
        ]
    else null
  end;
$function$;
revoke all on function public.provider_public_catalog(uuid) from public, anon;
grant execute on function public.provider_public_catalog(uuid)
  to authenticated;

-- Strip identity/contact fields from both SOS match versions. Keep the
-- pseudonymous provider ID required by the authenticated intervention action.
alter function public.sos_match_providers(
  text, text, double precision, double precision, numeric, integer
) rename to sos_match_providers_internal;
revoke all on function public.sos_match_providers_internal(
  text, text, double precision, double precision, numeric, integer
) from public, anon, authenticated;

create function public.sos_match_providers(
  p_vehicule text,
  p_panne text,
  p_lat double precision,
  p_lng double precision,
  p_rayon_km numeric default 15,
  p_limit integer default 5
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $function$
  select coalesce(
    pg_catalog.jsonb_agg(
      r.item - array[
        'nom', 'business_name', 'telephone', 'phone', 'first_name',
        'last_name', 'full_name', 'email', 'photo_url', 'adresse', 'address'
      ]
      order by r.ordinality
    ),
    '[]'::jsonb
  )
  from pg_catalog.jsonb_array_elements(
    coalesce(
      public.sos_match_providers_internal(
        p_vehicule, p_panne, p_lat, p_lng, p_rayon_km, p_limit
      ),
      '[]'::jsonb
    )
  ) with ordinality as r(item, ordinality);
$function$;
revoke all on function public.sos_match_providers(
  text, text, double precision, double precision, numeric, integer
) from public, anon;
grant execute on function public.sos_match_providers(
  text, text, double precision, double precision, numeric, integer
) to authenticated;

alter function public.sos_match_providers_v2(
  text, text, double precision, double precision, numeric, integer, boolean, text
) rename to sos_match_providers_v2_internal;
revoke all on function public.sos_match_providers_v2_internal(
  text, text, double precision, double precision, numeric, integer, boolean, text
) from public, anon, authenticated;

create function public.sos_match_providers_v2(
  p_vehicule text,
  p_panne text,
  p_lat double precision,
  p_lng double precision,
  p_rayon_km numeric default 15,
  p_limit integer default 5,
  p_verifies_seuls boolean default false,
  p_pays text default 'BJ'
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $function$
  select coalesce(
    pg_catalog.jsonb_agg(
      r.item - array[
        'nom', 'business_name', 'telephone', 'phone', 'first_name',
        'last_name', 'full_name', 'email', 'photo_url', 'adresse', 'address'
      ]
      order by r.ordinality
    ),
    '[]'::jsonb
  )
  from pg_catalog.jsonb_array_elements(
    coalesce(
      public.sos_match_providers_v2_internal(
        p_vehicule, p_panne, p_lat, p_lng, p_rayon_km, p_limit,
        p_verifies_seuls, p_pays
      ),
      '[]'::jsonb
    )
  ) with ordinality as r(item, ordinality);
$function$;
revoke all on function public.sos_match_providers_v2(
  text, text, double precision, double precision, numeric, integer, boolean, text
) from public, anon;
grant execute on function public.sos_match_providers_v2(
  text, text, double precision, double precision, numeric, integer, boolean, text
) to authenticated;

-- Only mission participants may see payment account details. Full names and
-- personal phone numbers are released to both parties only after acceptance.
alter function public.mission_build_json(public.missions, uuid, boolean)
  rename to mission_build_json_internal;
revoke all on function public.mission_build_json_internal(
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
  v_participant boolean := p_viewer = m.client_id
                        or p_viewer = m.provider_id;
  v_reveal_contact boolean := v_participant
    and m.status in ('accepted', 'arrived', 'working', 'completed');
  v_reveal_payment boolean := v_participant
    and m.status in ('pending', 'accepted', 'arrived', 'working', 'completed');
begin
  v_result := public.mission_build_json_internal(m, p_viewer, p_admin);

  return v_result || pg_catalog.jsonb_build_object(
    'client_name',
      case when v_reveal_contact then v_result -> 'client_name'
           else pg_catalog.to_jsonb('Client'::text) end,
    'provider_name',
      case when v_reveal_contact then v_result -> 'provider_name'
           else pg_catalog.to_jsonb('Prestataire'::text) end,
    'client_phone',
      case when v_reveal_contact and p_viewer = m.provider_id
           then v_result -> 'client_phone' else 'null'::jsonb end,
    'provider_phone',
      case when v_reveal_contact and p_viewer = m.client_id
           then v_result -> 'provider_phone' else 'null'::jsonb end,
    'provider_momo',
      case when v_reveal_payment then v_result -> 'provider_momo'
           else 'null'::jsonb end
  );
end;
$function$;
revoke all on function public.mission_build_json(
  public.missions, uuid, boolean
) from public, anon, authenticated;

-- SOS participant details reveal only the other party's contact, and only
-- after acceptance. The matching response and sector fallback stay anonymous.
create or replace function public.sos_details(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $function$
declare
  v_uid uuid := auth.uid();
  v_row public.sos_interventions;
  v_reveal_identity boolean := false;
  v_contact_name text;
  v_contact_phone text;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE';
  end if;

  select * into v_row
    from public.sos_interventions
   where id = p_id;
  if not found then
    raise exception 'INTROUVABLE';
  end if;
  if v_row.client_id <> v_uid
     and not public.is_admin()
     and (v_row.prestataire_id is null or v_row.prestataire_id <> v_uid) then
    raise exception 'NON_AUTORISE';
  end if;

  v_reveal_identity := coalesce(
    v_uid in (v_row.client_id, v_row.prestataire_id)
      and v_row.statut in (
        'ACCEPTEE', 'ATTACHEE', 'EN_COURS', 'TERMINEE', 'PAYEE', 'NOTEE'
      ),
    false
  );

  if v_reveal_identity and v_uid = v_row.client_id then
    select
      coalesce(
        nullif(pg_catalog.btrim(p.business_name), ''),
        nullif(
          pg_catalog.btrim(pg_catalog.concat_ws(' ', pf.first_name, pf.last_name)),
          ''
        ),
        'Prestataire'
      ),
      pf.phone
      into v_contact_name, v_contact_phone
      from public.providers as p
      join public.profiles as pf on pf.id = p.id
     where p.id = v_row.prestataire_id;
  elsif v_reveal_identity then
    select
      nullif(
        pg_catalog.btrim(pg_catalog.concat_ws(' ', pf.first_name, pf.last_name)),
        ''
      ),
      pf.phone
      into v_contact_name, v_contact_phone
      from public.profiles as pf
     where pf.id = v_row.client_id;
  end if;

  return pg_catalog.jsonb_build_object(
    'id', v_row.id,
    'client_id', v_row.client_id,
    'prestataire_id', v_row.prestataire_id,
    'vehicule_code', v_row.vehicule_code,
    'panne_code', v_row.panne_code,
    'niveau_securite', v_row.niveau_securite,
    'gps_lat', v_row.gps_lat,
    'gps_lng', v_row.gps_lng,
    'repere_local', v_row.repere_local,
    'description', v_row.description,
    'devis', v_row.devis,
    'statut', v_row.statut,
    'created_at', v_row.created_at,
    'updated_at', v_row.updated_at,
    'contact_name', v_contact_name,
    'contact_phone', v_contact_phone,
    'avis', (
      select pg_catalog.jsonb_build_object(
        'stars', r.stars, 'comment', r.comment, 'created_at', r.created_at
      )
        from public.sos_reviews as r
       where r.intervention_id = p_id
    ),
    'events', (
      select coalesce(
        pg_catalog.jsonb_agg(
          pg_catalog.jsonb_build_object(
            'kind', e.kind, 'payload', e.payload, 'created_at', e.created_at
          )
          order by e.created_at
        ),
        '[]'::jsonb
      )
        from public.mission_events as e
       where e.sos_intervention_id = p_id
    )
  );
end;
$function$;
revoke all on function public.sos_details(uuid) from public, anon;
grant execute on function public.sos_details(uuid) to authenticated;

-- These admin RPCs retain their authenticated grants and server-side is_admin
-- checks; neither PUBLIC nor anon should inherit execute permission.
revoke all on function public.admin_dashboard_stats() from public, anon;
grant execute on function public.admin_dashboard_stats() to authenticated;
revoke all on function public.admin_finance_summary(integer) from public, anon;
grant execute on function public.admin_finance_summary(integer) to authenticated;
revoke all on function public.admin_resolve_report(
  uuid, text, text, boolean
) from public, anon;
grant execute on function public.admin_resolve_report(
  uuid, text, text, boolean
) to authenticated;
revoke all on function public.admin_sondage_creer(text, text[])
  from public, anon;
grant execute on function public.admin_sondage_creer(text, text[])
  to authenticated;
revoke all on function public.admin_sondage_clore(uuid) from public, anon;
grant execute on function public.admin_sondage_clore(uuid) to authenticated;

commit;

-- Rollback (manual; keep the admin RPC revocations from this and the preceding
-- migration in place). WARNING: reversing the catalog/SOS wrappers restores
-- pre-acceptance identity or metadata exposure to anon; prefer roll-forward.
-- drop function public.mission_build_json(public.missions, uuid, boolean);
-- alter function public.mission_build_json_internal(public.missions, uuid, boolean)
--   rename to mission_build_json;
-- drop function public.sos_match_providers_v2(
--   text, text, double precision, double precision, numeric, integer, boolean, text);
-- alter function public.sos_match_providers_v2_internal(
--   text, text, double precision, double precision, numeric, integer, boolean, text)
--   rename to sos_match_providers_v2;
-- revoke all on function public.sos_match_providers_v2(
--   text, text, double precision, double precision, numeric, integer, boolean, text)
--   from public, anon, authenticated;
-- grant execute on function public.sos_match_providers_v2(
--   text, text, double precision, double precision, numeric, integer, boolean, text)
--   to anon, authenticated;
-- drop function public.sos_match_providers(
--   text, text, double precision, double precision, numeric, integer);
-- alter function public.sos_match_providers_internal(
--   text, text, double precision, double precision, numeric, integer)
--   rename to sos_match_providers;
-- revoke all on function public.sos_match_providers(
--   text, text, double precision, double precision, numeric, integer)
--   from public, anon, authenticated;
-- grant execute on function public.sos_match_providers(
--   text, text, double precision, double precision, numeric, integer)
--   to authenticated;
-- drop function public.provider_public_catalog(uuid);
-- alter function public.provider_public_catalog_internal(uuid)
--   rename to provider_public_catalog;
-- revoke all on function public.provider_public_catalog(uuid)
--   from public, anon, authenticated;
-- grant execute on function public.provider_public_catalog(uuid)
--   to anon, authenticated;
-- drop function public.providers_nearest(
--   double precision, double precision, text, text, numeric, integer);
-- alter function public.providers_nearest_internal(
--   double precision, double precision, text, text, numeric, integer)
--   rename to providers_nearest;
-- revoke all on function public.providers_nearest(
--   double precision, double precision, text, text, numeric, integer)
--   from public;
-- grant execute on function public.providers_nearest(
--   double precision, double precision, text, text, numeric, integer)
--   to anon, authenticated;
-- grant execute on function public.provider_vehicle_map()
--   to anon, authenticated;
-- create or replace function public.sos_details(p_id uuid)
-- returns jsonb language plpgsql stable security definer
-- set search_path = public as $rollback$
-- declare
--   v_uid uuid := auth.uid();
--   v_row public.sos_interventions;
-- begin
--   if v_uid is null then raise exception 'NON_CONNECTE'; end if;
--   select * into v_row from public.sos_interventions where id = p_id;
--   if not found then raise exception 'INTROUVABLE'; end if;
--   if v_row.client_id <> v_uid and not public.is_admin()
--      and (v_row.prestataire_id is null or v_row.prestataire_id <> v_uid) then
--     raise exception 'NON_AUTORISE';
--   end if;
--   return jsonb_build_object(
--     'id', v_row.id, 'client_id', v_row.client_id,
--     'prestataire_id', v_row.prestataire_id,
--     'vehicule_code', v_row.vehicule_code, 'panne_code', v_row.panne_code,
--     'niveau_securite', v_row.niveau_securite,
--     'gps_lat', v_row.gps_lat, 'gps_lng', v_row.gps_lng,
--     'repere_local', v_row.repere_local, 'description', v_row.description,
--     'devis', v_row.devis, 'statut', v_row.statut,
--     'created_at', v_row.created_at, 'updated_at', v_row.updated_at,
--     'avis', (select jsonb_build_object(
--       'stars', r.stars, 'comment', r.comment, 'created_at', r.created_at)
--       from public.sos_reviews r where r.intervention_id = p_id),
--     'events', (select coalesce(jsonb_agg(jsonb_build_object(
--       'kind', e.kind, 'payload', e.payload, 'created_at', e.created_at)
--       order by e.created_at), '[]'::jsonb)
--       from public.mission_events e where e.sos_intervention_id = p_id)
--   );
-- end;
-- $rollback$;
-- revoke all on function public.sos_details(uuid) from public, anon;
-- grant execute on function public.sos_details(uuid) to authenticated;
