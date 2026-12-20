-- Vérification en lecture seule de l'éligibilité SOS électrique.
-- Les résultats contiennent uniquement des comptes et des valeurs de configuration.

-- A. Flags de compatibilité du matching v2.
SELECT key, value_int, value_json
FROM public.app_config
WHERE key IN (
  'pro.competence_badges.enabled',
  'sos_match_v2_mode_bj'
)
ORDER BY key;

-- B. Prestataires par métier déclaré.
SELECT coalesce(metier, '(non renseigné)') AS metier, count(*) AS prestataires
FROM public.providers
GROUP BY metier
ORDER BY metier;

-- C. Prestataires possédant chacune des compétences électriques, ou au moins une.
WITH competences AS (
  SELECT
    'pro_competence'::text AS source,
    provider_id,
    competence_code
  FROM public.pro_competence
  WHERE competence_code IN ('ELEC_VEHICULE_HAB', 'SWAP_BATTERIE')
  UNION ALL
  SELECT
    'provider_skill_codes'::text AS source,
    provider_id,
    skill_code AS competence_code
  FROM public.provider_skill_codes
  WHERE skill_code IN ('ELEC_VEHICULE_HAB', 'SWAP_BATTERIE')
)
SELECT
  source,
  count(DISTINCT provider_id)
    FILTER (WHERE competence_code = 'ELEC_VEHICULE_HAB')
    AS elec_vehicule_hab,
  count(DISTINCT provider_id)
    FILTER (WHERE competence_code = 'SWAP_BATTERIE')
    AS swap_batterie,
  count(DISTINCT provider_id) AS au_moins_une_competence
FROM competences
GROUP BY source
ORDER BY source;

-- D. Prestataires couvrant chaque code de véhicule SOS électrique.
SELECT
  vehicule.code AS vehicle_code,
  count(provider.id) AS prestataires
FROM (
  VALUES ('E_MOTO'), ('E_SCOOTER'), ('E_CAR')
) AS vehicule(code)
LEFT JOIN public.providers AS provider
  ON vehicule.code = ANY(provider.vehicle_categories)
GROUP BY vehicule.code
ORDER BY vehicule.code;

-- E. Prestataires déclarant l'habilitation électrique.
SELECT count(*) AS prestataires_habilites_electrique
FROM public.providers
WHERE 'HAB_ELECTRIQUE' = ANY(habilitations);

-- F. Nombre de résultats du matching E_CAR / BATTERIE_VIDE.
-- Remplacer les deux NULL ci-dessous par les coordonnées du point à tester.
WITH coordonnees AS (
  SELECT
    NULL::double precision AS latitude,
    NULL::double precision AS longitude
)
SELECT
  CASE
    WHEN latitude IS NULL OR longitude IS NULL THEN NULL
    ELSE jsonb_array_length(
      coalesce(
        public.sos_match_providers(
          'E_CAR',
          'BATTERIE_VIDE',
          latitude,
          longitude,
          15,
          8
        ),
        '[]'::jsonb
      )
    )
  END AS prestataires_compatibles,
  CASE
    WHEN latitude IS NULL OR longitude IS NULL
      THEN 'Renseigner latitude et longitude avant le test.'
    ELSE 'Nombre de résultats de sos_match_providers.'
  END AS statut;
