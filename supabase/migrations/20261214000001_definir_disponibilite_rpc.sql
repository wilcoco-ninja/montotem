begin;

create or replace function public.definir_disponibilite(
  p_disponible boolean
) returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'NON_AUTHENTIFIE' using errcode = '42501';
  end if;
  if p_disponible is null then
    raise exception 'DISPONIBILITE_INVALIDE' using errcode = '22023';
  end if;

  update public.providers
     set disponible = p_disponible
   where id = v_uid;

  if not found then
    raise exception 'PROVIDER_INCONNU' using errcode = '22023';
  end if;
end;
$function$;

revoke all on function public.definir_disponibilite(boolean)
  from public, anon, authenticated;
grant execute on function public.definir_disponibilite(boolean)
  to authenticated;

commit;
