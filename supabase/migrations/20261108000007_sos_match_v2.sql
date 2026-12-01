-- ============================================================================
-- MonTotem — PHASE R4 : sos_match_providers_v2 + badges de compatibilité.
--
-- Principe (spec R4, points 1, 3 et 4) :
--   - l'ANCIENNE `sos_match_providers` (sos/07) reste INCHANGÉE : c'est le
--     contrat de lecture actuel de l'app ;
--   - `sos_match_providers_v2` tient compte de la compétence requise par la
--     panne ET du niveau de sécurité requis (sos_pannes.niveau_securite_requis,
--     ajouté en R2) en s'appuyant sur pro_competence (déclaré vs vérifié) ;
--   - mode par pays via app_config : 'shadow' (défaut) = la v2 calcule avec le
--     MÊME classement que la v1 et SANS élargir la liste (comparaison seule) ;
--     'actif' = la v2 ajoute après les vérifiés les « déclarés » (jamais
--     présentés comme vérifiés). Bascule = validation humaine, un pays à
--     la fois (convention F-26 : le Bénin 'bj' est le seul pays actif) ;
--   - flag global `pro.competence_badges.enabled` = 0 par défaut : v2 et
--     badges renvoient un résultat vide tant qu'il n'est pas ouvert ;
--   - `sos_badges_panne` : badges par lot pour une liste de prestataires
--     (mode shadow : l'afficheur continue d'appeler la v1 et enrichit).
--
-- JAMAIS de document, de chemin de fichier, de pièce ni de donnée d'identité
-- dans les sorties : seulement compatibilité, niveau, qualifications dérivées
-- (codes, pas de fichiers) et nombre d'interventions réussies.
--
-- Dépend de : sos/03-07 (sos_pannes, sos_panne_competences, sos_services,
-- sos_panne_services), 20261108000005 (pro_metier/pro_competence,
-- niveau_securite_requis), 20261108000006 (pro_badges/pro_compatible_panne).
-- Non destructif, idempotent. Appliquer via :
--   supabase db query --remote --file supabase/migrations/20261108000007_sos_match_v2.sql
-- ============================================================================

begin;

-- -----------------------------------------------------------------------------
-- 1. Flags (règle 7 : DÉSACTIVÉ par défaut — kill switch global + mode pays)
-- -----------------------------------------------------------------------------
insert into public.app_config (key, value_int, note) values
  ('pro.competence_badges.enabled', 0,
   'Badges de compatibilité SOS côté client (0 = désactivé, comportement v1)')
on conflict (key) do nothing;

-- Mode par pays : 'shadow' (défaut) ou 'actif'. Bascule = validation humaine.
insert into public.app_config (key, value_json, note) values
  ('sos_match_v2_mode_bj', '"shadow"'::jsonb,
   'Mode sos_match_providers_v2 pour le Bénin : shadow = calcul de comparaison sans changer l''affichage (v1 conservée), actif = liste v2 (vérifiés puis déclarés avec avertissement)')
on conflict (key) do nothing;

create or replace function public.pro_competence_badges_flag()
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select coalesce((
    select c.value_int from public.app_config c
    where c.key = 'pro.competence_badges.enabled'
  ), 0) = 1;
$func$;

create or replace function public.sos_match_v2_mode(p_pays text default 'BJ')
returns text
language sql
stable
security definer
set search_path = public, extensions
as $func$
  select case
    when coalesce((
      select c.value_json #>> '{}'
      from public.app_config c
      where c.key = 'sos_match_v2_mode_' || lower(btrim(p_pays))
    ), 'shadow') = 'actif'
    then 'actif'
    else 'shadow'
  end;
$func$;

-- -----------------------------------------------------------------------------
-- 2. sos_badges_panne : badges par lot (jamais de document ni de pièce).
--    Qualifications DÉRIVÉES uniquement :
--      - 'diplome_verifie'     : compétence justifiée par un diplôme VALIDÉE ;
--      - 'maitre_artisan'      : attestation (maître artisan) VALIDÉE ;
--      - 'habilitation_validee': les habilitations exigées par les services
--                                de la panne sont portées par le prestataire.
-- -----------------------------------------------------------------------------
create or replace function public.sos_badges_panne(
  p_panne_code   text,
  p_provider_ids uuid[]
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $func$
declare
  v_panne text := upper(btrim(p_panne_code));
  v_hab_panne text[];
begin
  if not public.pro_competence_badges_flag() then
    return '[]'::jsonb;
  end if;

  if p_provider_ids is null or array_length(p_provider_ids, 1) is null then
    return '[]'::jsonb;
  end if;

  select coalesce(array_agg(distinct h), '{}'::text[]) into v_hab_panne
  from public.sos_panne_services ps
  join public.sos_services s on s.code = ps.service_code
  cross join lateral unnest(s.habilitations) as h
  where ps.panne_code = v_panne;

  return coalesce(jsonb_agg(
    jsonb_build_object(
      'provider_id',               t.provider_id,
      'compatibilite',             t.compatibilite,
      'niveau_securite_requis',    t.niveau_requis,
      'nb_interventions_reussies', t.nb_ok,
      'qualifications',            to_jsonb(t.quals)
    ) order by t.provider_id
  ), '[]'::jsonb)
  from (
    select
      u.provider_id,
      public.pro_compatible_panne(u.provider_id, v_panne) as compatibilite,
      (select p.niveau_securite_requis from public.sos_pannes p
       where p.code = v_panne) as niveau_requis,
      (select count(*)::integer from public.missions m
       where m.provider_id = u.provider_id and m.status = 'completed') as nb_ok,
      (
        select coalesce(array_agg(distinct q), '{}'::text[])
        from (
          select 'diplome_verifie' as q
          where exists (
            select 1 from public.pro_competence pc
            where pc.provider_id = u.provider_id
              and pc.source = 'diplome'
              and pc.niveau_valide is not null
          )
          union
          select 'maitre_artisan'
          where exists (
            select 1 from public.pro_competence pc
            where pc.provider_id = u.provider_id
              and pc.source = 'attestation'
              and pc.niveau_valide is not null
          )
          union
          select 'habilitation_validee'
          where array_length(v_hab_panne, 1) is not null
            and exists (
            select 1 from public.providers pr
            where pr.id = u.provider_id
              and pr.habilitations @> v_hab_panne
          )
        ) q
      ) as quals
    from unnest(p_provider_ids) as u(provider_id)
  ) t;
end;
$func$;

-- -----------------------------------------------------------------------------
-- 3. sos_match_providers_v2 — copie enrichie de la v1.
--    Mêmes critères de protection (dispo, approved, véhicule, habilitations,
--    services, pièce en stock si obligatoire, suspension, wallet, haversine)
--    MAIS la compétence est évaluée sur pro_competence avec le niveau de
--    sécurité requis de la panne :
--      'verifie'  : compétence requise VALIDÉE au niveau requis
--                   (panne de niveau 3 ⇒ habilitation exigée portée) ;
--      'declare'  : seulement déclarée au niveau requis ;
--      non retenu : 'non_compatible'.
--    Classement : vérifiés d'abord (total asc, distance asc — comme la v1),
--    puis déclarés en mode 'actif'. En mode 'shadow' : vérifiés SEULEMENT,
--    même classement que la v1 (comparaison sans changer l'affichage).
-- -----------------------------------------------------------------------------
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
  ) filter (where t.id is not null), '[]'::jsonb)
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

-- -----------------------------------------------------------------------------
-- 4. Grants ciblés (convention 062 / r3)
-- -----------------------------------------------------------------------------
revoke all on function public.pro_competence_badges_flag() from public, anon;
grant execute on function public.pro_competence_badges_flag() to authenticated;

revoke all on function public.sos_match_v2_mode(text) from public, anon;
grant execute on function public.sos_match_v2_mode(text) to anon, authenticated;

revoke all on function public.sos_badges_panne(text, uuid[]) from public, anon;
grant execute on function public.sos_badges_panne(text, uuid[]) to anon, authenticated;

revoke all on function
  sos_match_providers_v2(text, text, double precision, double precision, numeric, int, boolean, text)
  from public;
grant execute on function
  sos_match_providers_v2(text, text, double precision, double precision, numeric, int, boolean, text)
  to anon, authenticated;

commit;

-- ============================================================================
-- Vérifications post-application (lecture seule) :
--   select public.pro_competence_badges_flag();            -- false attendu
--   select public.sos_match_v2_mode('BJ');                 -- 'shadow' attendu
--   select public.sos_match_v2_mode('bj');                 -- 'shadow' attendu
--   select public.sos_match_providers_v2('ZEM_MOTO','BATTERIE_MORTE',6.37,2.39);
--     -- '[]' attendu tant que le flag est désactivé
-- ============================================================================
