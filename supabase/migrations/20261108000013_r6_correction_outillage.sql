-- ============================================================================
-- MONTOTEM — 20261108000013 : R6 suite — CORRECTION OUTILLAGE.
--
-- Décision : le pro ne déclare JAMAIS ses outils de travail ; rien
-- d'outillage n'est public. Toute la partie « outillage » introduite par
-- les migrations 20261108000009/10/11 est supprimée ici (nouvelle migration
-- additive — les anciennes ne sont PAS modifiées).
--
-- Contenu :
--   1. flag de la suite R6 'pro.profil_etendu.enabled' (0 par défaut) ;
--   2. garde commune pro_profil_etendu_garde() pour les RPC à venir ;
--   3. SUPPRESSION de l'outillage : RPC pro_declarer_outil,
--      pro_retirer_outil, admin_valider_outil ; tables pro_outillage et
--      outil_type ; colonne sos_pannes.outillage_requis ; type 'outil'
--      dans proposition_referentiel.
--      GARDE ANTI-PERTE : chaque table est vérifiée VIDE avant suppression ;
--      si des lignes existent, la migration échoue et rien n'est supprimé
--      (à signaler, aucune donnée perdue) ;
--   4. pro_fiche_publique remplacée (create or replace, même signature) :
--      la clé « outils » disparaît — restent métiers validés, niveau
--      (1, 2, 3), déclaré/vérifié, interventions réussies, type de lieu,
--      repère local ou zone de déplacement (fixe : position arrondie, pas
--      l'adresse exacte avant commande acceptée ; mobile : jamais de
--      position exacte ni en temps réel). Revoke/grant explicites refaits ;
--   5. type 'piece' ajouté à proposition_referentiel (à la place d'outil) ;
--      pro_proposer_referentiel, admin_accepter_proposition et
--      admin_fusionner_proposition suivent (création/validation/fusion
--      de propositions de pièces dans le référentiel public.piece).
--
-- N'est PAS touché ici : pro_lieu, pro_declarer_lieu, pro_modifier_lieu,
-- pro_supprimer_lieu, admin_valider_lieu (déjà exécutés — ne pas refaire).
-- ============================================================================

begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. Flag de la suite R6 (kill switch DÉSACTIVÉ par défaut — convention R2/R4)
-- -----------------------------------------------------------------------------
insert into public.app_config (key, value_int, note) values
  ('pro.profil_etendu.enabled', 0,
   'Profil pro étendu : stock de pièces PRIVÉ (0 = désactivé)')
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- 2. Garde commune des RPC du profil étendu : flag + auth.uid() +
--    prestataire existant + non suspendu (convention pro_lieux_garde).
-- -----------------------------------------------------------------------------
create or replace function public.pro_profil_etendu_garde()
returns uuid
language plpgsql
stable
security definer
set search_path = public, extensions
as $func$
declare v_uid uuid := auth.uid();
begin
  if not coalesce((select c.value_int from public.app_config c
                    where c.key = 'pro.profil_etendu.enabled'), 0) = 1 then
    raise exception 'La fonctionnalité profil étendu est actuellement désactivée';
  end if;
  if v_uid is null then
    raise exception 'Non connecté';
  end if;
  if not exists (select 1 from public.providers pr where pr.id = v_uid) then
    raise exception 'Réservé aux prestataires';
  end if;
  if exists (select 1 from public.profiles pf
             where pf.id = v_uid and pf.is_suspended) then
    raise exception 'Compte suspendu';
  end if;
  return v_uid;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 3. Suppression de l'outillage — GARDE ANTI-PERTE de données :
--    aucune table n'est supprimée si elle contient des lignes.
-- -----------------------------------------------------------------------------
do $guard$
begin
  if to_regclass('public.pro_outillage') is not null
     and exists (select 1 from public.pro_outillage) then
    raise exception 'pro_outillage contient des lignes — suppression annulée, rien n''a été supprimé (signalez-le)';
  end if;
  if to_regclass('public.outil_type') is not null
     and exists (select 1 from public.outil_type) then
    raise exception 'outil_type contient des lignes — suppression annulée, rien n''a été supprimé (signalez-le)';
  end if;
  if to_regclass('public.proposition_referentiel') is not null
     and exists (select 1 from public.proposition_referentiel
                  where type = 'outil') then
    raise exception 'Des propositions de type ''outil'' existent — suppression annulée (traitez-les d''abord)';
  end if;
end;
$guard$;

drop function if exists public.pro_declarer_outil(text, integer, text, text);
drop function if exists public.pro_retirer_outil(text);
drop function if exists public.admin_valider_outil(uuid, text, text);

drop table if exists public.pro_outillage;
drop table if exists public.outil_type;

alter table public.sos_pannes
  drop column if exists outillage_requis;

-- -----------------------------------------------------------------------------
-- 4. proposition_referentiel : le type 'outil' disparaît, 'piece' le
--    remplace (stock de pièces du référentiel public.piece).
-- -----------------------------------------------------------------------------
alter table public.proposition_referentiel drop constraint
  if exists proposition_referentiel_type_check;
alter table public.proposition_referentiel
  add constraint proposition_referentiel_type_check
  check (type in ('metier', 'competence', 'diplome', 'vehicule', 'piece'));

-- -----------------------------------------------------------------------------
-- 5. pro_fiche_publique — SANS la clé « outils ». Même signature, mêmes
--    garanties de confidentialité (fixe : repère + position arrondie,
--    jamais l'adresse exacte ; mobile : rayon uniquement, jamais de
--    position exacte ni en temps réel ; inconnu/suspendu = même erreur).
-- -----------------------------------------------------------------------------
create or replace function public.pro_fiche_publique(p_provider_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $func$
declare
  v_precision integer := least(greatest(coalesce(
    (select c.value_int from public.app_config c
      where c.key = 'pro_lieu_precision_publique'), 3), 1), 4);
begin
  if not public.pro_lieux_flag() then
    raise exception 'La fonctionnalité lieux et outillage est actuellement désactivée';
  end if;

  -- Inconnu ou suspendu : même réponse, aucun état interne révélé.
  if not exists (select 1 from public.providers pr
                  where pr.id = p_provider_id)
     or exists (select 1 from public.profiles pf
                 where pf.id = p_provider_id and pf.is_suspended) then
    raise exception 'Prestataire inconnu';
  end if;

  return jsonb_build_object(
    'provider_id', p_provider_id,

    -- Métiers : refusés exclus, distinction déclaré/vérifié, niveau 1-2-3.
    'metiers', (
      select coalesce(jsonb_agg(jsonb_build_object(
                 'code',    pm.metier_code,
                 'libelle', mt.libelle,
                 'statut',  pm.statut,
                 'verifie', pm.statut = 'valide',
                 'niveau', (select max(coalesce(pc.niveau_valide,
                                            pc.niveau_declare))
                             from public.pro_competence pc
                             join public.competence_metier cm
                               on cm.competence_code = pc.competence_code
                             where cm.metier_code = pm.metier_code
                               and pc.provider_id = pm.provider_id))
                 order by pm.metier_code), '[]'::jsonb)
        from public.pro_metier pm
        join public.metier mt on mt.code = pm.metier_code
       where pm.provider_id = p_provider_id
         and pm.statut <> 'refuse'
    ),

    -- Interventions réussies (même source que pro_badges).
    'interventions_reussies', (
      select count(*)::integer from public.missions m
       where m.provider_id = p_provider_id
         and m.status = 'completed'
    ),

    -- Lieux UNIQUEMENT (aucune clé « outils », aucun stock — le stock de
    -- pièces est PRIVÉ). Fixe = repère local + position ARRONDIE ; mobile =
    -- rayon de déplacement uniquement.
    'lieux', (
      select coalesce(jsonb_agg(
                 case l.type
                   when 'fixe' then jsonb_build_object(
                     'type',         'fixe',
                     'statut',       l.statut,
                     'verifie',      l.statut = 'verifie',
                     'libelle',      l.libelle,
                     'repere_local', l.repere_local,
                     'latitude',     round(l.latitude::numeric, v_precision),
                     'longitude',    round(l.longitude::numeric, v_precision))
                   else jsonb_build_object(
                     'type',                 'mobile',
                     'statut',               l.statut,
                     'verifie',              l.statut = 'verifie',
                     'libelle',              l.libelle,
                     'rayon_deplacement_km', l.rayon_deplacement_km)
                 end order by l.type), '[]'::jsonb)
        from public.pro_lieu l
       where l.provider_id = p_provider_id
    )
  );
end;
$func$;

revoke all on function public.pro_fiche_publique(uuid) from public;
grant execute on function public.pro_fiche_publique(uuid)
  to anon, authenticated;

-- -----------------------------------------------------------------------------
-- 6. Propositions de référentiel : 'piece' remplace 'outil' dans les trois
--    RPC (recréation additive — mêmes signatures et comportements).
-- -----------------------------------------------------------------------------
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
  if p_type not in ('metier', 'competence', 'diplome', 'vehicule', 'piece') then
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
  elsif v_type = 'piece' then
    insert into public.piece (code, libelle, source, actif)
    values (v_code, v_libelle, 'proposition:' || p_proposition_id::text, true)
    on conflict (code) do nothing;
    if not found then
      raise exception 'Une pièce avec ce code existe déjà (%). Utilisez la fusion.', v_code;
    end if;
    v_cree := 'piece:' || v_code;
  else
    raise exception 'Type de proposition invalide';
  end if;

  update public.proposition_referentiel
     set statut = 'acceptee', traitee_par = v_uid, traitee_le = now()
   where id = p_proposition_id and statut = 'en_attente';
  if not found then
    raise exception 'Proposition déjà traitée — vérifiez le référentiel';
  end if;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_accepter_proposition', p_proposition_id::text,
          jsonb_build_object('type', v_type, 'libelle', v_libelle,
                             'cree', v_cree));
  return v_cree;
end;
$func$;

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
  elsif v_type = 'piece' then
    v_cible := lower(v_cible);
    if not exists (select 1 from public.piece where code = v_cible) then
      raise exception 'Pièce cible inconnue : %', v_cible;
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
-- 7. Grants ciblés.
-- -----------------------------------------------------------------------------
revoke all on function public.pro_profil_etendu_garde() from public, anon;
grant execute on function public.pro_profil_etendu_garde() to authenticated;

revoke all on function public.pro_proposer_referentiel(text, text, text)
  from public, anon;
grant execute on function public.pro_proposer_referentiel(text, text, text)
  to authenticated;

revoke all on function public.admin_accepter_proposition(uuid)
  from public, anon;
grant execute on function public.admin_accepter_proposition(uuid)
  to authenticated;

revoke all on function public.admin_fusionner_proposition(uuid, text)
  from public, anon;
grant execute on function public.admin_fusionner_proposition(uuid, text)
  to authenticated;

commit;
