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

do $$
declare
  r            record;
  chemin       text;
  elements     text[];
  nouveau      text;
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

    if chemin is null then
      -- Aucun search_path figé : adopter la convention du dépôt + pg_temp.
      execute format(
        'alter function %I.%I(%s) set search_path = public, extensions, pg_temp',
        r.schema, r.proname, r.identite
      );
    else
      elements := array(
        select btrim(x)
          from unnest(string_to_array(chemin, ',')) as x
         where btrim(x) <> ''
      );
      if 'pg_temp' = any(elements) then
        continue;
      end if;
      nouveau := array_to_string(array_append(elements, 'pg_temp'), ', ');
      execute format(
        'alter function %I.%I(%s) set search_path = %s',
        r.schema, r.proname, r.identite, nouveau
      );
    end if;
  end loop;
end;
$$;

commit;
