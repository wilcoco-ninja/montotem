-- ============================================================================
-- MONTOTEM — 20261108000003 : RÉFÉRENTIEL MÉTIERS & COMPÉTENCES (phase R1)
-- ============================================================================
-- Issue de l'audit R0 : les métiers vivent dans la contrainte
-- providers.provider_kind (F-24, 10 codes) et les libellés français dans le
-- trigger provider_kind_from_metier / sync_provider_sos_profile (F-22, F-23).
-- Cette migration crée metier + competence_metier en extrayant VERBATIM ces
-- données existantes. sos_panne_competences EXISTE déjà : on l'étend, on ne
-- la duplique pas.
--
-- Libellés serveur intouchables ('Zémidjan', 'Tricycle Passagers',
-- 'Tricycle Fret') : repris tels quels. code_nomenclature_bj = NULL (aucune
-- nomenclature BJ existante dans le dépôt — zéro invention).
-- ============================================================================

begin;

set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. metier — les 10 kinds du trigger des métiers (verbatim F-24 + libellés
--    verbatim sync_provider_sos_profile F-22/F-23 + F-24).
-- -----------------------------------------------------------------------------
create table if not exists public.metier (
  code                 text primary key check (code ~ '^[a-z0-9_]+$'),
  libelle              text not null,
  code_nomenclature_bj text,
  source               text,
  a_verifier           boolean,
  actif                boolean
);

insert into public.metier (code, libelle, source, actif) values
  ('zemidjan',            'Zémidjan',                  'providers.provider_kind (F-24)', true),
  ('tricycle_passenger',  'Tricycle Passagers',        'providers.provider_kind (F-24)', true),
  ('tricycle_fret',       'Tricycle Fret',             'providers.provider_kind (F-24)', true),
  ('mecanicien',          'Mécanicien',                'sync_provider_sos_profile (F-22)', true),
  ('vulcanisateur',       'Vulcanisateur pneu',        'sync_provider_sos_profile (F-22)', true),
  ('electricien',         'Électricien auto & moto',   'sync_provider_sos_profile (F-22)', true),
  ('garage',              'Service garage',            'sync_provider_sos_profile (F-22)', true),
  ('station',             'Vendeur de carburant',      'sync_provider_sos_profile (F-22)', true),
  ('remorquage',          'Dépanneuse / Remorquage',   'sync_provider_sos_profile (F-22)', true),
  ('lavage',              'Lavage auto & moto',        'providers.provider_kind (F-24)', true)
on conflict (code) do nothing;

-- -----------------------------------------------------------------------------
-- 2. Rattrapage des compétences ajoutées par les scripts manuels F-22/F-23 :
--    en base FRAÎCHE (ci.yml, supabase db reset) seules les 13 compétences de
--    20260415000001 existent ; l'insertion de competence_metier ci-dessous
--    référence 6 codes supplémentaires (SQLSTATE 23503 sinon). Insertion
--    verbatim, idempotente (no-op si F-22/F-23 déjà passés).
-- -----------------------------------------------------------------------------
insert into sos_competences (code, libelle) values
  ('LIVRAISON_CARBURANT', 'Livraison de carburant express (panne sèche)'),
  ('SOUDURE_CHASSIS',     'Soudeur / réparation châssis & benne (tricycles)'),
  ('DIAG_ELECTRONIQUE',   'Mécatronicien : diagnostic électronique OBD2 / ECU'),
  ('INJECTION_DIESEL',    'Diéséliste : pompes & injecteurs haute pression'),
  ('HYDRAULIQUE_PL',      'Hydraulicien PL : vérins, flexibles, bennes, hayons'),
  ('CARROSSERIE_TOLE',    'Tôlier-peintre : carrosserie & peinture')
on conflict (code) do update set libelle = excluded.libelle;

-- -----------------------------------------------------------------------------
-- 3. competence_metier — correspondance métier ↔ compétence SOS, extraite
--    VERBATIM des dérivations existantes (F-22 puis F-23). Les métiers
--    experts reprennent la famille 'garage' (provider_kind_from_metier, F-23) ;
--    le libellé exact d'origine est conservé dans metier_libelle.
-- -----------------------------------------------------------------------------
create table if not exists public.competence_metier (
  metier_code       text not null references public.metier (code)
                    on delete cascade,
  competence_code   text not null references public.sos_competences (code)
                    on delete cascade,
  metier_libelle    text,
  source            text,
  a_verifier        boolean,
  actif             boolean,
  primary key (metier_code, competence_code)
);

create index if not exists competence_metier_competence_idx
  on public.competence_metier (competence_code);

insert into public.competence_metier (metier_code, competence_code, metier_libelle, source, actif)
select m.metier_code, s.skill_code, m.metier_libelle, 'sync_provider_sos_profile (F-22/F-23)', true
from (values
  ('mecanicien',     'Mécanicien',               array['MECANIQUE_MOTO','MECANIQUE_VL']),
  ('garage',         'Service garage',           array['MECANIQUE_MOTO','MECANIQUE_VL']),
  ('vulcanisateur',  'Vulcanisateur pneu',       array['PNEU_MOTO','PNEU_VL']),
  ('electricien',    'Électricien auto & moto',  array['ELEC_AUTO','ELEC_VEHICULE_HAB','SWAP_BATTERIE']),
  ('remorquage',     'Dépanneuse / Remorquage',  array['REMORQUAGE_VL','REMORQUAGE_PL']),
  ('station',        'Vendeur de carburant',     array['LIVRAISON_CARBURANT']),
  ('garage',         'Soudeur / Châssis',        array['SOUDURE_CHASSIS','MECANIQUE_MOTO']),
  ('garage',         'Mécatronicien (diagnostic auto)',
                                                 array['DIAG_ELECTRONIQUE','ELEC_AUTO','ELEC_VEHICULE_HAB']),
  ('garage',         'Diéséliste (injection)',   array['INJECTION_DIESEL','MECANIQUE_VL']),
  ('garage',         'Tôlier-Peintre',           array['CARROSSERIE_TOLE']),
  ('garage',         'Hydraulicien PL',          array['HYDRAULIQUE_PL','MECA_LOURDE_PL'])
) as m(metier_code, metier_libelle, skills)
cross join lateral unnest(m.skills) as s(skill_code)
on conflict (metier_code, competence_code) do nothing;

-- -----------------------------------------------------------------------------
-- 4. Extension additive de sos_competences (traçabilité).
-- -----------------------------------------------------------------------------
alter table public.sos_competences add column if not exists source text;
alter table public.sos_competences add column if not exists a_verifier boolean;
alter table public.sos_competences add column if not exists actif boolean;

-- -----------------------------------------------------------------------------
-- 5. RLS + grants + admin + audit (r4/r6).
-- -----------------------------------------------------------------------------
alter table public.metier            enable row level security;
alter table public.competence_metier enable row level security;

revoke all on public.metier            from anon, public;
revoke all on public.competence_metier from anon, public;
grant select on public.metier            to authenticated;
grant select on public.competence_metier to authenticated;
grant insert, update, delete on public.metier            to authenticated;
grant insert, update, delete on public.competence_metier to authenticated;

drop policy if exists metier_lecture on public.metier;
create policy metier_lecture
  on public.metier for select to authenticated using (true);
drop policy if exists metier_admin on public.metier;
create policy metier_admin
  on public.metier for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists competence_metier_lecture on public.competence_metier;
create policy competence_metier_lecture
  on public.competence_metier for select to authenticated using (true);
drop policy if exists competence_metier_admin on public.competence_metier;
create policy competence_metier_admin
  on public.competence_metier for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop trigger if exists trg_metier_audit on public.metier;
create trigger trg_metier_audit
  after insert or update or delete on public.metier
  for each row execute function referentiel_audit();
drop trigger if exists trg_competence_metier_audit on public.competence_metier;
create trigger trg_competence_metier_audit
  after insert or update or delete on public.competence_metier
  for each row execute function referentiel_audit();

commit;
