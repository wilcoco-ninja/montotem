-- ============================================================================
-- MONTOTEM — 20261108000002 : RÉFÉRENTIEL PIÈCES (phase R1)
-- ============================================================================
-- Issue de l'audit R0 : 3 systèmes de pièces cohabitent (atelier_pieces
-- lowercase + UUID, sos_pannes.piece_code UPPERCASE, provider_catalog_items).
-- Cette migration crée le référentiel UNIFIÉ demandé (piece_famille, piece,
-- panne_piece) en l'ALIMENTANT verbatim depuis les sources existantes :
--   - piece_famille  ← atelier_categories (6 rayons, verbatim) ;
--   - piece          ← atelier_pieces standard (15) + sos_pannes (codes
--                      UPPERCASE, a_verifier = true pour marquer la
--                      divergence de nomenclature détectée en R0) ;
--   - panne_piece    ← sos_pannes.piece_code (lien automatique).
-- Aucune marque, aucun prix, aucune durée inventés : duree_estimee_min et
-- prix_indicatif_xof restent NULL par défaut.
--
-- r1 : additif uniquement ; r2 : numérotation continue ; r4 : RLS dès la
-- création, écriture admin only + audit ; r5 : tests §10 ; r15 : zéro invention.
-- ============================================================================

begin;

set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. piece_famille — familles (« rayons ») alimentées verbatim depuis
--    atelier_categories (source de vérité existante).
-- -----------------------------------------------------------------------------
create table if not exists public.piece_famille (
  code               text primary key check (code ~ '^[a-z0-9_]+$'),
  libelle            text not null,
  duree_max_minutes  integer,
  ordre              integer not null default 0,
  source             text,
  a_verifier         boolean,
  actif              boolean
);

insert into public.piece_famille (code, libelle, duree_max_minutes, ordre, source, actif)
select ac.code, ac.nom, ac.duree_max_minutes, ac.ordre, 'atelier_categories', true
from public.atelier_categories ac
on conflict (code) do nothing;

-- -----------------------------------------------------------------------------
-- 2. piece — référentiel unifié des pièces (codes des deux conventions).
-- -----------------------------------------------------------------------------
create table if not exists public.piece (
  id                 uuid primary key default gen_random_uuid(),
  code               text not null unique,
  famille_code       text references public.piece_famille (code)
                     on delete set null,
  libelle            text not null,
  types_vehicule     text[]
                     check (types_vehicule is null or types_vehicule <@ array[
                       'moto', 'tricycle', 'voiture', 'bus', 'camion',
                       'electrique'
                     ]::text[]),
  duree_estimee_min  integer,
  prix_indicatif_xof integer,
  source             text,
  a_verifier         boolean,
  actif              boolean
);

create index if not exists piece_famille_idx on public.piece (famille_code);

-- 2a. Pièces STANDARD de l'étagère atelier (verbatim, 15 lignes attendues).
insert into public.piece (code, famille_code, libelle, types_vehicule, source, actif)
select ap.code, ac.code, ap.nom, ap.types_vehicule, 'atelier_pieces', true
from public.atelier_pieces ap
join public.atelier_categories ac on ac.id = ap.categorie_id
where ap.proprietaire_id is null
on conflict (code) do nothing;

-- 2b. Pièces référencées par les PANNES SOS (verbatim sos_pannes).
--     a_verifier = true : la nomenclature UPPERCASE diverge de l'atelier
--     (constat R0) — à rapprocher par l'admin, aucun inventaire de notre part.
insert into public.piece (code, libelle, source, a_verifier, actif)
select distinct sp.piece_code, sp.piece_libelle, 'sos_pannes', true, true
from public.sos_pannes sp
where sp.piece_code is not null
on conflict (code) do nothing;

-- -----------------------------------------------------------------------------
-- 3. panne_piece — lien panne ↔ pièce, déduit automatiquement de sos_pannes.
-- -----------------------------------------------------------------------------
create table if not exists public.panne_piece (
  panne_code text not null references public.sos_pannes (code)
             on delete cascade,
  piece_id   uuid not null references public.piece (id)
             on delete cascade,
  primary key (panne_code, piece_id)
);

create index if not exists panne_piece_piece_idx on public.panne_piece (piece_id);

insert into public.panne_piece (panne_code, piece_id)
select sp.code, pi.id
from public.sos_pannes sp
join public.piece pi on pi.code = sp.piece_code
where sp.piece_code is not null
on conflict (panne_code, piece_id) do nothing;

-- -----------------------------------------------------------------------------
-- 4. Extension additive de sos_pannes (traçabilité).
-- -----------------------------------------------------------------------------
alter table public.sos_pannes add column if not exists source text;
alter table public.sos_pannes add column if not exists a_verifier boolean;
alter table public.sos_pannes add column if not exists actif boolean;

-- -----------------------------------------------------------------------------
-- 5. RLS + grants + admin + audit (r4/r6) — même convention que 20261108000001.
-- -----------------------------------------------------------------------------
alter table public.piece_famille enable row level security;
alter table public.piece         enable row level security;
alter table public.panne_piece   enable row level security;

revoke all on public.piece_famille from anon, public;
revoke all on public.piece         from anon, public;
revoke all on public.panne_piece   from anon, public;
grant select on public.piece_famille to authenticated;
grant select on public.piece         to authenticated;
grant select on public.panne_piece   to authenticated;
grant insert, update, delete on public.piece_famille to authenticated;
grant insert, update, delete on public.piece         to authenticated;
grant insert, update, delete on public.panne_piece   to authenticated;

drop policy if exists piece_famille_lecture on public.piece_famille;
create policy piece_famille_lecture
  on public.piece_famille for select to authenticated using (true);
drop policy if exists piece_famille_admin on public.piece_famille;
create policy piece_famille_admin
  on public.piece_famille for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists piece_lecture on public.piece;
create policy piece_lecture
  on public.piece for select to authenticated using (true);
drop policy if exists piece_admin on public.piece;
create policy piece_admin
  on public.piece for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists panne_piece_lecture on public.panne_piece;
create policy panne_piece_lecture
  on public.panne_piece for select to authenticated using (true);
drop policy if exists panne_piece_admin on public.panne_piece;
create policy panne_piece_admin
  on public.panne_piece for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop trigger if exists trg_piece_famille_audit on public.piece_famille;
create trigger trg_piece_famille_audit
  after insert or update or delete on public.piece_famille
  for each row execute function referentiel_audit();
drop trigger if exists trg_piece_audit on public.piece;
create trigger trg_piece_audit
  after insert or update or delete on public.piece
  for each row execute function referentiel_audit();
drop trigger if exists trg_panne_piece_audit on public.panne_piece;
create trigger trg_panne_piece_audit
  after insert or update or delete on public.panne_piece
  for each row execute function referentiel_audit();

commit;
