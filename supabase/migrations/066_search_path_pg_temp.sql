-- ============================================================================
-- 066 — SÉCURITÉ : search_path figé avec pg_temp en dernier recours
--
-- Chaque fonction SECURITY DEFINER du schéma public doit avoir un
-- search_path explicite : sinon un attaquant ayant un CREATE dans un schéma
-- du chemin de recherche (ou dans temp) peut « éclipser » une fonction non
-- qualifiée appelée par la fonction définitrice (escalade de privilèges,
-- recommandation officielle PostgreSQL/CIS).
--
-- La convention du dépôt est `set search_path = public, extensions` : la
-- migration ajoute `pg_temp` EN DERNIER à ce chemin existant (le schéma temp
-- reste consultable mais ne peut plus masquer public), et pose la même
-- convention sur les rares fonctions definer qui n'avaient aucun search_path.
--
-- Idempotent : les fonctions ayant déjà pg_temp dans leur chemin ne sont pas
-- retouchées. Les fonctions volatiles de recopie (event triggers, etc.) ne
-- sont pas concernées : seules les fonctions definer du schéma public sont
-- parcourues.
--
-- Exécution : après 065 (renumérotée 064 -> 066 : 064_avis_etoiles existe sur main). Non destructif (aucune donnée touchée).
-- ============================================================================

begin;

-- NB : proconfig stocke la valeur de search_path telle quelle — un chemin
-- vide (`set search_path = ''`) est stocké `search_path=""` (avec guillemets).
-- On traite donc `""` comme « chemin vide » (→ convention du dépôt + pg_temp),
-- on ignore les guillemets pour détecter un pg_temp déjà présent, et on
-- réinjecte le chemin ORIGINAL (guillemets préservés) en y ajoutant pg_temp.
do $$
declare
  r      record;
  chemin text;
  nouveau text;
begin
  for r in
    select p.oid,
           p.proname,
           n.nspname as schema,
           pg_get_function_identity_arguments(p.oid) as identite,
           p.proconfig
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.prosecdef
       and p.prokind = 'f'
  loop
    chemin := null;
    if r.proconfig is not null then
      select substring(e from 'search_path=(.*)$')
        into chemin
        from unnest(r.proconfig) as e
       where e like 'search_path=%'
       limit 1;
    end if;

    if chemin is null or not exists (
      select 1
        from unnest(string_to_array(chemin, ',')) as x
       where btrim(x) not in ('', '""')
    ) then
      -- Aucun search_path figé (ou vide) : convention du dépôt + pg_temp.
      execute format(
        'alter function %I.%I(%s) set search_path = public, extensions, pg_temp',
        r.schema, r.proname, r.identite
      );
    elsif exists (
      select 1
        from unnest(string_to_array(chemin, ',')) as x
       where replace(btrim(x), '"', '') = 'pg_temp'
    ) then
      -- pg_temp déjà présent : rien à faire.
      continue;
    else
      nouveau := btrim(chemin) || ', pg_temp';
      execute format(
        'alter function %I.%I(%s) set search_path = %s',
        r.schema, r.proname, r.identite, nouveau
      );
    end if;
  end loop;
end;
$$;

commit;
