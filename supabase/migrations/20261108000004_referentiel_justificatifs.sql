-- ============================================================================
-- MONTOTEM — 20261108000004 : RÉFÉRENTIEL JUSTIFICATIFS (phase R1)
-- ============================================================================
-- Types de justificatifs (diplômes, certificats, habilitations, CIN…).
-- TABLE SANS SEED : aucun référentiel de justificatifs n'existe dans le dépôt
-- (constat R0 — « Diplômes : RIEN n'existe ») et la règle 15 interdit
-- d'inventer la liste. Alimentation future par l'admin (écriture auditée).
--
-- Colonnes : pays et source_url (nullable, demandées en R1) + traçabilité.
-- Lecture : authenticated SEULEMENT (point 4 de la R1) ; écriture admin
-- seulement (convention sos/09) + audit (r6). Aucun bucket créé : les fichiers
-- continuent de suivre la convention F-29 (bucket privé documents, chemins
-- courts, URL signées 15 min).
-- ============================================================================

begin;

set local search_path = public, extensions;

create table if not exists public.justificatif_type (
  code       text primary key check (code ~ '^[a-z0-9_]+$'),
  libelle    text not null,
  pays       text,
  source_url text,
  source     text,
  a_verifier boolean,
  actif      boolean
);

alter table public.justificatif_type enable row level security;

revoke all on public.justificatif_type from anon, public;
grant select on public.justificatif_type to authenticated;
grant insert, update, delete on public.justificatif_type to authenticated;

drop policy if exists justificatif_type_lecture on public.justificatif_type;
create policy justificatif_type_lecture
  on public.justificatif_type for select to authenticated using (true);
drop policy if exists justificatif_type_admin on public.justificatif_type;
create policy justificatif_type_admin
  on public.justificatif_type for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop trigger if exists trg_justificatif_type_audit on public.justificatif_type;
create trigger trg_justificatif_type_audit
  after insert or update or delete on public.justificatif_type
  for each row execute function referentiel_audit();

commit;
