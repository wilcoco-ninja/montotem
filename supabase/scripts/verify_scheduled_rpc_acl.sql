-- Vérification post-migration des RPC planifiés — lecture seule.
-- À exécuter après 20261211000001_scheduled_rpc_access_hardening.sql.
-- Aucun SELECT ne retourne de données utilisateur ; les contrôles portent sur
-- les catalogues, les privilèges et les noms/commandes des jobs cron.

do $verify$
declare
  v_functions text[] := array[
    'public.expire_unpaid_missions(integer)',
    'public.purge_old_notifications()',
    'public.cloturer_courses_paiement()',
    'public.purger_courses_attente_paiement(integer)'
  ];
  v_function text;
begin
  foreach v_function in array v_functions
  loop
    if to_regprocedure(v_function) is null then
      raise exception 'ECHEC : RPC planifie absent : %', v_function;
    end if;

    if has_function_privilege('anon', v_function, 'EXECUTE')
       or has_function_privilege('authenticated', v_function, 'EXECUTE') then
      raise exception 'ECHEC : role API peut executer %', v_function;
    end if;

    if has_function_privilege('service_role', v_function, 'EXECUTE')
       is distinct from true
       or has_function_privilege('postgres', v_function, 'EXECUTE')
       is distinct from true then
      raise exception 'ECHEC : chemin serveur absent pour %', v_function;
    end if;
  end loop;

  if to_regprocedure('public.sync_provider_sos_profile(uuid)') is not null then
    if has_function_privilege(
         'anon', 'public.sync_provider_sos_profile(uuid)', 'EXECUTE'
       )
       or has_function_privilege(
         'authenticated', 'public.sync_provider_sos_profile(uuid)', 'EXECUTE'
       ) then
      raise exception 'ECHEC : role API peut executer sync_provider_sos_profile';
    end if;

    if has_function_privilege(
         'service_role', 'public.sync_provider_sos_profile(uuid)', 'EXECUTE'
       ) is distinct from true
       or has_function_privilege(
         'postgres', 'public.sync_provider_sos_profile(uuid)', 'EXECUTE'
       ) is distinct from true then
      raise exception 'ECHEC : chemin serveur absent pour sync_provider_sos_profile';
    end if;
  end if;

  if not exists (
    select 1
      from cron.job
     where jobname = 'montotem_expire_missions'
       and active
       and username = 'postgres'
       and command ilike '%public.expire_unpaid_missions%'
  ) then
    raise exception 'ECHEC : job pg_cron expire_unpaid_missions absent ou incorrect';
  end if;

  if not exists (
    select 1
      from cron.job
     where jobname = 'montotem_purge_notifications'
       and active
       and username = 'postgres'
       and command ilike '%public.purge_old_notifications%'
  ) then
    raise exception 'ECHEC : job pg_cron purge_old_notifications absent ou incorrect';
  end if;

  if not exists (
    select 1
      from cron.job
     where jobname = 'montotem_ride_paiement_cloture'
       and active
       and username = 'postgres'
       and command ilike '%public.cloturer_courses_paiement%'
  ) then
    raise exception 'ECHEC : job pg_cron de cloture des courses absent ou incorrect';
  end if;

  if not exists (
    select 1
      from cron.job
     where jobname = 'montotem_ride_paiement_purge'
       and active
       and username = 'postgres'
       and command ilike '%public.purger_courses_attente_paiement%'
  ) then
    raise exception 'ECHEC : job pg_cron de purge des courses absent ou incorrect';
  end if;
end;
$verify$;

select 'OK : ACL API fermees, chemins serveur et jobs pg_cron verifies'
  as resultat;
