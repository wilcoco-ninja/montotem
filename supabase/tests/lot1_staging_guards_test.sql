-- Negative security tests for Lot 1. Run only on qpnnnwxdafilvxbgtoro.
-- All fixtures and attempted writes are rolled back.
begin;

set local role postgres;
set local search_path = public, extensions;

insert into auth.users (id, email, encrypted_password) values
  ('a1000000-0000-4000-8000-000000000001', 'lot1-client-a@test.local', 'x'),
  ('a1000000-0000-4000-8000-000000000002', 'lot1-client-b@test.local', 'x'),
  ('b1000000-0000-4000-8000-000000000001', 'lot1-driver@test.local', 'x'),
  ('b1000000-0000-4000-8000-000000000002', 'lot1-mechanic@test.local', 'x'),
  ('b1000000-0000-4000-8000-000000000003', 'lot1-pending@test.local', 'x'),
  ('b1000000-0000-4000-8000-000000000004', 'lot1-available@test.local', 'x'),
  ('b1000000-0000-4000-8000-000000000005', 'lot1-suspended@test.local', 'x');

insert into public.profiles (id, role, is_suspended) values
  ('a1000000-0000-4000-8000-000000000001', 'client', false),
  ('a1000000-0000-4000-8000-000000000002', 'client', false),
  ('b1000000-0000-4000-8000-000000000001', 'provider', false),
  ('b1000000-0000-4000-8000-000000000002', 'provider', false),
  ('b1000000-0000-4000-8000-000000000003', 'provider', false),
  ('b1000000-0000-4000-8000-000000000004', 'provider', false),
  ('b1000000-0000-4000-8000-000000000005', 'provider', true);

insert into public.providers
  (id, business_name, metier, provider_kind, latitude, longitude,
   statut_validation, disponible)
values
  ('b1000000-0000-4000-8000-000000000001', 'Lot1 driver', 'zemidjan',
   'zemidjan', 6.37, 2.42, 'approved', false),
  ('b1000000-0000-4000-8000-000000000002', 'Lot1 mechanic', 'mecanicien',
   'mecanicien', 6.37, 2.42, 'approved', false),
  ('b1000000-0000-4000-8000-000000000003', 'Lot1 pending', 'mecanicien',
   'mecanicien', 6.37, 2.42, 'pending', false),
  ('b1000000-0000-4000-8000-000000000004', 'Lot1 available', 'mecanicien',
   'mecanicien', 6.37, 2.42, 'approved', false),
  ('b1000000-0000-4000-8000-000000000005', 'Lot1 suspended', 'mecanicien',
   'mecanicien', 6.37, 2.42, 'approved', false);

insert into public.wallets (provider_id)
select id
  from public.providers
 where id in (
   'b1000000-0000-4000-8000-000000000001',
   'b1000000-0000-4000-8000-000000000002',
   'b1000000-0000-4000-8000-000000000003',
   'b1000000-0000-4000-8000-000000000004',
   'b1000000-0000-4000-8000-000000000005'
 )
on conflict (provider_id) do nothing;

update public.wallets
   set balance_fcfa = 3000
 where provider_id in (
   'b1000000-0000-4000-8000-000000000001',
   'b1000000-0000-4000-8000-000000000002',
   'b1000000-0000-4000-8000-000000000003',
   'b1000000-0000-4000-8000-000000000004',
   'b1000000-0000-4000-8000-000000000005'
 );

update public.providers
   set disponible = true
 where id = 'b1000000-0000-4000-8000-000000000002';

update public.wallets
   set blocked = true,
       block_reason = 'LOT1_TEST'
 where provider_id in (
   'b1000000-0000-4000-8000-000000000001',
   'b1000000-0000-4000-8000-000000000002'
 );

do $test$
begin
  if (select disponible from public.providers
       where id = 'b1000000-0000-4000-8000-000000000002') then
    raise exception 'ECHEC: bloquer le wallet doit mettre le prestataire hors ligne';
  end if;

  if not has_table_privilege('authenticated', 'public.app_config', 'select')
     or has_table_privilege('anon', 'public.app_config', 'select') then
    raise exception 'ECHEC: droits SELECT app_config incorrects';
  end if;

  if has_function_privilege(
       'anon', 'public._credit_limit_effectif(uuid)', 'execute'
     )
     or has_function_privilege(
       'authenticated', 'public._credit_limit_effectif(uuid)', 'execute'
     )
     or has_function_privilege(
       'anon', 'public.est_bloque_cash(uuid)', 'execute'
     )
     or has_function_privilege(
       'authenticated', 'public.est_bloque_cash(uuid)', 'execute'
     ) then
    raise exception 'ECHEC: helper financier executable par anon/authenticated';
  end if;

  if not exists (
    select 1 from pg_policies
     where schemaname = 'public'
       and tablename = 'sos_reviews'
       and policyname = 'sos_reviews_lecture'
       and cmd = 'SELECT'
  ) then
    raise exception 'ECHEC: policy de lecture des avis SOS absente';
  end if;

  if not has_table_privilege(
       'authenticated', 'public.sos_interventions', 'select'
     )
     or not has_table_privilege(
       'authenticated', 'public.sos_interventions', 'insert'
     )
     or not has_table_privilege(
       'authenticated', 'public.sos_reviews', 'select'
     ) then
    raise exception 'ECHEC: droits de lecture/creation SOS incorrects';
  end if;

  if exists (
    select 1 from pg_policies
     where schemaname = 'public'
       and tablename = 'sos_interventions'
       and policyname in ('sos_interventions_prestataire',
                          'sos_interventions_annulation')
       and cmd = 'UPDATE'
  ) then
    raise exception 'ECHEC: policy UPDATE directe SOS encore active';
  end if;

  if has_table_privilege(
       'authenticated', 'public.sos_interventions', 'update'
     ) then
    raise exception 'ECHEC: authenticated conserve UPDATE direct sur SOS';
  end if;
end
$test$;

set local "request.jwt.claim.sub" = 'b1000000-0000-4000-8000-000000000003';
do $test$
declare
  v_denied boolean := false;
begin
  begin
    update public.providers
       set disponible = true
     where id = auth.uid();
  exception when sqlstate 'P0001' then
    if sqlerrm <> 'PRESTATAIRE_NON_VALIDE' then
      raise;
    end if;
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'ECHEC: garde directe accepte un prestataire non approuvé';
  end if;
end
$test$;

set local "request.jwt.claim.sub" = 'b1000000-0000-4000-8000-000000000002';
do $test$
declare
  v_denied boolean := false;
begin
  begin
    update public.providers
       set disponible = true
     where id = auth.uid();
  exception when sqlstate 'P0001' then
    if sqlerrm <> 'WALLET_BLOQUE' then
      raise;
    end if;
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'ECHEC: garde directe accepte un prestataire bloqué';
  end if;

  v_denied := false;
  begin
    perform public.definir_disponibilite(true);
  exception when sqlstate 'P0001' then
    if sqlerrm <> 'WALLET_BLOQUE' then
      raise;
    end if;
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'ECHEC: prestataire bloqué a pu passer en ligne';
  end if;
end
$test$;

set local "request.jwt.claim.sub" = 'b1000000-0000-4000-8000-000000000003';
do $test$
declare
  v_denied boolean := false;
begin
  begin
    perform public.definir_disponibilite(true);
  exception when sqlstate 'P0001' then
    if sqlerrm <> 'PRESTATAIRE_NON_VALIDE' then
      raise;
    end if;
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'ECHEC: prestataire non approuvé a pu passer en ligne';
  end if;
end
$test$;

set local "request.jwt.claim.sub" = 'b1000000-0000-4000-8000-000000000005';
do $test$
declare
  v_denied boolean := false;
begin
  begin
    update public.providers
       set disponible = true
     where id = auth.uid();
  exception when sqlstate 'P0001' then
    if sqlerrm <> 'COMPTE_SUSPENDU' then
      raise;
    end if;
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'ECHEC: garde directe accepte un prestataire suspendu';
  end if;

  v_denied := false;
  begin
    perform public.definir_disponibilite(true);
  exception when sqlstate 'P0001' then
    if sqlerrm <> 'COMPTE_SUSPENDU' then
      raise;
    end if;
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'ECHEC: prestataire suspendu a pu passer en ligne';
  end if;
end
$test$;

set local "request.jwt.claim.sub" = 'b1000000-0000-4000-8000-000000000004';
do $test$
begin
  perform public.definir_disponibilite(true);
  if not exists (
    select 1 from public.providers
     where id = auth.uid() and disponible
  ) then
    raise exception 'ECHEC: prestataire approuvé et non bloqué ne peut passer en ligne';
  end if;
end
$test$;

insert into public.rides
  (client_id, service_kind, pickup, dropoff, distance_m, fare_fcfa)
values (
  'a1000000-0000-4000-8000-000000000001',
  'zemidjan',
  extensions.st_setsrid(extensions.st_makepoint(2.42, 6.37), 4326),
  extensions.st_setsrid(extensions.st_makepoint(2.43, 6.38), 4326),
  1000,
  500
);

do $test$
declare
  v_denied boolean := false;
begin
  begin
    update public.rides
       set provider_id = 'b1000000-0000-4000-8000-000000000001',
           status = 'accepted'
     where client_id = 'a1000000-0000-4000-8000-000000000001';
  exception when sqlstate 'P0001' then
    if sqlerrm <> 'WALLET_BLOQUE' then
      raise;
    end if;
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'ECHEC: un prestataire bloqué a accepté une course';
  end if;
end
$test$;

insert into public.missions
  (client_id, provider_id, vehicle_type, problem, client_lat, client_lng)
values (
  'a1000000-0000-4000-8000-000000000002',
  'b1000000-0000-4000-8000-000000000002',
  'moto',
  'Panne de test',
  6.37,
  2.42
);

do $test$
declare
  v_denied boolean := false;
begin
  begin
    update public.missions
       set status = 'accepted'
     where client_id = 'a1000000-0000-4000-8000-000000000002';
  exception when sqlstate 'P0001' then
    if sqlerrm <> 'WALLET_BLOQUE' then
      raise;
    end if;
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'ECHEC: un prestataire bloqué a accepté une mission';
  end if;
end
$test$;

do $test$
begin
  if not exists (select 1 from public.sos_vehicules)
     or not exists (select 1 from public.sos_pannes)
     or not exists (select 1 from public.sos_competences) then
    raise exception 'ECHEC: référentiels SOS absents pour le test';
  end if;
end
$test$;

insert into public.sos_interventions
  (client_id, prestataire_id, vehicule_code, panne_code, gps_lat, gps_lng)
select
  'a1000000-0000-4000-8000-000000000001',
  'b1000000-0000-4000-8000-000000000002',
  (select code from public.sos_vehicules order by code limit 1),
  (select code from public.sos_pannes order by code limit 1),
  6.37,
  2.42;

set local role authenticated;
set local "request.jwt.claim.sub" = 'a1000000-0000-4000-8000-000000000002';

do $test$
begin
  if exists (select 1 from public.sos_interventions) then
    raise exception 'ECHEC: un autre client voit une intervention SOS';
  end if;

  begin
    update public.sos_interventions
       set statut = 'ANNULEE'
     where client_id = 'a1000000-0000-4000-8000-000000000001';
    raise exception 'ECHEC: authenticated peut modifier directement une intervention SOS';
  exception when insufficient_privilege then
    null;
  end;

  begin
    insert into public.provider_skill_codes (provider_id, skill_code)
    select
      'b1000000-0000-4000-8000-000000000002',
      (select code from public.sos_competences order by code limit 1);
    raise exception 'ECHEC: un client peut modifier les compétences d''un autre prestataire';
  exception when insufficient_privilege then
    null;
  end;
end
$test$;

do $test$
declare
  v_denied boolean := false;
begin
  begin
    perform public._credit_limit_effectif(
      'b1000000-0000-4000-8000-000000000001'
    );
  exception when insufficient_privilege then
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'ECHEC: authenticated peut appeler _credit_limit_effectif';
  end if;

  v_denied := false;
  begin
    perform public.est_bloque_cash(
      'b1000000-0000-4000-8000-000000000001'
    );
  exception when insufficient_privilege then
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'ECHEC: authenticated peut appeler est_bloque_cash';
  end if;
end
$test$;

set local "request.jwt.claim.sub" = 'a1000000-0000-4000-8000-000000000001';
do $test$
begin
  if (select count(*) from public.sos_interventions) <> 1 then
    raise exception 'ECHEC: le client propriétaire ne voit pas son intervention SOS';
  end if;
  perform count(*) from public.app_config;
end
$test$;

set local "request.jwt.claim.sub" = 'b1000000-0000-4000-8000-000000000002';
do $test$
begin
  if (select count(*) from public.sos_interventions) <> 1 then
    raise exception 'ECHEC: le prestataire assigné ne voit pas son intervention SOS';
  end if;
end
$test$;

rollback;
