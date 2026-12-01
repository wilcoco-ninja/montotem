-- ============================================================================
-- MONTOTEM — 20261108000006 : PROFIL PRO — RPC (phase R2)
-- ============================================================================
-- Toutes les écritures passent par ces RPC (r3) : security definer,
-- search_path épinglé, revoke public/anon puis grants ciblés, signatures _v1
-- (nouvelles fonctions : pas de _v2 nécessaire), flag 'pro.documents.enabled'
-- lu CÔTÉ SERVEUR (r7), audit admin_audit_log (r6).
--
-- Conventions :
--   - chemin de document : premier dossier = auth.uid() (F-29) ; le MIME
--     déclaré est une DÉCLARATION : l'extension du chemin doit lui
--     correspondre (liste blanche). La vérification des PREMIERS OCTETS
--     nécessite une Edge Function — proposée au rapport, NON implémentée
--     sans accord (r14).
--   - idempotence : unique (provider_id, client_request_id).
--   - les RPC publiques pro_badges / pro_compatible_panne ne renvoient
--     JAMAIS de document, d'identité ni de chemin de fichier.
-- ============================================================================

begin;

set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. RPC PRESTATAIRE (_v1)
-- -----------------------------------------------------------------------------

-- Déclarer un métier (le référentiel `metier` fait foi : rien d'inventé).
create or replace function public.pro_declarer_metier(p_metier_code text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid();
begin
  if not public.pro_documents_flag() then
    raise exception 'La fonctionnalité documents pro est actuellement désactivée';
  end if;
  if v_uid is null then
    raise exception 'Non connecté';
  end if;
  if not exists (select 1 from public.providers pr where pr.id = v_uid) then
    raise exception 'Réservé aux prestataires';
  end if;
  if not exists (select 1 from public.metier m
                 where m.code = p_metier_code
                   and coalesce(m.actif, true)) then
    raise exception 'Métier inconnu ou désactivé';
  end if;

  insert into public.pro_metier (provider_id, metier_code, statut)
  values (v_uid, p_metier_code, 'declare')
  on conflict (provider_id, metier_code) do update
    set statut = 'declare', updated_at = now();

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_declarer_metier', p_metier_code,
          jsonb_build_object('provider_id', v_uid));
end;
$func$;

-- Déclarer une compétence avec son niveau (1, 2, 3) et sa source.
create or replace function public.pro_declarer_competence(
  p_competence_code text,
  p_niveau          smallint,
  p_source          text default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid();
begin
  if not public.pro_documents_flag() then
    raise exception 'La fonctionnalité documents pro est actuellement désactivée';
  end if;
  if v_uid is null then
    raise exception 'Non connecté';
  end if;
  if not exists (select 1 from public.providers pr where pr.id = v_uid) then
    raise exception 'Réservé aux prestataires';
  end if;
  if p_niveau is null or p_niveau not between 1 and 3 then
    raise exception 'Niveau invalide (attendu 1, 2 ou 3)';
  end if;
  if p_source is not null and p_source not in
     ('diplome', 'attestation', 'test', 'references', 'mission') then
    raise exception 'Source invalide (diplome, attestation, test, references, mission)';
  end if;
  if not exists (select 1 from public.sos_competences c
                 where c.code = p_competence_code
                   and coalesce(c.actif, true)) then
    raise exception 'Compétence inconnue ou désactivée';
  end if;

  insert into public.pro_competence
    (provider_id, competence_code, niveau_declare, source)
  values (v_uid, p_competence_code, p_niveau, p_source)
  on conflict (provider_id, competence_code) do update
    set niveau_declare = excluded.niveau_declare,
        source         = coalesce(excluded.source, pro_competence.source),
        updated_at     = now(),
        -- re-déclaration à un autre niveau : la validation admin est
        -- réinitialisée (elle devra être confirmée à nouveau).
        niveau_valide  = case
          when excluded.niveau_declare = pro_competence.niveau_declare
            then pro_competence.niveau_valide
          else null
        end;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_declarer_competence', p_competence_code,
          jsonb_build_object('provider_id', v_uid, 'niveau', p_niveau,
                             'source', p_source));
end;
$func$;

-- Enregistrer un document : chemin dans SON dossier, type connu, MIME de la
-- liste blanche cohérent avec l'extension, taille bornée (config), nombre de
-- fichiers borné (config), idempotence par client_request_id.
create or replace function public.pro_enregistrer_document(
  p_type_code        text,
  p_fichier_path     text,
  p_mime             text,
  p_taille           integer,
  p_client_request_id text
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid       uuid := auth.uid();
  v_ext       text;
  v_mime_attendu text;
  v_id        uuid;
begin
  if not public.pro_documents_flag() then
    raise exception 'La fonctionnalité documents pro est actuellement désactivée';
  end if;
  if v_uid is null then
    raise exception 'Non connecté';
  end if;
  if not exists (select 1 from public.providers pr where pr.id = v_uid) then
    raise exception 'Réservé aux prestataires';
  end if;

  -- Idempotence : même demande client → même document (pas de doublon).
  select d.id into v_id
  from public.pro_document d
  where d.provider_id = v_uid
    and d.client_request_id = p_client_request_id;
  if v_id is not null then
    return v_id;
  end if;

  -- Chemin court : premier dossier = auth.uid(), pas de remontée '..'.
  if p_fichier_path is null
     or length(btrim(p_fichier_path)) not between 3 and 300
     or position('..' in p_fichier_path) > 0
     or coalesce((storage.foldername(p_fichier_path))[1], '')
        <> v_uid::text then
    raise exception 'Chemin invalide : le document doit être dans votre dossier';
  end if;

  -- Type de justificatif connu et actif (référentiel alimenté par l'admin).
  if not exists (select 1 from public.justificatif_type t
                 where t.code = p_type_code and coalesce(t.actif, true)) then
    raise exception 'Type de justificatif inconnu ou désactivé';
  end if;

  -- Liste blanche MIME + cohérence extension ↔ MIME déclaré.
  v_ext := lower(split_part(p_fichier_path, '.', length(p_fichier_path)
             - length(replace(p_fichier_path, '.', '')) + 1));
  v_mime_attendu := case v_ext
    when 'jpg'  then 'image/jpeg'
    when 'jpeg' then 'image/jpeg'
    when 'png'  then 'image/png'
    when 'webp' then 'image/webp'
    when 'pdf'  then 'application/pdf'
    when 'doc'  then 'application/msword'
    when 'docx' then 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
    when 'txt'  then 'text/plain'
    else null
  end;
  if v_mime_attendu is null or p_mime is distinct from v_mime_attendu then
    raise exception 'Type de fichier non autorisé (JPEG, PNG, WebP, PDF, DOC, DOCX, TXT uniquement)';
  end if;

  -- Taille : valeur lue dans app_config (jamais codée en dur).
  if p_taille is null or p_taille <= 0
     or p_taille > public.pro_documents_taille_max() then
    raise exception 'Fichier trop grand (limite actuelle : % octets)',
      public.pro_documents_taille_max();
  end if;

  -- Nombre de fichiers : valeur lue dans app_config (jamais codée en dur).
  if (select count(*) from public.pro_document d
      where d.provider_id = v_uid)
       >= public.pro_documents_max_fichiers() then
    raise exception 'Nombre maximal de documents atteint (%)',
      public.pro_documents_max_fichiers();
  end if;

  insert into public.pro_document
    (provider_id, type_code, fichier_path, mime, taille, statut,
     client_request_id)
  values
    (v_uid, p_type_code, p_fichier_path, p_mime, p_taille, 'soumis',
     p_client_request_id)
  returning id into v_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_enregistrer_document', v_id::text,
          jsonb_build_object('provider_id', v_uid, 'type', p_type_code,
                             'mime', p_mime, 'taille', p_taille));
  return v_id;
end;
$func$;

-- Demander un test pratique pour un de ses métiers déclarés.
create or replace function public.pro_demander_test_pratique(p_metier_code text)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid(); v_id uuid;
begin
  if not public.pro_documents_flag() then
    raise exception 'La fonctionnalité documents pro est actuellement désactivée';
  end if;
  if v_uid is null then
    raise exception 'Non connecté';
  end if;
  if not exists (select 1 from public.pro_metier pm
                 where pm.provider_id = v_uid
                   and pm.metier_code = p_metier_code
                   and pm.statut in ('declare', 'valide')) then
    raise exception 'Déclarez d''abord ce métier avant de demander un test';
  end if;

  insert into public.pro_test_pratique (provider_id, metier_code, statut)
  values (v_uid, p_metier_code, 'demande')
  returning id into v_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_demander_test_pratique', v_id::text,
          jsonb_build_object('provider_id', v_uid, 'metier', p_metier_code));
  return v_id;
end;
$func$;

-- Proposer un ajout au référentiel : le pro propose, l'ADMIN décide (r14).
create or replace function public.pro_proposer_referentiel(
  p_type        text,
  p_libelle     text,
  p_description text default ''
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid(); v_id uuid;
begin
  if not public.pro_documents_flag() then
    raise exception 'La fonctionnalité documents pro est actuellement désactivée';
  end if;
  if v_uid is null then
    raise exception 'Non connecté';
  end if;
  if p_type not in ('metier', 'competence', 'diplome', 'vehicule') then
    raise exception 'Type de proposition invalide';
  end if;
  if p_libelle is null or length(btrim(p_libelle)) not between 2 and 120 then
    raise exception 'Libellé invalide (2 à 120 caractères)';
  end if;

  insert into public.proposition_referentiel
    (type, libelle, description, propose_par, statut)
  values (p_type, btrim(p_libelle), coalesce(p_description, ''), v_uid,
          'en_attente')
  returning id into v_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'pro_proposer_referentiel', v_id::text,
          jsonb_build_object('type', p_type, 'libelle', btrim(p_libelle)));
  return v_id;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 2. RPC ADMIN (audit systématique, r6)
-- -----------------------------------------------------------------------------

create or replace function public.admin_valider_document(
  p_document_id uuid,
  p_statut      text,
  p_motif_refus text default null,
  p_expire_le   timestamptz default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid();
begin
  if not public.is_admin() then
    raise exception 'Réservé aux administrateurs';
  end if;
  if p_statut not in ('en_verification', 'valide', 'refuse', 'expire') then
    raise exception 'Statut invalide';
  end if;
  if p_statut = 'refuse' and coalesce(btrim(p_motif_refus), '') = '' then
    raise exception 'Un motif est requis pour refuser un document';
  end if;

  update public.pro_document
     set statut      = p_statut,
         verifie_par = v_uid,
         verifie_le  = now(),
         motif_refus = p_motif_refus,
         expire_le   = p_expire_le,
         updated_at  = now()
   where id = p_document_id;
  if not found then
    raise exception 'Document inconnu';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_valider_document', p_document_id::text,
          jsonb_build_object('statut', p_statut, 'motif', p_motif_refus));
end;
$func$;

create or replace function public.admin_valider_competence(
  p_provider_id     uuid,
  p_competence_code text,
  p_niveau_valide   smallint
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid();
begin
  if not public.is_admin() then
    raise exception 'Réservé aux administrateurs';
  end if;
  if p_niveau_valide is null or p_niveau_valide not between 1 and 3 then
    raise exception 'Niveau invalide (attendu 1, 2 ou 3)';
  end if;

  update public.pro_competence
     set niveau_valide = p_niveau_valide,
         valide_par    = v_uid,
         valide_le     = now(),
         updated_at    = now()
   where provider_id = p_provider_id
     and competence_code = p_competence_code;
  if not found then
    raise exception 'Compétence déclarée inconnue pour ce prestataire';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_valider_competence', p_competence_code,
          jsonb_build_object('provider_id', p_provider_id,
                             'niveau', p_niveau_valide));
end;
$func$;

create or replace function public.admin_enregistrer_test_pratique(
  p_provider_id    uuid,
  p_metier_code    text,
  p_grille         jsonb default null,
  p_note           integer default null,
  p_duree_secondes integer default null
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid(); v_id uuid;
begin
  if not public.is_admin() then
    raise exception 'Réservé aux administrateurs';
  end if;
  if p_note is not null and p_note not between 0 and 100 then
    raise exception 'Note invalide (attendu 0 à 100)';
  end if;
  if p_duree_secondes is not null and p_duree_secondes not between 0 and 86400 then
    raise exception 'Durée invalide (attendu 0 à 86400 secondes)';
  end if;

  insert into public.pro_test_pratique
    (provider_id, metier_code, grille, note, duree_secondes, evaluateur,
     date, statut)
  values
    (p_provider_id, p_metier_code, p_grille, p_note, p_duree_secondes, v_uid,
     now(), 'passe')
  returning id into v_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_enregistrer_test_pratique', v_id::text,
          jsonb_build_object('provider_id', p_provider_id,
                             'metier', p_metier_code, 'note', p_note));
  return v_id;
end;
$func$;

create or replace function public.admin_traiter_proposition(
  p_proposition_id uuid,
  p_acceptee       boolean,
  p_motif          text default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid();
begin
  if not public.is_admin() then
    raise exception 'Réservé aux administrateurs';
  end if;
  if not p_acceptee and coalesce(btrim(p_motif), '') = '' then
    raise exception 'Un motif est requis pour refuser une proposition';
  end if;

  update public.proposition_referentiel
     set statut      = case when p_acceptee then 'acceptee' else 'refusee' end,
         traitee_par = v_uid,
         traitee_le  = now(),
         motif_refus = case when p_acceptee then null else p_motif end
   where id = p_proposition_id
     and statut = 'en_attente';
  if not found then
    raise exception 'Proposition inconnue ou déjà traitée';
  end if;

  -- L'écriture éventuelle dans le référentiel reste un geste ADMIN DISTINCT
  -- (tables référentiel auditées par déclencheurs) : ici on ne fait que
  -- trancher la proposition.
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_traiter_proposition', p_proposition_id::text,
          jsonb_build_object('acceptee', p_acceptee, 'motif', p_motif));
end;
$func$;

-- Ouvrir un document en tant qu'admin : CHAQUE ouverture est auditée (r6).
-- Retourne le chemin court ; l'URL signée (≤ 15 min, convention F-29) est
-- créée par le client admin à partir de ce chemin.
create or replace function public.admin_ouvrir_document(p_document_id uuid)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid  uuid := auth.uid();
  v_path text;
  v_prov uuid;
begin
  if not public.is_admin() then
    raise exception 'Réservé aux administrateurs';
  end if;
  select fichier_path, provider_id into v_path, v_prov
  from public.pro_document where id = p_document_id;
  if v_path is null then
    raise exception 'Document inconnu';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_ouvrir_document', p_document_id::text,
          jsonb_build_object('provider_id', v_prov));
  return v_path;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 3. RPC PUBLIQUES DE LECTURE DÉRIVÉE — jamais de document, d'identité ni de
--    chemin : métiers, niveau (1, 2, 3), déclaré/vérifié, interventions OK.
-- -----------------------------------------------------------------------------

create or replace function public.pro_badges(p_provider_id uuid)
returns table (
  metier_code               text,
  statut                    text,
  niveau                    smallint,
  verifie                   boolean,
  nb_interventions_reussies integer
)
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select pm.metier_code,
         pm.statut,
         (select max(coalesce(pc.niveau_valide, pc.niveau_declare))
          from public.pro_competence pc
          join public.competence_metier cm
            on cm.competence_code = pc.competence_code
          where cm.metier_code = pm.metier_code
            and pc.provider_id = pm.provider_id),
         pm.statut = 'valide',
         (select count(*)::integer from public.missions m
          where m.provider_id = p_provider_id
            and m.status = 'completed')
  from public.pro_metier pm
  where pm.provider_id = p_provider_id
    and pm.statut <> 'refuse';
$func$;

-- Règle R2 point 7 :
--   'verifie'        : une compétence requise par la panne est VALIDÉE au
--                      niveau de sécurité requis (et, pour une panne de
--                      niveau 3, l'habilitation exigée par ses services est
--                      portée par le prestataire) ;
--   'declare'        : seulement déclarée au niveau requis ;
--   'non_compatible' : sinon.
create or replace function public.pro_compatible_panne(
  p_provider_id uuid,
  p_panne_code  text
)
returns text
language plpgsql
stable
security definer
set search_path = public, extensions
as $func$
declare
  v_requis    smallint;
  v_resultat  text := 'non_compatible';
  v_hab_panne text[];
begin
  select p.niveau_securite_requis into v_requis
  from public.sos_pannes p
  where p.code = p_panne_code;
  if v_requis is null then
    return 'non_compatible';
  end if;

  if exists (
    select 1 from public.pro_competence pc
    where pc.provider_id = p_provider_id
      and coalesce(pc.niveau_valide, 0) >= v_requis
      and pc.competence_code in (
        select pc2.skill_code from public.sos_panne_competences pc2
        where pc2.panne_code = p_panne_code)
  ) then
    v_resultat := 'verifie';
  elsif exists (
    select 1 from public.pro_competence pc
    where pc.provider_id = p_provider_id
      and pc.niveau_declare >= v_requis
      and pc.competence_code in (
        select pc2.skill_code from public.sos_panne_competences pc2
        where pc2.panne_code = p_panne_code)
  ) then
    v_resultat := 'declare';
  end if;

  if v_resultat = 'verifie' and v_requis = 3 then
    select coalesce(array_agg(distinct h), '{}'::text[]) into v_hab_panne
    from public.sos_panne_services ps
    join public.sos_services s on s.code = ps.service_code
    cross join lateral unnest(s.habilitations) as h
    where ps.panne_code = p_panne_code;
    if not exists (
      select 1 from public.providers pr
      where pr.id = p_provider_id
        and pr.habilitations && v_hab_panne
    ) then
      v_resultat := 'declare';
    end if;
  end if;

  return v_resultat;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 4. Grants ciblés (r3)
-- -----------------------------------------------------------------------------
revoke all on function public.pro_declarer_metier(text) from public, anon;
grant execute on function public.pro_declarer_metier(text) to authenticated;
revoke all on function public.pro_declarer_competence(text, smallint, text) from public, anon;
grant execute on function public.pro_declarer_competence(text, smallint, text) to authenticated;
revoke all on function public.pro_enregistrer_document(text, text, text, integer, text) from public, anon;
grant execute on function public.pro_enregistrer_document(text, text, text, integer, text) to authenticated;
revoke all on function public.pro_demander_test_pratique(text) from public, anon;
grant execute on function public.pro_demander_test_pratique(text) to authenticated;
revoke all on function public.pro_proposer_referentiel(text, text, text) from public, anon;
grant execute on function public.pro_proposer_referentiel(text, text, text) to authenticated;

revoke all on function public.admin_valider_document(uuid, text, text, timestamptz) from public, anon;
grant execute on function public.admin_valider_document(uuid, text, text, timestamptz) to authenticated;
revoke all on function public.admin_valider_competence(uuid, text, smallint) from public, anon;
grant execute on function public.admin_valider_competence(uuid, text, smallint) to authenticated;
revoke all on function public.admin_enregistrer_test_pratique(uuid, text, jsonb, integer, integer) from public, anon;
grant execute on function public.admin_enregistrer_test_pratique(uuid, text, jsonb, integer, integer) to authenticated;
revoke all on function public.admin_traiter_proposition(uuid, boolean, text) from public, anon;
grant execute on function public.admin_traiter_proposition(uuid, boolean, text) to authenticated;
revoke all on function public.admin_ouvrir_document(uuid) from public, anon;
grant execute on function public.admin_ouvrir_document(uuid) to authenticated;

revoke all on function public.pro_badges(uuid) from public, anon;
grant execute on function public.pro_badges(uuid) to anon, authenticated;
revoke all on function public.pro_compatible_panne(uuid, text) from public, anon;
grant execute on function public.pro_compatible_panne(uuid, text) to anon, authenticated;

commit;
