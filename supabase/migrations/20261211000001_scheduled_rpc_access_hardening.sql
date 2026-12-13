-- ============================================================================
-- 20261211000001 — RPC d'automatisation : API fermée, serveur préservé
--
-- Les jobs pg_cron s'exécutent comme propriétaire postgres. Les appels directs
-- du client passent par authenticated/anon et sont révoqués. service_role
-- reste autorisé pour les exécutions serveur légitimes.
-- ============================================================================

begin;

revoke all on function public.expire_unpaid_missions(integer)
  from public, anon, authenticated;
grant execute on function public.expire_unpaid_missions(integer)
  to service_role;

revoke all on function public.purge_old_notifications()
  from public, anon, authenticated;
grant execute on function public.purge_old_notifications()
  to service_role;

do $migration$
begin
  if to_regprocedure('public.sync_provider_sos_profile(uuid)') is not null then
    execute $sql$
      revoke all on function public.sync_provider_sos_profile(uuid)
        from public, anon, authenticated
    $sql$;
    execute $sql$
      grant execute on function public.sync_provider_sos_profile(uuid)
        to service_role
    $sql$;
  end if;
end;
$migration$;

commit;
