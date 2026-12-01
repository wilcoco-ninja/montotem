-- ============================================================================
-- MONTOTEM — 20261108000008 : ADMIN PARTENAIRES (phase R5)
-- ============================================================================
-- Poste « Responsable Partenaires » (flavor admin) :
--   1. file des pièces à vérifier, filtrable par métier / type / ancienneté
--      (RPC de lecture SANS chemin de fichier — l'ouverture passe TOUJOURS
--      par admin_ouvrir_document (R2), qui audite ; l'URL signée est créée
--      par le client admin pour 5 à 15 minutes maximum, convention F-29) ;
--   2. actions : valider, refuser avec motif, fixer le niveau (1, 2, 3),
--      poser une date d'expiration, enregistrer un test pratique — les RPC
--      R2 existantes sont réutilisées telles quelles (admin_valider_document,
--      admin_valider_competence, admin_enregistrer_test_pratique) ;
--      complément : admin_valider_metier (métier déclaré → validé/refusé) ;
--   3. propositions : accepter (CRÉE l'entrée dans le référentiel), refuser
--      (admin_traiter_proposition R2), fusionner avec un alias existant
--      (nouveau statut 'fusionnee' + colonne fusion_dans — additif) ;
--   4. permissions : `admin_peut_partenaires()` — is_admin() aujourd'hui ;
--      POINT UNIQUE de bascule future vers les rôles du personnel
--      (admin_roles) : il suffira d'élargir cette fonction, sans toucher
--      aux RPC ni aux apps. Les RPC R2 gardent is_admin() (inchangées).
--
-- Conventions : security definer, search_path épinglé, revoke/grants ciblés,
-- audit admin_audit_log systématique, transaction, idempotent.
-- Dépend de : 20261108000005 (socle), 20261108000006 (RPC R2),
--             20261108000001..04 (référentiels R1).
-- ============================================================================

begin;

set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. Permission du poste Partenaires — point unique (r5 point 4)
-- -----------------------------------------------------------------------------
create or replace function public.admin_peut_partenaires()
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $func$
  -- Phase R5 : is_admin() uniquement, aucun changement de comportement.
  -- Passage futur aux rôles du personnel : élargir ICI (ex. existerait dans
  -- admin_roles avec level in ('super_admin','support')) — les RPC et les
  -- apps n'ont rien à changer.
  select public.is_admin();
$func$;

-- -----------------------------------------------------------------------------
-- 2. Propositions : statut 'fusionnee' + cible d'alias (additif)
-- -----------------------------------------------------------------------------
alter table public.proposition_referentiel drop constraint
  if exists proposition_referentiel_statut_check;
alter table public.proposition_referentiel
  add constraint proposition_referentiel_statut_check
  check (statut in ('en_attente', 'acceptee', 'refusee', 'fusionnee'));

alter table public.proposition_referentiel
  add column if not exists fusion_dans text;
-- fusion_dans : '<type>:<code>' de l'entrée de référentiel retenue comme
-- alias (ex. 'metier:mecanicien_moto'). Jamais rempli pour acceptee/refusee.

-- -----------------------------------------------------------------------------
-- 3. Aide : slug de code référentiel (sans extension externe — translitération
--    manuelle des accents français, déterministe, idempotent).
-- -----------------------------------------------------------------------------
create or replace function public.admin_slug_referentiel(p_libelle text)
returns text
language sql
immutable
set search_path = public, extensions
as $func$
  select regexp_replace(
    lower(
      translate(
        coalesce(btrim(p_libelle), ''),
        'àâäãçéèêëîïíôöõùûüúÿñÀÂÄÃÇÉÈÊËÎÏÍÔÖÕÙÛÜÚÑ',
        'aaaaaceeeeiiioooouuuuynAAAAACEEEEIIIOOOOUUUUYN'
      )
    ),
    '[^a-z0-9]+', '_', 'g'
  );
$func$;

-- -----------------------------------------------------------------------------
-- 4. FILE DES PIÈCES À VÉRIFIER — lecture metadata UNIQUEMENT (jamais le
--    chemin : toute ouverture passe par admin_ouvrir_document, auditée).
--    Filtres : statut, métier (métiers déclarés du pro), type de justificatif,
--    ancienneté (« en attente depuis plus de N jours »).
-- -----------------------------------------------------------------------------
create or replace function public.admin_file_documents(
  p_statut               text default 'a_verifier',
  p_metier               text default null,
  p_type                 text default null,
  p_anciennete_min_jours int default null
)
returns table (
  id            uuid,
  provider_id   uuid,
  nom           text,
  telephone     text,
  metiers       jsonb,
  type_code     text,
  type_libelle  text,
  statut        text,
  mime          text,
  taille        integer,
  soumis_le     timestamptz,
  jours_attente integer,
  expire_le     timestamptz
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
         d.expire_le
  from public.pro_document d
  join public.providers p on p.id = d.provider_id
  left join public.profiles pr on pr.id = d.provider_id
  left join public.justificatif_type jt on jt.code = d.type_code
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
  order by d.created_at asc;
$func$;

-- -----------------------------------------------------------------------------
-- 5. admin_valider_metier — valider / refuser le métier DÉCLARÉ d'un pro
--    (complète admin_valider_competence : pro_badges s'appuie sur ce statut).
-- -----------------------------------------------------------------------------
create or replace function public.admin_valider_metier(
  p_provider_id uuid,
  p_metier_code text,
  p_statut      text,
  p_motif       text default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid();
begin
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;
  if p_statut not in ('declare', 'valide', 'refuse') then
    raise exception 'Statut invalide (declare, valide, refuse)';
  end if;

  update public.pro_metier
     set statut = p_statut, updated_at = now()
   where provider_id = p_provider_id
     and metier_code = p_metier_code;
  if not found then
    raise exception 'Métier déclaré inconnu pour ce prestataire';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_valider_metier', p_metier_code,
          jsonb_build_object('provider_id', p_provider_id, 'statut', p_statut,
                             'motif', p_motif));
end;
$func$;

-- -----------------------------------------------------------------------------
-- 6. admin_accepter_proposition — l'admin tranche ET le référentiel est
--    créé ici (même RPC, atomique, audit + déclencheurs d'audit R1).
--    Le code est dérivé du libellé (slug) ; s'il existe déjà → erreur claire
--    invitant à utiliser la fusion (admin_fusionner_proposition).
-- -----------------------------------------------------------------------------
create or replace function public.admin_accepter_proposition(
  p_proposition_id uuid
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid     uuid := auth.uid();
  v_type    text;
  v_libelle text;
  v_code    text;
  v_cree    text;
begin
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;

  select type, libelle into v_type, v_libelle
  from public.proposition_referentiel
  where id = p_proposition_id;
  if v_type is null then
    raise exception 'Proposition inconnue';
  end if;

  v_code := public.admin_slug_referentiel(v_libelle);
  if v_code is null or length(v_code) < 2 then
    raise exception 'Libellé impropre à un code de référentiel';
  end if;

  if v_type = 'metier' then
    insert into public.metier (code, libelle, source, actif)
    values (v_code, v_libelle, 'proposition:' || p_proposition_id::text, true)
    on conflict (code) do nothing;
    if not found then
      raise exception 'Un métier avec ce code existe déjà (%). Utilisez la fusion.', v_code;
    end if;
    v_cree := 'metier:' || v_code;
  elsif v_type = 'competence' then
    insert into public.sos_competences (code, libelle)
    values (upper(v_code), v_libelle)
    on conflict (code) do nothing;
    if not found then
      raise exception 'Une compétence avec ce code existe déjà (%). Utilisez la fusion.', upper(v_code);
    end if;
    v_cree := 'competence:' || upper(v_code);
  elsif v_type = 'diplome' then
    insert into public.justificatif_type (code, libelle, source, actif)
    values (v_code, v_libelle, 'proposition:' || p_proposition_id::text, true)
    on conflict (code) do nothing;
    if not found then
      raise exception 'Un type de justificatif avec ce code existe déjà (%). Utilisez la fusion.', v_code;
    end if;
    v_cree := 'diplome:' || v_code;
  elsif v_type = 'vehicule' then
    insert into public.vehicule_type (code, libelle, source, actif)
    values (v_code, v_libelle, 'proposition:' || p_proposition_id::text, true)
    on conflict (code) do nothing;
    if not found then
      raise exception 'Un type de véhicule avec ce code existe déjà (%). Utilisez la fusion.', v_code;
    end if;
    v_cree := 'vehicule:' || v_code;
  else
    raise exception 'Type de proposition invalide';
  end if;

  update public.proposition_referentiel
     set statut = 'acceptee', traitee_par = v_uid, traitee_le = now()
   where id = p_proposition_id and statut = 'en_attente';
  if not found then
    -- Impossible en théorie (sécurise les appels concurrents).
    raise exception 'Proposition déjà traitée — vérifiez le référentiel';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_accepter_proposition', p_proposition_id::text,
          jsonb_build_object('type', v_type, 'libelle', v_libelle,
                             'cree', v_cree));
  return v_cree;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 7. admin_fusionner_proposition — le libellé proposé devient un ALIAS d'une
--    entrée existante du référentiel (tracé sur la proposition, jamais de
--    doublon créé). Le refus simple reste admin_traiter_proposition (R2).
-- -----------------------------------------------------------------------------
create or replace function public.admin_fusionner_proposition(
  p_proposition_id uuid,
  p_cible_code     text
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_uid   uuid := auth.uid();
  v_type  text;
  v_cible text := btrim(coalesce(p_cible_code, ''));
begin
  if not public.admin_peut_partenaires() then
    raise exception 'Réservé aux administrateurs';
  end if;
  select type into v_type from public.proposition_referentiel
  where id = p_proposition_id;
  if v_type is null then
    raise exception 'Proposition inconnue';
  end if;
  if v_cible = '' then
    raise exception 'Code cible requis pour fusionner';
  end if;

  -- La cible doit exister dans le référentiel correspondant au type.
  if v_type = 'metier' then
    v_cible := lower(v_cible);
    if not exists (select 1 from public.metier where code = v_cible) then
      raise exception 'Métier cible inconnu : %', v_cible;
    end if;
  elsif v_type = 'competence' then
    v_cible := upper(v_cible);
    if not exists (select 1 from public.sos_competences where code = v_cible) then
      raise exception 'Compétence cible inconnue : %', v_cible;
    end if;
  elsif v_type = 'diplome' then
    v_cible := lower(v_cible);
    if not exists (select 1 from public.justificatif_type where code = v_cible) then
      raise exception 'Type de justificatif cible inconnu : %', v_cible;
    end if;
  elsif v_type = 'vehicule' then
    v_cible := lower(v_cible);
    if not exists (select 1 from public.vehicule_type where code = v_cible) then
      raise exception 'Type de véhicule cible inconnu : %', v_cible;
    end if;
  else
    raise exception 'Type de proposition invalide';
  end if;

  update public.proposition_referentiel
     set statut      = 'fusionnee',
         fusion_dans = v_type || ':' || v_cible,
         traitee_par = v_uid,
         traitee_le  = now()
   where id = p_proposition_id and statut = 'en_attente';
  if not found then
    raise exception 'Proposition inconnue ou déjà traitée';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_fusionner_proposition', p_proposition_id::text,
          jsonb_build_object('type', v_type, 'fusion_dans',
                             v_type || ':' || v_cible));
  return v_type || ':' || v_cible;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 8. Grants ciblés (r3) — lecture et actions du poste Partenaires.
-- -----------------------------------------------------------------------------
revoke all on function public.admin_peut_partenaires() from public, anon;
grant execute on function public.admin_peut_partenaires() to authenticated;

revoke all on function public.admin_slug_referentiel(text) from public, anon;
grant execute on function public.admin_slug_referentiel(text) to authenticated;

revoke all on function
  public.admin_file_documents(text, text, text, int) from public, anon;
grant execute on function
  public.admin_file_documents(text, text, text, int) to authenticated;

revoke all on function
  public.admin_valider_metier(uuid, text, text, text) from public, anon;
grant execute on function
  public.admin_valider_metier(uuid, text, text, text) to authenticated;

revoke all on function
  public.admin_accepter_proposition(uuid) from public, anon;
grant execute on function
  public.admin_accepter_proposition(uuid) to authenticated;

revoke all on function
  public.admin_fusionner_proposition(uuid, text) from public, anon;
grant execute on function
  public.admin_fusionner_proposition(uuid, text) to authenticated;

commit;

-- ============================================================================
-- Vérifications post-application (lecture seule) :
--   select public.admin_peut_partenaires();                      -- true si admin
--   select public.admin_slug_referentiel('CQM Soudeur Niveau 2'); -- cqm_soudeur_niveau_2
--   select * from public.admin_file_documents();                 -- file à vérifier
-- ============================================================================
