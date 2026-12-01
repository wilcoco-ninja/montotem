-- =============================================================================
-- 20261108000023 — R7 F : SÉCURITÉ DU POSTE ADMIN (flavor admin)
-- =============================================================================
-- Additif et idempotent. Aucune suppression, aucune rupture de signature.
--
--   1. app_config : kill switches et seuils (TOUT à 0 / neutre par défaut) :
--        admin.mfa.exige              = 0  (bascule en DEUX TEMPS : reste à 0
--                                           jusqu'à enrôlement TOTP confirmé
--                                           de tout le personnel) ;
--        admin.reauth.delai_max_s     = 600 (10 min — ré-authentification) ;
--        admin.session.inactivite_min = 15 (déconnexion auto côté app) ;
--        admin.staff_role.demande.expire_h = 48 (double validation des rôles).
--   2. Helpers de sécurité (auditables, security definer, search_path épinglé) :
--        admin_mfa_exige()          — lecture du kill switch ;
--        admin_aal2()               — claim JWT `aal` = 'aal2' ;
--        admin_dernier_defi_mfa()   — claim JWT `amr` (dernier défi TOTP) ;
--        admin_reauth_recente()     — délai maximal depuis la dernière
--                                     vérification MFA (app_config).
--   3. admin_peut_partenaires() ENRICHIE (point unique de bascule R5) :
--        is_admin()  ET  (kill switch à 0  OU  session aal2).
--      Toutes les RPC déjà branchées sur admin_peut_partenaires() (R5, R6,
--      R7-A/D) deviennent aal2-exigeantes dès la bascule, sans autre change-
--      ment. is_admin() elle-même N'EST PAS modifiée (RLS + connexion Dart).
--   4. RPC recréées À L'IDENTIQUE (mêmes signatures, mêmes règles R2→R7 :
--      antivirus, conflit d'intérêt, double validation) en passant par
--      admin_peut_partenaires() + ré-authentification récente :
--        admin_ouvrir_document        (06)  — ré-auth TOUJOURS ;
--        admin_valider_document       (21)  — ré-auth si validation sensible
--                                              (double validation requise) ;
--        admin_valider_competence     (21)  — ré-auth si niveau 3 ;
--        admin_enregistrer_test_pratique (06) — porte aal2 uniquement.
--   5. Rôles du personnel (préparation de la bascule is_admin() → staff_role,
--      SANS casser is_admin()) :
--        staff_role(user_id PK, role 'verificateur'|'responsable_partenaires'|
--          'finance'|'super_admin', actif, accorde_par, accorde_le) ;
--        staff_role_demande — DOUBLE VALIDATION : un admin A demande, un
--          admin B <> A accepte ; expiration 48 h ; auto-attribution
--          impossible ; désactivation immédiate (actif=false coupe au
--          prochain appel) ; garde « dernier super_admin actif » ;
--          chaque étape est audité dans admin_audit_log.
--
--   BOOTSTRAP du premier super_admin (procédure documentée, éditeur SQL,
--   à exécuter par un exploitant avec accès direct postgres) :
--       insert into public.staff_role (user_id, role, accorde_par)
--       values ('<uuid-du-compte>', 'super_admin', null);
--       insert into public.admin_audit_log (admin_id, action, cible, details)
--       values (null, 'bootstrap_super_admin', '<uuid-du-compte>',
--               jsonb_build_object('source', 'procedure_bootstrap'));
--   Les super_admins suivants passent par la double validation normale.
-- =============================================================================

begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. app_config — kill switches et seuils (0 = comportement actuel)
-- -----------------------------------------------------------------------------
insert into public.app_config (key, value_int, note) values
  ('admin.mfa.exige', 0,
   'R7-F : exige une session aal2 (MFA TOTP) pour admin_peut_partenaires(). Bascule en deux temps : 0 jusqu''à enrôlement confirmé de tout le personnel.'),
  ('admin.reauth.delai_max_s', 600,
   'R7-F : délai maximal (secondes) depuis la dernière vérification MFA pour admin_ouvrir_document et les validations sensibles.'),
  ('admin.session.inactivite_min', 15,
   'R7-F : déconnexion automatique de la console admin après inactivité (minutes).'),
  ('admin.staff_role.demande.expire_h', 48,
   'R7-F : expiration des demandes de rôle du personnel non acceptées (heures).')
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- 2. Helpers de sécurité
-- -----------------------------------------------------------------------------
create or replace function public.admin_mfa_exige()
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select coalesce((select c.value_int from public.app_config c
                    where c.key = 'admin.mfa.exige'), 0) = 1;
$func$;

create or replace function public.admin_aal2()
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2';
$func$;

create or replace function public.admin_dernier_defi_mfa()
returns timestamptz
language sql
stable
security definer
set search_path = public, extensions
as $func$
  -- Claim JWT `amr` (authentication methods references) : chaque entrée porte
  -- {method, timestamp}. On retient le dernier défi TOTP (méthodes 'totp' ou
  -- 'mfa/totp' selon les versions du serveur d'authentification).
  select max(to_timestamp((m ->> 'timestamp')::double precision))
    from jsonb_array_elements(coalesce(auth.jwt() -> 'amr', '[]'::jsonb)) m
   where coalesce(m ->> 'method', '') in ('totp', 'mfa/totp');
$func$;

create or replace function public.admin_reauth_recente()
returns boolean
language plpgsql
stable
security definer
set search_path = public, extensions
as $func$
declare
  v_dernier timestamptz;
  v_delai_s integer;
begin
  -- Kill switch à 0 : aucune exigence de ré-authentification
  -- (comportement actuel R2→R7 conservé).
  if not public.admin_mfa_exige() then
    return true;
  end if;
  v_delai_s := coalesce((select c.value_int from public.app_config c
                          where c.key = 'admin.reauth.delai_max_s'), 600);
  v_dernier := public.admin_dernier_defi_mfa();
  return v_dernier is not null
     and v_dernier >= now() - make_interval(secs => v_delai_s);
end;
$func$;

revoke all on function public.admin_mfa_exige() from public, anon;
revoke all on function public.admin_aal2() from public, anon;
revoke all on function public.admin_dernier_defi_mfa() from public, anon;
revoke all on function public.admin_reauth_recente() from public, anon;
grant execute on function public.admin_mfa_exige() to authenticated;
grant execute on function public.admin_aal2() to authenticated;
grant execute on function public.admin_dernier_defi_mfa() to authenticated;
grant execute on function public.admin_reauth_recente() to authenticated;

-- -----------------------------------------------------------------------------
-- 3. admin_peut_partenaires() — ENRICHIE (point unique de bascule R5)
-- -----------------------------------------------------------------------------
create or replace function public.admin_peut_partenaires()
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $func$
  -- R7-F : rôle autorisé (is_admin() — point de bascule futur vers les rôles
  -- du personnel staff_role) ET session aal2 quand le kill switch vaut 1.
  -- Sans MFA (kill switch à 1), tous les RPC admin de R2 à R7 sont refusés.
  select public.is_admin()
     and (not public.admin_mfa_exige() or public.admin_aal2());
$func$;

revoke all on function public.admin_peut_partenaires() from public, anon;
grant execute on function public.admin_peut_partenaires() to authenticated;

-- -----------------------------------------------------------------------------
-- 4. RPC recréées À L'IDENTIQUE (signatures + règles R2→R7 conservées)
-- -----------------------------------------------------------------------------

-- 4.a admin_ouvrir_document — chaque ouverture audité (R2/R6), porte aal2 via
--     admin_peut_partenaires + ré-authentification TOUJOURS exigée (R7-F).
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
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;
  if not public.admin_reauth_recente() then
    raise exception 'Nouvelle vérification de sécurité requise : confirmez votre identité (code TOTP) avant d''ouvrir un document';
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

revoke all on function public.admin_ouvrir_document(uuid) from public, anon;
grant execute on function public.admin_ouvrir_document(uuid) to authenticated;

-- 4.b admin_valider_document — porte antivirus (R7-C) + conflit d'intérêt +
--     double validation (R7-D) conservés ; porte aal2 + ré-authentification
--     pour les validations SENSIBLES (double validation requise — l'équivalent
--     « niveau 3 » côté documents).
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
  if not public.admin_peut_partenaires() then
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

  -- Ré-authentification récente pour les validations sensibles (R7-F) :
  -- toute validation exigeant la double validation (habilitations, niveau 3).
  if p_statut = 'valide'
     and public.pro_verif_double_requise_document(p_document_id)
     and not public.admin_reauth_recente() then
    raise exception 'Nouvelle vérification de sécurité requise : confirmez votre identité (code TOTP) avant cette validation sensible';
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

-- 4.c admin_valider_competence — conflit d'intérêt + double validation (R7-D)
--     conservés ; porte aal2 + ré-authentification pour le NIVEAU 3 (R7-F).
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
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;
  if p_niveau_valide is null or p_niveau_valide not between 1 and 3 then
    raise exception 'Niveau invalide (attendu 1, 2 ou 3)';
  end if;

  -- Ré-authentification récente pour les validations de NIVEAU 3 (R7-F).
  if p_niveau_valide = 3 and not public.admin_reauth_recente() then
    raise exception 'Nouvelle vérification de sécurité requise : confirmez votre identité (code TOTP) avant de valider un niveau 3';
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

-- 4.d admin_enregistrer_test_pratique — logique R2 conservée ; porte aal2
--     via admin_peut_partenaires.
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
  if not public.admin_peut_partenaires() then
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

revoke all on function
  public.admin_enregistrer_test_pratique(uuid, text, jsonb, integer, integer)
  from public, anon;
grant execute on function
  public.admin_enregistrer_test_pratique(uuid, text, jsonb, integer, integer)
  to authenticated;

-- -----------------------------------------------------------------------------
-- 5. RÔLES DU PERSONNEL — staff_role + double validation (R7-F)
-- -----------------------------------------------------------------------------
create table if not exists public.staff_role (
  user_id     uuid primary key references public.profiles(id) on delete cascade,
  role        text not null
              check (role in ('verificateur', 'responsable_partenaires',
                              'finance', 'super_admin')),
  actif       boolean not null default true,
  accorde_par uuid references public.profiles(id),
  accorde_le  timestamptz not null default now()
);

create index if not exists staff_role_actif_idx
  on public.staff_role (role) where actif;

alter table public.staff_role enable row level security;

drop policy if exists staff_role_lecture on public.staff_role;
create policy staff_role_lecture on public.staff_role
  for select to authenticated
  using (user_id = auth.uid() or public.is_admin());

-- Aucune écriture directe : RPC only.
revoke all on public.staff_role from public, anon, authenticated;
grant select on public.staff_role to authenticated;

create table if not exists public.staff_role_demande (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references public.profiles(id) on delete cascade,
  role         text not null
               check (role in ('verificateur', 'responsable_partenaires',
                               'finance', 'super_admin')),
  action       text not null default 'accorder'
               check (action in ('accorder', 'desactiver')),
  demandee_par uuid not null references public.profiles(id),
  demandee_le  timestamptz not null default now(),
  expire_le    timestamptz not null,
  acceptee_par uuid references public.profiles(id),
  acceptee_le  timestamptz,
  statut       text not null default 'en_attente'
               check (statut in ('en_attente', 'acceptee', 'refusee',
                                 'expiree'))
);

-- Une seule demande en attente par (compte, rôle, action).
create unique index if not exists staff_role_demande_active_idx
  on public.staff_role_demande (user_id, role, action)
  where statut = 'en_attente';

create index if not exists staff_role_demande_en_attente_idx
  on public.staff_role_demande (statut, expire_le);

alter table public.staff_role_demande enable row level security;

drop policy if exists staff_role_demande_lecture on public.staff_role_demande;
create policy staff_role_demande_lecture on public.staff_role_demande
  for select to authenticated
  using (user_id = auth.uid() or public.is_admin());

revoke all on public.staff_role_demande from public, anon, authenticated;
grant select on public.staff_role_demande to authenticated;

-- 5.a Demander un changement de rôle (première validation).
create or replace function public.admin_demander_role(
  p_user_id uuid,
  p_role    text,
  p_action  text default 'accorder'
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid      uuid := auth.uid();
  v_id       uuid;
  v_expire_h integer;
  v_actuels  integer;
begin
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;
  if p_role not in ('verificateur', 'responsable_partenaires',
                    'finance', 'super_admin') then
    raise exception 'Rôle invalide';
  end if;
  if p_action not in ('accorder', 'desactiver') then
    raise exception 'Action invalide';
  end if;
  -- Aucun administrateur ne s'accorde ou ne modifie son propre rôle.
  if p_user_id = v_uid then
    raise exception 'Vous ne pouvez pas modifier votre propre rôle';
  end if;
  if not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'Compte inconnu';
  end if;

  if p_action = 'desactiver' then
    -- Garde « dernier super_admin actif ».
    select count(*) into v_actuels
      from public.staff_role
     where role = 'super_admin' and actif
       and user_id = p_user_id;
    if v_actuels > 0 then
      select count(*) into v_actuels
        from public.staff_role
       where role = 'super_admin' and actif;
      if v_actuels <= 1 then
        raise exception 'Impossible de désactiver le dernier super_admin actif';
      end if;
    end if;
  end if;

  v_expire_h := greatest(coalesce((select c.value_int from public.app_config c
                                    where c.key = 'admin.staff_role.demande.expire_h'),
                                  48), 1);

  insert into public.staff_role_demande
    (user_id, role, action, demandee_par, expire_le)
  values
    (p_user_id, p_role, p_action, v_uid,
     now() + make_interval(hours => v_expire_h))
  returning id into v_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'staff_role_demande', p_user_id::text,
          jsonb_build_object('role', p_role, 'action', p_action,
                             'demande_id', v_id));
  return v_id;
end;
$func$;

revoke all on function public.admin_demander_role(uuid, text, text)
  from public, anon;
grant execute on function public.admin_demander_role(uuid, text, text)
  to authenticated;

-- 5.b Accepter une demande (seconde validation — admin distinct du demandeur
--     ET du compte cible).
create or replace function public.admin_accepter_role_demande(p_demande_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid   uuid := auth.uid();
  v_dem   public.staff_role_demande%rowtype;
  v_actuels integer;
begin
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;

  select * into v_dem
    from public.staff_role_demande
   where id = p_demande_id
     for update;
  if v_dem.user_id is null then
    raise exception 'Demande inconnue';
  end if;
  if v_dem.statut <> 'en_attente' then
    raise exception 'Demande déjà traitée';
  end if;

  -- Double validation : le demandeur ne peut pas accepter sa propre demande.
  if v_dem.demandee_par = v_uid then
    raise exception 'Le demandeur ne peut pas accepter sa propre demande';
  end if;
  -- Aucun administrateur ne modifie son propre rôle.
  if v_dem.user_id = v_uid then
    raise exception 'Vous ne pouvez pas modifier votre propre rôle';
  end if;

  if v_dem.expire_le < now() then
    update public.staff_role_demande set statut = 'expiree'
     where id = p_demande_id;
    insert into public.admin_audit_log (admin_id, action, cible, details)
    values (v_uid, 'staff_role_demande_expiree', v_dem.user_id::text,
            jsonb_build_object('demande_id', p_demande_id));
    raise exception 'Demande expirée — faites une nouvelle demande';
  end if;

  if v_dem.action = 'accorder' then
    insert into public.staff_role (user_id, role, actif, accorde_par)
    values (v_dem.user_id, v_dem.role, true, v_uid)
    on conflict (user_id) do update
      set role        = excluded.role,
          actif       = true,
          accorde_par = excluded.accorde_par,
          accorde_le  = now();
  else
    -- Garde « dernier super_admin actif ».
    select count(*) into v_actuels
      from public.staff_role
     where role = 'super_admin' and actif
       and user_id = v_dem.user_id;
    if v_actuels > 0 then
      select count(*) into v_actuels
        from public.staff_role
       where role = 'super_admin' and actif;
      if v_actuels <= 1 then
        raise exception 'Impossible de désactiver le dernier super_admin actif';
      end if;
    end if;
    update public.staff_role set actif = false, accorde_par = v_uid
     where user_id = v_dem.user_id;
  end if;

  update public.staff_role_demande
     set statut = 'acceptee', acceptee_par = v_uid, acceptee_le = now()
   where id = p_demande_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'staff_role_change', v_dem.user_id::text,
          jsonb_build_object('role', v_dem.role, 'action', v_dem.action,
                             'demande_id', p_demande_id,
                             'double_validation', true));
end;
$func$;

revoke all on function public.admin_accepter_role_demande(uuid)
  from public, anon;
grant execute on function public.admin_accepter_role_demande(uuid)
  to authenticated;

-- 5.c Désactivation IMMÉDIATE (actif=false coupe l'accès au prochain appel).
create or replace function public.admin_desactiver_role(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid     uuid := auth.uid();
  v_role    text;
  v_actuels integer;
begin
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;
  if p_user_id = v_uid then
    raise exception 'Vous ne pouvez pas modifier votre propre rôle';
  end if;
  select role into v_role from public.staff_role where user_id = p_user_id;
  if v_role is null then
    raise exception 'Aucun rôle du personnel pour ce compte';
  end if;

  if v_role = 'super_admin' then
    select count(*) into v_actuels
      from public.staff_role
     where role = 'super_admin' and actif;
    if v_actuels <= 1 then
      raise exception 'Impossible de désactiver le dernier super_admin actif';
    end if;
  end if;

  update public.staff_role set actif = false, accorde_par = v_uid
   where user_id = p_user_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'staff_role_desactive', p_user_id::text,
          jsonb_build_object('role', v_role, 'immediat', true));
end;
$func$;

revoke all on function public.admin_desactiver_role(uuid) from public, anon;
grant execute on function public.admin_desactiver_role(uuid) to authenticated;

-- 6. admin_file_documents — WRAPPER gardé : la file de vérification expose
--    des données personnelles (noms, téléphones) — elle n'est JAMAIS lisible
--    sans la porte aal2. La 20261108000021 étant déjà appliquée sur les
--    environnements existants, elle n'est PAS modifiée : son corps est
--    RENOMMÉ ici en admin_file_documents_impl (signature et filtres
--    inchangés), puis la fonction publique du même nom devient le wrapper
--    gardé par admin_peut_partenaires().
--    Renommage idempotent : sauté si l'_impl existe déjà (rejeu de la paire
--    21+23 — dans ce cas la 21 recrée une version non gardée, écrasée
--    juste après par le create or replace du wrapper ci-dessous).
do $do$
begin
  if to_regprocedure('public.admin_file_documents_impl(text, text, text, int)') is null
     and to_regprocedure('public.admin_file_documents(text, text, text, int)') is not null then
    execute 'alter function public.admin_file_documents(text, text, text, int)'
            ' rename to admin_file_documents_impl';
  end if;
end;
$do$;

-- Le « grant execute ... to authenticated » posé par la 20261108000021 a
-- suivi le renommage : la fonction impl ne doit plus être appelée
-- directement par qui que ce soit (seul le wrapper SECURITY DEFINER l'appelle).
revoke all on function
  public.admin_file_documents_impl(text, text, text, int)
  from public, anon, authenticated;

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
language plpgsql
stable
security definer
set search_path = public, extensions
as $func$
begin
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux vérificateurs partenaires';
  end if;
  return query
  select * from public.admin_file_documents_impl(
    p_statut, p_metier, p_type, p_anciennete_min_jours);
end;
$func$;

revoke all on function
  public.admin_file_documents(text, text, text, int) from public, anon;
grant execute on function
  public.admin_file_documents(text, text, text, int) to authenticated;

commit;
