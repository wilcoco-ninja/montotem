-- =============================================================================
-- MONTOTEM — 20261107000001 : ÉTAGÈRE ATELIER (stock de pièces du prestataire)
-- =============================================================================
-- Spécification utilisateur : chaque pro du métier dispose d'une « étagère »
-- (rayons nommés par famille de pièces) où il note ses pièces, ses prix et ses
-- quantités ; le client consulte l'étagère et les prix depuis le profil du pro.
-- Catalogue HYBRIDE : référentiel standard (seed) + pièces personnalisées du pro.
--
-- Conformité aux règles de changement sûr :
--   r1 : migrations additives uniquement — create table if not exists,
--        insert ... on conflict do nothing, aucun DROP/RENAME d'existant ;
--   r2 : numérotation continue (précédente : 20261106_extend_wallet_transaction_kinds) ;
--   r3 : RPC security definer, search_path épinglé, revoke public/anon puis
--        grants ciblés (nouvelles signatures → pas de _v2 nécessaire) ;
--   r4 : RLS activée dès la création, aucune écriture directe possible
--        (insert/update/delete sans policy = refusés), tests positifs ET
--        négatifs dans supabase/tests/rls_isolation_test.sql ;
--   r6 : toute action d'écriture passe par RPC et journalise dans
--        admin_audit_log (acteur = auth.uid(), système sinon) ;
--   r7 : kill switch app_config.atelier_etagere_active = 0 (DÉSACTIVÉ par
--        défaut), lu CÔTÉ SERVEUR dans chaque RPC.
--
-- Types de véhicule autorisés : codes alignés sur providers.vehicle_types
-- (+ 'electrique' pour les véhicules électriques, cf. spécification).
-- Libellés serveur ('Zémidjan', 'Tricycle Passagers', 'Tricycle Fret') et
-- trigger providers_default_kind/provider_kind_from_metier() : intouchés.
-- =============================================================================

begin;

set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. Kill switch (règle 7) — DÉSACTIVÉ par défaut
-- -----------------------------------------------------------------------------
insert into public.app_config (key, value_int, note)
values (
  'atelier_etagere_active',
  0,
  'Étagère atelier : stock de pièces visible client (0 = désactivé)'
)
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- 2. Tables
-- -----------------------------------------------------------------------------

-- Familles de pièces (« rayons » de l'étagère) + durée d'intervention estimée.
create table if not exists public.atelier_categories (
  id                uuid primary key default gen_random_uuid(),
  code              text not null unique,
  nom               text not null,
  duree_max_minutes integer not null check (duree_max_minutes between 5 and 240),
  ordre             integer not null default 0
);

-- Pièces : standard (proprietaire_id NULL, seed) ou personnalisée du pro
-- (proprietaire_id = providers.id). Catalogue hybride (décision utilisateur).
create table if not exists public.atelier_pieces (
  id              uuid primary key default gen_random_uuid(),
  code            text unique,          -- NULL pour les pièces personnalisées
  categorie_id    uuid not null references public.atelier_categories (id)
                  on delete restrict,
  nom             text not null check (length(btrim(nom)) between 1 and 80),
  types_vehicule  text[] not null
                  check (types_vehicule <> '{}'
                         and types_vehicule <@ array[
                           'moto', 'tricycle', 'voiture', 'camion', 'electrique'
                         ]::text[]),
  proprietaire_id uuid references public.providers (id) on delete cascade,
  created_at      timestamptz not null default now()
);

create index if not exists atelier_pieces_categorie_idx
  on public.atelier_pieces (categorie_id);
create index if not exists atelier_pieces_proprietaire_idx
  on public.atelier_pieces (proprietaire_id);

-- L'étagère d'un pro : quantité, prix FIXÉ PAR LE PRO, déclaration « pièce
-- manquante ». Écritures = RPC uniquement (RLS sans policy d'écriture).
create table if not exists public.atelier_stock (
  provider_id  uuid not null references public.providers (id) on delete cascade,
  piece_id     uuid not null references public.atelier_pieces (id) on delete cascade,
  quantite     integer not null default 0 check (quantite between 0 and 10000),
  prix_fcfa    integer not null default 0 check (prix_fcfa between 0 and 10000000),
  manquante    boolean not null default false,
  updated_at   timestamptz not null default now(),
  primary key (provider_id, piece_id)
);

create index if not exists atelier_stock_piece_idx
  on public.atelier_stock (piece_id);

-- Stations essence : litres max transportables par type + prix du litre.
create table if not exists public.station_carburants (
  provider_id      uuid not null references public.providers (id) on delete cascade,
  type_carburant   text not null check (type_carburant in ('essence', 'gasoil', 'gpl')),
  litres_max       integer not null check (litres_max between 1 and 100000),
  prix_litre_fcfa  integer not null check (prix_litre_fcfa between 0 and 1000000),
  updated_at       timestamptz not null default now(),
  primary key (provider_id, type_carburant)
);

-- -----------------------------------------------------------------------------
-- 3. Seed du référentiel standard (idempotent)
-- -----------------------------------------------------------------------------
insert into public.atelier_categories (code, nom, duree_max_minutes, ordre) values
  ('pneumatique',     'Pneumatiques',              60, 1),
  ('eclairage',       'Éclairage',                 30, 2),
  ('moteur',          'Moteur & bougies',          60, 3),
  ('courroie_chaine', 'Courroies & chaînes',       60, 4),
  ('vidange',         'Vidange & filtres',         60, 5),
  ('electricite',     'Électricité & batteries',   60, 6)
on conflict (code) do nothing;

insert into public.atelier_pieces (code, categorie_id, nom, types_vehicule)
select c.code_piece, c2.id, c.nom_piece, c.types_v::text[]
from (values
  ('pneu',               'pneumatique',     'Pneu',                       '{moto,tricycle,voiture,camion}'),
  ('chambre_a_air',      'pneumatique',     'Chambre à air',              '{moto,tricycle}'),
  ('kit_reparation_pneu','pneumatique',     'Kit de réparation de pneu',  '{moto,tricycle,voiture,camion}'),
  ('ampoule_phare',      'eclairage',       'Ampoule de phare avant',     '{moto,tricycle,voiture,camion,electrique}'),
  ('ampoule_feu_arriere','eclairage',       'Ampoule de feu arrière',     '{moto,tricycle,voiture,camion,electrique}'),
  ('ampoule_clignotant', 'eclairage',       'Ampoule de clignotant',      '{moto,tricycle,voiture,camion,electrique}'),
  ('bougie',             'moteur',          'Bougie d''allumage',         '{moto,tricycle,voiture}'),
  ('filtre_a_air',       'moteur',          'Filtre à air',               '{moto,tricycle,voiture,camion}'),
  ('courroie',           'courroie_chaine', 'Courroie neuve',             '{voiture,camion}'),
  ('chaine',             'courroie_chaine', 'Chaîne de transmission',     '{moto,tricycle}'),
  ('huile_vidange',      'vidange',         'Huile de vidange',           '{moto,tricycle,voiture,camion}'),
  ('filtre_a_huile',     'vidange',         'Filtre à huile',             '{voiture,camion}'),
  ('batterie_12v',       'electricite',     'Batterie 12V',               '{moto,tricycle,voiture,camion}'),
  ('batterie_electrique','electricite',     'Batterie de traction (électrique)', '{electrique}'),
  ('fusible',            'electricite',     'Fusible',                    '{moto,tricycle,voiture,camion,electrique}')
) as c(code_piece, cat, nom_piece, types_v)
join public.atelier_categories c2 on c2.code = c.cat
on conflict (code) do nothing;

-- -----------------------------------------------------------------------------
-- 4. RLS dès la création (règle 4)
--    Lecture : référentiel + étagères visibles des connectés (par conception,
--    c'est ce que le client consulte sur le profil d'un pro).
--    Écriture : AUCUNE policy → refusée pour anon/authenticated (r3/r4) ;
--    seuls les RPC security definer écrivent.
-- -----------------------------------------------------------------------------
alter table public.atelier_categories  enable row level security;
alter table public.atelier_pieces      enable row level security;
alter table public.atelier_stock       enable row level security;
alter table public.station_carburants  enable row level security;

drop policy if exists atelier_categories_lecture on public.atelier_categories;
create policy atelier_categories_lecture
  on public.atelier_categories for select
  to authenticated
  using (true);

-- Pièces : standard (proprietaire NULL, partagées) + personnalisées — TOUTES
-- visibles des connectés : le client doit voir l'étagère complète du pro qu'il
-- consulte. Modification UNIQUEMENT par RPC du propriétaire (aucune policy
-- d'écriture).
drop policy if exists atelier_pieces_lecture on public.atelier_pieces;
create policy atelier_pieces_lecture
  on public.atelier_pieces for select
  to authenticated
  using (true);

drop policy if exists atelier_stock_lecture on public.atelier_stock;
create policy atelier_stock_lecture
  on public.atelier_stock for select
  to authenticated
  using (true);

drop policy if exists station_carburants_lecture on public.station_carburants;
create policy station_carburants_lecture
  on public.station_carburants for select
  to authenticated
  using (true);

-- Moindre privilège (règle 3) : aucune écriture directe, lecture connectée.
revoke all on public.atelier_categories  from anon, public;
revoke all on public.atelier_pieces      from anon, public;
revoke all on public.atelier_stock       from anon, public;
revoke all on public.station_carburants  from anon, public;
grant select on public.atelier_categories  to authenticated;
grant select on public.atelier_pieces      to authenticated;
grant select on public.atelier_stock       to authenticated;
grant select on public.station_carburants  to authenticated;

-- -----------------------------------------------------------------------------
-- 5. RPC (règles 3, 6, 7) — security definer, search_path épinglé,
--    kill switch lu côté serveur, audit admin_audit_log, idempotentes.
-- -----------------------------------------------------------------------------

-- Kill switch (règle 7) : lu côté SERVEUR, jamais côté client.
create or replace function public.atelier_etagere_active()
returns boolean
language sql
stable
security definer
set search_path = public
as $func$
  select coalesce((
    select c.value_int from public.app_config c
    where c.key = 'atelier_etagere_active'
  ), 0) = 1;
$func$;

-- Le pro note le nombre et le prix d'une pièce de SON étagère.
-- p_quantite = valeur absolue notée (l'étagère reflète le stock réel) ;
-- p_manquante = déclaration « je n'ai pas cette pièce en rechange ».
create or replace function public.atelier_stock_ajuster(
  p_piece_id  uuid,
  p_quantite  integer,
  p_prix_fcfa integer,
  p_manquante boolean default false
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
begin
  if not public.atelier_etagere_active() then
    raise exception 'La fonctionnalité étagère est actuellement désactivée';
  end if;
  if p_quantite is null or p_quantite < 0 or p_quantite > 10000 then
    raise exception 'Quantité invalide (attendu 0 à 10 000)';
  end if;
  if p_prix_fcfa is null or p_prix_fcfa < 0 or p_prix_fcfa > 10000000 then
    raise exception 'Prix invalide (attendu 0 à 10 000 000 FCFA)';
  end if;
  if not exists (
    select 1 from public.atelier_pieces ap
    where ap.id = p_piece_id
      and (ap.proprietaire_id is null or ap.proprietaire_id = auth.uid())
  ) then
    raise exception 'Pièce inconnue ou non autorisée pour ce prestataire';
  end if;

  insert into public.atelier_stock
    (provider_id, piece_id, quantite, prix_fcfa, manquante)
  values
    (auth.uid(), p_piece_id, p_quantite, p_prix_fcfa, coalesce(p_manquante, false))
  on conflict (provider_id, piece_id) do update
    set quantite   = excluded.quantite,
        prix_fcfa  = excluded.prix_fcfa,
        manquante  = excluded.manquante,
        updated_at = now();

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    auth.uid(), 'atelier_stock_ajuster', p_piece_id::text,
    jsonb_build_object(
      'quantite', p_quantite, 'prix_fcfa', p_prix_fcfa,
      'manquante', coalesce(p_manquante, false)
    )
  );
end;
$func$;

-- Le pro consomme une pièce lors d'une intervention : l'étagère diminue
-- automatiquement (planche pour le câblage du cycle d'intervention).
create or replace function public.atelier_stock_consommer(
  p_piece_id uuid,
  p_quantite integer
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_restant integer;
begin
  if not public.atelier_etagere_active() then
    raise exception 'La fonctionnalité étagère est actuellement désactivée';
  end if;
  if p_quantite is null or p_quantite <= 0 then
    raise exception 'Quantité consommée invalide (attendu > 0)';
  end if;

  update public.atelier_stock
     set quantite = greatest(quantite - p_quantite, 0),
         manquante = (greatest(quantite - p_quantite, 0) = 0),
         updated_at = now()
   where provider_id = auth.uid()
     and piece_id = p_piece_id
   returning quantite into v_restant;

  if v_restant is null then
    raise exception 'Pièce absente de l''étagère de ce prestataire';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    auth.uid(), 'atelier_stock_consommer', p_piece_id::text,
    jsonb_build_object('consomme', p_quantite, 'restant', v_restant)
  );
end;
$func$;

-- Catalogue hybride : le pro ajoute une pièce PERSONNALISÉE à son étagère.
create or replace function public.atelier_piece_personnalisee_creer(
  p_nom            text,
  p_categorie_id   uuid,
  p_types_vehicule text[],
  p_quantite       integer default 0,
  p_prix_fcfa      integer default 0
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_id uuid;
begin
  if not public.atelier_etagere_active() then
    raise exception 'La fonctionnalité étagère est actuellement désactivée';
  end if;
  if p_nom is null or length(btrim(p_nom)) not between 1 and 80 then
    raise exception 'Nom de pièce invalide (1 à 80 caractères)';
  end if;
  if not exists (
    select 1 from public.atelier_categories c where c.id = p_categorie_id
  ) then
    raise exception 'Rayon (catégorie) inconnu';
  end if;
  if p_types_vehicule is null or p_types_vehicule = '{}'
     or not p_types_vehicule <@ array[
       'moto', 'tricycle', 'voiture', 'camion', 'electrique'
     ]::text[] then
    raise exception 'Types de véhicule invalides';
  end if;

  insert into public.atelier_pieces
    (categorie_id, nom, types_vehicule, proprietaire_id)
  values (p_categorie_id, btrim(p_nom), p_types_vehicule, auth.uid())
  returning id into v_id;

  insert into public.atelier_stock
    (provider_id, piece_id, quantite, prix_fcfa)
  values (auth.uid(), v_id, greatest(coalesce(p_quantite, 0), 0),
          greatest(coalesce(p_prix_fcfa, 0), 0));

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    auth.uid(), 'atelier_piece_personnalisee_creer', v_id::text,
    jsonb_build_object('nom', btrim(p_nom), 'categorie_id', p_categorie_id,
                       'types_vehicule', to_jsonb(p_types_vehicule))
  );
  return v_id;
end;
$func$;

-- Le pro retire une pièce personnalisée (son étagère se vide d'elle-même :
-- cascade sur atelier_stock). Les pièces standard ne sont jamais supprimables.
create or replace function public.atelier_piece_personnalisee_supprimer(
  p_piece_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
begin
  if not public.atelier_etagere_active() then
    raise exception 'La fonctionnalité étagère est actuellement désactivée';
  end if;
  delete from public.atelier_pieces
   where id = p_piece_id and proprietaire_id = auth.uid();
  if not found then
    raise exception 'Pièce personnalisée inconnue pour ce prestataire';
  end if;
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (auth.uid(), 'atelier_piece_personnalisee_supprimer', p_piece_id::text, null);
end;
$func$;

-- Stations essence : litres max transportables par type + prix du litre.
create or replace function public.station_carburant_definir(
  p_type_carburant text,
  p_litres_max     integer,
  p_prix_litre_fcfa integer
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
begin
  if not public.atelier_etagere_active() then
    raise exception 'La fonctionnalité étagère est actuellement désactivée';
  end if;
  if p_type_carburant not in ('essence', 'gasoil', 'gpl') then
    raise exception 'Type de carburant invalide (essence, gasoil, gpl)';
  end if;
  if p_litres_max is null or p_litres_max < 1 or p_litres_max > 100000 then
    raise exception 'Litres max invalides (attendu 1 à 100 000)';
  end if;
  if p_prix_litre_fcfa is null or p_prix_litre_fcfa < 0
     or p_prix_litre_fcfa > 1000000 then
    raise exception 'Prix du litre invalide';
  end if;

  insert into public.station_carburants
    (provider_id, type_carburant, litres_max, prix_litre_fcfa)
  values (auth.uid(), p_type_carburant, p_litres_max, p_prix_litre_fcfa)
  on conflict (provider_id, type_carburant) do update
    set litres_max       = excluded.litres_max,
        prix_litre_fcfa  = excluded.prix_litre_fcfa,
        updated_at       = now();

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    auth.uid(), 'station_carburant_definir', p_type_carburant,
    jsonb_build_object('litres_max', p_litres_max,
                       'prix_litre_fcfa', p_prix_litre_fcfa)
  );
end;
$func$;

-- Moindre privilège sur les RPC : anon et public révoqués, authenticated ciblé.
revoke all on function public.atelier_etagere_active()                from public, anon;
revoke all on function public.atelier_stock_ajuster(uuid, integer, integer, boolean) from public, anon;
revoke all on function public.atelier_stock_consommer(uuid, integer)  from public, anon;
revoke all on function public.atelier_piece_personnalisee_creer(text, uuid, text[], integer, integer) from public, anon;
revoke all on function public.atelier_piece_personnalisee_supprimer(uuid) from public, anon;
revoke all on function public.station_carburant_definir(text, integer, integer) from public, anon;
grant execute on function public.atelier_etagere_active()                to authenticated;
grant execute on function public.atelier_stock_ajuster(uuid, integer, integer, boolean) to authenticated;
grant execute on function public.atelier_stock_consommer(uuid, integer)  to authenticated;
grant execute on function public.atelier_piece_personnalisee_creer(text, uuid, text[], integer, integer) to authenticated;
grant execute on function public.atelier_piece_personnalisee_supprimer(uuid) to authenticated;
grant execute on function public.station_carburant_definir(text, integer, integer) to authenticated;

commit;
