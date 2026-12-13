begin;

revoke all on function public.is_super_admin()
  from public, anon, authenticated, service_role;
grant execute on function public.is_super_admin()
  to authenticated;

revoke all on function public.admin_finance_summary(integer)
  from public, anon, authenticated, service_role;
grant execute on function public.admin_finance_summary(integer)
  to authenticated;

revoke all on function public.admin_resolve_report(uuid, text, text, boolean)
  from public, anon, authenticated, service_role;
grant execute on function public.admin_resolve_report(uuid, text, text, boolean)
  to authenticated;

revoke all on function public.admin_sondage_creer(text, text[])
  from public, anon, authenticated, service_role;
grant execute on function public.admin_sondage_creer(text, text[])
  to authenticated;

commit;

-- Rollback (manual; this intentionally reopens anon access to three admin RPCs):
-- begin;
-- grant execute on function public.admin_finance_summary(integer)
--   to anon, authenticated;
-- grant execute on function public.admin_resolve_report(uuid, text, text, boolean)
--   to anon, authenticated;
-- grant execute on function public.admin_sondage_creer(text, text[])
--   to anon, authenticated;
-- grant execute on function public.is_super_admin() to authenticated;
-- commit;
