-- ============================================================================
-- MONTOTEM — 20261108000001 : RÉFÉRENTIEL VÉHICULES (phase R1)
-- ============================================================================
-- Issue de l'audit R0 (rapport validé) : unifier les 3 taxonomies de véhicules
-- (sos_vehicules 14 codes UPPERCASE, providers.vehicle_types 5 codes
-- lowercase, missions.vehicle_type 5 codes) SANS dupliquer l'existant :
--   - on ÉTEND sos_vehicules (colonne d'alias additive) ;
--   - on crée vehicule_type / vehicule_marque / vehicule_modele (manquants).
--
-- Conformité aux règles de changement sûr :
--   r1 : migrations additives uniquement (create table if not exists,
--        add column if not exists, on conflict do nothing) ;
--   r2 : numérotation continue (précédente : 20261107000002) ;
--   r4 : RLS dès la création, écriture admin uniquement (convention sos/09 :
--        policy is_admin) — tests positifs ET négatifs §10 ;
--   r5 : tests SQL en transaction ROLLBACK ;
--   r6 : tout write admin sur le référentiel est journalisé dans
--        admin_audit_log via déclencheurs additifs (les politiques sos/09
--        autorisaient déjà l'écriture directe admin sans audit) ;
--   r15 : seeds EXTRAITS VERBATIM de l'existant — aucune marque, aucun prix,
--        aucune durée inventés (choix utilisateur « Extraire de l'existant »).
-- ============================================================================

begin;

set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. Déclencheur d'audit partagé (r6) — additif, pour tout le référentiel.
--    Les tables sos_* récurrentes (sos/09) autorisaient l'écriture directe
--    admin SANS trace : ce déclencheur comble le trou, sans rien casser.
-- -----------------------------------------------------------------------------
create or replace function public.referentiel_audit()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_cible text;
  v_row   jsonb;
begin
  v_row := coalesce(to_jsonb(new), to_jsonb(old));
  v_cible := coalesce(
    v_row ->> 'code',
    v_row ->> 'panne_code',
    v_row ->> 'id',
    v_row ->> 'provider_id',
    ''
  );
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    auth.uid(),
    'referentiel_' || tg_table_name || '_' || lower(tg_op),
    v_cible,
    jsonb_build_object('op', tg_op, 'ligne', v_row)
  );
  return coalesce(new, old);
end;
$func$;

revoke all on function public.referentiel_audit() from public, anon;
grant execute on function public.referentiel_audit() to authenticated;

-- Déclencheurs additifs sur les référentiels SOS EXISTANTS (écriture admin
-- directe déjà permise par sos/09 → désormais auditée, r6).
drop trigger if exists trg_sos_referentiel_audit on sos_niveaux_securite;
create trigger trg_sos_referentiel_audit
  after insert or update or delete on sos_niveaux_securite
  for each row execute function referentiel_audit();
drop trigger if exists trg_sos_referentiel_audit on sos_vehicules;
create trigger trg_sos_referentiel_audit
  after insert or update or delete on sos_vehicules
  for each row execute function referentiel_audit();
drop trigger if exists trg_sos_referentiel_audit on sos_habilitations;
create trigger trg_sos_referentiel_audit
  after insert or update or delete on sos_habilitations
  for each row execute function referentiel_audit();
drop trigger if exists trg_sos_referentiel_audit on sos_competences;
create trigger trg_sos_referentiel_audit
  after insert or update or delete on sos_competences
  for each row execute function referentiel_audit();
drop trigger if exists trg_sos_referentiel_audit on sos_services;
create trigger trg_sos_referentiel_audit
  after insert or update or delete on sos_services
  for each row execute function referentiel_audit();
drop trigger if exists trg_sos_referentiel_audit on sos_pannes;
create trigger trg_sos_referentiel_audit
  after insert or update or delete on sos_pannes
  for each row execute function referentiel_audit();
drop trigger if exists trg_sos_referentiel_audit on sos_panne_vehicules;
create trigger trg_sos_referentiel_audit
  after insert or update or delete on sos_panne_vehicules
  for each row execute function referentiel_audit();
drop trigger if exists trg_sos_referentiel_audit on sos_panne_competences;
create trigger trg_sos_referentiel_audit
  after insert or update or delete on sos_panne_competences
  for each row execute function referentiel_audit();
drop trigger if exists trg_sos_referentiel_audit on sos_panne_services;
create trigger trg_sos_referentiel_audit
  after insert or update or delete on sos_panne_services
  for each row execute function referentiel_audit();

-- -----------------------------------------------------------------------------
-- 2. vehicule_type — les 6 codes lowercase de l'existant
--    (providers.vehicle_types + missions.vehicle_type + atelier_pieces).
--    Libellés verbatim : kVehicules ('Moto','Voiture','Camion'),
--    kLabelsTypesVehicule ('Kloboto','Électrique'), sos_vehicules ('Bus').
-- -----------------------------------------------------------------------------
create table if not exists public.vehicule_type (
  code       text primary key check (code ~ '^[a-z0-9_]+$'),
  libelle    text not null,
  detail     text not null default '',
  ordre      integer not null default 0,
  source     text,
  a_verifier boolean,
  actif      boolean
);

insert into public.vehicule_type (code, libelle, detail, ordre, source, actif) values
  ('moto',       'Moto',       'Deux roues (thermique et électrique)', 10,
   'providers.vehicle_types', true),
  ('tricycle',   'Kloboto',    'Tricycle passagers et fret',           20,
   'providers.vehicle_types', true),
  ('voiture',    'Voiture',    'Voitures et utilitaires légers',       30,
   'providers.vehicle_types', true),
  ('bus',        'Bus',        'Minibus et bus de transport',          40,
   'missions.vehicle_type',   true),
  ('camion',     'Camion',     'Poids lourds',                         50,
   'providers.vehicle_types', true),
  ('electrique', 'Électrique', 'Véhicules électriques',                60,
   'atelier_pieces.types_vehicule', true)
on conflict (code) do nothing;

-- -----------------------------------------------------------------------------
-- 3. vehicule_marque / vehicule_modele — tables SANS seed : rien n'existe
--    encore dans le dépôt, zéro invention (r15). Alimentation future par
--    l'admin (écriture auditée via déclencheur).
-- -----------------------------------------------------------------------------
create table if not exists public.vehicule_marque (
  code       text primary key check (code ~ '^[a-z0-9_]+$'),
  libelle    text not null,
  pays       text,
  source     text,
  a_verifier boolean,
  actif      boolean
);

create table if not exists public.vehicule_modele (
  code       text primary key check (code ~ '^[a-z0-9_]+$'),
  marque_code text not null references public.vehicule_marque (code)
             on delete cascade,
  libelle    text not null,
  source     text,
  a_verifier boolean,
  actif      boolean
);

create index if not exists vehicule_modele_marque_idx
  on public.vehicule_modele (marque_code);

-- -----------------------------------------------------------------------------
-- 4. ÉTENSION additive de sos_vehicules : alias vers vehicule_type
--    (reverse VERBATIM de la dérivation existante sos_categories_from_types,
--    F-22) + colonnes de traçabilité.
-- -----------------------------------------------------------------------------
alter table public.sos_vehicules
  add column if not exists vehicule_type_code text
    references public.vehicule_type (code);
alter table public.sos_vehicules
  add column if not exists source text;
alter table public.sos_vehicules
  add column if not exists a_verifier boolean;
alter table public.sos_vehicules
  add column if not exists actif boolean;

update public.sos_vehicules v
   set vehicule_type_code = m.ty
from (values
  ('moto',     array['ZEM_MOTO','SCOOTER_THERM','E_MOTO','E_SCOOTER']),
  ('tricycle', array['CLOBOTO_PAX','KLOBOTO_FRET']),
  ('voiture',  array['CAR_THERM','E_CAR','UTILITAIRE_VAN']),
  ('bus',      array['MINIBUS','BUS_TRANSPORT']),
  ('camion',   array['CAMION_6_ROUES','CAMION_10_ROUES','SEMI_REMORQUE'])
) as m(ty, cats)
where v.code = any (m.cats);

-- -----------------------------------------------------------------------------
-- 5. RLS dès la création (r4) : lecture authenticated (tables internes,
--    le client continue de lire sos_vehicules en anon), écriture admin
--    seulement (convention sos/09 : policy is_admin) + audit (r6).
-- -----------------------------------------------------------------------------
alter table public.vehicule_type   enable row level security;
alter table public.vehicule_marque enable row level security;
alter table public.vehicule_modele enable row level security;

revoke all on public.vehicule_type   from anon, public;
revoke all on public.vehicule_marque from anon, public;
revoke all on public.vehicule_modele from anon, public;
grant select on public.vehicule_type   to authenticated;
grant select on public.vehicule_marque to authenticated;
grant select on public.vehicule_modele to authenticated;
grant insert, update, delete on public.vehicule_type   to authenticated;
grant insert, update, delete on public.vehicule_marque to authenticated;
grant insert, update, delete on public.vehicule_modele to authenticated;

drop policy if exists vehicule_type_lecture on public.vehicule_type;
create policy vehicule_type_lecture
  on public.vehicule_type for select to authenticated using (true);
drop policy if exists vehicule_type_admin on public.vehicule_type;
create policy vehicule_type_admin
  on public.vehicule_type for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists vehicule_marque_lecture on public.vehicule_marque;
create policy vehicule_marque_lecture
  on public.vehicule_marque for select to authenticated using (true);
drop policy if exists vehicule_marque_admin on public.vehicule_marque;
create policy vehicule_marque_admin
  on public.vehicule_marque for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists vehicule_modele_lecture on public.vehicule_modele;
create policy vehicule_modele_lecture
  on public.vehicule_modele for select to authenticated using (true);
drop policy if exists vehicule_modele_admin on public.vehicule_modele;
create policy vehicule_modele_admin
  on public.vehicule_modele for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- Audit (r6) sur les nouvelles tables.
drop trigger if exists trg_vehicule_type_audit on public.vehicule_type;
create trigger trg_vehicule_type_audit
  after insert or update or delete on public.vehicule_type
  for each row execute function referentiel_audit();
drop trigger if exists trg_vehicule_marque_audit on public.vehicule_marque;
create trigger trg_vehicule_marque_audit
  after insert or update or delete on public.vehicule_marque
  for each row execute function referentiel_audit();
drop trigger if exists trg_vehicule_modele_audit on public.vehicule_modele;
create trigger trg_vehicule_modele_audit
  after insert or update or delete on public.vehicule_modele
  for each row execute function referentiel_audit();

commit;
