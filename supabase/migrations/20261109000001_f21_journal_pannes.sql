-- ============================================================================
-- 20261109000001 — PANNES TRANSMISSION + JOURNAL DES PANNES (conversion F-21)
-- ============================================================================
-- Conversion versionnée de supabase/scripts/F-21_pannes_transmission_journal.sql,
-- à l'exception de la RPC sos_demander_intervention déjà versionnée et corrigée
-- par 20260416000001_sos_cycle_complet.sql (colonne description incluse).
-- Contenu : pannes COURROIE_CASSEE / CHAINE_CASSEE + matrice panne↔véhicule,
-- journal sos_pannes_journal (RLS admin) et RPC sos_journaliser_panne (appelée
-- par l'app, lib/features/sos/data/sos_service.dart). Place : APRÈS la
-- reconstruction du référentiel r6 (20261108000001). Idempotent.
-- ============================================================================

begin;

-- 1. Nouvelles pannes (référentiel)
-- ---------------------------------------------------------------------------
insert into sos_pannes (code, libelle, description, main_oeuvre_fcfa,
                        piece_obligatoire, piece_code, piece_libelle, position)
values
  ('COURROIE_CASSEE', 'Courroie de scooter cassée (scooter : juste accélérer)',
   'Transmission variateur-courroie : remplacement sur place.', 3500, true,
   'COURROIE_SCOOTER', 'Courroie de transmission scooter', 45),
  ('CHAINE_CASSEE', 'Chaîne cassée (moto à vitesses)',
   'Kit chaîne : dérivation ou remplacement sur place.', 4000, true,
   'KIT_CHAINE_MOTO', 'Kit chaîne moto (chaîne + pignons)', 46)
on conflict (code) do update
  set libelle           = excluded.libelle,
      description       = excluded.description,
      main_oeuvre_fcfa  = excluded.main_oeuvre_fcfa,
      piece_obligatoire = excluded.piece_obligatoire,
      piece_code        = excluded.piece_code,
      piece_libelle     = excluded.piece_libelle,
      position          = excluded.position;

-- ---------------------------------------------------------------------------
-- 2. Matrice panne ↔ véhicule (uniquement les nouvelles paires)
-- ---------------------------------------------------------------------------
insert into sos_panne_vehicules (panne_code, vehicule_code)
values
  ('COURROIE_CASSEE', 'SCOOTER_THERM'),
  ('CHAINE_CASSEE',   'ZEM_MOTO'),
  ('CHAINE_CASSEE',   'CLOBOTO_PAX'),
  ('CHAINE_CASSEE',   'KLOBOTO_FRET')
on conflict (panne_code, vehicule_code) do nothing;

-- ---------------------------------------------------------------------------
-- 3. Description libre sur les interventions SOS
-- ---------------------------------------------------------------------------
alter table sos_interventions
  add column if not exists description text;


-- ---------------------------------------------------------------------------
create table if not exists sos_pannes_journal (
  id            uuid primary key default gen_random_uuid(),
  client_id     uuid references profiles (id) on delete set null,
  vehicule_code text not null,
  panne_code    text not null,
  description   text,
  gps_lat       double precision check (gps_lat is null or gps_lat between -90 and 90),
  gps_lng       double precision check (gps_lng is null or gps_lng between -180 and 180),
  created_at    timestamptz not null default now()
);

-- Statistiques de diagnostic rapide : pannes les plus fréquentes récentes.
create index if not exists sos_pannes_journal_panne_idx
  on sos_pannes_journal (panne_code, created_at desc);
create index if not exists sos_pannes_journal_vehicule_idx
  on sos_pannes_journal (vehicule_code, created_at desc);

alter table sos_pannes_journal enable row level security;

-- Lecture réservée aux administrateurs (poste de travail admin).
drop policy if exists sos_pannes_journal_read_admin on sos_pannes_journal;
create policy sos_pannes_journal_read_admin
  on sos_pannes_journal for select
  using (public.is_admin());

-- RPC de journalisation : chaque usager enregistre SA panne uniquement.
create or replace function sos_journaliser_panne(
  p_vehicule    text,
  p_panne       text,
  p_description text default null,
  p_lat         double precision default null,
  p_lng         double precision default null
) returns void
language sql
volatile
security definer
set search_path = public
as $func$
  insert into sos_pannes_journal (
    client_id, vehicule_code, panne_code, description, gps_lat, gps_lng
  ) values (
    auth.uid(),
    upper(btrim(p_vehicule)),
    upper(btrim(p_panne)),
    nullif(btrim(coalesce(p_description, '')), ''),
    p_lat,
    p_lng
  );
$func$;

revoke all on function sos_journaliser_panne(text, text, text, double precision, double precision)
  from public;
grant execute on function sos_journaliser_panne(text, text, text, double precision, double precision)
  to authenticated;

commit;
