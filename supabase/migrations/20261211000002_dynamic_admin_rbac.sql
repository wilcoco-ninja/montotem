-- ============================================================================
-- 20261211000002 — RBAC admin dynamique, permissions serveur fail-closed
--
-- Les rôles et leurs permissions sont gérés par le super_admin. Le catalogue
-- des permissions reste fermé : chaque entrée correspond à une capacité
-- explicitement vérifiée par le serveur. Les anciens points d'entrée fondés
-- sur is_admin() deviennent super_admin-only jusqu'à leur migration dédiée.
-- ============================================================================

begin;

create table if not exists public.admin_role_definitions (
  role_code text primary key
    check (role_code ~ '^[a-z][a-z0-9_]{1,39}$'),
  display_name text not null,
  description text not null default '',
  is_system boolean not null default false,
  created_by uuid,
  updated_by uuid,
  created_at timestamptz not null default pg_catalog.now(),
  updated_at timestamptz not null default pg_catalog.now()
);

create table if not exists public.admin_permission_catalog (
  permission_code text primary key
    check (permission_code ~ '^[a-z][a-z0-9_.:-]{1,119}$'),
  display_name text not null,
  category text not null,
  config_key text unique
);

create table if not exists public.admin_role_permissions (
  role_code text not null
    references public.admin_role_definitions(role_code) on delete cascade,
  permission_code text not null
    references public.admin_permission_catalog(permission_code) on delete cascade,
  created_by uuid,
  created_at timestamptz not null default pg_catalog.now(),
  primary key (role_code, permission_code)
);

alter table public.admin_role_definitions enable row level security;
alter table public.admin_permission_catalog enable row level security;
alter table public.admin_role_permissions enable row level security;
revoke all on public.admin_role_definitions from public, anon, authenticated;
revoke all on public.admin_permission_catalog from public, anon, authenticated;
revoke all on public.admin_role_permissions from public, anon, authenticated;

insert into public.admin_role_definitions
  (role_code, display_name, description, is_system)
values
  ('super_admin', 'Administrateur principal',
   'Accès complet; poste réservé et non modifiable.', true),
  ('finance', 'Finances & MoMo',
   'Configuration des plafonds wallet autorisés.', false),
  ('validator', 'Validation des dossiers',
   'Lecture et traitement des documents KYC.', false),
  ('supervisor', 'Superviseur Tour de Contrôle',
   'Aucune action non migrée n’est accordée par défaut.', false),
  ('support', 'Support Client & Signalements',
   'Aucune action non migrée n’est accordée par défaut.', false)
on conflict (role_code) do nothing;

insert into public.admin_permission_catalog
  (permission_code, display_name, category, config_key)
values
  ('admin.route.finance_config', 'Plafonds cash / wallet', 'Modules', null),
  ('admin.route.documents', 'Documents KYC', 'Modules', null),
  ('documents.read', 'Lire les documents KYC', 'Documents', null),
  ('documents.review', 'Valider ou refuser les documents KYC', 'Documents', null),
  ('config.write:cash_credit_limit_fcfa', 'Modifier le plafond global de dette cash',
   'Configuration finance', 'cash_credit_limit_fcfa'),
  ('config.write:wallet_block_threshold_fcfa', 'Modifier le seuil de blocage wallet',
   'Configuration finance', 'wallet_block_threshold_fcfa'),
  ('config.write:ride_zemidjan_base_fcfa', 'Modifier le tarif de départ Zémidjan',
   'Configuration tarifs', 'ride_zemidjan_base_fcfa'),
  ('config.write:ride_zemidjan_per_km_fcfa', 'Modifier le tarif/km Zémidjan',
   'Configuration tarifs', 'ride_zemidjan_per_km_fcfa'),
  ('config.write:ride_cloboto_base_fcfa', 'Modifier le tarif de départ Cloboto',
   'Configuration tarifs', 'ride_cloboto_base_fcfa'),
  ('config.write:ride_cloboto_per_km_fcfa', 'Modifier le tarif/km Cloboto',
   'Configuration tarifs', 'ride_cloboto_per_km_fcfa'),
  ('config.write:ride_kloboto_base_fcfa', 'Modifier le tarif de départ Kloboto',
   'Configuration tarifs', 'ride_kloboto_base_fcfa'),
  ('config.write:ride_kloboto_per_km_fcfa', 'Modifier le tarif/km Kloboto',
   'Configuration tarifs', 'ride_kloboto_per_km_fcfa'),
  ('config.write:deplacement_atelier_fcfa_km', 'Modifier le tarif/km atelier',
   'Configuration tarifs', 'deplacement_atelier_fcfa_km'),
  ('config.write:deplacement_garage_fcfa_km', 'Modifier le tarif/km garage',
   'Configuration tarifs', 'deplacement_garage_fcfa_km'),
  ('config.write:deplacement_station_fcfa_km', 'Modifier le tarif/km station',
   'Configuration tarifs', 'deplacement_station_fcfa_km'),
  ('config.write:sos_deplacement_express_fcfa_km', 'Modifier le tarif/km SOS express',
   'Configuration tarifs', 'sos_deplacement_express_fcfa_km'),
  ('config.write:sos_remorquage_fcfa_km', 'Modifier le tarif/km remorquage',
   'Configuration tarifs', 'sos_remorquage_fcfa_km'),
  ('config.write:nuit_debut_heure', 'Modifier l’heure de début du mode nuit',
   'Configuration opérationnelle', 'nuit_debut_heure'),
  ('config.write:nuit_fin_heure', 'Modifier l’heure de fin du mode nuit',
   'Configuration opérationnelle', 'nuit_fin_heure')
on conflict (permission_code) do nothing;

insert into public.admin_role_permissions (role_code, permission_code)
select 'finance', p.permission_code
  from public.admin_permission_catalog p
 where p.permission_code in (
   'admin.route.finance_config',
   'config.write:cash_credit_limit_fcfa',
   'config.write:wallet_block_threshold_fcfa'
 )
on conflict do nothing;

insert into public.admin_role_permissions (role_code, permission_code)
select 'validator', p.permission_code
  from public.admin_permission_catalog p
 where p.permission_code in (
   'admin.route.documents', 'documents.read', 'documents.review'
 )
on conflict do nothing;

alter table public.admin_roles
  drop constraint if exists admin_roles_level_check;
alter table public.admin_roles
  drop constraint if exists admin_roles_level_fkey;
alter table public.admin_roles
  add constraint admin_roles_level_fkey
  foreign key (level) references public.admin_role_definitions(role_code)
  on update cascade on delete restrict;

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select public.is_super_admin();
$function$;

create or replace function public.admin_a_un_poste()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select auth.uid() is not null
     and exists (
       select 1
         from public.admin_roles ar
        where ar.user_id = auth.uid()
     );
$function$;

create or replace function public.admin_a_permission(p_permission_code text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select coalesce(
    p_permission_code is not null
    and exists (
      select 1
        from public.admin_permission_catalog pc
       where pc.permission_code = p_permission_code
    )
    and (
      public.is_super_admin()
      or exists (
        select 1
          from public.admin_roles ar
          join public.admin_role_permissions rp
            on rp.role_code = ar.level
         where ar.user_id = auth.uid()
           and rp.permission_code = p_permission_code
      )
    ),
    false
  );
$function$;

create or replace function public.admin_peut_modifier_config(p_key text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select p_key is not null
     and exists (
       select 1
         from public.admin_permission_catalog pc
        where pc.config_key = p_key
          and pc.permission_code = 'config.write:' || p_key
     )
     and public.admin_a_permission('config.write:' || p_key);
$function$;

create or replace function public.admin_contexte_courant()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_code text;
  v_nom text;
  v_permissions jsonb;
begin
  select ar.level, rd.display_name
    into v_code, v_nom
    from public.admin_roles ar
    join public.admin_role_definitions rd on rd.role_code = ar.level
   where ar.user_id = auth.uid();

  if not found then
    return pg_catalog.jsonb_build_object(
      'role_code', null, 'role_name', null, 'permissions', '[]'::jsonb
    );
  end if;

  if v_code = 'super_admin' then
    v_permissions := '["*"]'::jsonb;
  else
    select coalesce(
      pg_catalog.jsonb_agg(rp.permission_code order by rp.permission_code),
      '[]'::jsonb
    )
      into v_permissions
      from public.admin_role_permissions rp
     where rp.role_code = v_code;
  end if;

  return pg_catalog.jsonb_build_object(
    'role_code', v_code,
    'role_name', v_nom,
    'permissions', v_permissions
  );
end;
$function$;

create or replace function public.admin_role_definitions_lister()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if not public.is_super_admin() then
    raise exception 'RESERVE_SUPER_ADMIN' using errcode = '42501';
  end if;
  return (
    select coalesce(
      pg_catalog.jsonb_agg(
        pg_catalog.jsonb_build_object(
          'role_code', rd.role_code,
          'display_name', rd.display_name,
          'description', rd.description,
          'is_system', rd.is_system,
          'permissions', coalesce((
            select pg_catalog.jsonb_agg(rp.permission_code
                                        order by rp.permission_code)
              from public.admin_role_permissions rp
             where rp.role_code = rd.role_code
          ), '[]'::jsonb)
        ) order by rd.display_name
      ),
      '[]'::jsonb
    )
      from public.admin_role_definitions rd
  );
end;
$function$;

create or replace function public.admin_permission_catalogue_lister()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if not public.is_super_admin() then
    raise exception 'RESERVE_SUPER_ADMIN' using errcode = '42501';
  end if;
  return (
    select coalesce(
      pg_catalog.jsonb_agg(
        pg_catalog.jsonb_build_object(
          'permission_code', pc.permission_code,
          'display_name', pc.display_name,
          'category', pc.category,
          'config_key', pc.config_key
        ) order by pc.category, pc.display_name
      ),
      '[]'::jsonb
    )
      from public.admin_permission_catalog pc
  );
end;
$function$;

create or replace function public.admin_roles_assignations_lister()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if not public.is_super_admin() then
    raise exception 'RESERVE_SUPER_ADMIN' using errcode = '42501';
  end if;
  return (
    select coalesce(
      pg_catalog.jsonb_agg(
        pg_catalog.jsonb_build_object(
          'user_id', ar.user_id,
          'level', ar.level,
          'granted_by', ar.granted_by,
          'created_at', ar.created_at,
          'first_name', p.first_name,
          'last_name', p.last_name,
          'phone', p.phone,
          'email', p.email
        ) order by (ar.level = 'super_admin') desc, ar.created_at desc
      ),
      '[]'::jsonb
    )
      from public.admin_roles ar
      left join public.profiles p on p.id = ar.user_id
  );
end;
$function$;

create or replace function public.admin_role_sauvegarder(
  p_role_code text,
  p_display_name text,
  p_description text,
  p_permission_codes text[] default array[]::text[]
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_code text := pg_catalog.lower(pg_catalog.btrim(p_role_code));
  v_nom text := pg_catalog.btrim(p_display_name);
  v_description text := pg_catalog.btrim(coalesce(p_description, ''));
  v_system boolean;
  v_existe boolean;
begin
  if not public.admin_peut_gerer_postes() then
    raise exception 'Super-admin, AAL2 et réauthentification récente requis'
      using errcode = '42501';
  end if;
  if v_code is null or v_code !~ '^[a-z][a-z0-9_]{1,39}$'
     or v_code = 'super_admin' then
    raise exception 'ROLE_CODE_INVALIDE' using errcode = '22023';
  end if;
  if v_nom is null or pg_catalog.length(v_nom) not between 2 and 80 then
    raise exception 'ROLE_NOM_INVALIDE' using errcode = '22023';
  end if;
  if pg_catalog.length(v_description) > 400 then
    raise exception 'ROLE_DESCRIPTION_TROP_LONGUE' using errcode = '22023';
  end if;
  if exists (
    select 1
      from pg_catalog.unnest(coalesce(p_permission_codes, array[]::text[])) u(code)
     where not exists (
       select 1 from public.admin_permission_catalog pc
        where pc.permission_code = u.code
     )
  ) then
    raise exception 'PERMISSION_INCONNUE' using errcode = '22023';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(1297047124, 1094993225);
  select rd.is_system
    into v_system
    from public.admin_role_definitions rd
   where rd.role_code = v_code
     for update;
  v_existe := found;
  if v_existe and v_system then
    raise exception 'ROLE_SYSTEME_NON_MODIFIABLE' using errcode = '42501';
  end if;

  if v_existe then
    update public.admin_role_definitions
       set display_name = v_nom,
           description = v_description,
           updated_by = auth.uid(),
           updated_at = pg_catalog.now()
     where role_code = v_code;
  else
    insert into public.admin_role_definitions
      (role_code, display_name, description, created_by)
    values (v_code, v_nom, v_description, auth.uid());
  end if;

  delete from public.admin_role_permissions where role_code = v_code;
  insert into public.admin_role_permissions
    (role_code, permission_code, created_by)
  select v_code, u.code, auth.uid()
    from (
      select distinct unnest(coalesce(p_permission_codes, array[]::text[])) as code
    ) u;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    auth.uid(),
    case when v_existe then 'ADMIN_ROLE_MODIFIE' else 'ADMIN_ROLE_CREE' end,
    v_code,
    pg_catalog.jsonb_build_object(
      'display_name', v_nom,
      'permissions', coalesce(p_permission_codes, array[]::text[])
    )
  );
end;
$function$;

create or replace function public.admin_role_supprimer(p_role_code text)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_system boolean;
  v_code text := pg_catalog.lower(pg_catalog.btrim(p_role_code));
begin
  if not public.admin_peut_gerer_postes() then
    raise exception 'Super-admin, AAL2 et réauthentification récente requis'
      using errcode = '42501';
  end if;
  if v_code is null or v_code = 'super_admin' then
    raise exception 'ROLE_SYSTEME_NON_SUPPRIMABLE' using errcode = '42501';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(1297047124, 1094993225);
  select rd.is_system
    into v_system
    from public.admin_role_definitions rd
   where rd.role_code = v_code
     for update;
  if not found then
    raise exception 'ROLE_INTROUVABLE' using errcode = 'P0002';
  end if;
  if v_system then
    raise exception 'ROLE_SYSTEME_NON_SUPPRIMABLE' using errcode = '42501';
  end if;
  if exists (select 1 from public.admin_roles ar where ar.level = v_code) then
    raise exception 'ROLE_ENCORE_ATTRIBUE' using errcode = '23503';
  end if;

  delete from public.admin_role_definitions where role_code = v_code;
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    auth.uid(), 'ADMIN_ROLE_SUPPRIME', v_code, '{}'::jsonb
  );
end;
$function$;

create or replace function public.admin_attribuer_poste(
  p_email text,
  p_level text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_ids uuid[];
  v_uid uuid;
  v_email text := pg_catalog.lower(pg_catalog.btrim(p_email));
  v_level_actuel text;
begin
  if not public.admin_peut_gerer_postes() then
    raise exception 'Super-admin, AAL2 et réauthentification récente requis'
      using errcode = '42501';
  end if;
  if p_level is null
     or not exists (
       select 1 from public.admin_role_definitions rd
        where rd.role_code = p_level
     ) then
    raise exception 'POSTE_INVALIDE' using errcode = '22023';
  end if;
  if v_email is null or v_email = '' then
    raise exception 'EMAIL_REQUIS' using errcode = '22023';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(1297047124, 1094993225);
  select pg_catalog.array_agg(p.id order by p.id)
    into v_ids
    from public.profiles p
   where pg_catalog.lower(p.email) = v_email;
  if coalesce(pg_catalog.cardinality(v_ids), 0) <> 1 then
    raise exception 'COMPTE_INTROUVABLE_OU_AMBIGU : %', v_email
      using errcode = 'P0002';
  end if;
  v_uid := v_ids[1];
  if v_uid = auth.uid() then
    raise exception 'AUTO_PROMOTION_INTERDITE' using errcode = '42501';
  end if;

  perform 1 from public.profiles p where p.id = v_uid for update;
  select ar.level into v_level_actuel
    from public.admin_roles ar where ar.user_id = v_uid for update;

  if v_level_actuel = 'super_admin'
     and p_level <> 'super_admin'
     and (select pg_catalog.count(*) from public.admin_roles ar
           where ar.level = 'super_admin') <= 1 then
    raise exception 'DERNIER_SUPER_ADMIN' using errcode = '42501';
  end if;

  insert into public.admin_roles (user_id, level, granted_by)
  values (v_uid, p_level, auth.uid())
  on conflict (user_id) do update
    set level = excluded.level, granted_by = excluded.granted_by;

  update public.profiles p
     set role = 'admin', updated_at = pg_catalog.now()
   where p.id = v_uid;
  return v_uid;
end;
$function$;

create or replace function public.admin_modifier_poste(
  p_user_id uuid,
  p_level text,
  p_prenom text default null,
  p_nom text default null,
  p_tel text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_level_actuel text;
begin
  if not public.admin_peut_gerer_postes() then
    raise exception 'Super-admin, AAL2 et réauthentification récente requis'
      using errcode = '42501';
  end if;
  if p_user_id is null then
    raise exception 'USER_ID_REQUIS' using errcode = '22023';
  end if;
  if p_level is null
     or not exists (
       select 1 from public.admin_role_definitions rd
        where rd.role_code = p_level
     ) then
    raise exception 'POSTE_INVALIDE' using errcode = '22023';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'AUTO_MODIFICATION_INTERDITE' using errcode = '42501';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(1297047124, 1094993225);
  perform 1 from public.profiles p where p.id = p_user_id for update;
  if not found then
    raise exception 'PROFIL_INTROUVABLE' using errcode = 'P0002';
  end if;
  select ar.level into v_level_actuel
    from public.admin_roles ar where ar.user_id = p_user_id for update;

  if v_level_actuel = 'super_admin'
     and p_level <> 'super_admin'
     and (select pg_catalog.count(*) from public.admin_roles ar
           where ar.level = 'super_admin') <= 1 then
    raise exception 'DERNIER_SUPER_ADMIN' using errcode = '42501';
  end if;

  insert into public.admin_roles (user_id, level, granted_by)
  values (p_user_id, p_level, auth.uid())
  on conflict (user_id) do update
    set level = excluded.level, granted_by = excluded.granted_by;

  update public.profiles p
     set role = 'admin',
         updated_at = pg_catalog.now(),
         first_name = coalesce(nullif(pg_catalog.btrim(p_prenom), ''), p.first_name),
         last_name = coalesce(nullif(pg_catalog.btrim(p_nom), ''), p.last_name),
         phone = coalesce(nullif(pg_catalog.btrim(p_tel), ''), p.phone)
   where p.id = p_user_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    auth.uid(), 'ROLE_ADMIN_PROFIL_MODIFIE', p_user_id::text,
    pg_catalog.jsonb_build_object(
      'level', p_level,
      'prenom_modifie', nullif(pg_catalog.btrim(p_prenom), '') is not null,
      'nom_modifie', nullif(pg_catalog.btrim(p_nom), '') is not null,
      'telephone_modifie', nullif(pg_catalog.btrim(p_tel), '') is not null
    )
  );
end;
$function$;

create or replace function public.admin_set_config(
  p_key text,
  p_value_int integer,
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_key text := pg_catalog.btrim(p_key);
begin
  if v_key is null or v_key = '' then
    raise exception 'CLE_INVALIDE' using errcode = '22023';
  end if;
  if not exists (
    select 1
      from public.admin_permission_catalog pc
     where pc.config_key = v_key
       and pc.permission_code = 'config.write:' || v_key
  ) then
    raise exception 'CLE_NON_AUTORISEE' using errcode = '22023';
  end if;
  if not public.admin_peut_modifier_config(v_key) then
    raise exception 'PERMISSION_CONFIG_REFUSEE' using errcode = '42501';
  end if;

  insert into public.app_config (key, value_int, note, updated_at)
  values (v_key, p_value_int, p_note, pg_catalog.now())
  on conflict (key) do update
    set value_int = excluded.value_int,
        note = coalesce(excluded.note, public.app_config.note),
        updated_at = pg_catalog.now();

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    auth.uid(), 'ADMIN_CONFIG_MODIFIEE', v_key,
    pg_catalog.jsonb_build_object('value_int', p_value_int, 'note', p_note)
  );
end;
$function$;

drop policy if exists app_config_insert_admin on public.app_config;
drop policy if exists app_config_update_admin on public.app_config;
create policy app_config_insert_admin on public.app_config
  for insert to authenticated
  with check (public.admin_peut_modifier_config(key));
create policy app_config_update_admin on public.app_config
  for update to authenticated
  using (public.admin_peut_modifier_config(key))
  with check (public.admin_peut_modifier_config(key));
revoke insert, update, delete, truncate on public.app_config
  from public, anon, authenticated;

drop policy if exists admin_roles_select on public.admin_roles;
drop policy if exists admin_roles_select_own on public.admin_roles;
create policy admin_roles_select on public.admin_roles
  for select to authenticated
  using (public.is_super_admin());
revoke all on public.admin_roles from public, anon, authenticated;

create or replace function public.admin_file_documents(
  p_statut text default 'a_verifier',
  p_metier text default null,
  p_type text default null,
  p_anciennete_min_jours integer default null
)
returns table (
  id uuid,
  provider_id uuid,
  nom text,
  telephone text,
  metiers jsonb,
  type_code text,
  type_libelle text,
  statut text,
  mime text,
  taille integer,
  soumis_le timestamptz,
  jours_attente integer,
  expire_le timestamptz,
  niveau_max smallint,
  complet boolean,
  prise_par uuid,
  prise_par_nom text,
  prise_expire_le timestamptz,
  alerte text,
  doublon boolean,
  scan_statut text
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if not public.admin_a_permission('documents.read')
     or (public.admin_mfa_exige() and not public.admin_aal2()) then
    raise exception 'Réservé aux vérificateurs autorisés'
      using errcode = '42501';
  end if;
  return query
    select * from public.admin_file_documents_impl(
      p_statut, p_metier, p_type, p_anciennete_min_jours
    );
end;
$function$;

create or replace function public.admin_prendre_verif(p_document_id uuid)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_exp timestamptz;
  v_prise record;
begin
  if v_uid is null then
    raise exception 'Non connecté' using errcode = '42501';
  end if;
  if not public.admin_a_permission('documents.review')
     or (public.admin_mfa_exige() and not public.admin_aal2()) then
    raise exception 'Réservé aux vérificateurs autorisés'
      using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.pro_document d where d.id = p_document_id
  ) then
    raise exception 'Document inconnu' using errcode = 'P0002';
  end if;

  select * into v_prise
    from public.pro_verif_prise
   where document_id = p_document_id and libere_le is null
   limit 1;
  if found then
    if v_prise.admin_id = v_uid then
      v_exp := pg_catalog.now()
        + pg_catalog.make_interval(mins => public.pro_verif_bail_minutes());
      update public.pro_verif_prise
         set prise_le = pg_catalog.now(), expire_le = v_exp
       where id = v_prise.id;
      return v_exp;
    end if;
    if v_prise.expire_le > pg_catalog.now() then
      raise exception 'Document déjà pris par un autre vérificateur jusqu''à %',
        pg_catalog.to_char(v_prise.expire_le, 'DD/MM HH24:MI');
    end if;
    v_exp := pg_catalog.now()
      + pg_catalog.make_interval(mins => public.pro_verif_bail_minutes());
    update public.pro_verif_prise
       set prise_le = pg_catalog.now(), expire_le = v_exp
     where id = v_prise.id;
    insert into public.admin_audit_log (admin_id, action, cible, details)
    values (
      v_uid, 'admin_prendre_verif', p_document_id::text,
      pg_catalog.jsonb_build_object('reprise_apres_expiration', true, 'expire_le', v_exp)
    );
    return v_exp;
  end if;

  v_exp := pg_catalog.now()
    + pg_catalog.make_interval(mins => public.pro_verif_bail_minutes());
  insert into public.pro_verif_prise (document_id, admin_id, expire_le)
  values (p_document_id, v_uid, v_exp);
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    v_uid, 'admin_prendre_verif', p_document_id::text,
    pg_catalog.jsonb_build_object('expire_le', v_exp)
  );
  return v_exp;
end;
$function$;

create or replace function public.admin_prolonger_verif(p_document_id uuid)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_exp timestamptz;
begin
  if v_uid is null then
    raise exception 'Non connecté' using errcode = '42501';
  end if;
  if not public.admin_a_permission('documents.review')
     or (public.admin_mfa_exige() and not public.admin_aal2()) then
    raise exception 'Réservé aux vérificateurs autorisés'
      using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.pro_verif_prise
     where document_id = p_document_id
       and admin_id = v_uid
       and libere_le is null
       and expire_le > pg_catalog.now()
  ) then
    raise exception 'Aucune prise active à votre nom sur ce document';
  end if;
  v_exp := pg_catalog.now()
    + pg_catalog.make_interval(mins => public.pro_verif_bail_minutes());
  update public.pro_verif_prise
     set expire_le = v_exp
   where document_id = p_document_id
     and admin_id = v_uid
     and libere_le is null;
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    v_uid, 'admin_prolonger_verif', p_document_id::text,
    pg_catalog.jsonb_build_object('expire_le', v_exp)
  );
  return v_exp;
end;
$function$;

create or replace function public.admin_liberer_verif(p_document_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Non connecté' using errcode = '42501';
  end if;
  if not public.admin_a_permission('documents.review')
     or (public.admin_mfa_exige() and not public.admin_aal2()) then
    raise exception 'Réservé aux vérificateurs autorisés'
      using errcode = '42501';
  end if;
  update public.pro_verif_prise
     set libere_le = pg_catalog.now()
   where document_id = p_document_id
     and admin_id = v_uid
     and libere_le is null;
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (v_uid, 'admin_liberer_verif', p_document_id::text, '{}'::jsonb);
end;
$function$;

create or replace function public.admin_ouvrir_document(p_document_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_path text;
  v_provider uuid;
begin
  if not public.admin_a_permission('documents.read')
     or (public.admin_mfa_exige() and not public.admin_aal2()) then
    raise exception 'Réservé aux lecteurs autorisés'
      using errcode = '42501';
  end if;
  if not public.admin_reauth_recente() then
    raise exception 'Nouvelle vérification de sécurité requise : confirmez votre identité (code TOTP) avant d''ouvrir un document'
      using errcode = '42501';
  end if;
  select d.fichier_path, d.provider_id
    into v_path, v_provider
    from public.pro_document d
   where d.id = p_document_id;
  if v_path is null then
    raise exception 'Document inconnu' using errcode = 'P0002';
  end if;
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    v_uid, 'admin_ouvrir_document', p_document_id::text,
    pg_catalog.jsonb_build_object('provider_id', v_provider)
  );
  return v_path;
end;
$function$;

create or replace function public.admin_valider_document(
  p_document_id uuid,
  p_statut text,
  p_motif_refus text default null,
  p_expire_le timestamptz default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_scan text;
  v_doc record;
  v_autre uuid;
begin
  if not public.admin_a_permission('documents.review')
     or (public.admin_mfa_exige() and not public.admin_aal2()) then
    raise exception 'Réservé aux vérificateurs autorisés'
      using errcode = '42501';
  end if;
  if p_statut is null
     or p_statut not in ('en_verification', 'valide', 'refuse', 'expire') then
    raise exception 'Statut invalide' using errcode = '22023';
  end if;
  if p_statut = 'refuse'
     and coalesce(pg_catalog.btrim(p_motif_refus), '') = '' then
    raise exception 'Un motif est requis pour refuser un document'
      using errcode = '22023';
  end if;

  select * into v_doc
    from public.pro_document d
   where d.id = p_document_id;
  if not found then
    raise exception 'Document inconnu' using errcode = 'P0002';
  end if;

  if p_statut = 'valide'
     and public.pro_verif_double_requise_document(p_document_id)
     and not public.admin_reauth_recente() then
    raise exception 'Nouvelle vérification de sécurité requise : confirmez votre identité (code TOTP) avant cette validation sensible'
      using errcode = '42501';
  end if;
  if p_statut = 'valide'
     and public.pro_verif_conflit_interet(v_doc.provider_id) then
    raise exception 'Conflit d''intérêt : ce dossier vous concerne directement — un autre administrateur doit le valider'
      using errcode = '42501';
  end if;
  if p_statut = 'valide'
     and coalesce((
       select c.value_int from public.app_config c
        where c.key = 'pro.documents.antivirus.active'
     ), 0) = 1 then
    select d.scan_statut into v_scan
      from public.pro_document d where d.id = p_document_id;
    if v_scan is distinct from 'scan_ok' then
      raise exception 'Scan antivirus requis avant validation (statut actuel : %)',
        coalesce(v_scan, 'inconnu');
    end if;
  end if;
  if p_statut = 'valide'
     and public.pro_verif_double_requise_document(p_document_id) then
    select d2.admin_id into v_autre
      from public.pro_double_validation d2
     where d2.cible_type = 'document'
       and d2.cible_id = p_document_id
       and d2.admin_id <> v_uid
     limit 1;
    if v_autre is null then
      insert into public.pro_double_validation
        (cible_type, cible_id, admin_id, cible_details)
      values (
        'document', p_document_id, v_uid,
        pg_catalog.jsonb_build_object('provider_id', v_doc.provider_id)
      )
      on conflict (cible_id) where cible_type = 'document' do nothing;
      insert into public.admin_audit_log (admin_id, action, cible, details)
      values (
        v_uid, 'double_validation_attente', p_document_id::text,
        pg_catalog.jsonb_build_object('cible_type', 'document')
      );
      raise exception 'DOUBLE_VALIDATION_ATTENTE : première validation enregistrée — un autre administrateur doit confirmer';
    end if;
  end if;

  update public.pro_document
     set statut = p_statut,
         verifie_par = v_uid,
         verifie_le = pg_catalog.now(),
         motif_refus = p_motif_refus,
         expire_le = p_expire_le,
         updated_at = pg_catalog.now()
   where id = p_document_id;
  if p_statut = 'valide' then
    delete from public.pro_double_validation
     where cible_type = 'document' and cible_id = p_document_id;
  end if;
  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    v_uid, 'admin_valider_document', p_document_id::text,
    pg_catalog.jsonb_build_object('statut', p_statut, 'motif', p_motif_refus)
  );
end;
$function$;

drop policy if exists pro_document_lecture on public.pro_document;
create policy pro_document_lecture on public.pro_document
  for select to authenticated
  using (
    provider_id = (select auth.uid())
    or public.admin_a_permission('documents.read')
  );

drop policy if exists storage_documents_select on storage.objects;
create policy storage_documents_select on storage.objects
  for select to authenticated
  using (
    bucket_id = 'documents'
    and (
      public.storage_owner_ok(name)
      or public.admin_a_permission('documents.read')
    )
  );

drop policy if exists storage_pro_documents_select on storage.objects;
create policy storage_pro_documents_select on storage.objects
  for select to authenticated
  using (
    bucket_id = 'pro-documents'
    and (
      (storage.foldername(name))[1] = (select auth.uid())::text
      or public.admin_a_permission('documents.read')
    )
  );

revoke all on function public.admin_a_un_poste() from public, anon;
revoke all on function public.is_admin() from public, anon;
revoke all on function public.admin_a_permission(text) from public, anon;
revoke all on function public.admin_peut_modifier_config(text) from public, anon;
revoke all on function public.admin_contexte_courant() from public, anon;
revoke all on function public.admin_role_definitions_lister() from public, anon;
revoke all on function public.admin_permission_catalogue_lister() from public, anon;
revoke all on function public.admin_roles_assignations_lister() from public, anon;
revoke all on function public.admin_role_sauvegarder(text, text, text, text[])
  from public, anon;
revoke all on function public.admin_role_supprimer(text) from public, anon;
revoke all on function public.admin_attribuer_poste(text, text) from public, anon;
revoke all on function public.admin_modifier_poste(uuid, text, text, text, text)
  from public, anon;
revoke all on function public.admin_set_config(text, integer, text)
  from public, anon;
revoke all on function public.admin_file_documents(text, text, text, integer)
  from public, anon;
revoke all on function public.admin_file_documents_impl(text, text, text, integer)
  from public, anon, authenticated;
revoke all on function public.admin_prendre_verif(uuid) from public, anon;
revoke all on function public.admin_prolonger_verif(uuid) from public, anon;
revoke all on function public.admin_liberer_verif(uuid) from public, anon;
revoke all on function public.admin_ouvrir_document(uuid) from public, anon;
revoke all on function public.admin_valider_document(uuid, text, text, timestamptz)
  from public, anon;

grant execute on function public.admin_a_un_poste() to authenticated;
grant execute on function public.is_admin() to authenticated;
grant execute on function public.admin_a_permission(text) to authenticated;
grant execute on function public.admin_peut_modifier_config(text) to authenticated;
grant execute on function public.admin_contexte_courant() to authenticated;
grant execute on function public.admin_role_definitions_lister() to authenticated;
grant execute on function public.admin_permission_catalogue_lister() to authenticated;
grant execute on function public.admin_roles_assignations_lister() to authenticated;
grant execute on function public.admin_role_sauvegarder(text, text, text, text[])
  to authenticated;
grant execute on function public.admin_role_supprimer(text) to authenticated;
grant execute on function public.admin_attribuer_poste(text, text) to authenticated;
grant execute on function public.admin_modifier_poste(uuid, text, text, text, text)
  to authenticated;
grant execute on function public.admin_set_config(text, integer, text)
  to authenticated;
grant execute on function public.admin_file_documents(text, text, text, integer)
  to authenticated;
grant execute on function public.admin_prendre_verif(uuid) to authenticated;
grant execute on function public.admin_prolonger_verif(uuid) to authenticated;
grant execute on function public.admin_liberer_verif(uuid) to authenticated;
grant execute on function public.admin_ouvrir_document(uuid) to authenticated;
grant execute on function public.admin_valider_document(uuid, text, text, timestamptz)
  to authenticated;

commit;
