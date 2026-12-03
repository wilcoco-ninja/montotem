-- ============================================================================
-- 20261109000002 — DOCUMENTS PRIVÉS : URL SIGNÉES → CHEMINS (conversion F-29)
-- ============================================================================
-- Conversion versionnée de supabase/scripts/F-29_documents_urls_courtes.sql
-- (correctif de sécurité appliqué en production) : convertit les anciennes URL
-- signées longue durée de providers.photo_cni_url / photo_cni_back_url en
-- chemins Storage. La convention (URL signée 5-15 min générée à la demande) est
-- portée par 20261108000004/05/06/08 et le code Dart (convention F-29).
-- Les UPDATE ne touchent que les lignes encore au format ancien : no-op après
-- première application. Idempotent.
-- ============================================================================

begin;

-- ---------------------------------------------------------------------------
-- 1. Recto : URL signée → chemin Storage
--    Format ancien : https://<projet>.supabase.co/storage/v1/object/sign/
--                    documents/<chemin>?token=...
--    On retire la chaîne de requête puis le préfixe de signature.
-- ---------------------------------------------------------------------------
update public.providers
   set photo_cni_url = regexp_replace(
         split_part(photo_cni_url, '?', 1),
         '^/storage/v1/object/sign/documents/', '')
 where photo_cni_url like '%/object/sign/documents/%';

-- ---------------------------------------------------------------------------
-- 2. Verso : URL signée → chemin Storage
-- ---------------------------------------------------------------------------
update public.providers
   set photo_cni_back_url = regexp_replace(
         split_part(photo_cni_back_url, '?', 1),
         '^/storage/v1/object/sign/documents/', '')
 where photo_cni_back_url like '%/object/sign/documents/%';

commit;
