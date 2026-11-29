-- ============================================================================
-- Script d'audit des droits (grants) — à exécuter sur la BASE LIVE
-- (Supabase > SQL Editor ou psql). Lecture seule : aucun changement.
--
-- Objectif (C5) : lister tout droit INSERT/UPDATE/DELETE/ALL accordé aux
-- rôles applicatifs (anon, authenticated) sur les tables du schéma public,
-- pour repérer tout droit excessif non couvert par une policy RLS stricte.
-- ============================================================================

-- 1. Tous les droits d'écriture accordés aux rôles applicatifs
select grantee, table_schema, table_name, privilege_type
  from information_schema.role_table_grants
 where table_schema = 'public'
   and grantee in ('anon', 'authenticated')
   and privilege_type in ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER')
 order by table_name, grantee, privilege_type;

-- 2. Tables du schéma public SANS row level security active (doit être vide)
select c.relname as table_sans_rls
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public'
   and c.relkind = 'r'
   and c.relrowsecurity = false
 order by 1;

-- 3. Fonctions SECURITY DEFINER dont le search_path n'est pas épinglé
--    (risque d'injection de search_path) — doit être vide
select p.proname, pg_get_function_identity_arguments(p.oid) as arguments
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public'
   and p.prosecdef = true
   and coalesce(p.proconfig::text, '') not like '%search_path%'
 order by 1;

-- 4. Tables accessibles en écriture via une policy trop large (using(true))
select schemaname, tablename, policyname, cmd
  from pg_policies
 where schemaname = 'public'
   and (qual like '%true%' or with_check like '%true%')
 order by tablename, policyname;
