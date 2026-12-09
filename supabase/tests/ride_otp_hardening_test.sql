-- Vérifie le contrat OTP ajouté par 20261208000002_ride_otp_hardening.sql.
begin;

do $$
declare
  v_code_check text;
  v_attempts_check text;
begin
  select pg_catalog.pg_get_constraintdef(oid)
    into v_code_check
    from pg_catalog.pg_constraint
   where conrelid = 'public.ride_otp'::regclass
     and conname = 'ride_otp_code_format';
  if v_code_check is null
     or v_code_check not like '%code%'
     or v_code_check not like '%[0-9]%' then
    raise exception 'ECHEC : ride_otp doit imposer un code numérique à 6 chiffres';
  end if;

  select pg_catalog.pg_get_constraintdef(oid)
    into v_attempts_check
    from pg_catalog.pg_constraint
   where conrelid = 'public.ride_otp'::regclass
     and conname = 'ride_otp_attempts_range';
  if v_attempts_check is null
     or v_attempts_check not like '%attempts%'
     or v_attempts_check not like '%0%'
     or v_attempts_check not like '%5%' then
    raise exception 'ECHEC : ride_otp doit borner les tentatives entre 0 et 5';
  end if;

  if has_table_privilege('anon', 'public.ride_otp', 'select')
     or has_table_privilege('authenticated', 'public.ride_otp', 'select') then
    raise exception 'ECHEC : ride_otp ne doit pas être directement lisible';
  end if;
end
$$;

rollback;
