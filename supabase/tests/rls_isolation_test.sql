-- =============================================================================
-- TEST RLS — Isolation stricte entre deux comptes (A = client, B = client)
-- Plus un prestataire P (portefeuille) et un compte anonyme.
--
-- Ce que ce script prouve (critère d'acceptation « le compte B ne voit jamais
-- les données du compte A ») :
--   1. A ne voit que SES lignes (rides, missions, avis, messages, points,
--      notifications, wallet, transactions) ;
--   2. B ne voit AUCUNE ligne de A sur ces mêmes tables ;
--   3. Aucun utilisateur connecté ne peut insérer/modifier/supprimer
--      directement (tout passe par des RPC — grants révoqués, migration 050) ;
--   4. Le rôle anon ne peut rien lire sur les données utilisateurs ;
--   5. Les données d'urgence restent publiques en lecture (par conception) ;
--   6. Non-régression F-30 : le déclencheur stamp_zone_devise remplit
--      zone_code = 'BJ' et currency_code = 'XOF' à l'insertion d'une mission.
--
-- PRÉREQUIS : migrations appliquées sur le projet distant lié `montotem`
-- (`zyjivkpmgzucfiubhbsg`) via `supabase db push --remote --include-all`.
-- Exécuter ce script uniquement dans le SQL Editor distant ou via une
-- connexion distante autorisée. Aucun stack Supabase/PostgreSQL local.
--
-- Toute la scène tourne dans une transaction annulée à la fin : la base de
-- test reste intacte. Le script s'arrête à la première assertion en échec
-- (ON_ERROR_STOP) avec un message « ECHEC : … » explicite.
-- =============================================================================

begin;

-- ── Fixtures (sous le rôle propriétaire : contourne RLS et grants) ──────────
set local role postgres;
set local search_path = public, extensions;

insert into auth.users (id, email, encrypted_password) values
  ('11111111-1111-1111-1111-111111111111', 'client-a@test.local', 'x'),
  ('22222222-2222-2222-2222-222222222222', 'client-b@test.local', 'x'),
  ('33333333-3333-3333-3333-333333333333', 'prestataire-p@test.local', 'x');

insert into public.profiles (id, role, phone) values
  ('11111111-1111-1111-1111-111111111111', 'client', '+22990000001'),
  ('22222222-2222-2222-2222-222222222222', 'client', '+22990000002'),
  ('33333333-3333-3333-3333-333333333333', 'provider', '+22990000003');

insert into public.providers (id, business_name, metier, provider_kind,
                              latitude, longitude)
values ('33333333-3333-3333-3333-333333333333', 'Garage Test', 'mecanicien', 'mecanicien', 6.37, 2.42);

insert into public.wallets (provider_id, balance_fcfa) values ('33333333-3333-3333-3333-333333333333', 5000);
insert into public.wallet_transactions (provider_id, kind, amount_fcfa,
                                        balance_after)
values ('33333333-3333-3333-3333-333333333333', 'topup', 5000, 5000);

insert into public.missions (client_id, provider_id, vehicle_type, problem,
                             client_lat, client_lng)
values ('11111111-1111-1111-1111-111111111111', '33333333-3333-3333-3333-333333333333', 'moto', 'Panne moteur test', 6.37, 2.42);

-- Non-régression F-30 : le déclencheur a tamponné zone/devise (BJ | XOF).
do $$ begin
  if (select count(*) from public.missions
      where zone_code is distinct from 'BJ'
         or currency_code is distinct from 'XOF') <> 0 then
    raise exception 'ECHEC : stamp zone/devise — mission attendue en BJ | XOF (F-30)';
  end if;
end $$;

insert into public.rides (client_id, provider_id, service_kind, pickup,
                          dropoff, distance_m, fare_fcfa)
values ('11111111-1111-1111-1111-111111111111', null, 'zemidjan',
        ST_SetSRID(ST_MakePoint(2.42, 6.37), 4326),
        ST_SetSRID(ST_MakePoint(2.43, 6.38), 4326),
        3000, 750);

insert into public.mission_reviews (mission_id, client_id, provider_id, stars,
                                    comment)
select id, client_id, provider_id, 5, 'Très rapide' from public.missions;

insert into public.mission_messages (mission_id, sender_id, body)
select id, client_id, 'Je suis en route' from public.missions;

insert into public.star_points_ledger (client_id, mission_id, delta, reason)
select client_id, id, 5, 'test' from public.missions;

insert into public.notifications (recipient_id, type, title, body)
values ('11111111-1111-1111-1111-111111111111', 'mission_accepted', 'Test A', 'Notification du compte A');

insert into public.emergency_numbers (country_code, country_name, police,
                                      fire, ambulance)
values ('BJ', 'Bénin', '117', '118', '119');

-- ── Compte A : il voit exactement SES données ───────────────────────────────
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
set local "request.jwt.claim.sub" = '11111111-1111-1111-1111-111111111111';

do $$ begin
  if (select count(*) from public.rides) <> 1 then
    raise exception 'ECHEC : A doit voir exactement 1 course';
  end if;
end $$;

do $$ begin
  if (select count(*) from public.missions) <> 1 then
    raise exception 'ECHEC : A doit voir exactement 1 mission';
  end if;
end $$;

do $$ begin
  if (select count(*) from public.mission_reviews) <> 1 then
    raise exception 'ECHEC : A doit voir exactement 1 avis (le sien)';
  end if;
end $$;

do $$ begin
  if (select count(*) from public.mission_messages) <> 1 then
    raise exception 'ECHEC : A doit voir exactement 1 message';
  end if;
end $$;

do $$ begin
  if (select count(*) from public.star_points_ledger) <> 1 then
    raise exception 'ECHEC : A doit voir exactement 1 ligne de points';
  end if;
end $$;

do $$ begin
  if (select count(*) from public.notifications) <> 1 then
    raise exception 'ECHEC : A doit voir exactement 1 notification';
  end if;
end $$;

do $$ begin
  if (select count(*) from public.profiles) <> 1 then
    raise exception 'ECHEC : A ne doit voir que son propre profil';
  end if;
end $$;

select 'OK — le compte A voit uniquement ses données' as controle;
-- ── Compte B : il ne voit RIEN de A ─────────────────────────────────────────
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
set local "request.jwt.claim.sub" = '22222222-2222-2222-2222-222222222222';

do $$ begin
  if (select count(*) from public.rides) <> 0 then
    raise exception 'ECHEC : B ne doit voir AUCUNE course de A';
  end if;
end $$;

do $$ begin
  if (select count(*) from public.missions) <> 0 then
    raise exception 'ECHEC : B ne doit voir AUCUNE mission de A';
  end if;
end $$;

do $$ begin
  if (select count(*) from public.mission_reviews) <> 0 then
    raise exception 'ECHEC : B ne doit voir AUCUN avis de A';
  end if;
end $$;

do $$ begin
  if (select count(*) from public.mission_messages) <> 0 then
    raise exception 'ECHEC : B ne doit voir AUCUN message du compte A';
  end if;
end $$;

do $$ begin
  if (select count(*) from public.star_points_ledger) <> 0 then
    raise exception 'ECHEC : B ne doit voir AUCUNE ligne de points de A';
  end if;
end $$;

do $$ begin
  if (select count(*) from public.notifications) <> 0 then
    raise exception 'ECHEC : B ne doit voir AUCUNE notification de A';
  end if;
end $$;

do $$ begin
  if (select count(*) from public.wallets) <> 0
     or (select count(*) from public.wallet_transactions) <> 0 then
    raise exception 'ECHEC : B ne doit rien voir du wallet de A';
  end if;
end $$;

do $$ begin
  if (select count(*) from public.profiles) <> 1 then
    raise exception 'ECHEC : B ne doit voir que son propre profil';
  end if;
end $$;

select 'OK — le compte B ne voit aucune donnée du compte A' as controle;
-- ── B ne peut pas écrire directement (tout passe par des RPC, migration 050) ─
do $$ begin
  begin
    insert into public.rides (client_id, service_kind, pickup, dropoff,
                              fare_fcfa)
    values ('22222222-2222-2222-2222-222222222222', 'zemidjan',
            ST_SetSRID(ST_MakePoint(2.42, 6.37), 4326),
            ST_SetSRID(ST_MakePoint(2.43, 6.38), 4326),
            999999);
  exception when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : B a pu insérer une course directement (prix libre !)';
end $$;

do $$ begin
  begin
    update public.rides set fare_fcfa = 1
    where client_id = '11111111-1111-1111-1111-111111111111';
  exception when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : B a pu modifier le prix d''une course de A';
end $$;

do $$ begin
  begin
    delete from public.missions
    where client_id = '11111111-1111-1111-1111-111111111111';
  exception when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : B a pu supprimer une mission de A';
end $$;

do $$ begin
  begin
    insert into public.mission_reviews (mission_id, client_id, provider_id,
                                        stars)
    select id, '22222222-2222-2222-2222-222222222222', provider_id, 1
    from public.missions;
  exception when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : B a pu insérer un avis directement';
end $$;

do $$ begin
  begin
    insert into public.missions (client_id, provider_id, vehicle_type,
                                 problem, client_lat, client_lng)
    values ('22222222-2222-2222-2222-222222222222',
            '33333333-3333-3333-3333-333333333333', 'moto', 'faux positif',
            6.37, 2.42);
  exception when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : B a pu insérer une mission directement';
end $$;

select 'OK — aucune écriture directe possible (RPC uniquement)' as controle;
-- ── Anonyme : aucune donnée utilisateur, numéros d''urgence publics ─────────
set local role anon;

do $$ begin
  begin
    perform 1 from public.rides;
  exception when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : anon peut lire les courses';
end $$;

do $$ begin
  if (select count(*) from public.emergency_numbers) < 1 then
    raise exception 'ECHEC : les numéros d''urgence doivent rester publics';
  end if;
end $$;

select 'OK — anon n''a accès qu''aux numéros d''urgence' as controle;
-- ── 6. F-31 : fermeture anon (default-deny) ─────────────────────────────────
-- À exécuter APRÈS le script F-31_fermeture_anon.sql. Avant F-31, ces tests
-- échouent volontairement : les fonctions restent exécutables par anon.
set local role anon;

do $$ begin
  perform public.admin_dashboard_stats();
  raise exception 'ECHEC : admin_dashboard_stats exécutable par anon (F-31)';
exception when insufficient_privilege then null; end $$;

do $$ begin
  perform public.admin_rides();
  raise exception 'ECHEC : admin_rides exécutable par anon (F-31)';
exception when insufficient_privilege then null; end $$;

do $$ begin
  perform public.sos_details('00000000-0000-0000-0000-000000000000');
  raise exception 'ECHEC : sos_details exécutable par anon (F-31)';
exception when insufficient_privilege then null; end $$;

-- Liste blanche : doit rester exécutable par anon (aucune exception levée).
do $$ begin
  perform public.get_emergency_numbers();
  perform public.sos_pannes_pour_vehicule('ZEM_MOTO');
  perform public.providers_map_public();
end $$;

select 'OK — F-31 : anon ne peut exécuter que la liste blanche' as controle;
-- ── 7. Recharges wallet Moneroo (Option A) ────────────────────────────────────
-- Kill switch moneroo_recharge_active DÉSACTIVÉ par défaut (règle 7) :
-- l'initiation doit refuser CÔTÉ SERVEUR. Activation en fixture, puis :
-- prestataire seul, bornes de montant, une recharge à la fois, isolation A/B,
-- aucune écriture directe, confirmation service_role (crédit + idempotence
-- + montant invalide refusé), exécution interdite aux rôles finaux.

set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';

-- 7a. Kill switch désactivé : le prestataire P ne peut pas initier.
do $$ begin
  begin
    perform public.initier_recharge_moneroo(2000, 'moneroo-rls-attempt-blocked-001');
  exception when raise_exception then return;  -- PAIEMENT_DESACTIVE
  end;
  raise exception 'ECHEC : recharge Moneroo initiée alors que le kill switch est désactivé (règle 7)';
end $$;

-- Activation du kill switch (fixture, sous le rôle propriétaire).
set local role postgres;
update public.app_config set value_int = 1 where key = 'moneroo_recharge_active';

-- 7b. Un client (A, non prestataire) ne peut pas initier (PAS_PRESTATAIRE).
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
do $$ begin
  begin
    perform public.initier_recharge_moneroo(2000, 'moneroo-rls-attempt-blocked-002');
  exception when no_data_found then return;  -- PAS_PRESTATAIRE
  end;
  raise exception 'ECHEC : un client non prestataire a initié une recharge Moneroo';
end $$;

-- 7c. Prestataire P : initiation valide → référence MTM-XXXXXXXXXXXXXXXXXXXX.
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
do $$
declare v_ref text; v_montant integer;
begin
  select r.reference, r.montant_fcfa into v_ref, v_montant
    from public.initier_recharge_moneroo(2000, 'moneroo-rls-attempt-next-001') r;
  if v_ref !~ '^MTM-[A-Z0-9]{20}$' or v_montant is distinct from 2000 then
    raise exception 'ECHEC : initiation Moneroo invalide (% | %)', v_ref, v_montant;
  end if;
end $$;

-- 7d. Montants hors bornes refusés (mêmes bornes que la déclaration manuelle).
do $$ begin
  begin
    perform public.initier_recharge_moneroo(100, 'moneroo-rls-attempt-small-001');
  exception when invalid_parameter_value then return;  -- MONTANT_INVALIDE
  end;
  raise exception 'ECHEC : montant < 500 accepté par initier_recharge_moneroo';
end $$;

-- 7e. Une seconde recharge simultanée est refusée (RECHARGE_EN_COURS).
do $$ begin
  begin
    perform public.initier_recharge_moneroo(3000, 'moneroo-rls-attempt-existing-001');
  exception when raise_exception then return;
  end;
  raise exception 'ECHEC : une seconde recharge simultanée a été initiée';
end $$;

-- 7f. Isolation : B ne lit aucune recharge de P.
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
do $$ begin
  if (select count(*) from public.moneroo_payments) <> 0 then
    raise exception 'ECHEC : B voit des recharges Moneroo qui ne sont pas les siennes';
  end if;
end $$;

-- 7g. Aucune écriture directe sur moneroo_payments (règle 4 : RPC uniquement).
do $$ begin
  begin
    insert into public.moneroo_payments (reference, user_id, montant_fcfa)
    values ('MTM-AAAAAAAAAAAAAAAAAAAA',
            '22222222-2222-2222-2222-222222222222', 2000);
  exception when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : insertion directe possible dans moneroo_payments';
end $$;

-- 7h. anon ne lit rien sur moneroo_payments.
set local role anon;
do $$ begin
  if (select count(*) from public.moneroo_payments) <> 0 then
    raise exception 'ECHEC : anon lit des recharges Moneroo';
  end if;
end $$;

-- 7i. Confirmation (service_role) : montant invalide → rejetée, jamais créditée.
set local role service_role;
do $$ begin
  if public.confirmer_recharge_moneroo(
       (select reference from public.moneroo_payments
         where user_id = '33333333-3333-3333-3333-333333333333' limit 1),
       'pay_test_montant_invalide', 999, '{"src":"test"}'::jsonb)
     <> 'montant_invalide' then
    raise exception 'ECHEC : un montant invalide a été accepté (confirmer_recharge_moneroo)';
  end if;
end $$;
do $$ begin
  if (select balance_fcfa from public.wallets
       where provider_id = '33333333-3333-3333-3333-333333333333') <> 5000 then
    raise exception 'ECHEC : wallet crédité malgré un montant invalide';
  end if;
end $$;

-- 7j. La recharge rejetée (failed) n'empêche pas une nouvelle initiation.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
do $$
declare v_ref text;
begin
  select r.reference into v_ref
    from public.initier_recharge_moneroo(2000, 'moneroo-rls-attempt-success-001') r;
  if v_ref !~ '^MTM-[A-Z0-9]{20}$' then
    raise exception 'ECHEC : seconde initiation Moneroo invalide (%)', v_ref;
  end if;
end $$;

-- 7k. Confirmation au bon montant : crédit du wallet + audit + transaction.
set local role service_role;
do $$ declare v_verdict text; begin
  v_verdict := public.confirmer_recharge_moneroo(
    (select reference from public.moneroo_payments
      where user_id = '33333333-3333-3333-3333-333333333333'
        and status <> 'failed' limit 1),
    'pay_test_succes', 2000, '{"src":"test"}'::jsonb);
  if v_verdict <> 'creditee' then
    raise exception 'ECHEC : confirmation Moneroo attendue creditee, reçue %', v_verdict;
  end if;
end $$;
do $$ begin
  if (select balance_fcfa from public.wallets
       where provider_id = '33333333-3333-3333-3333-333333333333') <> 7000 then
    raise exception 'ECHEC : wallet non crédité de 2000 FCFA après paiement Moneroo validé';
  end if;
end $$;
set local role postgres;
do $$ begin
  if (select count(*) from public.admin_audit_log
       where action = 'moneroo_recharge_creditee') <> 1 then
    raise exception 'ECHEC : le crédit Moneroo n''a pas été journalisé (règle 6)';
  end if;
  if (select count(*) from public.admin_audit_log
       where action = 'moneroo_recharge_rejetee') <> 1 then
    raise exception 'ECHEC : le rejet de montant invalide n''a pas été journalisé (règle 6)';
  end if;
  if (select count(*) from public.wallet_transactions
       where reference in (select reference from public.moneroo_payments
                            where status = 'succeeded')) <> 1 then
    raise exception 'ECHEC : aucune transaction wallet pour la recharge Moneroo';
  end if;
end $$;

-- 7l. Idempotence : rejouer le même webhook ne crédite pas deux fois.
set local role service_role;
do $$ begin
  if public.confirmer_recharge_moneroo(
       (select reference from public.moneroo_payments where status = 'succeeded' limit 1),
       'pay_test_succes', 2000, '{"src":"test"}'::jsonb)
     <> 'deja_traite' then
    raise exception 'ECHEC : rejouer le webhook Moneroo a modifié l''état (idempotence)';
  end if;
end $$;
do $$ begin
  if (select balance_fcfa from public.wallets
       where provider_id = '33333333-3333-3333-3333-333333333333') <> 7000 then
    raise exception 'ECHEC : wallet crédité deux fois (idempotence cassée)';
  end if;
end $$;

-- 7m. Les RPC Edge Function sont interdites aux rôles finaux (règle 3).
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
do $$ begin
  begin
    perform public.confirmer_recharge_moneroo('MTM-BBBBBBBBBBBBBBBBBBBB', 'x', 2000, null);
  exception when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : authenticated peut exécuter confirmer_recharge_moneroo';
end $$;

do $$ begin
  begin
    perform public.echouer_recharge_moneroo('MTM-BBBBBBBBBBBBBBBBBBBB', 'test', null);
  exception when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : authenticated peut exécuter echouer_recharge_moneroo';
end $$;

select 'OK — recharges Moneroo : kill switch, bornes, isolation, crédit idempotent, journalisation' as controle;
-- =============================================================================
-- 8. ÉTAGÈRE ATELIER (migration 20261107000001) — r4 : tests positifs ET
--    négatifs. Kill switch DÉSACTIVÉ par défaut (r7), écritures RPC only (r3),
--    audit (r6), stock non négatif, pièce standard insupprimable.
-- =============================================================================

-- 8a. Fixtures : un second prestataire Q pour l'isolation inter-pro.
set local role postgres;
set local search_path = public, extensions;

insert into auth.users (id, email, encrypted_password) values
  ('44444444-4444-4444-4444-444444444444', 'prestataire-q@test.local', 'x');
insert into public.profiles (id, role, phone) values
  ('44444444-4444-4444-4444-444444444444', 'provider', '+22990000004');
insert into public.providers (id, business_name, metier, provider_kind,
                              latitude, longitude)
values ('44444444-4444-4444-4444-444444444444', 'Garage Voisin', 'mecanicien', 'mecanicien', 6.38, 2.43);

-- 8b. Kill switch DÉSACTIVÉ (0 par défaut, r7) : tout RPC refuse.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
do $$ begin
  begin
    perform public.atelier_stock_ajuster(
      (select id from public.atelier_pieces where code = 'bougie'), 5, 1500);
  exception
    when others then
      if sqlerrm like '%désactivée%' then return; end if;
      raise;
  end;
  raise exception 'ECHEC : atelier_stock_ajuster exécuté alors que le kill switch est à 0';
end $$;

-- 8c. Activation locale (dans la transaction de test uniquement).
set local role postgres;
update public.app_config set value_int = 1 where key = 'atelier_etagere_active';

-- 8d. POSITIF : le prestataire P note son stock (pièce standard du référentiel).
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
select public.atelier_stock_ajuster(
  (select id from public.atelier_pieces where code = 'bougie'), 5, 1500);
do $$ begin
  if (select quantite from public.atelier_stock s
       join public.atelier_pieces p on p.id = s.piece_id
       where s.provider_id = '33333333-3333-3333-3333-333333333333'
         and p.code = 'bougie') <> 5 then
    raise exception 'ECHEC : le stock noté (bougie × 5) n''apparaît pas sur l''étagère';
  end if;
end $$;

-- 8e. NÉGATIF : écriture directe sur atelier_stock interdite (RPC only, r3/r4).
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
do $$ begin
  begin
    insert into public.atelier_stock (provider_id, piece_id, quantite, prix_fcfa)
    values ('33333333-3333-3333-3333-333333333333',
            (select id from public.atelier_pieces where code = 'pneu'), 1, 100);
  exception when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : authenticated insère directement dans atelier_stock';
end $$;

-- 8f. POSITIF : pièce personnalisée (catalogue hybride) créée + stockée.
do $$ declare v_id uuid; begin
  v_id := public.atelier_piece_personnalisee_creer(
    'Durite carburant spéciale',
    (select id from public.atelier_categories where code = 'moteur'),
    array['moto','tricycle'], 3, 2500);
  if v_id is null then raise exception 'ECHEC : création pièce personnalisée sans id'; end if;
  if (select proprietaire_id from public.atelier_pieces where id = v_id)
       <> '33333333-3333-3333-3333-333333333333' then
    raise exception 'ECHEC : pièce personnalisée sans propriétaire';
  end if;
end $$;

-- 8g. NÉGATIF : P ne peut pas gérer une pièce personnalisée de Q (isolation).
set local "request.jwt.claims" = '{"sub": "44444444-4444-4444-4444-444444444444"}';
select public.atelier_piece_personnalisee_creer(
  'Pièce secrète du voisin',
  (select id from public.atelier_categories where code = 'moteur'),
  array['voiture'], 2, 9999);

set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
do $$ begin
  begin
    perform public.atelier_stock_ajuster(
           (select id from public.atelier_pieces
             where nom = 'Pièce secrète du voisin'
               and proprietaire_id = '44444444-4444-4444-4444-444444444444'),
           9, 900);
  exception
    when others then
      if sqlerrm like '%non autorisée%' then return; end if;
      raise;
  end;
  raise exception 'ECHEC : P a modifié une pièce personnalisée de Q';
end $$;

-- 8h. POSITIF : consommation → la quantité de l'étagère diminue, et à zéro
--     la pièce est automatiquement marquée manquante (étagère vide).
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
select public.atelier_stock_consommer(
  (select id from public.atelier_pieces where code = 'bougie'), 5);
do $$ begin
  if not exists (
    select 1 from public.atelier_stock s
      join public.atelier_pieces p on p.id = s.piece_id
     where s.provider_id = '33333333-3333-3333-3333-333333333333'
       and p.code = 'bougie' and s.quantite = 0 and s.manquante
  ) then
    raise exception 'ECHEC : l''étagère n''est pas vide / pièce non marquée manquante après consommation';
  end if;
end $$;

-- 8i. NÉGATIF : supprimer une pièce STANDARD est interdit.
do $$ begin
  begin
    perform public.atelier_piece_personnalisee_supprimer(
      (select id from public.atelier_pieces where code = 'bougie'));
  exception
    when others then
      if sqlerrm like '%inconnue%' then return; end if;
      raise;
  end;
  raise exception 'ECHEC : une pièce standard du référentiel a été supprimée';
end $$;

-- 8j. NÉGATIF : bornes d'entrée (quantité négative, prix négatif).
do $$ begin
  begin
    perform public.atelier_stock_ajuster(
      (select id from public.atelier_pieces where code = 'bougie'), -1, 1500);
  exception when others then
    if sqlerrm like '%Quantité invalide%' then return; end if;
    raise;
  end;
  raise exception 'ECHEC : quantité négative acceptée';
end $$;
do $$ begin
  begin
    perform public.atelier_stock_ajuster(
      (select id from public.atelier_pieces where code = 'bougie'), 1, -50);
  exception when others then
    if sqlerrm like '%Prix invalide%' then return; end if;
    raise;
  end;
  raise exception 'ECHEC : prix négatif accepté';
end $$;

-- 8k. POSITIF : station essence — litres max par type + prix du litre.
select public.station_carburant_definir('essence', 5000, 825);
do $$ begin
  if (select litres_max from public.station_carburants
       where provider_id = '33333333-3333-3333-3333-333333333333'
         and type_carburant = 'essence') <> 5000 then
    raise exception 'ECHEC : capacité de la station essence non enregistrée';
  end if;
end $$;

-- 8l. NÉGATIF : le rôle anon ne lit RIEN (étagère, pièces, stations)
--     et n'exécute aucune RPC étagère.
set local role anon;
do $$ declare n integer; begin
  select count(*) into n from public.atelier_stock;
  if n <> 0 then
    raise exception 'ECHEC : anon lit l''étagère de prestataires (% lignes)', n;
  end if;
end $$;
do $$ begin
  begin
    perform public.atelier_stock_ajuster(
      (select id from public.atelier_pieces where code = 'bougie'), 1, 100);
  exception when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : anon exécute atelier_stock_ajuster';
end $$;

-- 8m. Audit (règle 6) : chaque action RPC a laissé une trace.
set local role postgres;
do $$ declare n integer; begin
  select count(*) into n from public.admin_audit_log
   where action in ('atelier_stock_ajuster', 'atelier_stock_consommer',
                    'atelier_piece_personnalisee_creer', 'station_carburant_definir');
  if n < 4 then
    raise exception 'ECHEC : audit étagère incomplet (% traces, attendu ≥ 4)', n;
  end if;
end $$;

select 'OK — étagère atelier : kill switch, RPC only, isolation inter-pro, stock 0 = manquante, bornes, anon fermé, audit' as controle;
-- =============================================================================
-- 9. CONSOMMATION LIÉE À LA MISSION (migration 20261107000002) — r4 : tests
--    positifs ET négatifs. Le serveur déduit le stock pendant l'intervention,
--    le client voit les pièces utilisées, personne d'autre.
-- =============================================================================

-- 9a. Fixture : mission « working » entre le client A et le prestataire P.
set local role postgres;
set local search_path = public, extensions;

insert into public.missions (client_id, provider_id, vehicle_type, problem,
                             client_lat, client_lng, status, travel_fee_paid)
values ('11111111-1111-1111-1111-111111111111', '33333333-3333-3333-3333-333333333333', 'moto', 'Bougie HS et clignotant cassé', 6.37, 2.42,
        'working', true);

-- 9b. NÉGATIF : kill switch à 0 → la déclaration de pièce utilisée refuse.
update public.app_config set value_int = 0 where key = 'atelier_etagere_active';
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
do $$ begin
  begin
    perform public.atelier_mission_piece_ajouter(
      (select id from public.missions limit 1),
      (select id from public.atelier_pieces where code = 'ampoule_clignotant'),
      1);
  exception
    when others then
      if sqlerrm like '%désactivée%' then return; end if;
      raise;
  end;
  raise exception 'ECHEC : pièce utilisée acceptée alors que le kill switch est à 0';
end $$;

-- 9c. Réactivation locale + le pro P note un stock d'ampoules clignotant.
set local role postgres;
update public.app_config set value_int = 1 where key = 'atelier_etagere_active';
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
select public.atelier_stock_ajuster(
  (select id from public.atelier_pieces where code = 'ampoule_clignotant'),
  3, 700);

-- 9d. POSITIF : P déclare 2 ampoules utilisées sur SA mission en cours →
--     le stock passe à 1 et la pièce est consignée au prix du moment.
select public.atelier_mission_piece_ajouter(
  (select id from public.missions where provider_id = '33333333-3333-3333-3333-333333333333' limit 1),
  (select id from public.atelier_pieces where code = 'ampoule_clignotant'),
  2);
do $$ declare
  v_stock integer; v_q integer; v_prix integer;
begin
  select quantite into v_stock from public.atelier_stock s
    join public.atelier_pieces p on p.id = s.piece_id
   where s.provider_id = '33333333-3333-3333-3333-333333333333'
     and p.code = 'ampoule_clignotant';
  select quantite, prix_unitaire_fcfa into v_q, v_prix
    from public.atelier_mission_pieces;
  if v_stock <> 1 then
    raise exception 'ECHEC : le stock n''a pas diminué (reste %, attendu 1)', v_stock;
  end if;
  if v_q <> 2 or v_prix <> 700 then
    raise exception 'ECHEC : pièce consignée incorrecte (% × % FCFA)', v_q, v_prix;
  end if;
end $$;

-- 9e. NÉGATIF : stock insuffisant (reste 1, demande 5) → refus.
do $$ begin
  begin
    perform public.atelier_mission_piece_ajouter(
      (select id from public.missions where provider_id = '33333333-3333-3333-3333-333333333333' limit 1),
      (select id from public.atelier_pieces where code = 'ampoule_clignotant'),
      5);
  exception
    when others then
      if sqlerrm like '%Stock insuffisant%' then return; end if;
      raise;
  end;
  raise exception 'ECHEC : consommation acceptée au-delà du stock';
end $$;

-- 9f. NÉGATIF : le client A ne peut pas déclarer une pièce (mission pas à lui).
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
do $$ begin
  begin
    perform public.atelier_mission_piece_ajouter(
      (select id from public.missions where provider_id = '33333333-3333-3333-3333-333333333333' limit 1),
      (select id from public.atelier_pieces where code = 'ampoule_clignotant'),
      1);
  exception
    when others then
      if sqlerrm like '%Mission inconnue%' then return; end if;
      raise;
  end;
  raise exception 'ECHEC : le client a pu déclarer une pièce utilisée';
end $$;

-- 9g. NÉGATIF : écriture directe sur atelier_mission_pieces interdite (r3/r4).
do $$ begin
  begin
    insert into public.atelier_mission_pieces
      (mission_id, piece_id, provider_id, quantite)
    select id,
           (select id from public.atelier_pieces where code = 'fusible'),
           '33333333-3333-3333-3333-333333333333', 1
    from public.missions limit 1;
  exception when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : insertion directe dans atelier_mission_pieces';
end $$;

-- 9h. POSITIF : le client A voit les pièces de SA mission ; B ne voit rien.
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
do $$ declare n integer; begin
  select count(*) into n from public.atelier_mission_pieces;
  if n <> 1 then
    raise exception 'ECHEC : le client ne voit pas les pièces de sa mission (%)', n;
  end if;
end $$;
set local "request.jwt.claims" = '{"sub": "22222222-2222-2222-2222-222222222222"}';
do $$ declare n integer; begin
  select count(*) into n from public.atelier_mission_pieces;
  if n <> 0 then
    raise exception 'ECHEC : B voit des pièces qui ne lui appartiennent pas (%)', n;
  end if;
end $$;

-- 9i. POSITIF : correction — P rend 1 ampoule à son étagère (stock 2, ligne 1).
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
select public.atelier_mission_piece_retirer(
  (select id from public.missions where provider_id = '33333333-3333-3333-3333-333333333333' limit 1),
  (select id from public.atelier_pieces where code = 'ampoule_clignotant'),
  1);
do $$ declare v_stock integer; v_q integer; begin
  select quantite into v_stock from public.atelier_stock s
    join public.atelier_pieces p on p.id = s.piece_id
   where s.provider_id = '33333333-3333-3333-3333-333333333333'
     and p.code = 'ampoule_clignotant';
  select quantite into v_q from public.atelier_mission_pieces;
  if v_stock <> 2 or v_q <> 1 then
    raise exception 'ECHEC : correction incorrecte (stock %, mission %)', v_stock, v_q;
  end if;
end $$;

-- 9j. NÉGATIF : rendre plus que consommé → refus.
do $$ begin
  begin
    perform public.atelier_mission_piece_retirer(
      (select id from public.missions where provider_id = '33333333-3333-3333-3333-333333333333' limit 1),
      (select id from public.atelier_pieces where code = 'ampoule_clignotant'),
      5);
  exception
    when others then
      if sqlerrm like '%trop grande%' then return; end if;
      raise;
  end;
  raise exception 'ECHEC : rendu supérieur au consommé accepté';
end $$;

-- 9k. NÉGATIF : mission terminée → plus aucune déclaration possible.
set local role postgres;
update public.missions set status = 'completed';
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
do $$ begin
  begin
    perform public.atelier_mission_piece_ajouter(
      (select id from public.missions where provider_id = '33333333-3333-3333-3333-333333333333' limit 1),
      (select id from public.atelier_pieces where code = 'fusible'),
      1);
  exception
    when others then
      if sqlerrm like '%pendant l''intervention%' then return; end if;
      raise;
  end;
  raise exception 'ECHEC : pièce déclarée après la fin du travail';
end $$;

-- 9l. Audit (règle 6) : les deux nouvelles actions ont laissé une trace.
set local role postgres;
do $$ declare n integer; begin
  select count(*) into n from public.admin_audit_log
   where action in ('atelier_mission_piece_ajouter',
                    'atelier_mission_piece_retirer');
  if n < 2 then
    raise exception 'ECHEC : audit consommation incomplet (% traces)', n;
  end if;
end $$;

select 'OK — consommation liée à la mission : stock déduit côté serveur, isolation, bornes, audit' as controle;
-- =============================================================================
-- 10. RÉFÉRENTIEL (migrations 20261108000001 à 20261108000004) — r4/r5/r6 :
--     seeds présents et verbatim, idempotence, RLS (anon refusé, authenticated
--     en lecture, écriture admin only), audit de chaque écriture admin.
-- =============================================================================

-- 10a. Fixture admin (transaction annulée à la fin).
set local role postgres;
insert into auth.users (id, email, encrypted_password) values
  ('55555555-5555-5555-5555-555555555555', 'admin-r1@test.local', 'x');
insert into public.profiles (id, role, phone) values
  ('55555555-5555-5555-5555-555555555555', 'admin', '+22990000005');

-- 10b. POSITIF : seeds présents — extraits verbatim de l'existant (r15).
do $$ begin
  if (select count(*) from public.vehicule_type) <> 6 then
    raise exception 'ECHEC : vehicule_type attendu 6 codes, trouvé %',
      (select count(*) from public.vehicule_type);
  end if;
  if (select count(*) from public.vehicule_type where code = 'electrique') <> 1 then
    raise exception 'ECHEC : vehicule_type electrique manquant';
  end if;
  if (select count(*) from public.sos_vehicules
      where vehicule_type_code is null) <> 0 then
    raise exception 'ECHEC : alias sos_vehicules.vehicule_type_code incomplet';
  end if;
  if (select count(*) from public.piece_famille) <> 6 then
    raise exception 'ECHEC : piece_famille attendu 6 rayons (atelier_categories)';
  end if;
  if (select count(*) from public.piece where source = 'atelier_pieces') < 15 then
    raise exception 'ECHEC : les 15 pièces standard de l''atelier manquent au référentiel';
  end if;
  if (select count(*) from public.piece where source = 'sos_pannes'
      and a_verifier) <> (select count(distinct piece_code) from public.sos_pannes
                          where piece_code is not null) then
    raise exception 'ECHEC : pièces SOS non reprises verbatim dans le référentiel';
  end if;
  if (select count(*) from public.panne_piece)
       <> (select count(*) from public.sos_pannes where piece_code is not null) then
    raise exception 'ECHEC : lien panne_piece incomplet';
  end if;
  if (select count(*) from public.metier) <> 10 then
    raise exception 'ECHEC : metier attendu 10 kinds (F-24)';
  end if;
  if (select libelle from public.metier where code = 'zemidjan')
       is distinct from 'Zémidjan' then
    raise exception 'ECHEC : libellé serveur intouchable Zémidjan altéré';
  end if;
  if not exists (select 1 from public.competence_metier
                 where metier_code = 'garage'
                   and competence_code = 'HYDRAULIQUE_PL') then
    raise exception 'ECHEC : competence_metier ne reprend pas la dérivation F-23';
  end if;
end $$;

-- 10c. Idempotence (r1/r5) : rejouer les seeds NE CHANGE RIEN.
do $$ begin
  insert into public.vehicule_type (code, libelle, source, actif)
  values ('moto', 'Moto', 'providers.vehicle_types', true)
  on conflict (code) do nothing;
  insert into public.piece (code, libelle, source, a_verifier, actif)
  select distinct sp.piece_code, sp.piece_libelle, 'sos_pannes', true, true
  from public.sos_pannes sp where sp.piece_code is not null
  on conflict (code) do nothing;
  insert into public.piece_famille (code, libelle, ordre, source, actif)
  select ac.code, ac.nom, ac.ordre, 'atelier_categories', true
  from public.atelier_categories ac on conflict (code) do nothing;
  insert into public.metier (code, libelle, source, actif)
  values ('mecanicien', 'Mécanicien', 'sync_provider_sos_profile (F-22)', true)
  on conflict (code) do nothing;
end $$;
do $$ begin
  if (select count(*) from public.vehicule_type) <> 6
     or (select count(*) from public.metier) <> 10
     or (select count(*) from public.piece where source = 'sos_pannes')
          <> (select count(distinct piece_code) from public.sos_pannes
              where piece_code is not null) then
    raise exception 'ECHEC : rejouer les seeds a modifié le référentiel';
  end if;
end $$;

-- 10d. NÉGATIF : anon ne lit RIEN des nouvelles tables (r4 : tables internes).
set local role anon;
do $$ begin
  begin
    perform 1 from public.vehicule_type limit 1;
  exception
    when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : anon a lu vehicule_type';
end $$;
do $$ begin
  begin
    perform 1 from public.justificatif_type limit 1;
  exception
    when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : anon a lu justificatif_type';
end $$;

-- 10e. POSITIF : authenticated (client A) lit le référentiel.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
do $$ begin
  if (select count(*) from public.vehicule_type) <> 6
     or (select count(*) from public.metier) <> 10 then
    raise exception 'ECHEC : authenticated ne lit pas le référentiel';
  end if;
end $$;

-- 10f. NÉGATIF : authenticated NON admin ne peut pas écrire (r4).
do $$ begin
  begin
    insert into public.vehicule_marque (code, libelle) values ('test_r1', 'Test R1');
  exception
    when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : un non-admin a écrit dans vehicule_marque';
end $$;

-- 10g. POSITIF : l'admin écrit directement (convention sos/09) ET l'écriture
--      est auditée (r6 — déclencheur additif).
set local "request.jwt.claims" = '{"sub": "55555555-5555-5555-5555-555555555555"}';
insert into public.vehicule_marque (code, libelle, source, actif)
values ('marque_test_r1', 'Marque de test (transaction annulée)', 'test', true);
insert into public.justificatif_type (code, libelle, pays, source, actif)
values ('justif_test_r1', 'Type de test (transaction annulée)', 'BJ', 'test', true);
set local role postgres;
do $$ begin
  if not exists (select 1 from public.admin_audit_log
                 where action = 'referentiel_vehicule_marque_insert'
                   and admin_id = '55555555-5555-5555-5555-555555555555') then
    raise exception 'ECHEC : écriture admin vehicule_marque non auditée';
  end if;
  if not exists (select 1 from public.admin_audit_log
                 where action = 'referentiel_justificatif_type_insert') then
    raise exception 'ECHEC : écriture admin justificatif_type non auditée';
  end if;
  if not exists (select 1 from public.admin_audit_log
                 where action like 'referentiel_sos_vehicules_%') then
    raise exception 'ECHEC : les référentiels SOS existants ne sont pas audités';
  end if;
end $$;

select 'OK — référentiel R1 : seeds verbatim, idempotents, RLS admin-only, audit complet' as controle;
-- =============================================================================
-- 11. PROFIL PRO — DOCUMENTS & COMPÉTENCES (migrations 20261108000005/06) —
--     r4/r5/r6/r7 : flag DÉSACTIVÉ par défaut, isolation stricte (pro / autre
--     pro / client / visiteur), chemin hors dossier refusé, type interdit
--     refusé, idempotence client_request_id, audit de chaque écriture.
-- =============================================================================

-- 11a. Fixture : un deuxième prestataire Q (P = 3333 et client A existent).
set local role postgres;
insert into auth.users (id, email, encrypted_password) values
  ('44444444-4444-4444-4444-444444444444', 'prestataire-q@test.local', 'x');
insert into public.profiles (id, role, phone) values
  ('44444444-4444-4444-4444-444444444444', 'provider', '+22990000004');
insert into public.providers (id, business_name, metier, provider_kind,
                              latitude, longitude)
values ('44444444-4444-4444-4444-444444444444', 'Garage Voisin', 'mecanicien', 'mecanicien', 6.38, 2.43);

-- 11b. NÉGATIF : flag DÉSACTIVÉ par défaut (r7) → chaque RPC refuse.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
do $$ begin
  begin
    perform public.pro_declarer_metier('mecanicien');
  exception
    when others then
      if sqlerrm like '%désactivée%' then return; end if;
      raise;
  end;
  raise exception 'ECHEC : RPC exécuté alors que le flag est à 0';
end $$;

-- 11c. Activation locale (dans la transaction annulée) + déclarations P.
set local role postgres;
update public.app_config set value_int = 1 where key = 'pro.documents.enabled';
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
select public.pro_declarer_metier('mecanicien');
select public.pro_declarer_competence('MECANIQUE_MOTO', 2::smallint,  'references');
do $$ begin
  if not exists (select 1 from public.pro_metier
                 where provider_id = '33333333-3333-3333-3333-333333333333'
                   and metier_code = 'mecanicien' and statut = 'declare') then
    raise exception 'ECHEC : pro_metier non enregistré';
  end if;
  if not exists (select 1 from public.pro_competence
                 where provider_id = '33333333-3333-3333-3333-333333333333'
                   and competence_code = 'MECANIQUE_MOTO'
                   and niveau_declare = 2 and niveau_valide is null) then
    raise exception 'ECHEC : pro_competence non enregistrée (déclarée, non validée)';
  end if;
end $$;

-- 11d. NÉGATIF : niveau hors bornes et source invalide refusés.
do $$ begin
  begin
    perform public.pro_declarer_competence('MECANIQUE_MOTO', 4::smallint,  'references');
  exception
    when others then
      if sqlerrm like '%Niveau invalide%' then return; end if;
      raise;
  end;
  raise exception 'ECHEC : niveau 4 accepté';
end $$;
do $$ begin
  begin
    perform public.pro_declarer_competence('MECANIQUE_MOTO', 2::smallint,  'twitter');
  exception
    when others then
      if sqlerrm like '%Source invalide%' then return; end if;
      raise;
  end;
  raise exception 'ECHEC : source invalide acceptée';
end $$;

-- 11e. Type de justificatif : l'ADMIN alimente le référentiel (écriture
--      auditée par déclencheur — cf. R1) puis P enregistre un document.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "55555555-5555-5555-5555-555555555555"}';
insert into public.justificatif_type (code, libelle, pays, source, actif)
values ('justif_test_r2', 'Justificatif de test (transaction annulée)', 'BJ',
        'test', true);
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';

-- 11e-1. NÉGATIF : chemin HORS de son dossier refusé (r4/F-29).
do $$ begin
  begin
    perform public.pro_enregistrer_document('justif_test_r2',
      '44444444-4444-4444-4444-444444444444/vole.pdf', 'application/pdf', 100,
      'req-hors-dossier');
  exception
    when others then
      if sqlerrm like '%doit être dans votre dossier%' then return; end if;
      raise;
  end;
  raise exception 'ECHEC : chemin hors dossier accepté';
end $$;

-- 11e-2. NÉGATIF : type MIME interdit (SVG) et incohérence extension/MIME.
do $$ begin
  begin
    perform public.pro_enregistrer_document('justif_test_r2',
      '33333333-3333-3333-3333-333333333333/logo.svg', 'image/svg+xml', 100,
      'req-svg');
  exception
    when others then
      if sqlerrm like '%non autorisé%' then return; end if;
      raise;
  end;
  raise exception 'ECHEC : SVG accepté';
end $$;
do $$ begin
  begin
    perform public.pro_enregistrer_document('justif_test_r2',
      '33333333-3333-3333-3333-333333333333/photo.png', 'application/pdf', 100,
      'req-incoherent');
  exception
    when others then
      if sqlerrm like '%non autorisé%' then return; end if;
      raise;
  end;
  raise exception 'ECHEC : extension/MIME incohérents acceptés';
end $$;

-- 11e-3. NÉGATIF : taille au-delà de la config (10 Mo par défaut) refusée.
do $$ begin
  begin
    perform public.pro_enregistrer_document('justif_test_r2',
      '33333333-3333-3333-3333-333333333333/gros.pdf', 'application/pdf',
      20000000, 'req-gros');
  exception
    when others then
      if sqlerrm like '%trop grand%' then return; end if;
      raise;
  end;
  raise exception 'ECHEC : fichier de 20 Mo accepté';
end $$;

-- 11e-4. POSITIF + idempotence : même client_request_id → même document.
select public.pro_enregistrer_document('justif_test_r2',
  '33333333-3333-3333-3333-333333333333/1719000000_diplome.pdf',
  'application/pdf', 500000, 'req-1');
select public.pro_enregistrer_document('justif_test_r2',
  '33333333-3333-3333-3333-333333333333/1719000000_diplome.pdf',
  'application/pdf', 500000, 'req-1');
do $$ begin
  if (select count(*) from public.pro_document
      where provider_id = '33333333-3333-3333-3333-333333333333'
        and client_request_id = 'req-1') <> 1 then
    raise exception 'ECHEC : idempotence client_request_id non respectée (doublon ou absence)';
  end if;
end $$;

-- 11f. ISOLATION (r4) : P voit SES documents ; Q, le client A et le visiteur
--      ne voient RIEN ; écriture directe refusée partout.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
do $$ begin
  if (select count(*) from public.pro_document
      where provider_id = '33333333-3333-3333-3333-333333333333') <> 1 then
    raise exception 'ECHEC : P ne voit pas son document';
  end if;
end $$;
set local "request.jwt.claims" = '{"sub": "44444444-4444-4444-4444-444444444444"}';
do $$ begin
  if exists (select 1 from public.pro_document) then
    raise exception 'ECHEC : Q voit un document de P';
  end if;
end $$;
set local "request.jwt.claims" = '{"sub": "11111111-1111-1111-1111-111111111111"}';
do $$ begin
  if exists (select 1 from public.pro_document) then
    raise exception 'ECHEC : le client A voit un document de P';
  end if;
end $$;
do $$ begin
  begin
    insert into public.pro_document (provider_id, type_code, fichier_path,
                                     mime, taille, client_request_id)
    values ('33333333-3333-3333-3333-333333333333', 'justif_test_r2',
            '33333333-3333-3333-3333-333333333333/x.pdf', 'application/pdf',
            10, 'req-directe');
  exception
    when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : écriture directe acceptée sur pro_document';
end $$;
set local role anon;
do $$ begin
  begin
    perform 1 from public.pro_document limit 1;
  exception
    when insufficient_privilege then return;
  end;
  raise exception 'ECHEC : le visiteur anon a lu pro_document';
end $$;

-- 11g. ADMIN : validation + ouverture auditée (r6).
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "55555555-5555-5555-5555-555555555555"}';
select public.admin_valider_document(
  (select id from public.pro_document where provider_id = '33333333-3333-3333-3333-333333333333' and client_request_id = 'req-1')::uuid, 'valide', null, null);
do $$ declare v_chemin text; begin
  select public.admin_ouvrir_document(
           (select id from public.pro_document where provider_id = '33333333-3333-3333-3333-333333333333' and client_request_id = 'req-1')::uuid) into v_chemin;
  if v_chemin is null
     or v_chemin not like '33333333-3333-3333-3333-333333333333/%' then
    raise exception 'ECHEC : admin_ouvrir_document n''a pas renvoyé le chemin court';
  end if;
  if not exists (select 1 from public.admin_audit_log
                 where action = 'admin_valider_document'
                   and cible = (select id from public.pro_document where provider_id = '33333333-3333-3333-3333-333333333333' and client_request_id = 'req-1')::text) then
    raise exception 'ECHEC : validation de document non auditée';
  end if;
  if not exists (select 1 from public.admin_audit_log
                 where action = 'admin_ouvrir_document'
                   and cible = (select id from public.pro_document where provider_id = '33333333-3333-3333-3333-333333333333' and client_request_id = 'req-1')::text) then
    raise exception 'ECHEC : ouverture de document non auditée';
  end if;
end $$;

-- 11h. BADGES (publics, jamais de document ni de chemin) + compatibilité panne.
set local role anon;
select metier_code, statut, niveau, verifie, nb_interventions_reussies
from public.pro_badges('33333333-3333-3333-3333-333333333333');
do $$ begin
  if (select statut from public.pro_badges('33333333-3333-3333-3333-333333333333'
        ) limit 1) is distinct from 'declare' then
    raise exception 'ECHEC : badges — statut attendu declare';
  end if;
end $$;
do $$ begin
  if public.pro_compatible_panne('33333333-3333-3333-3333-333333333333',
       'CREVAISON_PNEU') is distinct from 'non_compatible' then
    raise exception 'ECHEC : compatible attendu non_compatible (compétence non déclarée)';
  end if;
end $$;
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
select public.pro_declarer_competence('PNEU_MOTO', 1::smallint,  'references');
do $$ begin
  if public.pro_compatible_panne('33333333-3333-3333-3333-333333333333',
       'CREVAISON_PNEU') is distinct from 'declare' then
    raise exception 'ECHEC : compatible attendu declare';
  end if;
end $$;
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "55555555-5555-5555-5555-555555555555"}';
select public.admin_valider_competence('33333333-3333-3333-3333-333333333333', 
  'PNEU_MOTO', 1::smallint);
do $$ begin
  if public.pro_compatible_panne('33333333-3333-3333-3333-333333333333',
       'CREVAISON_PNEU') is distinct from 'verifie' then
    raise exception 'ECHEC : compatible attendu verifie après validation';
  end if;
end $$;

-- 11h-2. Règle niveau 3 : une panne de niveau 3 n'est 'verifie' qu'avec
--        l'habilitation exigée par ses services (ici VULCANISATEUR_EXPRESS
--        n'en exige aucune → pas de 'verifie').
set local role postgres;
update public.sos_pannes set niveau_securite_requis = 3
 where code = 'CREVAISON_PNEU';
do $$ begin
  if public.pro_compatible_panne('33333333-3333-3333-3333-333333333333',
       'CREVAISON_PNEU') is distinct from 'declare' then
    raise exception 'ECHEC : panne de niveau 3 sans habilitation validée ne doit pas être verifie';
  end if;
end $$;
update public.sos_pannes set niveau_securite_requis = 1
 where code = 'CREVAISON_PNEU';

-- 11i. Test pratique + proposition de référentiel (le pro propose, l'admin
--      décide) — audit de chaque geste.
set local role authenticated;
set local "request.jwt.claims" = '{"sub": "33333333-3333-3333-3333-333333333333"}';
select public.pro_demander_test_pratique('mecanicien');
select public.pro_proposer_referentiel('competence',
  'Réparation de boîte de vitesses automatiques',
  'Proposition de test (transaction annulée)');
set local "request.jwt.claims" = '{"sub": "55555555-5555-5555-5555-555555555555"}';
select public.admin_enregistrer_test_pratique(
  '33333333-3333-3333-3333-333333333333', 'mecanicien',
  '{"stations": 3}'::jsonb, 78, 1800);
select public.admin_traiter_proposition((select id from public.proposition_referentiel where libelle = 'Réparation de boîte de vitesses automatiques')::uuid, false,
  'Hors périmètre pour cette livraison');
do $$ begin
  if (select statut from public.pro_test_pratique
      where id = (select id from public.pro_test_pratique where provider_id = '33333333-3333-3333-3333-333333333333' and metier_code = 'mecanicien' and note = 78 order by id desc limit 1)::uuid) is distinct from 'passe' then
    raise exception 'ECHEC : test pratique non enregistré';
  end if;
  if (select statut from public.proposition_referentiel
      where id = (select id from public.proposition_referentiel where libelle = 'Réparation de boîte de vitesses automatiques')::uuid) is distinct from 'refusee' then
    raise exception 'ECHEC : proposition non traitée';
  end if;
  if not exists (select 1 from public.admin_audit_log
                 where action = 'admin_enregistrer_test_pratique') then
    raise exception 'ECHEC : enregistrement du test non audité';
  end if;
  if not exists (select 1 from public.admin_audit_log
                 where action = 'admin_traiter_proposition') then
    raise exception 'ECHEC : traitement de proposition non audité';
  end if;
end $$;

-- 11j. NÉGATIF : un NON-admin ne peut pas valider (isolation des RPC admin).
set local "request.jwt.claims" = '{"sub": "44444444-4444-4444-4444-444444444444"}';
do $$ begin
  begin
    perform public.admin_valider_competence(
      '33333333-3333-3333-3333-333333333333',  'PNEU_MOTO', 2::smallint);
  exception
    when others then
      if sqlerrm like '%Réservé aux administrateurs%' then return; end if;
      raise;
  end;
  raise exception 'ECHEC : un non-admin a validé une compétence';
end $$;

select 'OK — profil pro : flag serveur, isolation P/Q/client/anon, chemin hors dossier refusé, types interdits refusés, idempotence, audit complet' as controle;
rollback;


select 'RLS : TOUS LES TESTS PASSENT (isolation A/B, écritures serveur only, anon)' as controle;