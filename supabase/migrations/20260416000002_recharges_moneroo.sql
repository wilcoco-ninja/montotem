-- =============================================================================
-- MONTOTEM — 20260416000002 : Recharges wallet par Moneroo (Option A)
-- =============================================================================
-- Intention : permettre aux prestataires de recharger leur wallet via un
-- checkout Moneroo (MTN/Moov Bénin) au lieu de la déclaration manuelle, avec
-- crédit automatique du wallet APRÈS vérification serveur du webhook
-- (signature HMAC-SHA256 + revérification API Moneroo par l'Edge Function).
--
-- Périmètre (décision du propriétaire, règle 14) : les recharges wallet
-- uniquement. Les paiements de mission (trajet/réparation) restent dans le
-- flux déclaratif existant (035) tant qu'aucun circuit de reversement
-- plateforme→prestataire n'est conçu.
--
-- Conformité aux règles de changement sûr :
--   r1 : migration additive — aucune modification de table existante ;
--   r2 : poursuite de la numérotation datée, idempotent (if not exists) ;
--   r3 : RPC security definer, search_path épinglé, revoke public/anon
--        puis grants ciblés, validation des entrées, idempotence ;
--   r4 : table créée avec RLS, aucune policy permissive, écritures réservées
--        aux RPC (insert/update/delete révoqués à anon/authenticated),
--        tests positifs ET négatifs (rls_isolation_test.sql §7) ;
--   r6 : le crédit écrit dans admin_audit_log (acteur system:moneroo-webhook) ;
--   r7 : kill switch app_config moneroo_recharge_active, lu CÔTÉ SERVEUR,
--        DÉSACTIVÉ par défaut.
--
-- L'ancien flux manuel (submit_wallet_topup + admin_review_wallet_topup)
-- reste inchangé : Moneroo s'ajoute, ne remplace rien.
-- =============================================================================

begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. Kill switch (règle 7) : désactivé par défaut, lu côté serveur uniquement
-- -----------------------------------------------------------------------------
insert into public.app_config (key, value_int, note)
values ('moneroo_recharge_active', 0,
        'Kill switch recharges wallet Moneroo (0 = désactivé, 1 = activé) — contrôlé côté serveur dans initier_recharge_moneroo')
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- 2. Table de suivi des paiements Moneroo (règle 4 : RLS dès la création)
-- -----------------------------------------------------------------------------
create table if not exists public.moneroo_payments (
  id                 uuid primary key default gen_random_uuid(),
  -- Référence MONTOTEM MTM-XXXXXXXXXXXXXXXXXXXX (portée dans metadata Moneroo).
  reference          text not null unique check (reference ~ '^MTM-[A-Z0-9]{20}$'),
  user_id            uuid not null references public.profiles (id) on delete cascade,
  montant_fcfa       integer not null check (montant_fcfa between 500 and 1000000),
  devise             text not null default 'XOF',
  moneroo_payment_id text unique,
  checkout_url       text,
  status             text not null default 'initiated'
                     check (status in ('initiated', 'pending', 'succeeded',
                                       'failed', 'cancelled')),
  raw                jsonb,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);

create index if not exists idx_moneroo_payments_user
  on public.moneroo_payments (user_id, created_at desc);
create index if not exists idx_moneroo_payments_status
  on public.moneroo_payments (status, created_at desc);

alter table public.moneroo_payments enable row level security;

drop policy if exists moneroo_payments_select on public.moneroo_payments;
create policy moneroo_payments_select on public.moneroo_payments
  for select to authenticated
  using (user_id = auth.uid());

-- Aucune policy d'écriture : insert/update/delete passent par les RPC.
-- Défense en profondeur : révocation explicite (règle 4).
revoke insert, update, delete on public.moneroo_payments
  from anon, authenticated;
grant select on public.moneroo_payments to authenticated;

-- -----------------------------------------------------------------------------
-- 3. RPC utilisateur : initier une recharge (retourne référence + montant)
--    Validations : prestataire, kill switch serveur, bornes de montant
--    (identiques à submit_wallet_topup), une seule recharge en cours.
-- -----------------------------------------------------------------------------
create or replace function public.initier_recharge_moneroo(
  p_amount integer
)
returns table (reference text, montant_fcfa integer)
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v_ref text;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE' using errcode = '28000';
  end if;
  if not exists (select 1 from public.providers where id = v_uid) then
    raise exception 'PAS_PRESTATAIRE' using errcode = 'P0002';
  end if;
  -- Kill switch lu côté serveur, jamais seulement côté client (règle 7).
  if coalesce((select c.value_int from public.app_config c
                where c.key = 'moneroo_recharge_active'), 0) <> 1 then
    raise exception 'PAIEMENT_DESACTIVE' using errcode = 'P0001';
  end if;
  if p_amount is null or p_amount < 500 or p_amount > 1000000 then
    raise exception 'MONTANT_INVALIDE' using errcode = '22023';
  end if;
  if exists (select 1 from public.moneroo_payments
              where user_id = v_uid and status in ('initiated', 'pending')) then
    raise exception 'RECHARGE_EN_COURS' using errcode = 'P0001';
  end if;

  -- 20 caractères hexadécimaux (sous-ensemble de [A-Z0-9]) après MTM-.
  v_ref := 'MTM-' || upper(substring(replace(gen_random_uuid()::text, '-', ''), 1, 20));

  insert into public.moneroo_payments (reference, user_id, montant_fcfa)
  values (v_ref, v_uid, p_amount);

  return query select v_ref, p_amount;
end;
$$;
revoke all on function public.initier_recharge_moneroo(integer)
  from public, anon, authenticated;
grant execute on function public.initier_recharge_moneroo(integer)
  to authenticated;

-- -----------------------------------------------------------------------------
-- 4. RPC Edge Function : confirmer une recharge (service_role uniquement)
--    Appelée par moneroo-webhook APRÈS vérification HMAC + revérification API.
--    Idempotence : statut déjà terminal → 'deja_traite' (webhooks rejoués).
--    Le montant est comparé à celui stocké à l'initiation : le contenu du
--    webhook ne fait jamais foi.
-- -----------------------------------------------------------------------------
create or replace function public.confirmer_recharge_moneroo(
  p_reference  text,
  p_moneroo_id text,
  p_montant    integer,
  p_raw        jsonb
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_p   public.moneroo_payments%rowtype;
  v_bal integer;
begin
  select * into v_p from public.moneroo_payments
   where reference = upper(btrim(coalesce(p_reference, '')))
   for update;
  if not found then
    raise exception 'INTROUVABLE' using errcode = 'P0002';
  end if;
  if v_p.status in ('succeeded', 'failed', 'cancelled') then
    return 'deja_traite';
  end if;

  if p_montant is null or p_montant <> v_p.montant_fcfa then
    update public.moneroo_payments
       set status = 'failed', raw = coalesce(p_raw, raw), updated_at = now()
     where id = v_p.id;
    insert into public.admin_audit_log (admin_id, action, cible, details)
    values (null, 'moneroo_recharge_rejetee', v_p.reference,
            jsonb_build_object('acteur', 'system:moneroo-webhook',
                               'raison', 'montant_invalide',
                               'montant_attendu_fcfa', v_p.montant_fcfa,
                               'montant_recu_fcfa', p_montant));
    return 'montant_invalide';
  end if;

  -- Crédit du wallet : logique existante (040), idempotente par référence
  -- (uq_wallet_tx_reference protège en profondeur contre les doubles crédits).
  v_bal := public.admin_credit_wallet(
    v_p.user_id, v_p.montant_fcfa, v_p.reference, 'Recharge MONEROO');

  update public.moneroo_payments
     set status = 'succeeded',
         moneroo_payment_id = coalesce(p_moneroo_id, v_p.moneroo_payment_id),
         raw = coalesce(p_raw, v_p.raw),
         updated_at = now()
   where id = v_p.id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (null, 'moneroo_recharge_creditee', v_p.reference,
          jsonb_build_object('acteur', 'system:moneroo-webhook',
                             'montant_fcfa', v_p.montant_fcfa,
                             'solde_apres_fcfa', v_bal,
                             'moneroo_payment_id', p_moneroo_id));

  perform public.safe_notify(v_p.user_id, 'wallet_topup_approved',
    'Recharge créditée',
    v_p.montant_fcfa || ' FCFA ajoutés. Solde : ' || v_bal || ' FCFA.',
    jsonb_build_object('reference', v_p.reference));

  return 'creditee';
end;
$$;
revoke all on function public.confirmer_recharge_moneroo(text, text, integer, jsonb)
  from public, anon, authenticated;
grant execute on function public.confirmer_recharge_moneroo(text, text, integer, jsonb)
  to service_role;

-- -----------------------------------------------------------------------------
-- 5. RPC Edge Function : marquer un paiement échoué/annulé (service_role)
--    Idempotent : ne touche jamais une recharge déjà créditée.
-- -----------------------------------------------------------------------------
create or replace function public.echouer_recharge_moneroo(
  p_reference text,
  p_raison    text,
  p_raw       jsonb
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_p public.moneroo_payments%rowtype;
begin
  select * into v_p from public.moneroo_payments
   where reference = upper(btrim(coalesce(p_reference, '')))
   for update;
  if not found then
    return;  -- Référence inconnue : rien à faire, la fonction appelante répond 202.
  end if;
  if v_p.status in ('succeeded', 'failed', 'cancelled') then
    return;  -- Déjà terminal : jamais rétrograder un crédit (idempotence).
  end if;

  update public.moneroo_payments
     set status = 'failed', raw = coalesce(p_raw, raw), updated_at = now()
   where id = v_p.id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (null, 'moneroo_recharge_echouee', v_p.reference,
          jsonb_build_object('acteur', 'system:moneroo-webhook',
                             'raison', left(coalesce(p_raison, 'inconnue'), 300)));
end;
$$;
revoke all on function public.echouer_recharge_moneroo(text, text, jsonb)
  from public, anon, authenticated;
grant execute on function public.echouer_recharge_moneroo(text, text, jsonb)
  to service_role;

commit;
