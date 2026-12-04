-- ============================================================================
-- 20261204000003 — Recharge wallet automatique (seuil par devise)
--
--   Demande : la recharge du wallet doit être créditée automatiquement dès
--   que le prestataire/conducteur déclare un montant supérieur ou égal au
--   seuil de son pays (500 FCFA au Bénin), sans passer par la file de
--   vérification admin. Le seuil dépend de la devise du pays : il est
--   configurable par clé app_config (recharge_auto_min_<DEVISE>).
--
--   Comportement après migration :
--     • montant déclaré >= recharge_auto_min(devise du prestataire)
--         -> crédit immédiat via admin_credit_wallet (kind 'topup'),
--            statut 'approved', reviewed_at posé, reviewed_by NULL
--            (distingue proprement l'auto-validation d'une validation admin),
--            notification wallet_topup_approved au prestataire,
--            la fonction renvoie 'approved'.
--     • montant < seuil -> comportement historique : file
--       'awaiting_validation' + notification admin, la fonction renvoie
--       'awaiting_validation'.
--
--   Idempotent : drop des surcharges submit_wallet_topup avant recréation
--   (le type de retour passe de void à text), semis on conflict do nothing.
--   À exécuter manuellement dans le SQL Editor Supabase.
--
--   Dart : wallet_service.dart (declarerRecharge renvoie le statut),
--   provider_wallet_screen.dart (message de confirmation adapté),
--   admin_topups_screen.dart (badge « Validée automatiquement »).
-- ============================================================================

begin;

set local search_path = public, extensions;

-- ---------------------------------------------------------------------------
-- 1. Seuil de crédit automatique par devise (lecture app_config, repli 500)
-- ---------------------------------------------------------------------------
create or replace function public.recharge_auto_min(p_devise text)
returns integer
language sql
stable
security definer
set search_path = public, extensions
as $$
  select coalesce(
    (select c.value_int
       from public.app_config c
      where c.key = 'recharge_auto_min_' || upper(btrim(coalesce(p_devise, 'XOF')))
      limit 1),
    500)
$$;

revoke all on function public.recharge_auto_min(text) from public, anon;
grant execute on function public.recharge_auto_min(text) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Semis des seuils par devise — équivalents d'environ 500 FCFA,
--    ajustables par un admin via admin_set_config, jamais écrasés ici.
-- ---------------------------------------------------------------------------
insert into public.app_config (key, value_int, note) values
  ('recharge_auto_min_XOF', 500,
   'Seuil de recharge automatique — franc CFA (UEMOA) : 500 FCFA'),
  ('recharge_auto_min_XAF', 500,
   'Seuil de recharge automatique — franc CFA (CEMAC) : 500 FCFA'),
  ('recharge_auto_min_NGN', 1500,
   'Seuil de recharge automatique — naira nigérian (équivalent ~500 FCFA)'),
  ('recharge_auto_min_GHS', 15,
   'Seuil de recharge automatique — cedi ghanéen (équivalent ~500 FCFA)'),
  ('recharge_auto_min_KES', 150,
   'Seuil de recharge automatique — shilling kényan (équivalent ~500 FCFA)')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- 3. submit_wallet_topup — même signature d'arguments, type de retour passe
--    de void à text (statut final de la demande). Drop préalable obligatoire
--    (SQLSTATE 42P13 sinon).
-- ---------------------------------------------------------------------------
drop function if exists public.submit_wallet_topup(integer, text, text, text);

create function public.submit_wallet_topup(
  p_amount integer, p_operateur text, p_payer_phone text, p_transaction_ref text
) returns text
language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_uid    uuid := auth.uid();
  v_pv     public.providers%rowtype;
  v_phone  text := regexp_replace(coalesce(p_payer_phone, ''), '\s+', '', 'g');
  v_ref    text := btrim(coalesce(p_transaction_ref, ''));
  v_devise text;
  v_min    integer;
  v_bal    integer;
  v_req_id uuid;
begin
  if v_uid is null then raise exception 'NON_CONNECTE' using errcode = '28000'; end if;
  select * into v_pv from public.providers where id = v_uid;
  if not found then raise exception 'PAS_PRESTATAIRE' using errcode = 'P0002'; end if;
  if p_amount is null or p_amount < 500 or p_amount > 1000000 then
    raise exception 'MONTANT_INVALIDE' using errcode = '22023';
  end if;
  if p_operateur is null or not exists (
    select 1 from public.payment_settings ps
     where ps.operateur = p_operateur and ps.actif) then
    raise exception 'OPERATEUR_INVALIDE' using errcode = '22023';
  end if;
  if v_phone !~ '^\+[0-9]{8,15}$' then
    raise exception 'TELEPHONE_INVALIDE' using errcode = '22023';
  end if;
  if char_length(v_ref) < 6 or char_length(v_ref) > 60 then
    raise exception 'REFERENCE_INVALIDE' using errcode = '22023';
  end if;
  if exists (select 1 from public.wallet_topup_requests
             where provider_id = v_uid and statut = 'awaiting_validation') then
    raise exception 'DEMANDE_EN_COURS' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.wallet_topup_requests
              where lower(transaction_ref) = lower(v_ref) and statut <> 'rejected')
     or exists (select 1 from public.wallet_transactions
                where lower(reference) = lower(v_ref)) then
    raise exception 'REFERENCE_DEJA_UTILISEE' using errcode = 'P0001';
  end if;

  insert into public.wallet_topup_requests
    (provider_id, amount_fcfa, operateur, payer_phone, transaction_ref)
  values (v_uid, p_amount, p_operateur, v_phone, v_ref)
  returning id into v_req_id;

  -- Crédit automatique au-dessus du seuil de la devise du pays du prestataire
  v_devise := upper(btrim(coalesce(public.devise_du_prestataire(v_uid), 'XOF')));
  v_min := public.recharge_auto_min(v_devise);

  if p_amount >= v_min then
    v_bal := public.admin_credit_wallet(
      v_uid, p_amount, v_ref,
      'Recharge automatique ' || upper(p_operateur));
    update public.wallet_topup_requests
       set statut = 'approved', reviewed_at = now()
     where id = v_req_id;
    perform public.safe_notify(v_uid, 'wallet_topup_approved',
      'Recharge créditée',
      p_amount || ' FCFA ajoutés automatiquement. Solde : ' || v_bal || ' FCFA.',
      jsonb_build_object('request_id', v_req_id));
    return 'approved';
  end if;

  perform public.safe_notify_admins(
    'topup_declared', 'Recharge de wallet à vérifier',
    v_pv.business_name || ' : ' || p_amount || ' FCFA (' || upper(p_operateur) || ')',
    jsonb_build_object('provider_id', v_uid, 'request_id', v_req_id));
  return 'awaiting_validation';
end;
$$;
revoke all on function public.submit_wallet_topup(integer, text, text, text)
  from public, anon;
grant execute on function public.submit_wallet_topup(integer, text, text, text)
  to authenticated;

commit;

-- ---------------------------------------------------------------------------
-- Contrôles post-exécution (SQL Editor) :
--   select public.recharge_auto_min('XOF');   -- 500
--   select public.recharge_auto_min('NGN');   -- 1500
--   select key, value_int from public.app_config
--    where key like 'recharge_auto_min_%' order by key;
-- ---------------------------------------------------------------------------
