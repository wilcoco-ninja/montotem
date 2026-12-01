-- =============================================================================
-- MONTOTEM — 20261108000021 : R7 point D — FILE DE VÉRIFICATION ET
-- CONCURRENCE.
--
-- 1. pro_verif_prise : prise EXCLUSIVE d'un document par un vérificateur
--    (bail lu dans app_config, défaut 15 min, renouvelable, libéré à
--    l'expiration). Deux administrateurs ne peuvent pas traiter le même
--    document.
-- 2. admin_file_documents recréée (drop + create — colonnes ajoutées) :
--    priorisation niveau 3 séparé puis dossiers complets les plus anciens,
--    colonnes de prise, d'alerte (J+3 / J+7, clés app_config) et de doublon
--    d'empreinte. Les filtres existants (métier, type, ancienneté) sont
--    conservés à l'identique.
-- 3. DOUBLE VALIDATION (deux administrateurs distincts) obligatoire pour
--    toute validation de niveau 3 et pour toute habilitation ; un
--    administrateur ne valide JAMAIS un dossier le concernant ou concernant
--    un compte qu'il a lui-même créé ou modifié (conflit d'intérêt détecté
--    via admin_audit_log).
-- 4. Compteur de délai : alerte admin à J+3 puis J+7 (clés app_config).
--
-- ADDITIF : la double validation réutilise admin_valider_document /
-- admin_valider_competence (signatures inchangées) ; la première validation
-- d'un couple exigé est SIGNALÉE par l'exception DOUBLE_VALIDATION_ATTENTE
-- (message FR), la seconde (par un autre admin) aboutit.
-- =============================================================================

begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. app_config (idempotent)
-- -----------------------------------------------------------------------------
insert into public.app_config (key, value_int, value_json, note) values
  ('pro.verif.bail_min', 15, null,
   'R7-D : durée du bail de prise exclusive d''un document (minutes), renouvelable, libéré à l''expiration.'),
  ('pro.verif.alerte_j3', 3, null,
   'R7-D : alerte admin à J+3 d''ancienneté dans la file.'),
  ('pro.verif.alerte_j7', 7, null,
   'R7-D : alerte admin à J+7 d''ancienneté dans la file.'),
  ('pro.verif.types_double_validation', null, '[]'::jsonb,
   'R7-D : codes justificatif_type exigeant une DOUBLE validation (JSON array). DÉFAUT [] : aucun code inventé — l''admin complète (ex. types d''habilitations).')
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- 2. Table pro_verif_prise (bail exclusif)
-- -----------------------------------------------------------------------------
create table if not exists public.pro_verif_prise (
  id          bigint generated always as identity primary key,
  document_id uuid not null references public.pro_document (id)
              on delete cascade,
  admin_id    uuid not null references public.profiles (id) on delete cascade,
  prise_le    timestamptz not null default now(),
  expire_le   timestamptz not null,
  libere_le   timestamptz,
  client_request_id text
);

-- Un document ne peut avoir QU'UNE prise active (libere_le null).
create unique index if not exists pro_verif_prise_active_idx
  on public.pro_verif_prise (document_id) where libere_le is null;

create index if not exists pro_verif_prise_admin_idx
  on public.pro_verif_prise (admin_id, libere_le);

alter table public.pro_verif_prise enable row level security;

revoke all on public.pro_verif_prise from public, anon;
grant select on public.pro_verif_prise to authenticated;

create policy pro_verif_prise_select_admin
  on public.pro_verif_prise for select
  to authenticated
  using (public.is_admin());

-- Écriture RPC-only : aucun grant insert/update/delete.

-- -----------------------------------------------------------------------------
-- 3. RPC de prise / renouvellement / libération (admin_peut_partenaires)
-- -----------------------------------------------------------------------------
create or replace function public.pro_verif_bail_minutes()
returns int
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select coalesce((select c.value_int from public.app_config c
                   where c.key = 'pro.verif.bail_min'), 15);
$func$;

revoke all on function public.pro_verif_bail_minutes() from public, anon;
grant execute on function public.pro_verif_bail_minutes() to authenticated;

create or replace function public.admin_prendre_verif(p_document_id uuid)
returns timestamptz
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid   uuid;
  v_exp   timestamptz;
  v_prise record;
begin
  v_uid := auth.uid();
  if v_uid is null then
    raise exception 'Non connecté';
  end if;
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux vérificateurs partenaires';
  end if;
  if not exists (select 1 from public.pro_document d
                 where d.id = p_document_id) then
    raise exception 'Document inconnu';
  end if;

  select * into v_prise
    from public.pro_verif_prise
   where document_id = p_document_id
     and libere_le is null
   limit 1;

  if found then
    if v_prise.admin_id = v_uid then
      -- Ma prise : renouvellement implicite (bail repoussé).
      v_exp := now() + make_interval(mins => public.pro_verif_bail_minutes());
      update public.pro_verif_prise
         set prise_le = now(), expire_le = v_exp
       where id = v_prise.id;
      return v_exp;
    end if;
    if v_prise.expire_le > now() then
      raise exception 'Document déjà pris par un autre vérificateur jusqu''à %',
        to_char(v_prise.expire_le, 'DD/MM HH24:MI');
    end if;
    -- Bail expiré : reprise (le bail est libéré à l'expiration).
    v_exp := now() + make_interval(mins => public.pro_verif_bail_minutes());
    update public.pro_verif_prise
       set prise_le = now(), expire_le = v_exp
     where id = v_prise.id;
    insert into public.admin_audit_log (admin_id, action, cible, details)
    values (v_uid, 'admin_prendre_verif', p_document_id::text,
            jsonb_build_object('reprise_apres_expiration', true,
                               'expire_le', v_exp));
    return v_exp;
  end if;

  v_exp := now() + make_interval(mins => public.pro_verif_bail_minutes());
  insert into public.pro_verif_prise (document_id, admin_id, expire_le)
  values (p_document_id, v_uid, v_exp);
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_prendre_verif', p_document_id::text,
          jsonb_build_object('expire_le', v_exp));
  return v_exp;
end;
$func$;

revoke all on function public.admin_prendre_verif(uuid) from public, anon;
grant execute on function public.admin_prendre_verif(uuid) to authenticated;

create or replace function public.admin_prolonger_verif(p_document_id uuid)
returns timestamptz
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid uuid := auth.uid();
  v_exp timestamptz;
begin
  if v_uid is null then
    raise exception 'Non connecté';
  end if;
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux vérificateurs partenaires';
  end if;
  if not exists (
    select 1 from public.pro_verif_prise
     where document_id = p_document_id
       and admin_id = v_uid
       and libere_le is null
       and expire_le > now()) then
    raise exception 'Aucune prise active à votre nom sur ce document';
  end if;
  v_exp := now() + make_interval(mins => public.pro_verif_bail_minutes());
  update public.pro_verif_prise
     set expire_le = v_exp
   where document_id = p_document_id
     and admin_id = v_uid
     and libere_le is null;
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_prolonger_verif', p_document_id::text,
          jsonb_build_object('expire_le', v_exp));
  return v_exp;
end;
$func$;

revoke all on function public.admin_prolonger_verif(uuid) from public, anon;
grant execute on function public.admin_prolonger_verif(uuid) to authenticated;

create or replace function public.admin_liberer_verif(p_document_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Non connecté';
  end if;
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux vérificateurs partenaires';
  end if;
  -- Libération : SA prise uniquement (une prise d'autrui reste — elle
  -- expirera d'elle-même).
  update public.pro_verif_prise
     set libere_le = now()
   where document_id = p_document_id
     and admin_id = v_uid
     and libere_le is null;
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_liberer_verif', p_document_id::text, '{}');
end;
$func$;

revoke all on function public.admin_liberer_verif(uuid) from public, anon;
grant execute on function public.admin_liberer_verif(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- 4. admin_file_documents — recréée (drop + create, colonnes ajoutées) :
--    priorisation (niveau 3 séparé, puis dossiers complets les plus
--    anciens), prise, alertes J+3/J+7, doublon d'empreinte. Les filtres
--    existants sont conservés à l'identique.
-- -----------------------------------------------------------------------------
drop function if exists public.admin_file_documents(text, text, text, int);

create or replace function public.admin_file_documents(
  p_statut               text default 'a_verifier',
  p_metier               text default null,
  p_type                 text default null,
  p_anciennete_min_jours int default null
)
returns table (
  id              uuid,
  provider_id     uuid,
  nom             text,
  telephone       text,
  metiers         jsonb,
  type_code       text,
  type_libelle    text,
  statut          text,
  mime            text,
  taille          integer,
  soumis_le       timestamptz,
  jours_attente   integer,
  expire_le       timestamptz,
  niveau_max      smallint,
  complet         boolean,
  prise_par       uuid,
  prise_par_nom   text,
  prise_expire_le timestamptz,
  alerte          text,
  doublon         boolean,
  scan_statut     text
)
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select d.id,
         d.provider_id,
         coalesce(nullif(trim(p.business_name), ''), pr.phone, '?') as nom,
         pr.phone,
         (select coalesce(jsonb_agg(pm.metier_code order by pm.metier_code),
                          '[]'::jsonb)
          from public.pro_metier pm where pm.provider_id = d.provider_id),
         d.type_code,
         jt.libelle,
         d.statut,
         d.mime,
         d.taille,
         d.created_at,
         (extract(epoch from (now() - d.created_at)) / 86400)::integer,
         d.expire_le,
         -- Niveau le plus élevé DÉCLARÉ par le prestataire (priorisation
         -- « niveau 3 séparé » ; l'affichage n'autorise rien).
         (select max(pc.niveau_declare) from public.pro_competence pc
           where pc.provider_id = d.provider_id),
         -- Dossier complet : tous les types exigés (app_config) présents.
         not exists (
           select 1
             from jsonb_array_elements_text(
                    coalesce((select c.value_json from public.app_config c
                              where c.key = 'pro.onboarding.types_requis'),
                             '[]'::jsonb)) as t(code)
            where not exists (
              select 1 from public.pro_document d2
               where d2.provider_id = d.provider_id
                 and d2.type_code = t.code
                 and d2.statut in ('soumis', 'en_verification', 'valide'))),
         vp.admin_id,
         -- profiles n'a PAS de colonne business_name (elle vit sur providers) :
         -- nom du vérificateur = prénom + nom de son profil.
         coalesce(nullif(btrim(concat_ws(' ', vpAdmin.first_name,
                                          vpAdmin.last_name)), ''), '?'),
         vp.expire_le,
         -- Alerte délai : J+7 puis J+3 (clés app_config).
         case
           when (extract(epoch from (now() - d.created_at)) / 86400)::integer
                >= coalesce((select c.value_int from public.app_config c
                             where c.key = 'pro.verif.alerte_j7'), 7)
             then 'j7'
           when (extract(epoch from (now() - d.created_at)) / 86400)::integer
                >= coalesce((select c.value_int from public.app_config c
                             where c.key = 'pro.verif.alerte_j3'), 3)
             then 'j3'
           else null
         end,
         d.doublon_signale,
         d.scan_statut
    from public.pro_document d
    join public.providers p on p.id = d.provider_id
    left join public.profiles pr on pr.id = d.provider_id
    left join public.justificatif_type jt on jt.code = d.type_code
    left join public.pro_verif_prise vp
           on vp.document_id = d.id and vp.libere_le is null
          and vp.expire_le > now()
    left join public.profiles vpAdmin on vpAdmin.id = vp.admin_id
   where (
           (p_statut = 'a_verifier' and d.statut in ('soumis', 'en_verification'))
           or p_statut = 'tous'
           or (p_statut not in ('a_verifier', 'tous') and d.statut = p_statut)
         )
     and (p_metier is null or exists (
           select 1 from public.pro_metier pm
            where pm.provider_id = d.provider_id
              and pm.metier_code = p_metier))
     and (p_type is null or d.type_code = p_type)
     and (p_anciennete_min_jours is null
          or d.created_at <= now()
               - make_interval(days => p_anciennete_min_jours))
   order by ((select max(pc.niveau_declare) from public.pro_competence pc
              where pc.provider_id = d.provider_id) = 3) desc nulls last,
            d.created_at asc;
$func$;

revoke all on function public.admin_file_documents(text, text, text, int)
  from public, anon;
grant execute on function public.admin_file_documents(text, text, text, int)
  to authenticated;

-- -----------------------------------------------------------------------------
-- 5. DOUBLE VALIDATION + conflit d'intérêt
-- -----------------------------------------------------------------------------
create table if not exists public.pro_double_validation (
  id          bigint generated always as identity primary key,
  cible_type  text not null check (cible_type in ('document', 'competence')),
  cible_id    uuid not null,
  admin_id    uuid not null references public.profiles (id) on delete cascade,
  cible_details jsonb,
  created_at  timestamptz not null default now()
);

-- Une seule première-validation EN ATTENTE par document ; pour les
-- compétences, par (prestataire, compétence, niveau) — le même admin peut
-- instruire plusieurs compétences distinctes.
create unique index if not exists pro_double_validation_document_idx
  on public.pro_double_validation (cible_id)
  where cible_type = 'document';

create unique index if not exists pro_double_validation_competence_idx
  on public.pro_double_validation
    (cible_id,
     coalesce(cible_details ->> 'competence_code', ''),
     coalesce(cible_details ->> 'niveau_valide', ''))
  where cible_type = 'competence';

alter table public.pro_double_validation enable row level security;

revoke all on public.pro_double_validation from public, anon;
grant select on public.pro_double_validation to authenticated;

create policy pro_double_validation_select_admin
  on public.pro_double_validation for select
  to authenticated
  using (public.is_admin());

-- Écriture RPC-only (via admin_valider_document / admin_valider_competence).

-- Conflit d'intérêt : l'admin est lui-même le prestataire, ou a un
-- historique d'action sur CE compte (créé ou modifié par lui — traces dans
-- admin_audit_log, détails.provider_id).
create or replace function public.pro_verif_conflit_interet(
  p_provider_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select auth.uid() = p_provider_id
      or exists (
        select 1 from public.admin_audit_log a
         where a.admin_id = auth.uid()
           and a.details ->> 'provider_id' = p_provider_id::text);
$func$;

revoke all on function public.pro_verif_conflit_interet(uuid)
  from public, anon;
grant execute on function public.pro_verif_conflit_interet(uuid)
  to authenticated;

-- La double validation est-elle exigée pour CE document ?
create or replace function public.pro_verif_double_requise_document(
  p_document_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select exists (
    select 1
      from public.pro_document d
      join jsonb_array_elements_text(
             coalesce((select c.value_json from public.app_config c
                       where c.key = 'pro.verif.types_double_validation'),
                      '[]'::jsonb)) as t(code)
        on t.code = d.type_code
     where d.id = p_document_id);
$func$;

revoke all on function public.pro_verif_double_requise_document(uuid)
  from public, anon;
grant execute on function public.pro_verif_double_requise_document(uuid)
  to authenticated;

-- La double validation est-elle exigée pour CETTE compétence (niveau 3 ou
-- habilitation portée par les services) ?
create or replace function public.pro_verif_double_requise_competence(
  p_provider_id     uuid,
  p_competence_code text,
  p_niveau_valide   smallint
)
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select p_niveau_valide >= 3
      or exists (
        select 1
          from public.sos_services s
         where p_competence_code = any (s.habilitations))
$func$;

revoke all on function public.pro_verif_double_requise_competence(uuid, text, smallint)
  from public, anon;
grant execute on function public.pro_verif_double_requise_competence(uuid, text, smallint)
  to authenticated;

-- -----------------------------------------------------------------------------
-- 6. admin_valider_document — recréée À L'IDENTIQUE (même signature) avec :
--    porte antivirus (R7-C) + conflit d'intérêt + double validation (R7-D).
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
declare
  v_uid       uuid := auth.uid();
  v_scan      text;
  v_doc       record;
  v_double    boolean;
  v_autre     uuid;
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

  select * into v_doc from public.pro_document where id = p_document_id;
  if not found then
    raise exception 'Document inconnu';
  end if;

  -- Conflit d'intérêt (R7-D) : un admin ne valide jamais un dossier le
  -- concernant ou concernant un compte qu'il a créé ou modifié.
  if p_statut = 'valide'
     and public.pro_verif_conflit_interet(v_doc.provider_id) then
    raise exception 'Conflit d''intérêt : ce dossier vous concerne directement — un autre administrateur doit le valider';
  end if;

  -- Porte antivirus (R7-C).
  if p_statut = 'valide'
     and coalesce((select c.value_int from public.app_config c
                   where c.key = 'pro.documents.antivirus.active'), 0) = 1 then
    select scan_statut into v_scan
      from public.pro_document where id = p_document_id;
    if v_scan is distinct from 'scan_ok' then
      raise exception 'Scan antivirus requis avant validation (statut actuel : %)',
        coalesce(v_scan, 'inconnu');
    end if;
  end if;

  -- Double validation (R7-D) : deux administrateurs DISTINCTS pour toute
  -- validation exigée. Première validation → exception DOUBLE_VALIDATION_ATTENTE
  -- (message FR) ; seconde par un autre admin → aboutit.
  if p_statut = 'valide'
     and public.pro_verif_double_requise_document(p_document_id) then
    select d2.admin_id into v_autre
      from public.pro_double_validation d2
     where d2.cible_type = 'document'
       and d2.cible_id = p_document_id
       and d2.admin_id <> v_uid
     limit 1;
    if v_autre is null then
      insert into public.pro_double_validation
        (cible_type, cible_id, admin_id, cible_details)
      values ('document', p_document_id, v_uid,
              jsonb_build_object('provider_id', v_doc.provider_id))
      on conflict (cible_id) where cible_type = 'document' do nothing;
      insert into public.admin_audit_log (admin_id, action, cible, details)
      values (v_uid, 'double_validation_attente', p_document_id::text,
              jsonb_build_object('cible_type', 'document'));
      raise exception 'DOUBLE_VALIDATION_ATTENTE : première validation enregistrée — un autre administrateur doit confirmer';
    end if;
  end if;

  update public.pro_document
     set statut      = p_statut,
         verifie_par = v_uid,
         verifie_le  = now(),
         motif_refus = p_motif_refus,
         expire_le   = p_expire_le,
         updated_at  = now()
   where id = p_document_id;

  if p_statut = 'valide' then
    delete from public.pro_double_validation
     where cible_type = 'document' and cible_id = p_document_id;
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_valider_document', p_document_id::text,
          jsonb_build_object('statut', p_statut, 'motif', p_motif_refus));
end;
$func$;

revoke all on function public.admin_valider_document(uuid, text, text, timestamptz)
  from public, anon;
grant execute on function public.admin_valider_document(uuid, text, text, timestamptz)
  to authenticated;

-- -----------------------------------------------------------------------------
-- 7. admin_valider_competence — recréée À L'IDENTIQUE (même signature) avec :
--    conflit d'intérêt + double validation niveau 3 / habilitations.
--    La version R2 (migration 06) est conservée dans sa logique : niveau
--    borné 1..3, mise à jour niveau_valide, audit.
-- -----------------------------------------------------------------------------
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
declare
  v_uid    uuid := auth.uid();
  v_double boolean;
  v_autre  uuid;
begin
  if not public.is_admin() then
    raise exception 'Réservé aux administrateurs';
  end if;
  if p_niveau_valide is null or p_niveau_valide not between 1 and 3 then
    raise exception 'Niveau invalide (attendu 1, 2 ou 3)';
  end if;

  -- Conflit d'intérêt (R7-D).
  if public.pro_verif_conflit_interet(p_provider_id) then
    raise exception 'Conflit d''intérêt : ce dossier vous concerne directement — un autre administrateur doit le valider';
  end if;

  -- Double validation (R7-D) : niveau 3 et habilitations.
  if public.pro_verif_double_requise_competence(
       p_provider_id, p_competence_code, p_niveau_valide) then
    select d2.admin_id into v_autre
      from public.pro_double_validation d2
     where d2.cible_type = 'competence'
       and d2.cible_id = p_provider_id
       and d2.admin_id <> v_uid
       and d2.cible_details ->> 'competence_code' = p_competence_code
       and d2.cible_details ->> 'niveau_valide' = p_niveau_valide::text
     limit 1;
    if v_autre is null then
      insert into public.pro_double_validation
        (cible_type, cible_id, admin_id, cible_details)
      values ('competence', p_provider_id, v_uid,
              jsonb_build_object('competence_code', p_competence_code,
                                 'niveau_valide', p_niveau_valide))
      on conflict (cible_id, coalesce(cible_details ->> 'competence_code', ''),
                   coalesce(cible_details ->> 'niveau_valide', ''))
      where cible_type = 'competence' do nothing;
      insert into public.admin_audit_log (admin_id, action, cible, details)
      values (v_uid, 'double_validation_attente', p_provider_id::text,
              jsonb_build_object('cible_type', 'competence',
                                 'competence_code', p_competence_code,
                                 'niveau_valide', p_niveau_valide));
      raise exception 'DOUBLE_VALIDATION_ATTENTE : première validation enregistrée — un autre administrateur doit confirmer';
    end if;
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

  delete from public.pro_double_validation
   where cible_type = 'competence'
     and cible_id = p_provider_id
     and cible_details ->> 'competence_code' = p_competence_code;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_valider_competence', p_competence_code,
          jsonb_build_object('provider_id', p_provider_id,
                             'niveau', p_niveau_valide));
end;
$func$;

revoke all on function
  public.admin_valider_competence(uuid, text, smallint) from public, anon;
grant execute on function
  public.admin_valider_competence(uuid, text, smallint) to authenticated;

commit;
