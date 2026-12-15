-- Regression checks for provider-data and phone privacy migrations.
-- Run only against a disposable test database after applying migrations.
begin;

set local search_path = public, extensions;

do $$
declare
  v_result text;
  v_body text;
begin
  if has_function_privilege(
    'anon',
    'public.admin_dashboard_stats()',
    'execute'
  ) or has_function_privilege(
    'anon',
    'public.admin_finance_summary(integer)',
    'execute'
  ) or has_function_privilege(
    'anon',
    'public.admin_resolve_report(uuid,text,text,boolean)',
    'execute'
  ) or has_function_privilege(
    'anon',
    'public.admin_sondage_creer(text,text[])',
    'execute'
  ) or has_function_privilege(
    'anon',
    'public.admin_sondage_clore(uuid)',
    'execute'
  ) then
    raise exception 'ECHEC : anon peut exécuter une RPC admin';
  end if;

  if not has_function_privilege(
    'authenticated',
    'public.admin_dashboard_stats()',
    'execute'
  ) or not has_function_privilege(
    'authenticated',
    'public.admin_finance_summary(integer)',
    'execute'
  ) or not has_function_privilege(
    'authenticated',
    'public.admin_resolve_report(uuid,text,text,boolean)',
    'execute'
  ) or not has_function_privilege(
    'authenticated',
    'public.admin_sondage_creer(text,text[])',
    'execute'
  ) or not has_function_privilege(
    'authenticated',
    'public.admin_sondage_clore(uuid)',
    'execute'
  ) then
    raise exception 'ECHEC : authenticated a perdu EXECUTE sur une RPC admin';
  end if;

  if has_function_privilege(
    'anon',
    'public.provider_public_catalog(uuid)',
    'execute'
  ) then
    raise exception 'ECHEC : anon peut exécuter provider_public_catalog';
  end if;
  if not has_function_privilege(
    'authenticated',
    'public.provider_public_catalog(uuid)',
    'execute'
  ) then
    raise exception 'ECHEC : authenticated a perdu provider_public_catalog';
  end if;
  if has_function_privilege(
    'authenticated',
    'public.provider_public_catalog_internal(uuid)',
    'execute'
  ) then
    raise exception 'ECHEC : authenticated peut contourner le masquage du catalogue';
  end if;

  v_body := lower(pg_get_functiondef(
    'public.provider_public_catalog(uuid)'::regprocedure
  ));
  if position('pro_est_visible' in v_body) = 0
     or position('accepte_mobile_money' in v_body) = 0
     or position('momo_numero' in v_body) = 0
     or position('momo_operateur' in v_body) = 0
     or position('id_document_type' in v_body) = 0 then
    raise exception 'ECHEC : provider_public_catalog ne filtre/retire pas les métadonnées privées';
  end if;

  if has_function_privilege(
    'anon',
    'public.sos_match_providers(text,text,double precision,double precision,numeric,integer)',
    'execute'
  ) then
    raise exception 'ECHEC : anon peut exécuter sos_match_providers';
  end if;
  if has_function_privilege(
    'anon',
    'public.providers_nearest(double precision,double precision,text,text,numeric,integer)',
    'execute'
  ) then
    raise exception 'ECHEC : anon peut exécuter providers_nearest';
  end if;
  if not has_function_privilege(
    'authenticated',
    'public.sos_match_providers(text,text,double precision,double precision,numeric,integer)',
    'execute'
  ) then
    raise exception 'ECHEC : authenticated a perdu l''accès à sos_match_providers';
  end if;
  if not has_function_privilege(
    'authenticated',
    'public.providers_nearest(double precision,double precision,text,text,numeric,integer)',
    'execute'
  ) then
    raise exception 'ECHEC : authenticated a perdu l''accès à providers_nearest';
  end if;
  if has_function_privilege(
    'authenticated',
    'public.providers_nearest_internal(double precision,double precision,text,text,numeric,integer)',
    'execute'
  ) then
    raise exception 'ECHEC : authenticated peut contourner le masquage de providers_nearest';
  end if;
  if has_function_privilege(
    'authenticated',
    'public.providers_nearest_before_position_redaction(double precision,double precision,text,text,numeric,integer)',
    'execute'
  ) then
    raise exception 'ECHEC : authenticated peut contourner l''arrondi de providers_nearest';
  end if;
  if has_function_privilege(
    'anon',
    'public.sos_match_providers_v2(text,text,double precision,double precision,numeric,integer,boolean,text)',
    'execute'
  ) then
    raise exception 'ECHEC : anon peut exécuter sos_match_providers_v2';
  end if;
  if not has_function_privilege(
    'authenticated',
    'public.sos_match_providers_v2(text,text,double precision,double precision,numeric,integer,boolean,text)',
    'execute'
  ) then
    raise exception 'ECHEC : authenticated a perdu l''accès à sos_match_providers_v2';
  end if;
  if not has_function_privilege('anon', 'public.providers_map_public()', 'execute') then
    raise exception 'ECHEC : providers_map_public doit rester accessible aux visiteurs';
  end if;
  if has_function_privilege('anon', 'public.provider_vehicle_map()', 'execute') then
    raise exception 'ECHEC : anon peut récupérer des UUID via provider_vehicle_map';
  end if;
  if not has_function_privilege(
    'authenticated',
    'public.provider_vehicle_map()',
    'execute'
  ) then
    raise exception 'ECHEC : authenticated a perdu l''accès à provider_vehicle_map';
  end if;

  v_body := lower(pg_get_functiondef(
    'public.sos_match_providers(text,text,double precision,double precision,numeric,integer)'::regprocedure
  ));
  if position('''nom''' in v_body) = 0
     or position('''business_name''' in v_body) = 0
     or position('''telephone''' in v_body) = 0
     or position('''first_name''' in v_body) = 0
     or position('''phone''' in v_body) = 0 then
    raise exception 'ECHEC : SOS v1 ne retire pas identité et téléphone';
  end if;
  if has_function_privilege(
    'authenticated',
    'public.sos_match_providers_internal(text,text,double precision,double precision,numeric,integer)',
    'execute'
  ) then
    raise exception 'ECHEC : authenticated peut contourner le masquage SOS v1';
  end if;

  v_body := lower(pg_get_functiondef(
    'public.sos_match_providers_v2(text,text,double precision,double precision,numeric,integer,boolean,text)'::regprocedure
  ));
  if position('''nom''' in v_body) = 0
     or position('''business_name''' in v_body) = 0
     or position('''telephone''' in v_body) = 0
     or position('''first_name''' in v_body) = 0
     or position('''phone''' in v_body) = 0 then
    raise exception 'ECHEC : SOS v2 ne retire pas identité et téléphone';
  end if;
  if has_function_privilege(
    'authenticated',
    'public.sos_match_providers_v2_internal(text,text,double precision,double precision,numeric,integer,boolean,text)',
    'execute'
  ) then
    raise exception 'ECHEC : authenticated peut contourner le masquage SOS v2';
  end if;
  if has_function_privilege('anon', 'public.sos_details(uuid)', 'execute')
     or not has_function_privilege(
       'authenticated',
       'public.sos_details(uuid)',
       'execute'
     ) then
    raise exception 'ECHEC : sos_details doit être réservé aux sessions authentifiées';
  end if;

  v_body := lower(pg_get_functiondef(
    'public.mission_build_json(public.missions,uuid,boolean)'::regprocedure
  ));
  if position('v_reveal_contact' in v_body) = 0
     or position('v_reveal_payment' in v_body) = 0
     or position('v_participant' in v_body) = 0 then
    raise exception 'ECHEC : les contacts/coordonnées de paiement ne sont pas bornés aux participants';
  end if;
  if has_function_privilege(
    'authenticated',
    'public.mission_build_json_internal(public.missions,uuid,boolean)',
    'execute'
  ) then
    raise exception 'ECHEC : authenticated peut contourner le masquage des missions';
  end if;

  v_body := lower(pg_get_functiondef(
    'public.providers_nearest(double precision,double precision,text,text,numeric,integer)'::regprocedure
  ));
  if position('''prestataire''::text' in v_body) = 0
     or position('round(r.latitude::numeric, 3)' in v_body) = 0
     or position('round(r.longitude::numeric, 3)' in v_body) = 0 then
    raise exception 'ECHEC : le fallback SOS expose une identité ou des coordonnées exactes';
  end if;
  v_result := lower(pg_get_function_result(
    'public.providers_nearest(double precision,double precision,text,text,numeric,integer)'::regprocedure
  ));
  if v_result like '%telephone%'
     or v_result like '%phone%'
     or v_result like '%contact_phone%' then
    raise exception 'ECHEC : le type de retour providers_nearest contient un téléphone';
  end if;

  v_body := lower(pg_get_functiondef('public.sos_details(uuid)'::regprocedure));
  if position('v_reveal_identity' in v_body) = 0
     or position('acceptee' in v_body) = 0
     or position('v_uid in (v_row.client_id, v_row.prestataire_id)' in v_body) = 0
     or position('contact_name' in v_body) = 0
     or position('contact_phone' in v_body) = 0 then
    raise exception 'ECHEC : les contacts SOS ne sont pas limités à l''après-acceptation';
  end if;

  v_result := lower(pg_get_function_result(
    'public.providers_map_public()'::regprocedure
  ));
  if v_result !~ 'metier text'
     or v_result !~ 'latitude double precision'
     or v_result !~ 'longitude double precision'
     or v_result !~ 'disponible boolean'
     or v_result !~ 'verifie boolean'
     or v_result !~ 'provider_kind text' then
    raise exception 'ECHEC : colonnes de carte invité inattendues : %', v_result;
  end if;
  if v_result ~ '(^|[,( ])(id|provider_id|nom|telephone|phone|business_name|first_name|last_name|email|adresse|address|photo_url)([ ,)]|$)' then
    raise exception 'ECHEC : providers_map_public expose une colonne identifiante : %', v_result;
  end if;

  v_body := lower(pg_get_functiondef(
    'public.providers_map_public()'::regprocedure
  ));
  if position('statut_validation' in v_body) = 0
     or position('approved' in v_body) = 0
     or position('pro_est_visible' in v_body) = 0 then
    raise exception 'ECHEC : la carte doit filtrer les prestataires approuvés et visibles';
  end if;
  if position('round(' in v_body) = 0
     or position('limit 100' in v_body) = 0 then
    raise exception 'ECHEC : la carte doit arrondir les coordonnées et plafonner à 100';
  end if;
end
$$;

set local role anon;
do $$
declare
  v_count integer;
begin
  select count(*) into v_count from public.providers_map_public();
  if v_count > 100 then
    raise exception 'ECHEC : providers_map_public dépasse son plafond de 100 lignes';
  end if;
  if exists (
    select 1
    from public.providers_map_public()
    where verifie is distinct from true
       or latitude <> round(latitude::numeric, 2)::double precision
       or longitude <> round(longitude::numeric, 2)::double precision
  ) then
    raise exception 'ECHEC : point invité non vérifié ou coordonnées trop précises';
  end if;
end
$$;

rollback;

select 'OK — RPC publiques : résultats invités grossiers, anonymes, visibles et plafonnés' as controle;
