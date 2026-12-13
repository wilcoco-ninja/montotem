-- Vérification post-migration financière — lecture seule.
-- À exécuter après 20261210000001_financial_credit_hardening.sql.
-- Aucun SELECT ne retourne de données utilisateur ; les contrôles portent sur
-- les catalogues, les privilèges et des compteurs d'anomalies agrégés.

do $verify$
declare
  v_count bigint;
begin
  if to_regclass('public.wallets') is null
     or to_regclass('public.wallet_transactions') is null
     or to_regclass('public.ledger_entries') is null
     or to_regclass('public.moneroo_payments') is null then
    raise exception 'ECHEC : une table financière attendue est absente';
  end if;

  if not exists (
    select 1
      from information_schema.columns
     where table_schema = 'public'
       and table_name = 'wallets'
       and column_name in (
         'payable_balance', 'cash_commission_debt', 'credit_limit'
       )
       and is_nullable = 'NO'
  ) or (
    select count(*)
      from information_schema.columns
     where table_schema = 'public'
       and table_name = 'wallets'
       and column_name in (
         'payable_balance', 'cash_commission_debt', 'credit_limit'
       )
       and is_nullable = 'NO'
  ) <> 3 then
    raise exception 'ECHEC : colonnes du double ledger absentes ou nullable';
  end if;

  if not exists (
    select 1
      from pg_constraint
     where conrelid = 'public.wallet_transactions'::regclass
       and contype = 'c'
       and pg_get_constraintdef(oid) ilike '%amount_fcfa%<> 0%'
  ) or not exists (
    select 1
      from pg_constraint
     where conrelid = 'public.ledger_entries'::regclass
       and contype = 'c'
       and pg_get_constraintdef(oid) ilike '%kind%'
       and pg_get_constraintdef(oid) ilike '%commission_cash%'
  ) then
    raise exception 'ECHEC : contraintes financières essentielles absentes';
  end if;

  if not exists (
    select 1
      from pg_trigger
     where tgrelid = 'public.ledger_entries'::regclass
       and tgname = 'trg_ledger_no_update'
       and not tgisinternal
  ) or not exists (
    select 1
      from pg_trigger
     where tgrelid = 'public.ledger_entries'::regclass
       and tgname = 'trg_ledger_no_delete'
       and not tgisinternal
  ) or not exists (
    select 1
      from pg_trigger
     where tgrelid = 'public.wallet_transactions'::regclass
       and tgname = 'trg_wallet_miroir_ledger'
       and not tgisinternal
  ) then
    raise exception 'ECHEC : triggers append-only ou miroir du ledger absents';
  end if;

  if not exists (
    select 1
      from pg_policies
     where schemaname = 'public'
       and tablename = 'ledger_entries'
       and policyname = 'ledger_lecture_proprio'
       and roles = '{authenticated}'
       and qual ilike '%provider_id = auth.uid()%'
  ) or exists (
    select 1
      from pg_policies
     where schemaname = 'public'
       and tablename = 'ledger_entries'
       and policyname = 'ledger_ecriture_service'
  ) then
    raise exception 'ECHEC : politiques RLS du grand livre incorrectes';
  end if;

  if has_table_privilege('anon', 'public.ledger_entries', 'INSERT')
     or has_table_privilege('authenticated', 'public.ledger_entries', 'INSERT')
     or has_table_privilege('anon', 'public.ledger_entries', 'UPDATE')
     or has_table_privilege('authenticated', 'public.ledger_entries', 'UPDATE')
     or has_table_privilege('anon', 'public.ledger_entries', 'DELETE')
     or has_table_privilege('authenticated', 'public.ledger_entries', 'DELETE') then
    raise exception 'ECHEC : un role applicatif peut modifier ledger_entries';
  end if;

  if has_table_privilege('authenticated', 'public.ledger_entries', 'SELECT')
     is distinct from true then
    raise exception 'ECHEC : authenticated ne peut pas lire son grand livre';
  end if;

  if has_function_privilege(
       'anon', 'public.admin_credit_wallet(uuid,integer,text,text)', 'EXECUTE'
     )
     or has_function_privilege(
       'authenticated', 'public.admin_credit_wallet(uuid,integer,text,text)',
       'EXECUTE'
     )
     or has_function_privilege(
       'service_role', 'public.admin_credit_wallet(uuid,integer,text,text)',
       'EXECUTE'
     ) is distinct from true then
    raise exception 'ECHEC : ACL de admin_credit_wallet incorrecte';
  end if;

  if has_function_privilege(
       'authenticated',
       'public.submit_wallet_topup(integer,text,text,text)',
       'EXECUTE'
     )
     or has_function_privilege(
       'anon', 'public.submit_wallet_topup(integer,text,text,text)', 'EXECUTE'
     ) then
    raise exception 'ECHEC : RPC historique submit_wallet_topup encore accessible';
  end if;

  if has_function_privilege(
       'authenticated',
       'public.confirmer_recharge_moneroo(text,text,integer,jsonb)',
       'EXECUTE'
     )
     or has_function_privilege(
       'anon', 'public.confirmer_recharge_moneroo(text,text,integer,jsonb)',
       'EXECUTE'
     )
     or has_function_privilege(
       'service_role',
       'public.confirmer_recharge_moneroo(text,text,integer,jsonb)',
       'EXECUTE'
     ) is distinct from true then
    raise exception 'ECHEC : ACL de confirmer_recharge_moneroo incorrecte';
  end if;

  if has_function_privilege(
       'authenticated', 'public.initier_recharge_moneroo(integer,text)',
       'EXECUTE'
     ) is distinct from true
     or has_function_privilege(
       'anon', 'public.initier_recharge_moneroo(integer,text)', 'EXECUTE'
     )
     or has_function_privilege(
       'authenticated', 'public.initier_recharge_moneroo(integer)', 'EXECUTE'
     ) is distinct from true
     or has_function_privilege(
       'anon', 'public.initier_recharge_moneroo(integer)', 'EXECUTE'
     ) then
    raise exception 'ECHEC : ACL des RPC Moneroo idempotents incorrecte';
  end if;

  if not exists (
    select 1
      from pg_indexes
     where schemaname = 'public'
       and tablename = 'moneroo_payments'
       and indexname = 'uq_moneroo_payments_user_idempotency'
       and indexdef ilike '%unique%'
       and indexdef ilike '%(user_id, idempotency_key)%'
  ) then
    raise exception 'ECHEC : unicite Moneroo idempotency_key absente';
  end if;

  select count(*) into v_count
    from public.wallet_transactions wt
   where wt.kind in (
           'topup', 'refund', 'adjustment',
           'commission_cash', 'commission_momo', 'commission_travel'
         )
     and not exists (
       select 1
         from public.ledger_entries le
        where le.provider_id = wt.provider_id
          and le.client_request_id = coalesce(
            wt.reference,
            'wt:' || wt.id::text
          )
     );
  if v_count <> 0 then
    raise exception 'ECHEC : % transaction(s) financiere(s) sans ecriture ledger', v_count;
  end if;

  select count(*) into v_count
    from public.ledger_entries le
   where le.amount_minor is null
      or le.provider_id is null
      or le.devise_code is null
      or le.kind not in (
        'cash_encaisse', 'commission_cash', 'commission_momo',
        'commission_travel', 'momo_paiement', 'topup',
        'debit_commission', 'ajustement', 'remboursement'
      );
  if v_count <> 0 then
    raise exception 'ECHEC : % ecriture(s) ledger invalide(s)', v_count;
  end if;
end;
$verify$;

select 'OK : garde-fous financiers, ledger, Moneroo et ACL verifies'
  as resultat;
