-- ============================================================================
-- MONTOTEM — 20261108000011 : Lieux et outillage — RPC admin audités.
--
-- Point 3 de la phase « Lieux & Outillage ». Portée stricte : AUCUN impact
-- sur le matching, les prix ni le wallet.
--
-- Contenu :
--   1. admin_valider_lieu RESSERRÉ : seuls 'verifie' et 'refuse' (motif
--      OBLIGATOIRE pour un refus) sont acceptés — un lieu non validé reste
--      'declare' et ne doit JAMAIS être présenté comme vérifié ;
--      « vérifié » signifie visité ou confirmé par le personnel
--      (permission admin_peut_partenaires(), audit admin_audit_log) ;
--   2. admin_valider_outillage RENOMMÉ admin_valider_outil (cohérence avec
--      les RPC prestataire pro_declarer_outil / pro_retirer_outil de la
--      migration 20261108000010) — ancienne signature supprimée ;
--   3. grants ciblés (revoke public/anon, grant authenticated).
--
-- Conventions inchangées : security definer + search_path épinglé,
-- audit admin_audit_log, permission unique admin_peut_partenaires().
-- ============================================================================

begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. admin_valider_lieu — « verifie » = lieu visité ou confirmé par le
--    personnel. Refus = motif obligatoire. Aucun autre statut n'est posable
--    par un admin : un lieu non traité reste 'declare' côté prestataire.
-- -----------------------------------------------------------------------------
create or replace function public.admin_valider_lieu(
  p_provider_id uuid,
  p_lieu_id     uuid,
  p_statut      text,
  p_motif       text default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid();
begin
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;
  -- Seuls deux aboutissements : vérifié (visité ou confirmé par le
  -- personnel) ou refusé (motif obligatoire).
  if p_statut not in ('verifie', 'refuse') then
    raise exception 'Statut invalide (verifie, refuse)';
  end if;
  if p_statut = 'refuse' and coalesce(btrim(coalesce(p_motif, '')), '') = '' then
    raise exception 'Un motif est requis pour refuser un lieu';
  end if;

  update public.pro_lieu
     set statut      = p_statut,
         verifie_par = case when p_statut = 'verifie' then v_uid end,
         verifie_le  = case when p_statut = 'verifie' then now() end,
         updated_at  = now()
   where id = p_lieu_id
     and provider_id = p_provider_id;
  if not found then
    raise exception 'Lieu inconnu pour ce prestataire';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_valider_lieu', p_lieu_id::text,
          jsonb_build_object('provider_id', p_provider_id, 'statut', p_statut,
                             'motif', p_motif));
end;
$func$;

-- -----------------------------------------------------------------------------
-- 2. admin_valider_outillage → admin_valider_outil (renommage, cohérence
--    avec pro_declarer_outil / pro_retirer_outil). État : 'verifie'
--    (outillage constaté par le personnel) ou 'declare' (retrait de la
--    vérification). Ancienne signature supprimée.
-- -----------------------------------------------------------------------------
drop function if exists public.admin_valider_outillage(uuid, text, text);

create or replace function public.admin_valider_outil(
  p_provider_id uuid,
  p_outil_code  text,
  p_etat        text
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid();
begin
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;
  if p_etat not in ('verifie', 'declare') then
    raise exception 'État invalide (verifie, declare)';
  end if;

  update public.pro_outillage
     set etat        = p_etat,
         verifie_par = case when p_etat = 'verifie' then v_uid end,
         verifie_le  = case when p_etat = 'verifie' then now() end,
         updated_at  = now()
   where provider_id = p_provider_id
     and outil_code = p_outil_code;
  if not found then
    raise exception 'Outil inconnu dans l''outillage de ce prestataire';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_valider_outil', p_outil_code,
          jsonb_build_object('provider_id', p_provider_id, 'etat', p_etat));
end;
$func$;

-- -----------------------------------------------------------------------------
-- 3. Grants ciblés (r3).
-- -----------------------------------------------------------------------------
revoke all on function public.admin_valider_lieu(uuid, uuid, text, text)
  from public, anon;
grant execute on function public.admin_valider_lieu(uuid, uuid, text, text)
  to authenticated;

revoke all on function public.admin_valider_outil(uuid, text, text)
  from public, anon;
grant execute on function public.admin_valider_outil(uuid, text, text)
  to authenticated;

commit;
