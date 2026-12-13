-- Vérification post-migration RBAC admin dynamique — lecture seule.
-- À exécuter après 20261211000002_dynamic_admin_rbac.sql.
-- Aucun SELECT ne retourne de données utilisateur ; les échecs sont signalés
-- par une exception dans le bloc DO.

do $verify$
declare
  v_count integer;
begin
  if to_regclass('public.admin_role_definitions') is null
     or to_regclass('public.admin_permission_catalog') is null
     or to_regclass('public.admin_role_permissions') is null
     or to_regclass('public.admin_roles') is null then
    raise exception 'ECHEC : une table RBAC dynamique est absente';
  end if;

  select count(*) into v_count
    from public.admin_role_definitions
   where role_code in (
     'super_admin', 'finance', 'validator', 'supervisor', 'support'
   );
  if v_count <> 5 then
    raise exception 'ECHEC : les cinq postes initiaux sont absents (% trouve)', v_count;
  end if;

  if exists (
    select 1
      from public.admin_role_definitions
     where role_code = 'super_admin'
       and is_system is distinct from true
  ) then
    raise exception 'ECHEC : super_admin n’est pas marque comme poste systeme';
  end if;

  select count(*) into v_count
    from public.admin_permission_catalog;
  if v_count <> 19 then
    raise exception 'ECHEC : catalogue de permissions inattendu (% entrées)', v_count;
  end if;

  select count(*) into v_count
    from public.admin_permission_catalog
   where config_key is not null;
  if v_count <> 15 then
    raise exception 'ECHEC : catalogue de configuration inattendu (% clés)', v_count;
  end if;

  if not exists (
    select 1
      from public.admin_role_permissions
     where role_code = 'finance'
       and permission_code = 'config.write:cash_credit_limit_fcfa'
  ) or not exists (
    select 1
      from public.admin_role_permissions
     where role_code = 'finance'
       and permission_code = 'config.write:wallet_block_threshold_fcfa'
  ) or not exists (
    select 1
      from public.admin_role_permissions
     where role_code = 'validator'
       and permission_code = 'documents.read'
  ) or not exists (
    select 1
      from public.admin_role_permissions
     where role_code = 'validator'
       and permission_code = 'documents.review'
  ) then
    raise exception 'ECHEC : permissions initiales Finance/Validator absentes';
  end if;

  if not exists (
    select 1
      from pg_constraint
     where conrelid = 'public.admin_roles'::regclass
       and conname = 'admin_roles_level_fkey'
       and contype = 'f'
       and confrelid = 'public.admin_role_definitions'::regclass
  ) then
    raise exception 'ECHEC : admin_roles.level n’est pas lie au catalogue dynamique';
  end if;

  if not exists (
    select 1
      from pg_constraint
     where conrelid = 'public.admin_role_permissions'::regclass
       and conname = 'admin_role_permissions_role_code_fkey'
       and contype = 'f'
       and confrelid = 'public.admin_role_definitions'::regclass
  ) or not exists (
    select 1
      from pg_constraint
     where conrelid = 'public.admin_role_permissions'::regclass
       and conname = 'admin_role_permissions_permission_code_fkey'
       and contype = 'f'
       and confrelid = 'public.admin_permission_catalog'::regclass
  ) then
    raise exception 'ECHEC : les clefs etrangères des permissions sont absentes';
  end if;

  if exists (
    select 1
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public'
       and c.relname in (
         'admin_role_definitions',
         'admin_permission_catalog',
         'admin_role_permissions'
       )
       and c.relrowsecurity is distinct from true
  ) then
    raise exception 'ECHEC : une table RBAC dynamique n’a pas RLS active';
  end if;

  if has_table_privilege('anon', 'public.admin_roles', 'SELECT')
     or has_table_privilege('authenticated', 'public.admin_roles', 'SELECT')
     or has_table_privilege('anon', 'public.admin_role_definitions', 'SELECT')
     or has_table_privilege('authenticated', 'public.admin_role_definitions', 'SELECT')
     or has_table_privilege('anon', 'public.admin_role_permissions', 'SELECT')
     or has_table_privilege('authenticated', 'public.admin_role_permissions', 'SELECT')
     or has_table_privilege('anon', 'public.admin_permission_catalog', 'SELECT')
     or has_table_privilege('authenticated', 'public.admin_permission_catalog', 'SELECT') then
    raise exception 'ECHEC : lecture directe d’une table RBAC autorisee';
  end if;

  if to_regprocedure('public.is_super_admin()') is null
     or not exists (
       select 1
         from pg_proc p
         join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public'
          and p.proname = 'is_super_admin'
          and pg_get_function_identity_arguments(p.oid) = ''
          and p.prosecdef
          and coalesce(p.proconfig::text, '') like '%search_path=%'
     ) then
    raise exception 'ECHEC : is_super_admin() n’est pas une fonction SECURITY DEFINER securisee';
  end if;

  if has_function_privilege(
       'authenticated', 'public.admin_contexte_courant()', 'EXECUTE'
     ) is distinct from true
     or has_function_privilege(
       'anon', 'public.admin_contexte_courant()', 'EXECUTE'
     )
     or has_function_privilege(
       'authenticated', 'public.admin_role_sauvegarder(text,text,text,text[])',
       'EXECUTE'
     ) is distinct from true
     or has_function_privilege(
       'anon', 'public.admin_role_sauvegarder(text,text,text,text[])',
       'EXECUTE'
     )
     or has_function_privilege(
       'authenticated', 'public.admin_role_supprimer(text)', 'EXECUTE'
     ) is distinct from true
     or has_function_privilege(
       'anon', 'public.admin_role_supprimer(text)', 'EXECUTE'
     )
     or has_function_privilege(
       'authenticated', 'public.admin_set_config(text,integer,text)', 'EXECUTE'
     ) is distinct from true
     or has_function_privilege(
       'anon', 'public.admin_set_config(text,integer,text)', 'EXECUTE'
     )
     or has_function_privilege(
       'authenticated', 'public.admin_file_documents(text,text,text,integer)',
       'EXECUTE'
     ) is distinct from true
     or has_function_privilege(
       'anon', 'public.admin_file_documents(text,text,text,integer)', 'EXECUTE'
     )
     or has_function_privilege(
       'authenticated', 'public.admin_valider_document(uuid,text,text,timestamptz)',
       'EXECUTE'
     ) is distinct from true
     or has_function_privilege(
       'anon', 'public.admin_valider_document(uuid,text,text,timestamptz)',
       'EXECUTE'
     ) then
    raise exception 'ECHEC : ACL des RPC RBAC/configuration/documents incorrectes';
  end if;

  if not exists (
    select 1
      from pg_policies
     where schemaname = 'public'
       and tablename = 'admin_roles'
       and policyname = 'admin_roles_select'
       and roles = '{authenticated}'
       and qual ilike '%is_super_admin%'
  ) then
    raise exception 'ECHEC : policy admin_roles_select n’utilise pas is_super_admin()';
  end if;

  if not exists (
    select 1
      from pg_policies
     where schemaname = 'public'
       and tablename = 'app_config'
       and policyname = 'app_config_update_admin'
       and roles = '{authenticated}'
       and qual ilike '%admin_peut_modifier_config%'
       and with_check ilike '%admin_peut_modifier_config%'
  ) then
    raise exception 'ECHEC : policy de modification app_config absente ou incorrecte';
  end if;

  if not exists (
    select 1
      from pg_policies
     where schemaname = 'public'
       and tablename = 'pro_document'
       and policyname = 'pro_document_lecture'
       and roles = '{authenticated}'
       and qual ilike '%admin_a_permission%'
  ) or not exists (
    select 1
      from pg_policies
     where schemaname = 'storage'
       and tablename = 'objects'
       and policyname = 'storage_documents_select'
       and roles = '{authenticated}'
       and qual ilike '%admin_a_permission%'
  ) or not exists (
    select 1
      from pg_policies
     where schemaname = 'storage'
       and tablename = 'objects'
       and policyname = 'storage_pro_documents_select'
       and roles = '{authenticated}'
       and qual ilike '%admin_a_permission%'
  ) then
    raise exception 'ECHEC : policy de lecture des documents non protegee par permission';
  end if;
end;
$verify$;

select 'OK : RBAC dynamique, is_super_admin(), politiques et ACL verifies'
  as resultat;
