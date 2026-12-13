-- ============================================================================
-- 20261210000001 — Verrouillage des crédits wallet et du grand livre
--
-- Les crédits de recharge ne sont autorisés qu'après confirmation serveur
-- Moneroo. Les déclarations manuelles historiques restent consultables et
-- peuvent être refusées, mais ne peuvent plus créditer un wallet.
-- ============================================================================

begin;

set local search_path = public, extensions;

-- Idempotence des intentions Moneroo utilisées par l'Edge Function actuelle.
alter table public.moneroo_payments
  add column if not exists idempotency_key text;

create unique index if not exists uq_moneroo_payments_user_idempotency
  on public.moneroo_payments (user_id, idempotency_key)
  where idempotency_key is not null;

create or replace function public.initier_recharge_moneroo(
  p_amount integer,
  p_idempotency_key text
)
returns table (
  reference text,
  montant_fcfa integer,
  moneroo_payment_id text,
  checkout_url text,
  already_initialized boolean
)
language plpgsql
security definer
set search_path = public, extensions
as $function$
declare
  v_uid uuid := auth.uid();
  v_provider_id uuid;
  v_p public.moneroo_payments%rowtype;
  v_ref text;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE' using errcode = '28000';
  end if;

  select id into v_provider_id
    from public.providers
   where id = v_uid
   for update;
  if not found then
    raise exception 'PAS_PRESTATAIRE' using errcode = 'P0002';
  end if;

  if coalesce((select c.value_int from public.app_config c
                where c.key = 'moneroo_recharge_active'), 0) <> 1 then
    raise exception 'PAIEMENT_DESACTIVE' using errcode = 'P0001';
  end if;

  if p_amount is null or p_amount < 500 or p_amount > 1000000 then
    raise exception 'MONTANT_INVALIDE' using errcode = '22023';
  end if;

  if p_idempotency_key is null
     or p_idempotency_key !~ '^[A-Za-z0-9._:-]{16,120}$' then
    raise exception 'IDEMPOTENCY_KEY_INVALID' using errcode = '22023';
  end if;

  select * into v_p
    from public.moneroo_payments
   where user_id = v_uid
     and idempotency_key = p_idempotency_key
   for update;

  if found then
    if v_p.montant_fcfa <> p_amount then
      raise exception 'IDEMPOTENCY_KEY_REUSED' using errcode = 'P0001';
    end if;
    if v_p.status in ('succeeded', 'failed', 'cancelled') then
      raise exception 'IDEMPOTENCY_KEY_ALREADY_FINAL' using errcode = 'P0001';
    end if;
    if v_p.moneroo_payment_id is null or v_p.checkout_url is null then
      raise exception 'INITIALIZATION_IN_PROGRESS' using errcode = 'P0001';
    end if;

    return query
      select v_p.reference, v_p.montant_fcfa, v_p.moneroo_payment_id,
             v_p.checkout_url, true;
    return;
  end if;

  if exists (
    select 1
      from public.moneroo_payments
     where user_id = v_uid
       and status in ('initiated', 'pending')
  ) then
    raise exception 'RECHARGE_EN_COURS' using errcode = 'P0001';
  end if;

  v_ref := 'MTM-' ||
    upper(substring(replace(gen_random_uuid()::text, '-', ''), 1, 20));

  insert into public.moneroo_payments
    (reference, user_id, montant_fcfa, idempotency_key)
  values
    (v_ref, v_uid, p_amount, p_idempotency_key);

  return query select v_ref, p_amount, null::text, null::text, false;
end;
$function$;

revoke all on function public.initier_recharge_moneroo(integer, text)
  from public, anon, authenticated;
grant execute on function public.initier_recharge_moneroo(integer, text)
  to authenticated;

-- Compatibilité avec l'ancienne Edge Function pendant son déploiement.
create or replace function public.initier_recharge_moneroo(p_amount integer)
returns table (reference text, montant_fcfa integer)
language plpgsql
security definer
set search_path = public, extensions
as $function$
declare
  v_intent record;
  v_idempotency_key text :=
    'legacy-' || replace(gen_random_uuid()::text, '-', '');
begin
  select * into v_intent
    from public.initier_recharge_moneroo(p_amount, v_idempotency_key);

  return query select v_intent.reference, v_intent.montant_fcfa;
end;
$function$;

revoke all on function public.initier_recharge_moneroo(integer)
  from public, anon, authenticated;
grant execute on function public.initier_recharge_moneroo(integer)
  to authenticated;

-- Le RPC déclaratif historique ne crédite plus de wallet.
drop function if exists public.submit_wallet_topup(integer, text, text, text);

create function public.submit_wallet_topup(
  p_amount integer,
  p_operateur text,
  p_payer_phone text,
  p_transaction_ref text
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $function$
begin
  raise exception 'PAIEMENT_VERIFIE_REQUIS' using errcode = 'P0001';
end;
$function$;

revoke all on function public.submit_wallet_topup(integer, text, text, text)
  from public, anon, authenticated;

-- Seul le webhook vérifié (service_role), ou une session SQL interne sans JWT,
-- peut appeler le helper de crédit. Les wrappers authentifiés ne suffisent pas.
create or replace function public.admin_credit_wallet(
  p_provider uuid,
  p_amount integer,
  p_reference text,
  p_note text default 'Recharge'
)
returns integer
language plpgsql
security definer
set search_path = public, extensions
as $function$
declare
  v_bal integer;
begin
  if auth.role() is not null and auth.role() <> 'service_role' then
    raise exception 'INTERDIT' using errcode = '42501';
  end if;

  if p_amount is null or p_amount <= 0 then
    raise exception 'MONTANT_INVALIDE' using errcode = '22023';
  end if;
  if exists (
    select 1 from public.wallet_transactions
     where lower(reference) = lower(p_reference)
  ) then
    raise exception 'REFERENCE_DEJA_UTILISEE' using errcode = 'P0001';
  end if;

  insert into public.wallets (provider_id, balance_fcfa)
  values (p_provider, p_amount)
  on conflict (provider_id) do update
     set balance_fcfa = public.wallets.balance_fcfa + p_amount,
         updated_at = now()
  returning balance_fcfa into v_bal;

  insert into public.wallet_transactions
    (provider_id, kind, amount_fcfa, balance_after, reference, note, created_by)
  values
    (p_provider, 'topup', p_amount, v_bal, p_reference, p_note, auth.uid());

  return v_bal;
end;
$function$;

revoke all on function public.admin_credit_wallet(uuid, integer, text, text)
  from public, anon, authenticated;
grant execute on function public.admin_credit_wallet(uuid, integer, text, text)
  to service_role;

-- Les anciennes déclarations manuelles ne constituent pas une preuve de
-- paiement. Elles peuvent être refusées, jamais approuvées/créditées.
create or replace function public.admin_review_wallet_topup(
  p_request_id uuid,
  p_approve boolean,
  p_reason text default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $function$
declare
  v_reason text := nullif(btrim(p_reason), '');
  req public.wallet_topup_requests%rowtype;
begin
  if not public.is_admin() then
    raise exception 'INTERDIT' using errcode = '42501';
  end if;

  select * into req
    from public.wallet_topup_requests
   where id = p_request_id
   for update;
  if not found then
    raise exception 'INTROUVABLE' using errcode = 'P0002';
  end if;
  if req.statut <> 'awaiting_validation' then
    raise exception 'DEJA_TRAITEE' using errcode = 'P0001';
  end if;
  if p_approve is distinct from false then
    raise exception 'PAIEMENT_VERIFIE_REQUIS' using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'MOTIF_OBLIGATOIRE' using errcode = '22023';
  end if;

  update public.wallet_topup_requests
     set statut = 'rejected',
         rejection_reason = left(v_reason, 300),
         reviewed_by = auth.uid(),
         reviewed_at = now()
   where id = req.id;

  perform public.safe_notify(req.provider_id, 'wallet_topup_rejected',
    'Recharge non validée', left(v_reason, 140),
    jsonb_build_object('request_id', req.id));
end;
$function$;

revoke all on function public.admin_review_wallet_topup(uuid, boolean, text)
  from public, anon;
grant execute on function public.admin_review_wallet_topup(uuid, boolean, text)
  to authenticated;

-- Grand livre : aucun droit direct d'écriture applicatif ni policy INSERT.
revoke insert, update, delete, truncate
  on public.ledger_entries from public, anon, authenticated;
drop policy if exists ledger_ecriture_service on public.ledger_entries;

commit;
