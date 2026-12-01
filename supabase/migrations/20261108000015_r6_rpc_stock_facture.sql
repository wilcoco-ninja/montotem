-- ============================================================================
-- MONTOTEM — 20261108000015 : R6 suite (C) — RPC prestataire du stock de
-- pièces PRIVÉ + lignes de facture « pièces ».
--
-- Remplace (sans modifier les migrations 13/14) les deux RPC provisoires de
-- la migration 20261108000014 :
--   pro_stock_ajuster (delta)      → pro_definir_stock_piece (quantité ABSOLUE,
--                                    écrit un mouvement 'ajustement' du delta)
--   pro_stock_supprimer            → pro_retirer_stock_piece (identique)
-- et ajoute :
--   pro_utiliser_piece_intervention (mission en cours, verrou FOR UPDATE,
--                                    pas de stock négatif, mouvement
--                                    'utilisation_intervention' + ligne de
--                                    facture dans UNE transaction, idempotent)
--   pro_annuler_utilisation_piece  (avant clôture de la facture, remet la
--                                    pièce en stock, mouvement 'correction')
--
-- Lignes de facture : AUCUN schéma de facturation n'existe encore (constat R6).
-- Table dédiée pro_facture_piece_ligne (source 'stock_pro', prix_unitaire
-- NULLABLE — règle de tarification NON décidée) avec colonnes RÉSERVÉES
-- facture_id / facture_cloture_le : le futur système de facturation posera la
-- FK et posera facture_cloture_le à la clôture. Tant que facture_cloture_le
-- est NULL, l'annulation d'une utilisation reste possible.
--
-- Règles inchangées : stock PRIVÉ (jamais public/clients/badges/matching),
-- RLS dès la création, écriture RPC-only, security definer, search_path
-- épinglé, refus d'un prestataire suspendu, journaux immuables, audit.
-- ============================================================================

begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. pro_facture_piece_ligne — lignes de facture « pièces » (source stock_pro).
--    Une ligne = une utilisation de pièce sur une mission. L'annulation ne
--    supprime PAS la ligne (traçabilité) : elle pose annule_le.
-- -----------------------------------------------------------------------------
create table if not exists public.pro_facture_piece_ligne (
  id                 uuid primary key default gen_random_uuid(),
  provider_id        uuid not null references public.providers (id)
                     on delete cascade,
  mission_id         uuid not null references public.missions (id)
                     on delete cascade,
  piece_code         text not null,
  etat               text not null check (etat in ('neuf', 'occasion')),
  quantite           integer not null check (quantite > 0),
  source             text not null default 'stock_pro'
                     check (source = 'stock_pro'),
  -- RÉSERVÉ : règle de tarification non décidée (montant en XOF lorsqu'elle
  -- le sera).
  prix_unitaire      integer,
  mouvement_id       uuid not null references public.pro_stock_mouvement (id),
  -- RÉSERVÉS : schéma de facturation à venir (facture + facture_ligne).
  facture_id         uuid,
  facture_cloture_le timestamptz,
  annule_le          timestamptz,
  client_request_id  text,
  cree_le            timestamptz not null default now(),
  unique (provider_id, client_request_id)
);

create index if not exists pro_facture_piece_ligne_mission_idx
  on public.pro_facture_piece_ligne (mission_id);
create index if not exists pro_facture_piece_ligne_provider_idx
  on public.pro_facture_piece_ligne (provider_id, cree_le);

-- RLS dès la création : lecture propriétaire + admin, écriture RPC-only.
alter table public.pro_facture_piece_ligne enable row level security;

revoke all on public.pro_facture_piece_ligne from anon, public;
grant select on public.pro_facture_piece_ligne to authenticated;

drop policy if exists pro_facture_piece_ligne_lecture
  on public.pro_facture_piece_ligne;
create policy pro_facture_piece_ligne_lecture on public.pro_facture_piece_ligne
  for select to authenticated
  using (provider_id = auth.uid() or public.is_admin());

-- -----------------------------------------------------------------------------
-- 2. Les RPC provisoires de la migration 14 disparaissent (API canonique du
--    point C). Aucun usage Dart n'existe encore.
-- -----------------------------------------------------------------------------
drop function if exists public.pro_stock_ajuster(text, text, integer, text,
  uuid, text);
drop function if exists public.pro_stock_supprimer(text, text);

-- -----------------------------------------------------------------------------
-- 3. pro_definir_stock_piece — fixe la QUANTITÉ ABSOLUE en étagère et écrit
--    un mouvement 'ajustement' portant le delta (jamais un delta nul : un
--    appel sans effet ne crée ni mouvement ni audit).
-- -----------------------------------------------------------------------------
create or replace function public.pro_definir_stock_piece(
  p_piece_code text,
  p_etat       text,
  p_quantite   integer
)
returns integer
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid    uuid := public.pro_profil_etendu_garde();
  v_old    integer;
  v_delta  integer;
begin
  if p_etat not in ('neuf', 'occasion') then
    raise exception 'État de pièce invalide (neuf, occasion)';
  end if;
  if p_quantite is null or p_quantite < 0 then
    raise exception 'Quantité invalide (entier positif ou nul)';
  end if;
  if not exists (select 1 from public.piece pc
                 where pc.code = p_piece_code
                   and coalesce(pc.actif, true)) then
    raise exception 'Pièce inconnue ou désactivée (proposez-la via le référentiel)';
  end if;

  -- Verrou de la ligne d'étagère (évite les courses entre ajustements).
  select quantite into v_old from public.pro_stock_piece
   where provider_id = v_uid and piece_code = p_piece_code and etat = p_etat
   for update;

  if v_old is null then
    if p_quantite = 0 then
      return 0;  -- rien à créer, aucun mouvement (delta nul interdit)
    end if;
    insert into public.pro_stock_piece (provider_id, piece_code, etat, quantite)
    values (v_uid, p_piece_code, p_etat, p_quantite);
    v_delta := p_quantite;
  else
    if v_old = p_quantite then
      return p_quantite;  -- aucun changement, appel naturellement idempotent
    end if;
    update public.pro_stock_piece
       set quantite = p_quantite, mis_a_jour_le = now()
     where provider_id = v_uid and piece_code = p_piece_code
       and etat = p_etat;
    v_delta := p_quantite - v_old;
  end if;

  insert into public.pro_stock_mouvement
    (provider_id, piece_code, etat, delta, motif)
  values (v_uid, p_piece_code, p_etat, v_delta, 'ajustement');

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_definir_stock_piece', p_piece_code,
          jsonb_build_object('provider_id', v_uid, 'etat', p_etat,
                             'quantite', p_quantite, 'delta', v_delta));
  return p_quantite;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 4. pro_retirer_stock_piece — retire une ligne d'étagère VIDE (quantité 0).
--    Le journal conserve l'historique (immuable).
-- -----------------------------------------------------------------------------
create or replace function public.pro_retirer_stock_piece(
  p_piece_code text,
  p_etat       text
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := public.pro_profil_etendu_garde();
begin
  if p_etat not in ('neuf', 'occasion') then
    raise exception 'État de pièce invalide (neuf, occasion)';
  end if;

  delete from public.pro_stock_piece
   where provider_id = v_uid
     and piece_code = p_piece_code
     and etat = p_etat
     and quantite = 0;
  if not found then
    if exists (select 1 from public.pro_stock_piece
                where provider_id = v_uid
                  and piece_code = p_piece_code
                  and etat = p_etat) then
      raise exception 'Retirez d''abord le stock (quantité à 0) — le journal doit rester cohérent';
    end if;
    raise exception 'Pièce inconnue dans votre stock';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_retirer_stock_piece', p_piece_code,
          jsonb_build_object('provider_id', v_uid, 'etat', p_etat));
end;
$func$;

-- -----------------------------------------------------------------------------
-- 5. pro_utiliser_piece_intervention — utilise une pièce du stock sur une
--    mission EN COURS du prestataire : verrou FOR UPDATE de la ligne de
--    stock, refus si quantité insuffisante (jamais de stock négatif),
--    décrémente, écrit le mouvement 'utilisation_intervention' et la ligne
--    de facture — le tout dans UNE transaction (atomicité de l'appel).
--    Idempotence : un rejeu avec le même client_request_id renvoie le
--    mouvement existant SANS décrémenter deux fois.
-- -----------------------------------------------------------------------------
create or replace function public.pro_utiliser_piece_intervention(
  p_mission_id        uuid,
  p_piece_code        text,
  p_etat              text,
  p_quantite          integer,
  p_client_request_id text default null
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid    uuid := public.pro_profil_etendu_garde();
  v_id     uuid;
  v_mvt    uuid;
  v_ligne  uuid;
  v_qte    integer;
  v_prov   uuid;
  v_statut text;
begin
  -- Idempotence : une requête déjà traitée renvoie le mouvement créé tel
  -- quel, SANS décrémenter deux fois (replay réseau / outbox).
  if p_client_request_id is not null and btrim(p_client_request_id) <> '' then
    if length(btrim(p_client_request_id)) > 120 then
      raise exception 'Identifiant de requête trop long (120 caractères maximum)';
    end if;
    p_client_request_id := btrim(p_client_request_id);
    select id into v_id from public.pro_stock_mouvement
     where provider_id = v_uid and client_request_id = p_client_request_id;
    if v_id is not null then
      return v_id;
    end if;
  else
    p_client_request_id := null;
  end if;

  if p_etat not in ('neuf', 'occasion') then
    raise exception 'État de pièce invalide (neuf, occasion)';
  end if;
  if p_quantite is null or p_quantite <= 0 then
    raise exception 'Quantité invalide (supérieure à 0)';
  end if;
  if not exists (select 1 from public.piece pc
                 where pc.code = p_piece_code
                   and coalesce(pc.actif, true)) then
    raise exception 'Pièce inconnue ou désactivée (proposez-la via le référentiel)';
  end if;

  -- La mission doit exister, appartenir au prestataire appelant et être EN
  -- COURS (acceptée, arrivé sur place ou travail démarré).
  select provider_id, status into v_prov, v_statut
    from public.missions where id = p_mission_id;
  if v_prov is null or v_prov <> v_uid then
    raise exception 'Mission inconnue pour ce prestataire';
  end if;
  if v_statut not in ('accepted', 'arrived', 'working') then
    raise exception 'La mission n''est pas en cours';
  end if;

  -- Verrou de la ligne de stock : pas de stock négatif, jamais.
  select quantite into v_qte from public.pro_stock_piece
   where provider_id = v_uid and piece_code = p_piece_code and etat = p_etat
   for update;
  if v_qte is null or v_qte < p_quantite then
    raise exception 'Stock insuffisant (la quantité résultante serait négative)';
  end if;

  update public.pro_stock_piece
     set quantite = quantite - p_quantite, mis_a_jour_le = now()
   where provider_id = v_uid and piece_code = p_piece_code and etat = p_etat;

  insert into public.pro_stock_mouvement
    (provider_id, piece_code, etat, delta, motif, mission_id,
     client_request_id)
  values (v_uid, p_piece_code, p_etat, -p_quantite,
          'utilisation_intervention', p_mission_id, p_client_request_id)
  returning id into v_mvt;

  insert into public.pro_facture_piece_ligne
    (provider_id, mission_id, piece_code, etat, quantite, source,
     mouvement_id, client_request_id)
  values (v_uid, p_mission_id, p_piece_code, p_etat, p_quantite,
          'stock_pro', v_mvt, p_client_request_id)
  returning id into v_ligne;

  -- La colonne réservée facture_ligne_id du journal pointe vers la ligne.
  update public.pro_stock_mouvement
     set facture_ligne_id = v_ligne
   where id = v_mvt;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_utiliser_piece_intervention', p_piece_code,
          jsonb_build_object('provider_id', v_uid, 'mission_id', p_mission_id,
                             'etat', p_etat, 'quantite', p_quantite,
                             'client_request_id', p_client_request_id));
  return v_mvt;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 6. pro_annuler_utilisation_piece — annule une utilisation AVANT la clôture
--    de la facture : remet la pièce en stock, écrit un mouvement 'correction'
--    et marque la ligne de facture annulée (annule_le) sans la supprimer.
--    Idempotent par client_request_id.
-- -----------------------------------------------------------------------------
create or replace function public.pro_annuler_utilisation_piece(
  p_mission_id        uuid,
  p_piece_code        text,
  p_etat              text,
  p_client_request_id text default null
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid   uuid := public.pro_profil_etendu_garde();
  v_id    uuid;
  v_mvt   uuid;
  v_ligne uuid;
  v_qte   integer;
  v_clot  timestamptz;
  v_prov  uuid;
begin
  -- Idempotence : un rejeu renvoie le mouvement de correction existant.
  if p_client_request_id is not null and btrim(p_client_request_id) <> '' then
    if length(btrim(p_client_request_id)) > 120 then
      raise exception 'Identifiant de requête trop long (120 caractères maximum)';
    end if;
    p_client_request_id := btrim(p_client_request_id);
    select id into v_id from public.pro_stock_mouvement
     where provider_id = v_uid and client_request_id = p_client_request_id;
    if v_id is not null then
      return v_id;
    end if;
  else
    p_client_request_id := null;
  end if;

  if p_etat not in ('neuf', 'occasion') then
    raise exception 'État de pièce invalide (neuf, occasion)';
  end if;

  select provider_id into v_prov from public.missions where id = p_mission_id;
  if v_prov is null or v_prov <> v_uid then
    raise exception 'Mission inconnue pour ce prestataire';
  end if;

  -- Dernière utilisation NON annulée pour cette pièce sur cette mission.
  select id, quantite, facture_cloture_le into v_ligne, v_qte, v_clot
    from public.pro_facture_piece_ligne
   where provider_id = v_uid
     and mission_id = p_mission_id
     and piece_code = p_piece_code
     and etat = p_etat
     and annule_le is null
   order by cree_le desc
   limit 1
   for update;
  if v_ligne is null then
    raise exception 'Aucune utilisation à annuler pour cette pièce';
  end if;
  if v_clot is not null then
    raise exception 'La facture est clôturée — annulation impossible';
  end if;

  -- Remise en stock (recrée la ligne si elle avait été retirée à zéro).
  insert into public.pro_stock_piece (provider_id, piece_code, etat, quantite)
  values (v_uid, p_piece_code, p_etat, v_qte)
  on conflict (provider_id, piece_code, etat) do update
    set quantite      = public.pro_stock_piece.quantite + excluded.quantite,
        mis_a_jour_le = now();

  insert into public.pro_stock_mouvement
    (provider_id, piece_code, etat, delta, motif, mission_id,
     client_request_id)
  values (v_uid, p_piece_code, p_etat, v_qte, 'correction', p_mission_id,
          p_client_request_id)
  returning id into v_mvt;

  update public.pro_facture_piece_ligne
     set annule_le = now()
   where id = v_ligne;

  -- Traçabilité : le mouvement de correction pointe vers la ligne annulée.
  update public.pro_stock_mouvement
     set facture_ligne_id = v_ligne
   where id = v_mvt;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_annuler_utilisation_piece', p_piece_code,
          jsonb_build_object('provider_id', v_uid, 'mission_id', p_mission_id,
                             'etat', p_etat, 'quantite', v_qte,
                             'ligne', v_ligne,
                             'client_request_id', p_client_request_id));
  return v_mvt;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 7. Grants ciblés (r3) — prestataires uniquement, écriture RPC-only.
-- -----------------------------------------------------------------------------
revoke all on function public.pro_definir_stock_piece(text, text, integer)
  from public, anon;
grant execute on function public.pro_definir_stock_piece(text, text, integer)
  to authenticated;

revoke all on function public.pro_retirer_stock_piece(text, text)
  from public, anon;
grant execute on function public.pro_retirer_stock_piece(text, text)
  to authenticated;

revoke all on function public.pro_utiliser_piece_intervention(
  uuid, text, text, integer, text) from public, anon;
grant execute on function public.pro_utiliser_piece_intervention(
  uuid, text, text, integer, text) to authenticated;

revoke all on function public.pro_annuler_utilisation_piece(
  uuid, text, text, text) from public, anon;
grant execute on function public.pro_annuler_utilisation_piece(
  uuid, text, text, text) to authenticated;

commit;
