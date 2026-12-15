-- Read-only verification of the deployed provider-discovery privacy contract.
begin transaction read only;

do $verify$
declare
  v_signature text;
  v_proc regprocedure;
  v_result text;
  v_definition text;
  v_public_execute boolean;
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
      raise exception 'RPC absente: %', v_signature;
    end if;
    v_is_public_map := v_signature = 'public.providers_map_public()';

    if not has_function_privilege('authenticated', v_proc, 'execute') then
      raise exception 'authenticated ne peut pas exécuter %', v_signature;
    end if;
    if v_is_public_map
       and not has_function_privilege('anon', v_proc, 'execute') then
      raise exception 'providers_map_public doit rester disponible aux visiteurs';
    end if;
    if not v_is_public_map
       and has_function_privilege('anon', v_proc, 'execute') then
      raise exception 'anon peut exécuter %', v_signature;
    end if;

    select exists (
      select 1
        from pg_catalog.pg_proc p
        cross join lateral pg_catalog.aclexplode(
          coalesce(p.proacl, pg_catalog.acldefault('f', p.proowner))
        ) acl
       where p.oid = v_proc
         and acl.grantee = 0
         and acl.privilege_type = 'EXECUTE'
    ) into v_public_execute;
    if v_public_execute then
      raise exception 'PUBLIC peut exécuter %', v_signature;
    end if;

    v_result := pg_catalog.lower(pg_catalog.pg_get_function_result(v_proc));
    if v_result like '%telephone%'
       or v_result like '%phone%'
       or v_result like '%contact_phone%' then
      raise exception 'Type de retour contenant un téléphone: % -> %',
        v_signature, v_result;
    end if;
  end loop;

  v_proc := to_regprocedure(
    'public.providers_in_bounds(double precision,double precision,numeric,integer)'
  );
  v_definition := pg_catalog.lower(pg_catalog.pg_get_functiondef(v_proc));
  if v_definition not like '%st_dwithin%'
     or v_definition not like '%p_radius_km > 15%'
     or v_definition not like '%coalesce(p_limit, 150)%'
     or v_definition not like '%), 150)%' then
    raise exception 'providers_in_bounds ne prouve plus le rayon/limite attendus';
  end if;

  v_proc := to_regprocedure(
    'public.providers_nearby(double precision,double precision,numeric,integer)'
  );
  v_definition := pg_catalog.lower(pg_catalog.pg_get_functiondef(v_proc));
  if v_definition not like '%public.providers_in_bounds%'
     or v_definition not like '%p_lat%'
     or v_definition not like '%p_lng%'
     or v_definition not like '%p_radius_km%' then
    raise exception 'providers_nearby ne délègue pas la recherche bornée';
  end if;

  v_proc := to_regprocedure(
    'public.providers_nearest(double precision,double precision,text,text,numeric,integer)'
  );
  v_definition := pg_catalog.lower(pg_catalog.pg_get_functiondef(v_proc));
  if v_definition not like '%p_radius_km > 25%'
     or v_definition not like '%), 40)%'
     or v_definition not like '%round(r.latitude::numeric, 3)%'
     or v_definition not like '%round(r.longitude::numeric, 3)%' then
    raise exception 'providers_nearest ne respecte plus le rayon/plafond/précision attendus';
  end if;

  foreach v_signature in array array[
    'public.providers_in_bounds_before_phone_policy(double precision,double precision,double precision,double precision,integer)',
    'public.providers_nearby_before_phone_policy()',
    'public.providers_nearest_before_position_redaction(double precision,double precision,text,text,numeric,integer)'
  ] loop
    v_proc := to_regprocedure(v_signature);
    if v_proc is null then
      raise exception 'Fonction legacy attendue absente: %', v_signature;
    end if;
    if has_function_privilege('authenticated', v_proc, 'execute')
       or has_function_privilege('anon', v_proc, 'execute') then
      raise exception 'Fonction legacy encore exécutable: %', v_signature;
    end if;
  end loop;
end
$verify$;

select
  p.oid::regprocedure as rpc,
  pg_catalog.pg_get_function_result(p.oid) as return_type,
  has_function_privilege('authenticated', p.oid, 'execute') as authenticated_execute,
  has_function_privilege('anon', p.oid, 'execute') as anon_execute
from pg_catalog.pg_proc p
where p.oid in (
  to_regprocedure(
    'public.providers_in_bounds(double precision,double precision,numeric,integer)'
  ),
  to_regprocedure(
    'public.providers_nearby(double precision,double precision,numeric,integer)'
  ),
  to_regprocedure(
    'public.providers_nearest(double precision,double precision,text,text,numeric,integer)'
  ),
  to_regprocedure('public.providers_map_public()')
)
order by p.proname;

commit;
