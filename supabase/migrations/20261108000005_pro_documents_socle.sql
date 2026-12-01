-- ============================================================================
-- MONTOTEM — 20261108000005 : PROFIL PRO — DOCUMENTS & COMPÉTENCES (socle R2)
-- ============================================================================
-- Derrière le flag app_config 'pro.documents.enabled' (0 = DÉSACTIVÉ par
-- défaut, lu CÔTÉ SERVEUR par chaque RPC — règle 7).
--
-- Contenu :
--   1. Flag + configuration lue dans app_config (taille max, nb de fichiers —
--      JAMAIS codées en dur ; valeurs proposées : 10 Mo / 10 fichiers).
--   2. Tables pro_metier, pro_competence, pro_document, pro_test_pratique,
--      proposition_referentiel — RLS dès la création (r4), AUCUNE écriture
--      directe (tout passe par les RPC de 20261108000006).
--   3. Bucket privé 'pro-documents' (taille + MIME posés sur le bucket) ;
--      SVG/HTML/macros/exécutables exclus par liste blanche.
--   4. Politiques de stockage : premier dossier du chemin = auth.uid()
--      (patron 051) ; admin en lecture.
--   5. Extension additive sos_pannes.niveau_securite_requis (1..3, défaut 1)
--      pour la règle de compatibilité pro_compatible_panne.
--
-- r1 : additif ; r2 : numérotation continue ; r3 : RPC security definer
-- (migration 06) ; r5 : tests §11 ; r6 : audit dans chaque RPC ; r15 : aucune
-- liste de types de justificatifs inventée (justificatif_type reste à
-- alimenter par l'admin, cf. R1).
-- ============================================================================

begin;

set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. Flag + configuration (règle 7 : kill switch DÉSACTIVÉ par défaut)
-- -----------------------------------------------------------------------------
insert into public.app_config (key, value_int, note) values
  ('pro.documents.enabled', 0,
   'Documents et compétences du profil pro (0 = désactivé)'),
  ('pro_documents_taille_max_octets', 10485760,
   'Taille maximale d''un document pro — PROPOSÉ à valider (10 Mo)'),
  ('pro_documents_max_par_metier', 10,
   'Nombre maximal de documents par prestataire — PROPOSÉ à valider')
on conflict (key) do nothing;

create or replace function public.pro_documents_flag()
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select coalesce((
    select c.value_int from public.app_config c
    where c.key = 'pro.documents.enabled'
  ), 0) = 1;
$func$;

create or replace function public.pro_documents_taille_max()
returns integer
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select coalesce((
    select c.value_int from public.app_config c
    where c.key = 'pro_documents_taille_max_octets'
  ), 10485760);
$func$;

create or replace function public.pro_documents_max_fichiers()
returns integer
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select coalesce((
    select c.value_int from public.app_config c
    where c.key = 'pro_documents_max_par_metier'
  ), 10);
$func$;

-- -----------------------------------------------------------------------------
-- 2. Tables
-- -----------------------------------------------------------------------------

-- Métiers déclarés par le prestataire (le référentiel `metier` fait foi).
create table if not exists public.pro_metier (
  provider_id  uuid not null references public.providers (id) on delete cascade,
  metier_code  text not null references public.metier (code) on delete cascade,
  statut       text not null default 'declare'
               check (statut in ('declare', 'valide', 'refuse')),
  updated_at   timestamptz not null default now(),
  primary key (provider_id, metier_code)
);

-- Compétences déclarées : niveau (1, 2, 3), distinction déclaré / validé.
-- source = d'où vient la déclaration (jamais de fichier ici).
create table if not exists public.pro_competence (
  provider_id     uuid not null references public.providers (id) on delete cascade,
  competence_code text not null references public.sos_competences (code)
                  on delete cascade,
  niveau_declare  smallint not null check (niveau_declare between 1 and 3),
  niveau_valide   smallint check (niveau_valide between 1 and 3),
  source          text check (source in
                    ('diplome', 'attestation', 'test', 'references', 'mission')),
  valide_par      uuid references public.profiles (id) on delete set null,
  valide_le       timestamptz,
  updated_at      timestamptz not null default now(),
  primary key (provider_id, competence_code)
);

-- Documents : chemin court (convention F-29 : premier dossier = auth.uid(),
-- URL signées courtes à la demande). Idempotence par client_request_id.
create table if not exists public.pro_document (
  id                uuid primary key default gen_random_uuid(),
  provider_id       uuid not null references public.providers (id)
                    on delete cascade,
  type_code         text not null references public.justificatif_type (code),
  fichier_path      text not null,
  mime              text not null,
  taille            integer not null check (taille > 0),
  statut            text not null default 'soumis'
                    check (statut in
                      ('soumis', 'en_verification', 'valide', 'refuse',
                       'expire')),
  verifie_par       uuid references public.profiles (id) on delete set null,
  verifie_le        timestamptz,
  expire_le         timestamptz,
  motif_refus       text,
  client_request_id text not null,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  unique (provider_id, client_request_id)
);

create index if not exists pro_document_provider_idx
  on public.pro_document (provider_id, statut);

-- Tests pratiques enregistrés (ou demandés) par métier.
create table if not exists public.pro_test_pratique (
  id             uuid primary key default gen_random_uuid(),
  provider_id    uuid not null references public.providers (id) on delete cascade,
  metier_code    text not null references public.metier (code) on delete cascade,
  grille         jsonb,
  note           integer,
  duree_secondes integer,
  evaluateur     uuid references public.profiles (id) on delete set null,
  date           timestamptz not null default now(),
  -- colonne additive : la demande précède le test enregistré.
  statut         text not null default 'demande'
                 check (statut in ('demande', 'planifie', 'passe', 'valide', 'refuse')),
  created_at     timestamptz not null default now()
);

create index if not exists pro_test_pratique_provider_idx
  on public.pro_test_pratique (provider_id, metier_code);

-- Propositions de référentiel par les pros (« l'IA propose, l'humain décide »,
-- appliqué au produit : le pro propose, l'admin décide).
create table if not exists public.proposition_referentiel (
  id          uuid primary key default gen_random_uuid(),
  type        text not null check (type in
                ('metier', 'competence', 'diplome', 'vehicule')),
  libelle     text not null check (length(btrim(libelle)) between 2 and 120),
  description text not null default '',
  propose_par uuid not null references public.profiles (id) on delete cascade,
  statut      text not null default 'en_attente'
              check (statut in ('en_attente', 'acceptee', 'refusee')),
  traitee_par uuid references public.profiles (id) on delete set null,
  traitee_le  timestamptz,
  motif_refus text,
  created_at  timestamptz not null default now()
);

create index if not exists proposition_referentiel_statut_idx
  on public.proposition_referentiel (statut, created_at);

-- -----------------------------------------------------------------------------
-- 3. RLS dès la création (r4) : lecture = propriétaire ou admin, écriture
--    DIRECTE impossible (aucune policy d'écriture + revoke) → RPC only (r3).
-- -----------------------------------------------------------------------------
alter table public.pro_metier                enable row level security;
alter table public.pro_competence            enable row level security;
alter table public.pro_document              enable row level security;
alter table public.pro_test_pratique         enable row level security;
alter table public.proposition_referentiel   enable row level security;

revoke all on public.pro_metier              from anon, public;
revoke all on public.pro_competence          from anon, public;
revoke all on public.pro_document            from anon, public;
revoke all on public.pro_test_pratique       from anon, public;
revoke all on public.proposition_referentiel from anon, public;
grant select on public.pro_metier              to authenticated;
grant select on public.pro_competence          to authenticated;
grant select on public.pro_document            to authenticated;
grant select on public.pro_test_pratique       to authenticated;
grant select on public.proposition_referentiel to authenticated;

drop policy if exists pro_metier_lecture on public.pro_metier;
create policy pro_metier_lecture on public.pro_metier
  for select to authenticated
  using (provider_id = auth.uid() or public.is_admin());

drop policy if exists pro_competence_lecture on public.pro_competence;
create policy pro_competence_lecture on public.pro_competence
  for select to authenticated
  using (provider_id = auth.uid() or public.is_admin());

drop policy if exists pro_document_lecture on public.pro_document;
create policy pro_document_lecture on public.pro_document
  for select to authenticated
  using (provider_id = auth.uid() or public.is_admin());

drop policy if exists pro_test_pratique_lecture on public.pro_test_pratique;
create policy pro_test_pratique_lecture on public.pro_test_pratique
  for select to authenticated
  using (provider_id = auth.uid() or public.is_admin());

drop policy if exists proposition_referentiel_lecture
  on public.proposition_referentiel;
create policy proposition_referentiel_lecture
  on public.proposition_referentiel for select to authenticated
  using (propose_par = auth.uid() or public.is_admin());

-- -----------------------------------------------------------------------------
-- 4. Bucket privé 'pro-documents' + politiques de stockage.
--    Liste blanche MIME : JPEG, PNG, WebP, PDF, DOC, DOCX, TXT.
--    Exclus de fait : SVG, HTML, macros (docm/xlsm), exécutables.
--    La taille limite vient d'app_config (jamais codée en dur).
-- -----------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
select
  'pro-documents', 'pro-documents', false,
  public.pro_documents_taille_max(),
  array[
    'image/jpeg', 'image/png', 'image/webp', 'application/pdf',
    'application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'text/plain'
  ]::text[]
where not exists (select 1 from storage.buckets where id = 'pro-documents');

-- Si le bucket existait déjà SANS limites, on les pose (idempotent).
update storage.buckets
   set file_size_limit = coalesce(file_size_limit, public.pro_documents_taille_max()),
       allowed_mime_types = coalesce(allowed_mime_types, array[
         'image/jpeg', 'image/png', 'image/webp', 'application/pdf',
         'application/msword',
         'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
         'text/plain'
       ]::text[])
 where id = 'pro-documents';

-- Premier dossier du chemin = auth.uid() du prestataire (patron 051).
drop policy if exists storage_pro_documents_select on storage.objects;
create policy storage_pro_documents_select on storage.objects
  for select to authenticated
  using (bucket_id = 'pro-documents'
         and ((storage.foldername(name))[1] = auth.uid()::text
              or public.is_admin()));

drop policy if exists storage_pro_documents_insert on storage.objects;
create policy storage_pro_documents_insert on storage.objects
  for insert to authenticated
  with check (bucket_id = 'pro-documents'
              and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists storage_pro_documents_update on storage.objects;
create policy storage_pro_documents_update on storage.objects
  for update to authenticated
  using (bucket_id = 'pro-documents'
         and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'pro-documents'
              and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists storage_pro_documents_delete on storage.objects;
create policy storage_pro_documents_delete on storage.objects
  for delete to authenticated
  using (bucket_id = 'pro-documents'
         and (storage.foldername(name))[1] = auth.uid()::text);

-- -----------------------------------------------------------------------------
-- 5. sos_pannes.niveau_securite_requis (additif) — règle de compatibilité
--    R2 point 7. Défaut 1 (= 'OK', le plus prudent pour l'existant) : la
--    montée en niveau des pannes existantes reste À VALIDER par l'admin
--    (aucune donnée existante ne la définit — zéro invention).
-- -----------------------------------------------------------------------------
alter table public.sos_pannes
  add column if not exists niveau_securite_requis smallint
    not null default 1 check (niveau_securite_requis between 1 and 3);

commit;
