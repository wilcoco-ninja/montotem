-- =============================================================================
-- MONTOTEM — 20261108000022 : R7 point E — VISIBILITÉ ET RECHARGE.
--
-- pro_est_visible(provider_id, niveau_panne) (STABLE, security definer) :
--   vrai si compte non suspendu, contact confirmé, recharge du compte au
--   moins égale au seuil app_config (lecture seule du wallet EXISTANT,
--   sans toucher au code de paiement), ET :
--   - niveau de panne ≤ 'pro.onboarding.visibilite_declare_niveau_max'
--     (défaut 1) → visible même en 'declare' (l'avertissement « compétence
--     déclarée, non vérifiée » est déjà affiché côté client depuis R4) ;
--   - niveau supérieur → visible seulement si état 'verifie' (machine R7 ;
--     cohabitation : statut_validation 'approved' tant que le flag R7 vaut 0)
--     ET compétence validée au niveau requis (règle pro_compatible_panne R2).
--
-- La recharge ne donne JAMAIS le badge « vérifié » ni ne change l'état de
-- vérification : elle n'entre QUE dans cette fonction de visibilité.
--
-- Intégration : sos_match_providers_v2 recréée (drop + create, MÊME
-- signature, corps original de la migration 07 avec DEUX injections
-- ciblées) :
--   - mode 'shadow' (défaut, tous pays) : chaque résultat reçoit un champ
--     `visible` (calcul et comparaison), classement INCHANGÉ ;
--   - mode 'actif' (bascule par pays via la clé existante
--     sos_match_v2_mode_<pays>, validation humaine requise) : les
--     prestataires non visibles sont exclus.
--   sos_match_providers_v1 reste INCHANGÉE.
--
-- pro_visibilite_etat(niveau_panne) : le prestataire voit DANS SON APP
-- pourquoi il n'est pas visible (étape manquante, en français), sans jamais
-- afficher de motif interne de l'équipe.
-- =============================================================================

begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. app_config (idempotent)
-- -----------------------------------------------------------------------------
insert into public.app_config (key, value_int, value_json, note) values
  ('pro.visibilite.seuil_recharge_fcfa', 0, null,
   'R7-E : solde wallet minimum (FCFA) pour être visible en SOS. DÉFAUT 0 = aucune exigence tant que la règle de recharge n''est pas validée par le propriétaire. La recharge ne donne JAMAIS le badge « vérifié ».')
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- 2. pro_est_visible (stable, security definer)
-- -----------------------------------------------------------------------------
create or replace function public.pro_est_visible(
  p_provider_id   uuid,
  p_niveau_panne  int
)
returns boolean
language plpgsql
stable
security definer
set search_path = public, extensions
as $func$
declare
  v_niveau      int;
  v_suspended   boolean;
  v_etat        text;
  v_solde       int;
  v_seuil       int;
  v_declare_max int;
  v_compat      text;
begin
  if p_provider_id is null then
    return false;
  end if;
  v_niveau := coalesce(p_niveau_panne, 1);

  -- a) Compte non suspendu (profiles.is_suspended — convention existante).
  select coalesce(pr.is_suspended, false) into v_suspended
    from public.profiles pr where pr.id = p_provider_id;
  if v_suspended is null or v_suspended then
    return false;
  end if;

  -- b) Contact confirmé (machine R7, uniquement quand son flag est ouvert :
  --    tant qu'il vaut 0, comportement historique inchangé).
  if public.pro_onboarding_flag() then
    select etat into v_etat from public.pro_compte_etat
     where provider_id = p_provider_id;
    if v_etat is null or v_etat in ('inscrit', 'suspendu', 'refuse') then
      return false;
    end if;
  end if;

  -- c) Recharge : lecture seule du wallet EXISTANT (aucune écriture, aucun
  --    changement au code de paiement). Wallet absent = solde 0.
  v_seuil := coalesce((select c.value_int from public.app_config c
                       where c.key = 'pro.visibilite.seuil_recharge_fcfa'), 0);
  select coalesce(w.balance_fcfa, 0) into v_solde
    from public.wallets w where w.provider_id = p_provider_id;
  if coalesce(v_solde, 0) < v_seuil then
    return false;
  end if;

  -- d) Compétence vs niveau de panne (règle pro_compatible_panne de R2,
  --    avec le niveau requis fourni par l'appelant).
  v_compat := public.pro_compatible_panne_par_niveau(p_provider_id, v_niveau);

  -- e) Plafond de visibilité « déclaré » (défaut 1 — validé par le
  --    propriétaire en R7).
  v_declare_max := coalesce((select c.value_int from public.app_config c
                             where c.key =
                               'pro.onboarding.visibilite_declare_niveau_max'),
                            1);
  if v_niveau <= v_declare_max then
    return v_compat in ('verifie', 'declare');
  end if;

  -- Niveau supérieur : « vérifié » seulement.
  if v_compat <> 'verifie' then
    return false;
  end if;
  if public.pro_onboarding_flag() then
    return v_etat = 'verifie';
  end if;
  -- Cohabitation (flag R7 fermé) : l'approbation historique vaut vérification.
  return exists (select 1 from public.providers pr
                  where pr.id = p_provider_id
                    and pr.statut_validation = 'approved');
end;
$func$;

revoke all on function public.pro_est_visible(uuid, int) from public, anon;
grant execute on function public.pro_est_visible(uuid, int) to authenticated;

-- -----------------------------------------------------------------------------
-- 3. pro_compatible_panne_par_niveau — même règle que pro_compatible_panne
--    (R2 : 'verifie' si compétence VALIDÉE au niveau requis ; 'declare' si
--    seulement déclarée) mais le niveau requis est fourni par l'appelant.
-- -----------------------------------------------------------------------------
create or replace function public.pro_compatible_panne_par_niveau(
  p_provider_id uuid,
  p_niveau      int
)
returns text
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select case
    when exists (
      select 1 from public.pro_competence pc
       where pc.provider_id = p_provider_id
         and coalesce(pc.niveau_valide, 0) >= p_niveau
         and pc.competence_code in (
           select c.skill_code from public.sos_panne_competences c
            join public.sos_pannes p on p.code = c.panne_code
           where coalesce(p.niveau_securite_requis, 1) = p_niveau))
      then 'verifie'
    when exists (
      select 1 from public.pro_competence pc
       where pc.provider_id = p_provider_id
         and pc.niveau_declare >= p_niveau
         and pc.competence_code in (
           select c.skill_code from public.sos_panne_competences c
            join public.sos_pannes p on p.code = c.panne_code
           where coalesce(p.niveau_securite_requis, 1) = p_niveau))
      then 'declare'
    else 'non_compatible'
  end;
$func$;

revoke all on function public.pro_compatible_panne_par_niveau(uuid, int)
  from public, anon;
grant execute on function public.pro_compatible_panne_par_niveau(uuid, int)
  to authenticated;

-- -----------------------------------------------------------------------------
-- 4. sos_match_providers_v2 — drop + recréation (MÊME signature, corps
--    original de la migration 07 + 2 injections R7-E uniquement).
-- -----------------------------------------------------------------------------
drop function if exists public.sos_match_providers_v2(
  text, text, double precision, double precision, numeric, int, boolean, text);

create or replace function sos_match_providers_v2(
  p_vehicule       text,
  p_panne          text,
  p_lat            double precision,
  p_lng            double precision,
  p_rayon_km       numeric default 15,
  p_limit          int    default 5,
  p_verifies_seuls boolean default false,
  p_pays           text   default 'BJ'
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $func$
declare
  v_vehicule   text := upper(btrim(p_vehicule));
  v_panne      text := upper(btrim(p_panne));
  v_existe     boolean;
  v_piece_code text;
  v_piece_obl  boolean;
  v_comp       text[];
  v_hab        text[];
  v_services   text[];
  v_requis     smallint;
  v_mode       text;
begin
  -- Autorité serveur : tout est coupé tant que le flag global est fermé.
  if not public.pro_competence_badges_flag() then
    return '[]'::jsonb;
  end if;
  v_mode := public.sos_match_v2_mode(p_pays);

  -- Validation stricte, identique à la v1 : la panne doit être déclarée
  -- compatible avec le véhicule.
  select true into v_existe
  from sos_pannes p
  join sos_panne_vehicules pv on pv.panne_code = p.code
  where p.code = v_panne and pv.vehicule_code = v_vehicule
  limit 1;

  if v_existe is null then
    raise exception 'PANNE_INCOMPATIBLE : la panne % n''est pas autorisée pour le véhicule %',
      v_panne, v_vehicule;
  end if;

  select sp.piece_code, sp.piece_obligatoire,
         coalesce(sp.niveau_securite_requis, 1)
    into v_piece_code, v_piece_obl, v_requis
  from sos_pannes sp
  where sp.code = v_panne;
  v_requis := coalesce(v_requis, 1);

  select coalesce(array_agg(distinct c.skill_code), '{}') into v_comp
  from sos_panne_competences c
  where c.panne_code = v_panne;

  select coalesce(array_agg(distinct h), '{}') into v_hab
  from (
    select unnest(s.habilitations) as h
    from sos_panne_services ps
    join sos_services s on s.code = ps.service_code
    where ps.panne_code = v_panne
  ) hab;

  select coalesce(array_agg(distinct ps.service_code), '{}') into v_services
  from sos_panne_services ps
  where ps.panne_code = v_panne;

  return coalesce(jsonb_agg(
    jsonb_build_object(
      'id',                        t.id,
      'nom',                       t.nom,
      'business_name',             t.business_name,
      'metier',                    t.metier,
      'telephone',                 t.telephone,
      'note_moyenne',              t.note_moyenne,
      'distance_km',               t.distance_km,
      'rayon_max_km',              t.rayon_max_km,
      'sos_services',              to_jsonb(t.services_match),
      'habilitations',             to_jsonb(t.habilitations),
      'competences',               to_jsonb(t.competences),
      'compatibilite',             t.compatibilite,
      'niveau_securite_requis',    v_requis,
      'nb_interventions_reussies', t.nb_ok,
      'qualifications',            to_jsonb(t.quals),
      -- R7-E : visibilité calculée (mode 'shadow' : annotation seule,
      -- classement inchangé ; mode 'actif' : exclusion plus bas).
      'visible', case when v_mode = 'shadow'
                      then public.pro_est_visible(t.id, v_requis::int)
                      else true end,
      'devis', jsonb_build_object(
        'main_oeuvre_fcfa', t.mo_fcfa,
        'piece_code',       v_piece_code,
        'piece_libelle',    t.piece_libelle,
        'piece_prix_fcfa',  t.piece_prix,
        'piece_stock',      t.piece_stock,
        'deplacement_fcfa', t.deplacement_fcfa,
        'total_fcfa',       t.total_fcfa,
        'tarif_km_garanti', t.tarif_km_fcfa
      )
    ) order by (t.compatibilite = 'verifie') desc,
              t.total_fcfa asc,
              t.distance_km asc
  ) filter (where t.id is not null
            -- R7-E : mode 'actif' (bascule par pays, validation
            -- humaine) : les prestataires non visibles sont exclus.
            and (v_mode <> 'actif'
                 or public.pro_est_visible(t.id, v_requis::int))),
        '[]'::jsonb)
  from (
    select
      p.id,
      p.business_name as nom,
      p.business_name,
      p.metier,
      prof.phone as telephone,
      p.note_moyenne,
      p.rayon_max_km,
      p.tarif_km_fcfa,
      p.habilitations,
      p.sos_services as services_match,
      haversine_km(p.latitude, p.longitude, p_lat, p_lng) as distance_km,
      pn.main_oeuvre_fcfa as mo_fcfa,
      piece.prix_fcfa     as piece_prix,
      piece.stock         as piece_stock,
      piece.libelle       as piece_libelle,
      greatest(
        p.frais_deplacement_min_fcfa,
        ceil(p.tarif_km_fcfa
             * least(
                 haversine_km(p.latitude, p.longitude, p_lat, p_lng),
                 p.rayon_max_km::numeric
               ) / 50.0)::int * 50
      )::int as deplacement_fcfa,
      (
        pn.main_oeuvre_fcfa
        + coalesce(piece.prix_fcfa, 0)
        + greatest(
            p.frais_deplacement_min_fcfa,
            ceil(p.tarif_km_fcfa
                 * least(
                     haversine_km(p.latitude, p.longitude, p_lat, p_lng),
                     p.rayon_max_km::numeric
                   ) / 50.0)::int * 50
          )::int
      ) as total_fcfa,
      case
        when exists (
          select 1 from public.pro_competence pc
          where pc.provider_id = p.id
            and coalesce(pc.niveau_valide, 0) >= v_requis
            and pc.competence_code = any (v_comp)
        ) then 'verifie'
        when exists (
          select 1 from public.pro_competence pc
          where pc.provider_id = p.id
            and pc.niveau_declare >= v_requis
            and pc.competence_code = any (v_comp)
        ) then 'declare'
        else 'non_compatible'
      end as compatibilite,
      (
        select count(*)::integer from public.missions m
        where m.provider_id = p.id and m.status = 'completed'
      ) as nb_ok,
      (
        select coalesce(array_agg(distinct q), '{}'::text[])
        from (
          select 'diplome_verifie' as q
          where exists (
            select 1 from public.pro_competence pc
            where pc.provider_id = p.id
              and pc.source = 'diplome'
              and pc.niveau_valide is not null
          )
          union
          select 'maitre_artisan'
          where exists (
            select 1 from public.pro_competence pc
            where pc.provider_id = p.id
              and pc.source = 'attestation'
              and pc.niveau_valide is not null
          )
          union
          select 'habilitation_validee'
          where array_length(v_hab, 1) is not null
            and p.habilitations @> v_hab
        ) q
      ) as quals
    from providers p
    join sos_pannes pn on pn.code = v_panne
    left join profiles prof on prof.id = p.id
    left join lateral (
      select ci.prix_fcfa, ci.stock, ci.piece_libelle as libelle
      from provider_catalog_items ci
      where ci.provider_id = p.id
        and ci.piece_code  = v_piece_code
        and ci.prix_fcfa is not null
        and ci.stock > 0
      order by ci.prix_fcfa asc
      limit 1
    ) piece on true
    where p.disponible is true
      and p.statut_validation = 'approved'
      and not exists (
        select 1 from profiles pf
        where pf.id = p.id and pf.is_suspended
      )
      and not exists (
        select 1 from wallets w
        where w.provider_id = p.id and w.blocked
      )
      and p.vehicle_categories @> array[v_vehicule]
      and p.habilitations @> coalesce(v_hab, '{}'::text[])
      and p.sos_services && coalesce(v_services, '{}'::text[])
      -- Compétence requise AU NIVEAU DE SÉCURITÉ requis : vérifiée ou déclarée
      -- (pro_competence, R2) — la v1 restait sur provider_skill_codes.valide.
      and exists (
        select 1 from public.pro_competence pc
        where pc.provider_id = p.id
          and pc.competence_code = any (v_comp)
          and greatest(coalesce(pc.niveau_valide, 0), pc.niveau_declare)
                >= v_requis
      )
      and (
        v_piece_obl is not true
        or (v_piece_code is not null and piece.stock is not null and piece.stock > 0)
      )
      and haversine_km(p.latitude, p.longitude, p_lat, p_lng)
            <= least(p_rayon_km, p.rayon_max_km::numeric)
      and public.pro_compatible_panne(p.id, v_panne) in
            ('verifie', 'declare')
      and (
        public.pro_compatible_panne(p.id, v_panne) = 'verifie'
        or (v_mode = 'actif' and coalesce(p_verifies_seuls, false) is false)
      )
    order by
      haversine_km(p.latitude, p.longitude, p_lat, p_lng) asc
    limit greatest(1, least(coalesce(p_limit, 5), 20))
  ) t;
end;
$func$;

revoke all on function
  sos_match_providers_v2(text, text, double precision, double precision, numeric, int, boolean, text)
  from public;
grant execute on function
  sos_match_providers_v2(text, text, double precision, double precision, numeric, int, boolean, text)
  to anon, authenticated;

-- -----------------------------------------------------------------------------
-- 5. pro_visibilite_etat — le prestataire voit DANS SON APP pourquoi il
--    n'est pas visible (étape manquante, en français), SANS jamais afficher
--    de motif interne de l'équipe.
-- -----------------------------------------------------------------------------
create or replace function public.pro_visibilite_etat(
  p_niveau_panne int default 1
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $func$
declare
  v_uid    uuid;
  v_etat   text;
  v_solde  int;
  v_seuil  int;
  v_compat text;
  v_visible boolean;
  v_flag   boolean := public.pro_onboarding_flag();
begin
  v_uid := auth.uid();
  if v_uid is null then
    raise exception 'Non connecté';
  end if;
  if not exists (select 1 from public.providers pr where pr.id = v_uid) then
    raise exception 'Réservé aux prestataires';
  end if;
  if p_niveau_panne not between 1 and 3 then
    raise exception 'Niveau invalide (1, 2 ou 3)';
  end if;

  select etat into v_etat from public.pro_compte_etat
   where provider_id = v_uid;

  v_seuil := coalesce((select c.value_int from public.app_config c
                       where c.key = 'pro.visibilite.seuil_recharge_fcfa'), 0);
  select coalesce(w.balance_fcfa, 0) into v_solde
    from public.wallets w where w.provider_id = v_uid;
  v_compat := public.pro_compatible_panne_par_niveau(v_uid, p_niveau_panne);
  v_visible := public.pro_est_visible(v_uid, p_niveau_panne);

  return jsonb_build_object(
    'niveau', p_niveau_panne,
    'visible', v_visible,
    'contact_ok',
      case when v_flag then
        coalesce(v_etat, 'inscrit') not in ('inscrit', 'suspendu', 'refuse')
      else true end,
    'recharge_ok', coalesce(v_solde, 0) >= v_seuil,
    'solde_fcfa', coalesce(v_solde, 0),
    'seuil_fcfa', v_seuil,
    'competence_ok', v_compat in ('verifie', 'declare'),
    'verifie_ok', v_compat = 'verifie'
        and (not v_flag or coalesce(v_etat, '') = 'verifie'),
    'etat', coalesce(v_etat, 'inscrit'),
    -- Message FR : la PREMIÈRE étape manquante, sans motif interne.
    'message', case
      when coalesce((select coalesce(pr.is_suspended, false)
                       from public.profiles pr where pr.id = v_uid), false)
        then 'Votre compte est suspendu : contactez notre équipe.'
      when v_flag and coalesce(v_etat, 'inscrit') in ('inscrit', 'refuse')
        then 'Confirmez d''abord votre contact (email ou téléphone).'
      when coalesce(v_solde, 0) < v_seuil
        then 'Rechargez votre portefeuille (minimum '
             || v_seuil::text || ' FCFA) pour être visible.'
      when v_compat = 'non_compatible'
        then 'Déclarez les compétences requises pour ce niveau de panne.'
      when p_niveau_panne > coalesce(
             (select c.value_int from public.app_config c
              where c.key = 'pro.onboarding.visibilite_declare_niveau_max'), 1)
           and v_compat <> 'verifie'
        then 'Faites vérifier votre compétence au niveau requis pour ce niveau de panne.'
      when v_flag and v_compat = 'verifie'
           and coalesce(v_etat, '') <> 'verifie'
        then 'Votre dossier doit être vérifié par l''équipe partenaires.'
      when v_visible then 'Vous êtes visible pour ce niveau de panne.'
      else 'Votre visibilité est en cours de finalisation.'
    end);
end;
$func$;

revoke all on function public.pro_visibilite_etat(int) from public, anon;
grant execute on function public.pro_visibilite_etat(int) to authenticated;

commit;
