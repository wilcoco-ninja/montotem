-- =============================================================================
-- MONTOTEM — 20261107000002 : Étagère atelier — consommation liée à la mission
-- =============================================================================
-- Phase 4 : le stock de l'étagère du pro diminue AUTOMATIQUEMENT, côté
-- serveur, quand il utilise des pièces pendant une intervention (statuts
-- accepted / arrived / working) ; le client voit le détail des pièces
-- remplacées et leur prix.
--
-- Règles de changement sûr :
--   r1 : migrations additives uniquement — create table if not exists,
--        create or replace function sur des signatures NOUVELLES, aucun
--        DROP/RENAME d'existant ;
--   r2 : numérotation continue (précédente : 20261107000001_atelier_etagere) ;
--   r3 : RPC security definer, search_path épinglé, revoke public/anon puis
--        grants ciblés ;
--   r4 : RLS activée dès la création — lecture réservée aux participants de
--        la mission (client + prestataire), AUCUNE écriture directe
--        (insert/update/delete sans policy = refusés), tests positifs ET
--        négatifs dans supabase/tests/rls_isolation_test.sql (§9) ;
--   r6 : toute écriture passe par RPC et journalise dans admin_audit_log
--        (acteur = auth.uid()) ;
--   r7 : kill switch app_config.atelier_etagere_active = 0 (DÉSACTIVÉ par
--        défaut), lu CÔTÉ SERVEUR dans chaque RPC ;
--   r8 : aucun contrat existant modifié — mission_provider_action et les
--        paiements (trajet / reparation = main d'œuvre) restent intacts ;
--        les pièces consommées sont consignées à part, avec le prix de
--        l'étagère au moment de l'usage.
-- =============================================================================

begin;

set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. Table de liaison mission ↔ pièces consommées (r1, r4)
-- -----------------------------------------------------------------------------
-- Une ligne par (mission, pièce) : la quantité est cumulée par le RPC.
-- prix_unitaire_fcfa = prix de l'étagère AU MOMENT de l'usage (figé pour
-- l'historique : le pro peut changer son prix entre-temps).
create table if not exists public.atelier_mission_pieces (
  id                  uuid primary key default gen_random_uuid(),
  mission_id          uuid not null references public.missions (id)
                      on delete cascade,
  piece_id            uuid not null references public.atelier_pieces (id)
                      on delete restrict,
  provider_id         uuid not null references public.providers (id)
                      on delete cascade,
  quantite            integer not null
                      check (quantite between 1 and 10000),
  prix_unitaire_fcfa  integer not null default 0
                      check (prix_unitaire_fcfa between 0 and 10000000),
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  unique (mission_id, piece_id)
);

create index if not exists idx_atelier_mission_pieces_mission
  on public.atelier_mission_pieces (mission_id);

-- RLS dès la création (r4) : lecture participants de la mission uniquement,
-- aucune écriture directe (RPC only).
alter table public.atelier_mission_pieces enable row level security;

drop policy if exists atelier_mission_pieces_lecture
  on public.atelier_mission_pieces;
create policy atelier_mission_pieces_lecture
  on public.atelier_mission_pieces for select
  to authenticated
  using (
    exists (
      select 1 from public.missions m
      where m.id = mission_id
        and (m.client_id = auth.uid() or m.provider_id = auth.uid())
    )
  );

-- Moindre privilège (r3) : aucune écriture directe, lecture participants.
revoke all on public.atelier_mission_pieces from anon, public;
grant select on public.atelier_mission_pieces to authenticated;

-- -----------------------------------------------------------------------------
-- 2. RPC : le pro déclare une pièce utilisée (r3, r6, r7)
-- -----------------------------------------------------------------------------
-- Le SERVEUR vérifie tout (mission à lui, intervention en cours, pièce sur
-- son étagère avec stock suffisant), DÉDUIT le stock immédiatement (jamais
-- négatif : à zéro l'étagère est vide et la pièce passe « manquante »),
-- consigne la pièce avec le prix du moment et notifie le client.
create or replace function public.atelier_mission_piece_ajouter(
  p_mission  uuid,
  p_piece_id uuid,
  p_quantite integer
) returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid     uuid := auth.uid();
  m         public.missions%rowtype;
  v_prix    integer;
  v_nom     text;
  v_restant integer;
begin
  if not public.atelier_etagere_active() then
    raise exception 'La fonctionnalité étagère est actuellement désactivée';
  end if;
  if p_quantite is null or p_quantite <= 0 or p_quantite > 10000 then
    raise exception 'Quantité utilisée invalide (1 à 10 000)';
  end if;

  select * into m from public.missions
   where id = p_mission and provider_id = v_uid for update;
  if not found then
    raise exception 'Mission inconnue ou qui ne vous est pas assignée';
  end if;
  if m.status not in ('accepted', 'arrived', 'working') then
    raise exception 'Pièces utilisables uniquement pendant l''intervention';
  end if;

  select s.quantite, s.prix_fcfa into v_restant, v_prix
    from public.atelier_stock s
   where s.provider_id = v_uid and s.piece_id = p_piece_id
   for update;
  if v_restant is null then
    raise exception 'Pièce absente de votre étagère';
  end if;
  if v_restant < p_quantite then
    raise exception 'Stock insuffisant : il reste % sur votre étagère',
      v_restant;
  end if;

  update public.atelier_stock
     set quantite = quantite - p_quantite,
         manquante = (quantite - p_quantite = 0),
         updated_at = now()
   where provider_id = v_uid and piece_id = p_piece_id
   returning quantite into v_restant;

  insert into public.atelier_mission_pieces
    (mission_id, piece_id, provider_id, quantite, prix_unitaire_fcfa)
  values (p_mission, p_piece_id, v_uid, p_quantite, v_prix)
  on conflict (mission_id, piece_id) do update
    set quantite           = atelier_mission_pieces.quantite
                             + excluded.quantite,
        prix_unitaire_fcfa = excluded.prix_unitaire_fcfa,
        updated_at         = now();

  select nom into v_nom from public.atelier_pieces where id = p_piece_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    v_uid, 'atelier_mission_piece_ajouter', p_piece_id::text,
    jsonb_build_object('mission_id', p_mission,
                       'quantite', p_quantite,
                       'prix_unitaire_fcfa', v_prix,
                       'restant', v_restant)
  );

  perform public.safe_notify(m.client_id, 'mission_piece',
    'Pièce utilisée',
    v_nom || ' × ' || p_quantite || ' — ' || (v_prix * p_quantite) || ' FCFA',
    jsonb_build_object('mission_id', p_mission, 'piece_id', p_piece_id));
end;
$func$;

-- -----------------------------------------------------------------------------
-- 3. RPC : correction d'erreur — le pro rend une pièce à son étagère
-- -----------------------------------------------------------------------------
-- Possible uniquement pendant l'intervention (avant end_work) : la ligne de
-- la mission diminue (supprimée à zéro), le stock remonte (plafonné à la
-- borne 10 000 de la table atelier_stock).
create or replace function public.atelier_mission_piece_retirer(
  p_mission  uuid,
  p_piece_id uuid,
  p_quantite integer
) returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid   uuid := auth.uid();
  m       public.missions%rowtype;
  v_nom   text;
  v_reste integer;
begin
  if not public.atelier_etagere_active() then
    raise exception 'La fonctionnalité étagère est actuellement désactivée';
  end if;
  if p_quantite is null or p_quantite <= 0 then
    raise exception 'Quantité à rendre invalide (attendu > 0)';
  end if;

  select * into m from public.missions
   where id = p_mission and provider_id = v_uid for update;
  if not found then
    raise exception 'Mission inconnue ou qui ne vous est pas assignée';
  end if;
  if m.status not in ('accepted', 'arrived', 'working') then
    raise exception 'Correction possible uniquement pendant l''intervention';
  end if;

  update public.atelier_mission_pieces
     set quantite = quantite - p_quantite,
         updated_at = now()
   where mission_id = p_mission and piece_id = p_piece_id
     and provider_id = v_uid
     and quantite >= p_quantite
   returning quantite into v_reste;
  if v_reste is null then
    raise exception 'Pièce non consommée (ou quantité à rendre trop grande)';
  end if;
  if v_reste = 0 then
    delete from public.atelier_mission_pieces
     where mission_id = p_mission and piece_id = p_piece_id;
  end if;

  update public.atelier_stock
     set quantite = least(quantite + p_quantite, 10000),
         manquante = false,
         updated_at = now()
   where provider_id = v_uid and piece_id = p_piece_id;

  select nom into v_nom from public.atelier_pieces where id = p_piece_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    v_uid, 'atelier_mission_piece_retirer', p_piece_id::text,
    jsonb_build_object('mission_id', p_mission, 'quantite', p_quantite)
  );

  perform public.safe_notify(m.client_id, 'mission_piece',
    'Pièce retirée de l''intervention',
    v_nom || ' × ' || p_quantite || ' rendue à l''étagère',
    jsonb_build_object('mission_id', p_mission, 'piece_id', p_piece_id));
end;
$func$;

-- Moindre privilège (r3) : anon et public révoqués, authenticated ciblé.
revoke all on function public.atelier_mission_piece_ajouter(uuid, uuid, integer)
  from public, anon;
revoke all on function public.atelier_mission_piece_retirer(uuid, uuid, integer)
  from public, anon;
grant execute on function public.atelier_mission_piece_ajouter(uuid, uuid, integer)
  to authenticated;
grant execute on function public.atelier_mission_piece_retirer(uuid, uuid, integer)
  to authenticated;

commit;
