-- Discovery RPCs stay phone-free, scoped to a caller-supplied GPS fix and capped.
begin;

do $test$
declare
  v_signature text;
  v_proc regprocedure;
  v_result text;
  v_definition text;
  v_row jsonb;
  v_count integer;
  v_is_public_map boolean;
begin
  foreach v_signature in array array[
    'public.providers_in_bounds(double precision,double precision,numeric,integer)',
    'public.providers_nearby(double precision,double precision,numeric,integer)',
    'public.providers_nearest(double precision,double precision,text,text,numeric,integer)',
    'public.providers_map_public()'
  ] loop
    v_proc := to_regprocedure(v_signature);
    if v_proc is null then
      raise exception 'ECHEC : RPC manquante %', v_signature;
    end if;
    v_is_public_map := v_signature = 'public.providers_map_public()';
    if not has_function_privilege('authenticated', v_proc, 'execute') then
      raise exception 'ECHEC : authenticated ne peut pas exécuter %', v_signature;
    end if;
    if v_is_public_map
       and not has_function_privilege('anon', v_proc, 'execute') then
      raise exception 'ECHEC : providers_map_public doit rester publique';
    end if;
    if not v_is_public_map
       and has_function_privilege('anon', v_proc, 'execute') then
      raise exception 'ECHEC : anon peut exécuter %', v_signature;
    end if;
    v_result := lower(pg_get_function_result(v_proc));
    if v_result like '%telephone%'
       or v_result like '%phone%'
       or v_result like '%contact_phone%' then
      raise exception 'ECHEC : le type de retour de % contient un contact', v_signature;
    end if;
  end loop;

  v_proc := to_regprocedure(
    'public.providers_in_bounds(double precision,double precision,numeric,integer)'
  );
  v_definition := lower(pg_get_functiondef(v_proc));
  if v_definition not like '%st_dwithin%'
     or v_definition not like '%p_radius_km > 15%'
     or v_definition not like '%coalesce(p_limit, 150)%'
     or v_definition not like '%), 150)%' then
    raise exception 'ECHEC : rayon ou plafond de providers_in_bounds non borné';
  end if;

  v_proc := to_regprocedure(
    'public.providers_nearest(double precision,double precision,text,text,numeric,integer)'
  );
  v_definition := lower(pg_get_functiondef(v_proc));
  if v_definition not like '%p_radius_km > 25%'
     or v_definition not like '%), 40)%'
     or v_definition not like '%round(r.latitude::numeric, 3)%'
     or v_definition not like '%round(r.longitude::numeric, 3)%' then
    raise exception 'ECHEC : providers_nearest expose des coordonnées exactes ou n''est plus bornée';
  end if;
end
$test$;

set local role authenticated;
set local "request.jwt.claim.sub" = 'c1000000-0000-4000-8000-000000000001';

do $test$
declare
  v_row jsonb;
begin
  select count(*) into v_count
    from public.providers_in_bounds(6.37, 2.39, 15, 1000);
  if v_count > 150 then
    raise exception 'ECHEC : providers_in_bounds dépasse 150 lignes';
  end if;

  select count(*) into v_count
    from public.providers_nearby(6.37, 2.39, 15, 1000);
  if v_count > 150 then
    raise exception 'ECHEC : providers_nearby dépasse 150 lignes';
  end if;

  select count(*) into v_count
    from public.providers_nearest(6.37, 2.39, null, null, 25, 150);
  if v_count > 40 then
    raise exception 'ECHEC : providers_nearest dépasse 40 lignes';
  end if;

  for v_row in
    select to_jsonb(p)
      from public.providers_in_bounds(6.37, 2.39, 15, 1000) p
  loop
    if v_row ?| array['telephone', 'phone', 'contact_phone'] then
      raise exception 'ECHEC : providers_in_bounds renvoie un téléphone';
    end if;
    if v_row->>'disponible' <> 'true'
       or v_row->>'verifie' <> 'true'
       or (v_row->>'latitude')::numeric <> round((v_row->>'latitude')::numeric, 3)
       or (v_row->>'longitude')::numeric <> round((v_row->>'longitude')::numeric, 3) then
      raise exception 'ECHEC : providers_in_bounds renvoie une fiche non conforme';
    end if;
  end loop;

  for v_row in
    select to_jsonb(p)
      from public.providers_nearby(6.37, 2.39, 15, 1000) p
  loop
    if v_row ?| array['telephone', 'phone', 'contact_phone'] then
      raise exception 'ECHEC : providers_nearby renvoie un téléphone';
    end if;
    if v_row->>'disponible' <> 'true'
       or v_row->>'verifie' <> 'true'
       or (v_row->>'latitude')::numeric <> round((v_row->>'latitude')::numeric, 3)
       or (v_row->>'longitude')::numeric <> round((v_row->>'longitude')::numeric, 3) then
      raise exception 'ECHEC : providers_nearby renvoie une fiche non conforme';
    end if;
  end loop;

  if exists (
    select 1
      from public.providers_nearest(6.37, 2.39, null, null, 3, 150) p
     where to_jsonb(p) ?| array['telephone', 'phone', 'contact_phone']
        or p.latitude::numeric <> round(p.latitude::numeric, 3)
        or p.longitude::numeric <> round(p.longitude::numeric, 3)
  ) then
    raise exception 'ECHEC : providers_nearest expose un contact ou des coordonnées exactes';
  end if;
  if exists (
    select 1
      from public.providers_map_public() p
     where to_jsonb(p) ?| array['telephone', 'phone', 'contact_phone']
  ) then
    raise exception 'ECHEC : providers_map_public expose un téléphone';
  end if;

  begin
    perform *
      from public.providers_nearby(6.37, 2.39, 15.1, 150);
    raise exception 'ECHEC : rayon supérieur à 15 km accepté';
  exception when invalid_parameter_value then
    null;
  end;
end
$test$;

rollback;
