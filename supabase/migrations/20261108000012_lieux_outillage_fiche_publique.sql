-- ============================================================================
-- MONTOTEM — 20261108000012 : Lieux et outillage — fiche publique dérivée.
--
-- Point 4 de la phase « Lieux & Outillage ». Portée stricte : AUCUN impact
-- sur le matching, les prix ni le wallet.
--
-- pro_fiche_publique(provider_id) — RPC de LECTURE dérivée, grant anon
-- (convention pro_badges / pro_compatible_panne de la migration
-- 20261108000006). Elle ne renvoie JAMAIS :
--   - de document, de chemin de fichier, de numéro d'identité, de téléphone ;
--   - l'adresse exacte d'un lieu fixe (adresse_texte, horaires) : seulement
--     le repère local (saisi volontairement par le pro) et une position
--     ARRONDIE (précision lue dans app_config, défaut 3 décimales ≈ 110 m),
--     tant qu'aucune commande n'est acceptée ;
--   - la position d'un pro mobile (aucune coordonnée, seulement son rayon
--     de déplacement) — jamais de position en temps réel.
--
-- Contenu renvoyé : métiers (statut, niveau 1-2-3, distinction déclaré/
-- vérifié — refusés exclus), nombre d'interventions réussies, lieux
-- (fixe/mobile avec statut), outillage (déclaré/vérifié).
--
-- Un prestataire inconnu OU suspendu renvoie la même erreur
-- ('Prestataire inconnu') : aucun état interne n'est révélé publiquement.
-- Kill switch : pro.lieux_outillage.enabled (0 par défaut).
-- ============================================================================

begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. Précision publique des coordonnées d'un lieu fixe — lue dans
--    app_config (jamais codée en dur), PROPOSÉE à valider. Valeur bornée
--    entre 1 (≈ 110 km) et 4 (≈ 11 m) quel que soit le réglage.
-- -----------------------------------------------------------------------------
insert into public.app_config (key, value_int, note) values
  ('pro_lieu_precision_publique', 3,
   'Décimales de la position arrondie d''un lieu fixe sur la fiche publique (3 ≈ 110 m) — PROPOSÉ à valider')
on conflict (key) do nothing;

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

    -- Lieux : fixe = repère local + position ARRONDIE uniquement (pas
    -- d'adresse exacte) ; mobile = rayon de déplacement uniquement (jamais
    -- de coordonnées, jamais de position en temps réel).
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
    ),

    -- Outillage : liste des outils (déclaré/vérifié), jamais plus.
    'outils', (
      select coalesce(jsonb_agg(jsonb_build_object(
                 'code',     o.outil_code,
                 'libelle',  coalesce(o.libelle_libre, ot.libelle),
                 'quantite', o.quantite,
                 'statut',   o.etat,
                 'verifie',  o.etat = 'verifie')
                 order by o.outil_code), '[]'::jsonb)
        from public.pro_outillage o
        left join public.outil_type ot on ot.code = o.outil_code
       where o.provider_id = p_provider_id
    )
  );
end;
$func$;

-- -----------------------------------------------------------------------------
-- 2. Grants : lecture publique (convention pro_badges / pro_compatible_panne).
-- -----------------------------------------------------------------------------
revoke all on function public.pro_fiche_publique(uuid) from public;
grant execute on function public.pro_fiche_publique(uuid) to anon, authenticated;

commit;
