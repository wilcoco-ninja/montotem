-- À exécuter uniquement sur le staging, après la migration Lot 1a.
-- Transactionnel : fixtures et écritures sont annulées à la fin.
begin;

set local role postgres;
set local search_path = public, extensions;

do $test$
begin
  if has_column_privilege(
    'authenticated',
    'public.profiles',
    'inscription_complete',
    'UPDATE'
  ) then
    raise exception 'ECHEC : authenticated conserve UPDATE sur inscription_complete';
  end if;

  if not has_function_privilege(
    'authenticated',
    'public.register_profile(text,text,text,text,text,text,text,text,text,text,text,double precision,double precision)',
    'EXECUTE'
  ) then
    raise exception 'ECHEC : authenticated a perdu EXECUTE sur register_profile';
  end if;

  if not has_function_privilege(
    'authenticated',
    'public.register_driver(text,text,text,text,text,text,text,double precision,double precision)',
    'EXECUTE'
  ) then
    raise exception 'ECHEC : authenticated a perdu EXECUTE sur register_driver';
  end if;
end
$test$;

insert into auth.users (id, email, encrypted_password) values
  ('f15a0000-0000-4000-8000-000000000001', 'lot1a-client@test.local', 'x'),
  ('f15a0000-0000-4000-8000-000000000002', 'lot1a-driver@test.local', 'x');

insert into public.profiles (id, role, inscription_complete) values
  ('f15a0000-0000-4000-8000-000000000001', 'client', false),
  ('f15a0000-0000-4000-8000-000000000002', 'client', false)
on conflict (id) do update
  set role = excluded.role,
      inscription_complete = excluded.inscription_complete;

-- Le provider préexistant empêche la RPC driver d'envoyer une notification
-- externe pendant ce test transactionnel.
insert into public.providers
  (id, business_name, metier, provider_kind, latitude, longitude)
values (
  'f15a0000-0000-4000-8000-000000000002',
  'Lot 1a - fixture',
  'zemidjan',
  'zemidjan',
  6.37,
  2.42
);

set local role authenticated;
set local "request.jwt.claim.sub" = 'f15a0000-0000-4000-8000-000000000001';

do $test$
begin
  begin
    update public.profiles
       set inscription_complete = true
     where id = auth.uid();
    raise exception 'ECHEC : écriture directe de inscription_complete acceptée';
  exception
    when insufficient_privilege then
      null;
  end;

  perform public.register_profile(
    p_role => 'client',
    p_first_name => 'Lot1a',
    p_last_name => 'Client'
  );

  if not exists (
    select 1
      from public.profiles
     where id = auth.uid()
       and role = 'client'
       and inscription_complete
  ) then
    raise exception 'ECHEC : register_profile n''a pas validé l''inscription client légitime';
  end if;
end
$test$;

set local "request.jwt.claim.sub" = 'f15a0000-0000-4000-8000-000000000002';

do $test$
begin
  begin
    update public.profiles
       set inscription_complete = true
     where id = auth.uid();
    raise exception 'ECHEC : écriture directe de inscription_complete acceptée';
  exception
    when insufficient_privilege then
      null;
  end;

  begin
    perform public.register_profile(p_role => 'admin');
    raise exception 'ECHEC : register_profile a accepté un rôle invalide';
  exception
    when sqlstate '22023' then
      if sqlerrm <> 'ROLE_INVALIDE' then
        raise;
      end if;
  end;

  if exists (
    select 1 from public.profiles
     where id = auth.uid()
       and inscription_complete
  ) then
    raise exception 'ECHEC : une inscription invalide a modifié le profil';
  end if;

  perform public.register_driver(
    'zemidjan',
    'Lot1a',
    'Conducteur',
    'Conducteur de test',
    'Cotonou',
    'https://example.invalid/avatar.jpg',
    'https://example.invalid/cni.jpg',
    6.37,
    2.42
  );

  if not exists (
    select 1
      from public.profiles
     where id = auth.uid()
       and role = 'driver'
       and inscription_complete
  ) then
    raise exception 'ECHEC : register_driver n''a pas validé l''inscription légitime';
  end if;
end
$test$;

rollback;

select 'OK — UPDATE direct refusé; RPC register_profile/register_driver testées' as controle;
