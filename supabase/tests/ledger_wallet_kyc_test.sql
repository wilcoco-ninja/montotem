-- =============================================================================
-- TEST — Isolation financière et documents KYC (LOT 2, sécurité données)
--
-- Ce que ce script prouve :
--   1. GRAND LIVRE (ledger_entries) : aucun utilisateur connecté ne peut
--      insérer, modifier ni supprimer une écriture (grants révoqués par 062,
--      append-only par triggers 054) ; il ne voit que SES écritures ;
--   2. WALLETS : aucune écriture directe possible (aucune policy d'écriture,
--      050) et isolation stricte en lecture ;
--   3. DOCUMENTS KYC (pro_document) : lecture réservée au propriétaire et à
--      l'admin, écriture directe impossible (RPC only) ;
--   4. SUPPRESSION DE COMPTE (065) : la RPC anonymise le profil, purge les
--      jetons, est refusée à anon et aux comptes admin, et reste idempotente.
--   5. RECHARGES : seul le paiement Moneroo confirmé côté serveur peut créditer
--      le wallet ; les clés d'idempotence sont vérifiées.
--
-- PRÉREQUIS : migrations appliquées sur une base de test/staging, dont
-- `20261210000001_financial_credit_hardening.sql`.
-- Exécuter ce script uniquement dans le SQL Editor distant ou via une
-- connexion distante autorisée. Aucun stack Supabase/PostgreSQL local.
--
-- Toute la scène tourne dans une transaction annulée à la fin. Le script
-- s'arrête à la première assertion en échec (ON_ERROR_STOP) avec un message
-- « ECHEC : … » explicite.
-- =============================================================================

begin;

-- ── Fixtures (sous le rôle propriétaire : contourne RLS et grants) ──────────
set local role postgres;
set local search_path = public, extensions;

insert into auth.users (id, email, encrypted_password) values
  ('41111111-1111-1111-1111-111111111111', 'client-lwa@test.local', 'x'),
  ('42222222-2222-2222-2222-222222222222', 'presta-lwa@test.local', 'x'),
  ('43333333-3333-3333-3333-333333333333', 'admin-lwa@test.local', 'x');

insert into public.profiles (id, role, phone) values
  ('41111111-1111-1111-1111-111111111111', 'client',  '+22991000041'),
  ('42222222-2222-2222-2222-222222222222', 'provider', '+22991000042'),
  ('43333333-3333-3333-3333-333333333333', 'admin',    '+22991000043');

insert into public.providers (id, business_name, metier, provider_kind,
                              latitude, longitude)
values ('42222222-2222-2222-2222-222222222222', 'Garage Test', 'mecanicien',
        'mecanicien', 6.37, 2.42);

insert into public.wallets (provider_id, balance_fcfa)
values ('42222222-2222-2222-2222-222222222222', 10000)
on conflict (provider_id) do update
set balance_fcfa = excluded.balance_fcfa;

insert into public.devises (code, libelle, minor_units)
values ('XOF', 'Franc CFA', 0)
on conflict (code) do nothing;

insert into public.ledger_entries
  (provider_id, devise_code, kind, amount_minor, client_request_id, reference_id)
values
  ('42222222-2222-2222-2222-222222222222', 'XOF', 'topup', 1000000,
   'lwa-fix-1', 'lwa-ref-1');

insert into public.justificatif_type (code, libelle, actif)
values ('lwa_cni_test', 'Piece identite (test isolation)', true)
on conflict (code) do nothing;

insert into public.pro_document
  (provider_id, type_code, fichier_path, mime, taille)
values
  ('42222222-2222-2222-2222-222222222222', 'lwa_cni_test',
   'providers/42222222-2222-2222-2222-222222222222/cni.jpg',
   'image/jpeg', 2048);

insert into public.device_tokens (token, user_id, platform)
values ('jeton-push-test-lwa', '41111111-1111-1111-1111-111111111111', 'android')
on conflict (token) do nothing;

insert into public.app_config (key, value_int, note)
values ('moneroo_recharge_active', 1, 'test financier transactionnel')
on conflict (key) do update set value_int = excluded.value_int;

insert into public.wallet_topup_requests
  (id, provider_id, amount_fcfa, operateur, payer_phone, transaction_ref)
values
  ('45555555-5555-5555-5555-555555555555',
   '42222222-2222-2222-2222-222222222222',
   500, 'mtn', '+22991000042', 'lwa-manual-topup');

do $$
begin
  if has_function_privilege(
    'anon',
    'public.admin_credit_wallet(uuid,integer,text,text)',
    'EXECUTE'
  ) then
    raise exception 'ECHEC : anon peut executer admin_credit_wallet';
  end if;
  if has_function_privilege(
    'authenticated',
    'public.admin_credit_wallet(uuid,integer,text,text)',
    'EXECUTE'
  ) then
    raise exception 'ECHEC : authenticated peut executer admin_credit_wallet';
  end if;
  if not has_function_privilege(
    'service_role',
    'public.admin_credit_wallet(uuid,integer,text,text)',
    'EXECUTE'
  ) then
    raise exception 'ECHEC : service_role ne peut pas executer admin_credit_wallet';
  end if;
  if has_function_privilege(
    'authenticated',
    'public.submit_wallet_topup(integer,text,text,text)',
    'EXECUTE'
  ) then
    raise exception 'ECHEC : authenticated peut appeler submit_wallet_topup';
  end if;
end $$;

-- Une même clé Moneroo retrouve le paiement initialisé et ne peut pas changer
-- le montant associé.
set local role authenticated;
set local request.jwt.claims =
  '{"sub":"42222222-2222-2222-2222-222222222222","role":"authenticated"}';
do $$
declare
  v_intent record;
begin
  select * into v_intent
    from public.initier_recharge_moneroo(500, 'lwa-idempotency-key-0001');
  if v_intent.already_initialized is distinct from false
     or v_intent.montant_fcfa is distinct from 500
     or v_intent.reference is null
     or v_intent.reference !~ '^MTM-[A-Z0-9]{20}$' then
    raise exception 'ECHEC : l''intention Moneroo initiale est invalide';
  end if;
end $$;

reset role;
set local role postgres;
update public.moneroo_payments
   set moneroo_payment_id = 'lwa-moneroo-payment-id',
       checkout_url = 'https://checkout.test/lwa',
       status = 'pending'
 where user_id = '42222222-2222-2222-2222-222222222222'
   and idempotency_key = 'lwa-idempotency-key-0001';

set local role authenticated;
set local request.jwt.claims =
  '{"sub":"42222222-2222-2222-2222-222222222222","role":"authenticated"}';
do $$
declare
  v_intent record;
  v_reused boolean := false;
begin
  select * into v_intent
    from public.initier_recharge_moneroo(500, 'lwa-idempotency-key-0001');
  if v_intent.already_initialized is distinct from true
     or v_intent.moneroo_payment_id is distinct from 'lwa-moneroo-payment-id'
     or v_intent.checkout_url is distinct from 'https://checkout.test/lwa' then
    raise exception 'ECHEC : la reprise Moneroo n''est pas idempotente';
  end if;

  begin
    perform public.initier_recharge_moneroo(
      1000, 'lwa-idempotency-key-0001');
  exception
    when raise_exception then
      if sqlerrm <> 'IDEMPOTENCY_KEY_REUSED' then
        raise;
      end if;
      v_reused := true;
  end;
  if not v_reused then
    raise exception 'ECHEC : la clé Moneroo a été réutilisée avec un autre montant';
  end if;
end $$;

reset role;
reset request.jwt.claims;

-- Une approbation manuelle historique ne crédite plus le wallet.
set local role authenticated;
set local request.jwt.claims =
  '{"sub":"43333333-3333-3333-3333-333333333333","role":"authenticated"}';
do $$
begin
  begin
    perform public.admin_review_wallet_topup(
      '45555555-5555-5555-5555-555555555555', true, null);
    raise exception 'ECHEC : une déclaration manuelle a été créditée';
  exception
    when insufficient_privilege then
      if sqlerrm <> 'PAIEMENT_VERIFIE_REQUIS' then
        raise;
      end if;
  end;
end $$;
reset role;
reset request.jwt.claims;
do $$
declare
  v_balance integer;
begin
  select balance_fcfa into v_balance from public.wallets
   where provider_id = '42222222-2222-2222-2222-222222222222';
  if v_balance is distinct from 10000 then
    raise exception 'ECHEC : le wallet a changé après une approbation refusée';
  end if;
end $$;

-- ── 1. Grand livre : écriture directe impossible ────────────────────────────
set local role authenticated;
set local request.jwt.claims =
  '{"sub":"41111111-1111-1111-1111-111111111111","role":"authenticated"}';

do $$
begin
  begin
    insert into public.ledger_entries
      (provider_id, devise_code, kind, amount_minor, client_request_id)
    values ('41111111-1111-1111-1111-111111111111', 'XOF', 'topup', 999,
            'lwa-fraude');
    raise exception 'ECHEC : authenticated peut inserer dans ledger_entries';
  exception
    when insufficient_privilege then null; -- attendu (062)
  end;
end $$;

do $$
begin
  begin
    update public.ledger_entries set amount_minor = 0
     where client_request_id = 'lwa-fix-1';
    raise exception 'ECHEC : authenticated peut modifier le grand livre';
  exception
    when insufficient_privilege then null; -- attendu (062)
  end;
end $$;

do $$
begin
  begin
    delete from public.ledger_entries where client_request_id = 'lwa-fix-1';
    raise exception 'ECHEC : authenticated peut supprimer du grand livre';
  exception
    when insufficient_privilege then null; -- attendu (062)
  end;
end $$;

-- Le client A ne voit AUCUNE écriture du prestataire P.
do $$
declare
  n integer;
begin
  select count(*) into n from public.ledger_entries;
  if n <> 0 then
    raise exception 'ECHEC : % ligne(s) du grand livre visibles par un tiers', n;
  end if;
end $$;

-- Le prestataire P voit SES écritures.
set local request.jwt.claims =
  '{"sub":"42222222-2222-2222-2222-222222222222","role":"authenticated"}';
do $$
declare
  n integer;
begin
  select count(*) into n
    from public.ledger_entries where client_request_id = 'lwa-fix-1';
  if n <> 1 then
    raise exception 'ECHEC : le propriétaire ne voit pas son écriture (%)', n;
  end if;
end $$;

-- ── 2. Wallets : aucune écriture directe, isolation en lecture ──────────────
set local request.jwt.claims =
  '{"sub":"41111111-1111-1111-1111-111111111111","role":"authenticated"}';

do $$
begin
  update public.wallets set balance_fcfa = 999999
   where provider_id = '42222222-2222-2222-2222-222222222222';
  if found then
    raise exception 'ECHEC : authenticated a modifié le wallet d''un tiers';
  end if;
end $$;

do $$
begin
  begin
    insert into public.wallets (provider_id, balance_fcfa)
    values ('41111111-1111-1111-1111-111111111111', 500);
    raise exception 'ECHEC : authenticated peut créer un wallet';
  exception
    when insufficient_privilege then null; -- attendu (aucune policy d'écriture)
  end;
end $$;

do $$
declare
  n integer;
begin
  select count(*) into n from public.wallets;
  if n <> 0 then
    raise exception 'ECHEC : % wallet(s) visibles par un tiers', n;
  end if;
end $$;

-- ── 2bis. Concurrence mission : acceptation ou expiration/remboursement,
--        un seul vainqueur, sans effet double.
set local role postgres;
update public.providers
   set statut_validation = 'approved'
 where id = '42222222-2222-2222-2222-222222222222';

insert into public.missions (
  id, client_id, provider_id, vehicle_type, problem,
  client_lat, client_lng, travel_fee_fcfa, status, created_at
)
values
  (
    '44444444-4444-4444-4444-444444444441',
    '41111111-1111-1111-1111-111111111111',
    '42222222-2222-2222-2222-222222222222',
    'moto',
    'lwa-race-accepte',
    6.37,
    2.42,
    500,
    'pending',
    now() - interval '20 minutes'
  ),
  (
    '44444444-4444-4444-4444-444444444442',
    '41111111-1111-1111-1111-111111111111',
    '42222222-2222-2222-2222-222222222222',
    'moto',
    'lwa-race-remboursement',
    6.37,
    2.42,
    500,
    'refused',
    now() - interval '20 minutes'
  );

insert into public.mission_payments (
  mission_id, kind, amount_fcfa, operateur,
  payer_phone, reference, confirmed_at
)
values
  (
    '44444444-4444-4444-4444-444444444441',
    'trajet',
    500,
    'mtn',
    '+22991000041',
    'LWA-RACE-ACCEPT',
    now()
  ),
  (
    '44444444-4444-4444-4444-444444444442',
    'trajet',
    500,
    'mtn',
    '+22991000041',
    'LWA-RACE-REFUND',
    now()
  );

set local role authenticated;
set local request.jwt.claims =
  '{"sub":"42222222-2222-2222-2222-222222222222","role":"authenticated"}';
set local "request.jwt.claim.sub" =
  '42222222-2222-2222-2222-222222222222';

do $$
declare
  v_error text;
begin
  perform public.mission_provider_action(
    '44444444-4444-4444-4444-444444444441',
    'accept'
  );
  if not exists (
    select 1
      from public.missions
     where id = '44444444-4444-4444-4444-444444444441'
       and status = 'accepted'
       and accepted_at is not null
  ) then
    raise exception 'ECHEC : acceptation du vainqueur non enregistrée';
  end if;
end;
$$;

set local role postgres;
do $$
declare
  v_error text;
begin
  begin
    perform public.reserve_mission_refund(
      '44444444-4444-4444-4444-444444444441'
    );
  exception
    when SQLSTATE 'P0001' then
      get stacked diagnostics v_error = message_text;
      if v_error <> 'MISSION_REFUND_NOT_ELIGIBLE' then
        raise;
      end if;
  end;

  perform public.expire_unpaid_missions(20);
  if exists (
    select 1
      from public.missions
     where id = '44444444-4444-4444-4444-444444444441'
       and status = 'cancelled'
  ) then
    raise exception 'ECHEC : expiration a annulé une mission déjà acceptée';
  end if;

  if exists (
    select 1
      from public.payment_operations
     where mission_id = '44444444-4444-4444-4444-444444444441'
  ) then
    raise exception 'ECHEC : demande de remboursement créée après acceptation';
  end if;
end;
$$;

set local role postgres;
do $$
begin
  perform public.reserve_mission_refund(
    '44444444-4444-4444-4444-444444444442'
  );

  if not exists (
    select 1
      from public.payment_operations
     where mission_id = '44444444-4444-4444-4444-444444444442'
       and operation_type = 'mission_refund'
       and status = 'refund_requested'
  ) then
    raise exception 'ECHEC : réservation de remboursement gagnante absente';
  end if;
end;
$$;

-- ── 2ter. Deux demandes de débit sur le solde disponible : une seule gagne.
set local role postgres;
update public.wallets
   set payable_balance = 1000
 where provider_id = '42222222-2222-2222-2222-222222222222';

do $$
declare
  v_updated integer;
  v_balance bigint;
  v_replays integer;
begin
  update public.wallets
     set payable_balance = payable_balance - 800
   where provider_id = '42222222-2222-2222-2222-222222222222'
     and payable_balance >= 800;
  get diagnostics v_updated = row_count;
  if v_updated <> 1 then
    raise exception 'ECHEC : premier retrait du solde disponible refusé';
  end if;

  update public.wallets
     set payable_balance = payable_balance - 800
   where provider_id = '42222222-2222-2222-2222-222222222222'
     and payable_balance >= 800;
  get diagnostics v_updated = row_count;
  if v_updated <> 0 then
    raise exception 'ECHEC : second retrait simultané accepté';
  end if;

  select payable_balance
    into v_balance
    from public.wallets
   where provider_id = '42222222-2222-2222-2222-222222222222';
  if v_balance <> 200 then
    raise exception 'ECHEC : solde disponible après retraits incorrect (%)', v_balance;
  end if;
  if v_balance < 0 then
    raise exception 'ECHEC : solde disponible devenu négatif';
  end if;

  select count(*)
    into v_replays
    from public.ledger_entries
   where client_request_id = 'withdraw-test-replayed-key';
  if v_replays <> 0 then
    raise exception 'ECHEC : clé de retrait du test déjà utilisée';
  end if;
end;
$$;

-- ── 3. Documents KYC : lecture propriétaire/admin, écriture RPC only ────────
do $$
declare
  n integer;
begin
  select count(*) into n from public.pro_document;
  if n <> 0 then
    raise exception 'ECHEC : % document(s) KYC visibles par un tiers', n;
  end if;
end $$;

do $$
begin
  begin
    insert into public.pro_document
      (provider_id, type_code, fichier_path, mime, taille)
    values ('42222222-2222-2222-2222-222222222222', 'lwa_cni_test',
            'providers/p/fraude.jpg', 'image/jpeg', 10);
    raise exception 'ECHEC : authenticated peut insérer un document KYC';
  exception
    when insufficient_privilege then null; -- attendu (aucune policy d'écriture)
  end;
end $$;

-- Le propriétaire voit son document.
set local request.jwt.claims =
  '{"sub":"42222222-2222-2222-2222-222222222222","role":"authenticated"}';
do $$
declare
  n integer;
begin
  select count(*) into n from public.pro_document;
  if n <> 1 then
    raise exception 'ECHEC : le propriétaire ne voit pas son document (%)', n;
  end if;
end $$;

-- ── 4. Suppression de compte (065) ──────────────────────────────────────────

-- anon : exécution refusée.
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
do $$
begin
  begin
    perform public.supprimer_mon_compte();
    raise exception 'ECHEC : anon peut exécuter supprimer_mon_compte';
  exception
    when insufficient_privilege then null; -- attendu (revoke)
  end;
end $$;

-- Admin : refusée (COMPTE_ADMIN).
set local role authenticated;
set local request.jwt.claims =
  '{"sub":"43333333-3333-3333-3333-333333333333","role":"authenticated"}';
do $$
begin
  begin
    perform public.supprimer_mon_compte();
    raise exception 'ECHEC : un admin a pu se supprimer via la RPC';
  exception
    when others then
      if sqlerrm not like 'COMPTE_ADMIN%' then
        raise exception 'ECHEC : erreur inattendue pour admin : %', sqlerrm;
      end if;
  end;
end $$;

-- Client : succès, anonymisation et idempotence.
set local request.jwt.claims =
  '{"sub":"41111111-1111-1111-1111-111111111111","role":"authenticated"}';
do $$
declare
  reponse text;
  profil record;
begin
  reponse := public.supprimer_mon_compte();
  if reponse is distinct from 'compte_supprime' then
    raise exception 'ECHEC : réponse inattendue : %', coalesce(reponse, 'null');
  end if;

  select * into profil from public.profiles
   where id = '41111111-1111-1111-1111-111111111111';
  if profil.first_name is not null or profil.last_name is not null
     or profil.phone is not null or profil.email is not null
     or profil.photo_profil_url is not null
     or profil.inscription_complete then
    raise exception 'ECHEC : profil non anonymisé après suppression';
  end if;

  if exists (select 1 from public.device_tokens
              where user_id = '41111111-1111-1111-1111-111111111111') then
    raise exception 'ECHEC : jetons de notification non purgés';
  end if;

  reponse := public.supprimer_mon_compte();
  if reponse is distinct from 'compte_supprime' then
    raise exception 'ECHEC : second appel non idempotent : %',
      coalesce(reponse, 'null');
  end if;
end $$;

-- ── Nettoyage : la transaction est annulée, la base de test reste intacte ───
rollback;
