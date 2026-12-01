-- ============================================================================
-- MONTOTEM — 20261108000014 : R6 suite — STOCK DE PIÈCES PRIVÉ du prestataire.
--
-- Règles :
--   - le stock de pièces est PRIVÉ : jamais affiché au public, aux clients,
--     ni dans pro_badges, pro_compatible_panne ou le matching ;
--   - AUCUN matching par budget, prix ou solde (sos_match_providers v1/v2
--     inchangées) ;
--   - RLS dès la création, AUCUNE écriture directe (RPC security definer,
--     search_path épinglé, idempotence par client_request_id, refus d'un
--     prestataire suspendu — convention pro_lieux/profil étendu) ;
--   - JOURNAL IMMUABLE : toute variation de quantité passe par une ligne de
--     pro_stock_mouvement (aucun UPDATE/DELETE possible sur le journal) ;
--   - piece_code référence le référentiel EXISTANT public.piece
--     (migration 20261108000002, alimentée par F-22/F-23 et les
--     propositions de type 'piece') — aucune nouvelle liste de pièces.
--
-- Facture : AUCUN schéma de facturation n'existe encore dans les migrations
-- (aucune table facture/facture_ligne/invoice trouvée). La colonne
-- facture_ligne_id est donc créée NULLABLE et RÉSERVÉE, sans FK, en
-- attendant la décision de tarification. À signaler + proposition dans le
-- rapport de phase.
-- Kill switch : 'pro.profil_etendu.enabled' (0 par défaut).
-- ============================================================================

begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. pro_stock_piece — étagère PRIVÉE du pro (pièce × état, quantité >= 0).
-- -----------------------------------------------------------------------------
create table if not exists public.pro_stock_piece (
  provider_id    uuid not null references public.providers (id)
                 on delete cascade,
  piece_code     text not null references public.piece (code)
                 on delete cascade,
  etat           text not null check (etat in ('neuf', 'occasion')),
  quantite       integer not null check (quantite >= 0),
  mis_a_jour_le  timestamptz not null default now(),
  primary key (provider_id, piece_code, etat)
);

create index if not exists pro_stock_piece_piece_idx
  on public.pro_stock_piece (piece_code);

-- -----------------------------------------------------------------------------
-- 2. pro_stock_mouvement — journal IMMUABLE des variations de quantité.
--    (client_request_id unique par prestataire pour l'idempotence)
-- -----------------------------------------------------------------------------
create table if not exists public.pro_stock_mouvement (
  id                uuid primary key default gen_random_uuid(),
  provider_id       uuid not null references public.providers (id)
                    on delete cascade,
  piece_code        text not null,
  etat              text not null check (etat in ('neuf', 'occasion')),
  delta             integer not null check (delta <> 0),
  motif             text not null check (motif in
                      ('ajustement', 'utilisation_intervention',
                       'correction')),
  mission_id        uuid references public.missions (id) on delete set null,
  -- RÉSERVÉ : aucun schéma de facturation existant à ce jour (aucune table
  -- facture/facture_ligne/invoice dans les migrations). FK posée lorsque le
  -- schéma de facturation sera créé — voir rapport de phase.
  facture_ligne_id  uuid,
  client_request_id text,
  cree_le           timestamptz not null default now(),
  unique (provider_id, client_request_id)
);

create index if not exists pro_stock_mouvement_provider_idx
  on public.pro_stock_mouvement (provider_id, cree_le);
create index if not exists pro_stock_mouvement_piece_idx
  on public.pro_stock_mouvement (piece_code);

-- -----------------------------------------------------------------------------
-- 3. RLS dès la création : lecture propriétaire + admin, AUCUNE écriture
--    directe (les RPC security definer écrivent). Le journal est immuable :
--    seules des lignes de mouvement sont insérées par les RPC.
-- -----------------------------------------------------------------------------
alter table public.pro_stock_piece    enable row level security;
alter table public.pro_stock_mouvement enable row level security;

revoke all on public.pro_stock_piece    from anon, public;
revoke all on public.pro_stock_mouvement from anon, public;
-- Le stock est PRIVÉ : même l'anon/connecté lambda ne lit rien.
grant select on public.pro_stock_piece    to authenticated;
grant select on public.pro_stock_mouvement to authenticated;

drop policy if exists pro_stock_piece_lecture on public.pro_stock_piece;
create policy pro_stock_piece_lecture on public.pro_stock_piece
  for select to authenticated
  using (provider_id = auth.uid() or public.is_admin());

drop policy if exists pro_stock_mouvement_lecture on public.pro_stock_mouvement;
create policy pro_stock_mouvement_lecture on public.pro_stock_mouvement
  for select to authenticated
  using (provider_id = auth.uid() or public.is_admin());

-- -----------------------------------------------------------------------------
-- 4. RPC pro_stock_ajuster — enregistre un mouvement (delta) et met à jour
--    la quantité. Idempotent par client_request_id : une requête déjà
--    traitée renvoie le mouvement existant SANS réappliquer le delta
--    (replay réseau / outbox / double-clic inoffensifs).
-- -----------------------------------------------------------------------------
create or replace function public.pro_stock_ajuster(
  p_piece_code        text,
  p_etat              text,
  p_delta             integer,
  p_motif             text default 'ajustement',
  p_mission_id        uuid default null,
  p_client_request_id text default null
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid      uuid := public.pro_profil_etendu_garde();
  v_id       uuid;
  v_quantite integer;
begin
  -- Idempotence : une requête déjà traitée renvoie le mouvement créé tel
  -- quel, SANS réappliquer le delta.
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
  if p_delta is null or p_delta = 0 then
    raise exception 'Delta invalide (non nul)';
  end if;
  if p_motif not in ('ajustement', 'utilisation_intervention', 'correction') then
    raise exception 'Motif invalide (ajustement, utilisation_intervention, correction)';
  end if;
  if not exists (select 1 from public.piece pc
                 where pc.code = p_piece_code
                   and coalesce(pc.actif, true)) then
    raise exception 'Pièce inconnue ou désactivée (proposez-la via le référentiel)';
  end if;
  -- La mission rattachée doit appartenir au prestataire appelant.
  if p_mission_id is not null and not exists (
       select 1 from public.missions m
        where m.id = p_mission_id and m.provider_id = v_uid) then
    raise exception 'Mission inconnue pour ce prestataire';
  end if;

  -- Mise à jour du stock : insert si première ligne, sinon cumul.
  insert into public.pro_stock_piece (provider_id, piece_code, etat, quantite)
  values (v_uid, p_piece_code, p_etat, p_delta)
  on conflict (provider_id, piece_code, etat) do update
    set quantite      = public.pro_stock_piece.quantite + excluded.quantite,
        mis_a_jour_le = now()
  returning quantite into v_quantite;

  -- Le stock ne peut jamais devenir négatif : l'exception annule toute la
  -- mise à jour (atomicité de l'appel).
  if v_quantite < 0 then
    raise exception 'Stock insuffisant (la quantité résultante serait négative)';
  end if;

  insert into public.pro_stock_mouvement
    (provider_id, piece_code, etat, delta, motif, mission_id,
     client_request_id)
  values (v_uid, p_piece_code, p_etat, p_delta, p_motif, p_mission_id,
          p_client_request_id)
  returning id into v_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_stock_ajuster', p_piece_code,
          jsonb_build_object('provider_id', v_uid, 'etat', p_etat,
                             'delta', p_delta, 'motif', p_motif,
                             'client_request_id', p_client_request_id));
  return v_id;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 5. RPC pro_stock_supprimer — retire une ligne d'étagère VIDE (quantité 0).
--    Le journal conserve l'historique : une ligne de stock ne peut disparaître
--    que lorsque sa quantité est à zéro.
-- -----------------------------------------------------------------------------
create or replace function public.pro_stock_supprimer(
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
  values (v_uid, 'pro_stock_supprimer', p_piece_code,
          jsonb_build_object('provider_id', v_uid, 'etat', p_etat));
end;
$func$;

-- -----------------------------------------------------------------------------
-- 6. Grants ciblés (r3) — prestataires uniquement, écriture RPC-only.
-- -----------------------------------------------------------------------------
revoke all on function public.pro_stock_ajuster(text, text, integer, text,
  uuid, text) from public, anon;
grant execute on function public.pro_stock_ajuster(text, text, integer, text,
  uuid, text) to authenticated;

revoke all on function public.pro_stock_supprimer(text, text)
  from public, anon;
grant execute on function public.pro_stock_supprimer(text, text)
  to authenticated;

commit;
