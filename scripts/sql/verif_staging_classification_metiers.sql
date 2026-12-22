-- Vérification en lecture seule de la classification des métiers.
-- Les résultats ne contiennent que des libellés, des catégories et des comptes.

-- G. Prestataires dont le métier déclaré mentionne carburant ou essence,
-- répartis par type de prestataire.
SELECT
  provider_kind,
  count(*) AS prestataires
FROM public.providers
WHERE metier ILIKE '%carburant%'
   OR metier ILIKE '%essence%'
GROUP BY provider_kind
ORDER BY provider_kind;

-- H. Prestataires par libellé du référentiel et type de prestataire.
SELECT
  metier.code,
  metier.libelle,
  coalesce(provider.provider_kind, '(aucun)') AS provider_kind,
  count(provider.id) AS prestataires
FROM public.metier AS metier
LEFT JOIN public.providers AS provider
  ON provider.metier = metier.libelle
GROUP BY metier.code, metier.libelle, provider.provider_kind
ORDER BY metier.code, provider_kind;

-- I. Résultat de la fonction de classification pour chaque libellé serveur,
-- puis pour le libellé VE non présent dans le référentiel.
WITH libelles AS (
  SELECT code, libelle
  FROM public.metier
  UNION ALL
  SELECT NULL::text AS code, 'Spécialiste batteries VE'::text AS libelle
)
SELECT
  code,
  libelle,
  public.provider_kind_from_metier(libelle) AS provider_kind
FROM libelles
ORDER BY code NULLS LAST, libelle;
