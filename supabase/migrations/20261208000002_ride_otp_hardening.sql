-- OTP de fin de course: format strict et compteur de tentatives borné.
-- Les changements search_path globaux, Storage et l'isolation pays restent
-- séparés; l'isolation pays attend la vérification des données existantes.

begin;

alter table public.ride_otp enable row level security;
revoke all on public.ride_otp from public, anon, authenticated;

do $migration$
begin
  if not exists (
    select 1
      from pg_catalog.pg_constraint
     where conrelid = 'public.ride_otp'::regclass
       and conname = 'ride_otp_code_format'
  ) then
    alter table public.ride_otp
      add constraint ride_otp_code_format
      check (code ~ '^[0-9]{6}$');
  end if;

  if not exists (
    select 1
      from pg_catalog.pg_constraint
     where conrelid = 'public.ride_otp'::regclass
       and conname = 'ride_otp_attempts_range'
  ) then
    alter table public.ride_otp
      add constraint ride_otp_attempts_range
      check (attempts between 0 and 5);
  end if;
end;
$migration$;

commit;

-- Rollback (manual):
-- begin;
-- alter table public.ride_otp
--   drop constraint if exists ride_otp_attempts_range;
-- alter table public.ride_otp
--   drop constraint if exists ride_otp_code_format;
-- commit;
-- Direct table grants stay revoked, as they were already revoked by
-- 20261123000001_script16_course_otp.sql.
