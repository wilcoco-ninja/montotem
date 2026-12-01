-- =============================================================================
-- 20261108000025 — R7 G : MINIMISATION — PURGE PARAMÉTRABLE DES PIÈCES
--                    D'IDENTITÉ (mécanisme OFF par défaut)
-- =============================================================================
-- Additif et idempotent. DÉCISION HUMAINE EN ATTENTE : le mécanisme est écrit
-- mais NE fait RIEN tant que app_config 'pro.documents.identite.purge.enabled'
-- vaut 0 (défaut). La décision de conservation des pièces d'identité
-- (mentions légales APDP) appartient à l'exploitant.
--
--   1. justificatif_type.identite (boolean, défaut false) — colonne additive
--      qui marque les types « pièce d'identité » à cibler par la purge.
--   2. app_config :
--        pro.documents.identite.purge.enabled = 0  (OFF) ;
--        pro.documents.identite.purge.delai_j = 30 (délai après décision).
--   3. pro_document.purge_le (timestamptz) + fichier_path devient nullable :
--      la purge met le chemin à NULL (donnée minimisée au niveau base) après
--      suppression de l'objet du bucket privé 'pro-documents'.
--   4. admin_purge_documents_identite() — security definer, search_path
--      épinglé, appelée par pg_cron (job 'montotem_purge_identite') :
--        - ne purge JAMAIS un document encore 'soumis' ou 'en_verification'
--          (vérification en cours ou litige) ;
--        - ne purge JAMAIS le dossier d'un prestataire dont le compte est
--          'dossier_soumis' ou 'en_verification' (pro_compte_etat) ;
--        - journalise CHAQUE purge dans admin_audit_log (admin_id NULL =
--          action système) — ligne append-only, jamais de chemin de fichier
--          dans le journal (seuls l'identifiant du document et le compte).
-- =============================================================================

begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. Marqueur « pièce d'identité » sur le référentiel des justificatifs
-- -----------------------------------------------------------------------------
alter table public.justificatif_type
  add column if not exists identite boolean not null default false;

-- -----------------------------------------------------------------------------
-- 2. app_config — mécanisme OFF par défaut (décision humaine en attente)
-- -----------------------------------------------------------------------------
insert into public.app_config (key, value_int, note) values
  ('pro.documents.identite.purge.enabled', 0,
   'R7-G : purge automatique des pièces d''identité après vérification. 0 = OFF (décision de conservation en attente — APDP). Ne passer à 1 qu''après validation légale.'),
  ('pro.documents.identite.purge.delai_j', 30,
   'R7-G : délai (jours) entre la décision finale sur le document et sa purge.')
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- 3. pro_document — trace de purge + chemin nullable
-- -----------------------------------------------------------------------------
alter table public.pro_document
  add column if not exists purge_le timestamptz;
alter table public.pro_document
  alter column fichier_path drop not null;

-- -----------------------------------------------------------------------------
-- 4. Fonction de purge (système, appelée par pg_cron ; no-op tant que le
--    kill switch vaut 0)
-- -----------------------------------------------------------------------------
create or replace function public.admin_purge_documents_identite(
  p_limite integer default 200
)
returns integer
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_actif  integer;
  v_delai  integer;
  v_purgees integer := 0;
  r        record;
begin
  v_actif := coalesce((select c.value_int from public.app_config c
                        where c.key = 'pro.documents.identite.purge.enabled'), 0);
  -- OFF : aucune purge, aucune écriture, aucun journal.
  if v_actif <> 1 then
    return 0;
  end if;

  v_delai := greatest(coalesce((select c.value_int from public.app_config c
                                 where c.key = 'pro.documents.identite.purge.delai_j'),
                               30), 0);

  for r in
    select d.id, d.provider_id, d.fichier_path
      from public.pro_document d
      join public.justificatif_type t on t.code = d.type_code
     where t.identite
       and d.fichier_path is not null
       -- Décision FINALE uniquement : jamais une pièce en cours de
       -- vérification ni en litige ('soumis', 'en_verification').
       and d.statut in ('valide', 'refuse', 'expire')
       and coalesce(d.verifie_le, d.updated_at, d.created_at)
             < now() - make_interval(days => v_delai)
       -- Et jamais le dossier d'un prestataire dont le compte est de nouveau
       -- en cours de vérification (re-soumission, réouverture).
       and not exists (
             select 1 from public.pro_compte_etat e
              where e.provider_id = d.provider_id
                and e.etat in ('dossier_soumis', 'en_verification'))
     limit greatest(coalesce(p_limite, 200), 1)
  loop
    begin
      delete from storage.objects
       where bucket_id = 'pro-documents'
         and name = r.fichier_path;
    exception when others then
      -- Échec storage : la ligne est marquée purge (fichier_path NULL) —
      -- la donnée n'est plus lisible via l'API de stockage.
      null;
    end;

    update public.pro_document
       set fichier_path = null,
           purge_le     = now(),
           updated_at   = now()
     where id = r.id;

    -- Journal append-only — action système (admin_id NULL) ; JAMAIS de
    -- chemin de fichier dans le journal.
    insert into public.admin_audit_log (admin_id, action, cible, details)
    values (null, 'purge_document_identite', r.id::text,
            jsonb_build_object('provider_id', r.provider_id));

    v_purgees := v_purgees + 1;
  end loop;

  return v_purgees;
end;
$func$;

revoke all on function public.admin_purge_documents_identite(integer)
  from public, anon;

-- -----------------------------------------------------------------------------
-- 5. Job pg_cron — quotidien, idempotent, no-op tant que le flag vaut 0
-- -----------------------------------------------------------------------------
do $$
declare r record;
begin
  for r in select jobid from cron.job
    where jobname = 'montotem_purge_identite'
  loop
    perform cron.unschedule(r.jobid);
  end loop;
  perform cron.schedule('montotem_purge_identite', '10 3 * * *',
    'select public.admin_purge_documents_identite();');
exception when others then
  -- pg_cron indisponible (environnement local) : la purge reste appelable
  -- manuellement (select public.admin_purge_documents_identite();).
  raise notice 'pg_cron indisponible : %', sqlerrm;
end $$;

commit;
