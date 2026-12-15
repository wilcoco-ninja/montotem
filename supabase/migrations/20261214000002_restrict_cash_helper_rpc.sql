begin;

revoke all on function public._credit_limit_effectif(uuid)
  from public, anon, authenticated;

revoke all on function public.est_bloque_cash(uuid)
  from public, anon, authenticated;

commit;
