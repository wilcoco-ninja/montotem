-- Admin role hardening:
-- - only an existing super_admin with AAL2 and a recent TOTP challenge may
--   read or mutate admin roles;
-- - no self-promotion or self-revocation;
-- - serialize last-super_admin checks and writes;
-- - keep all role changes auditable.

begin;

create or replace function public.admin_roles_session_renforcee()
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_dernier_defi timestamptz;
  v_delai_s integer;
begin
  if not public.admin_aal2() then
    return false;
  end if;

  v_dernier_defi := public.admin_dernier_defi_mfa();
  v_delai_s := greatest(
    coalesce(
      (select c.value_int
         from public.app_config c
        where c.key = 'admin.reauth.delai_max_s'),
      600
    ),
    1
  );

  return v_dernier_defi is not null
     and v_dernier_defi <= pg_catalog.now()
     and v_dernier_defi >= pg_catalog.now()
                              - pg_catalog.make_interval(secs => v_delai_s);
end;
$function$;

create or replace function public.admin_peut_gerer_postes()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select coalesce(
    public.is_super_admin()
    and public.admin_roles_session_renforcee(),
    false
  );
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
     or p_level not in ('super_admin', 'finance', 'validator', 'supervisor', 'support') then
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
    raise exception 'AUTO_PROMOTION_INTERDITE'
      using errcode = '42501';
  end if;

  perform 1
    from public.profiles p
   where p.id = v_uid
     for update;

  select ar.level
    into v_level_actuel
    from public.admin_roles ar
   where ar.user_id = v_uid
     for update;

  if v_level_actuel = 'super_admin'
     and p_level <> 'super_admin'
     and (select pg_catalog.count(*)
            from public.admin_roles ar
           where ar.level = 'super_admin') <= 1 then
    raise exception 'DERNIER_SUPER_ADMIN'
      using errcode = '42501';
  end if;

  insert into public.admin_roles (user_id, level, granted_by)
  values (v_uid, p_level, auth.uid())
  on conflict (user_id) do update
    set level = excluded.level,
        granted_by = excluded.granted_by;

  update public.profiles p
     set role = 'admin',
         updated_at = pg_catalog.now()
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
     or p_level not in ('super_admin', 'finance', 'validator', 'supervisor', 'support') then
    raise exception 'POSTE_INVALIDE' using errcode = '22023';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'AUTO_MODIFICATION_INTERDITE'
      using errcode = '42501';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(1297047124, 1094993225);

  perform 1
    from public.profiles p
   where p.id = p_user_id
     for update;
  if not found then
    raise exception 'PROFIL_INTROUVABLE' using errcode = 'P0002';
  end if;

  select ar.level
    into v_level_actuel
    from public.admin_roles ar
   where ar.user_id = p_user_id
     for update;

  if v_level_actuel = 'super_admin'
     and p_level <> 'super_admin'
     and (select pg_catalog.count(*)
            from public.admin_roles ar
           where ar.level = 'super_admin') <= 1 then
    raise exception 'DERNIER_SUPER_ADMIN'
      using errcode = '42501';
  end if;

  insert into public.admin_roles (user_id, level, granted_by)
  values (p_user_id, p_level, auth.uid())
  on conflict (user_id) do update
    set level = excluded.level,
        granted_by = excluded.granted_by;

  update public.profiles p
     set role = 'admin',
         updated_at = pg_catalog.now(),
         first_name = coalesce(
           nullif(pg_catalog.btrim(p_prenom), ''),
           p.first_name
         ),
         last_name = coalesce(
           nullif(pg_catalog.btrim(p_nom), ''),
           p.last_name
         ),
         phone = coalesce(
           nullif(pg_catalog.btrim(p_tel), ''),
           p.phone
         )
   where p.id = p_user_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    auth.uid(),
    'ROLE_ADMIN_PROFIL_MODIFIE',
    p_user_id::text,
    pg_catalog.jsonb_build_object(
      'level', p_level,
      'prenom_modifie', nullif(pg_catalog.btrim(p_prenom), '') is not null,
      'nom_modifie', nullif(pg_catalog.btrim(p_nom), '') is not null,
      'telephone_modifie', nullif(pg_catalog.btrim(p_tel), '') is not null
    )
  );
end;
$function$;

create or replace function public.admin_retirer_poste(p_user_id uuid)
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
  if p_user_id = auth.uid() then
    raise exception 'AUTO_REVOCATION_INTERDITE'
      using errcode = '42501';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(1297047124, 1094993225);

  select ar.level
    into v_level_actuel
    from public.admin_roles ar
   where ar.user_id = p_user_id
     for update;
  if not found then
    raise exception 'POSTE_INTROUVABLE' using errcode = 'P0002';
  end if;

  if v_level_actuel = 'super_admin'
     and (select pg_catalog.count(*)
            from public.admin_roles ar
           where ar.level = 'super_admin') <= 1 then
    raise exception 'DERNIER_SUPER_ADMIN'
      using errcode = '42501';
  end if;

  delete from public.admin_roles ar
   where ar.user_id = p_user_id;

  if not exists (
    select 1 from public.admin_roles ar where ar.user_id = p_user_id
  ) then
    update public.profiles p
       set role = 'client',
           updated_at = pg_catalog.now()
     where p.id = p_user_id
       and p.role = 'admin';
  end if;
end;
$function$;

create or replace function public.admin_demander_role(
  p_user_id uuid,
  p_role text,
  p_action text default 'accorder'
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_expire_h integer;
  v_role_actuel text;
  v_actif_actuel boolean;
begin
  if not public.admin_peut_gerer_postes() then
    raise exception 'Super-admin, AAL2 et réauthentification récente requis'
      using errcode = '42501';
  end if;
  if p_user_id is null
     or p_role is null
     or p_action is null then
    raise exception 'PARAMETRE_REQUIS' using errcode = '22023';
  end if;
  if p_role not in ('verificateur', 'responsable_partenaires',
                    'finance', 'super_admin') then
    raise exception 'ROLE_INVALIDE' using errcode = '22023';
  end if;
  if p_action not in ('accorder', 'desactiver') then
    raise exception 'ACTION_INVALIDE' using errcode = '22023';
  end if;
  if p_user_id = v_uid then
    raise exception 'AUTO_MODIFICATION_INTERDITE'
      using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.profiles p where p.id = p_user_id
  ) then
    raise exception 'COMPTE_INCONNU' using errcode = 'P0002';
  end if;

  if p_action = 'desactiver' then
    perform pg_catalog.pg_advisory_xact_lock(1297047124, 1094993225);

    select sr.role, sr.actif
      into v_role_actuel, v_actif_actuel
      from public.staff_role sr
     where sr.user_id = p_user_id
       for update;
    if not found or v_role_actuel is distinct from p_role then
      raise exception 'ROLE_CIBLE_ABSENT_OU_MODIFIE' using errcode = 'P0002';
    end if;

    if v_role_actuel = 'super_admin'
       and v_actif_actuel
       and (select pg_catalog.count(*)
              from public.staff_role sr
             where sr.role = 'super_admin'
               and sr.actif) <= 1 then
      raise exception 'DERNIER_SUPER_ADMIN_ACTIF'
        using errcode = '42501';
    end if;
  end if;

  v_expire_h := greatest(
    coalesce(
      (select c.value_int
         from public.app_config c
        where c.key = 'admin.staff_role.demande.expire_h'),
      48
    ),
    1
  );

  insert into public.staff_role_demande
    (user_id, role, action, demandee_par, expire_le)
  values
    (p_user_id, p_role, p_action, v_uid,
     pg_catalog.now() + pg_catalog.make_interval(hours => v_expire_h))
  returning id into v_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    v_uid,
    'staff_role_demande',
    p_user_id::text,
    pg_catalog.jsonb_build_object('role', p_role, 'action', p_action,
                                  'demande_id', v_id)
  );
  return v_id;
end;
$function$;

create or replace function public.admin_accepter_role_demande(p_demande_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_dem public.staff_role_demande%rowtype;
  v_role_actuel text;
  v_actif_actuel boolean;
begin
  if not public.admin_peut_gerer_postes() then
    raise exception 'Super-admin, AAL2 et réauthentification récente requis'
      using errcode = '42501';
  end if;
  if p_demande_id is null then
    raise exception 'DEMANDE_ID_REQUIS' using errcode = '22023';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(1297047124, 1094993225);

  select d.*
    into v_dem
    from public.staff_role_demande d
   where d.id = p_demande_id
     for update;
  if not found then
    raise exception 'DEMANDE_INCONNUE' using errcode = 'P0002';
  end if;
  if v_dem.statut <> 'en_attente' then
    raise exception 'DEMANDE_DEJA_TRAITEE' using errcode = 'P0001';
  end if;
  if v_dem.demandee_par = v_uid then
    raise exception 'LE_DEMANDEUR_NE_PEUT_PAS_ACCEPTER_SA_DEMANDE'
      using errcode = '42501';
  end if;
  if v_dem.user_id = v_uid then
    raise exception 'AUTO_MODIFICATION_INTERDITE'
      using errcode = '42501';
  end if;
  if v_dem.action = 'accorder'
     and v_dem.role = 'super_admin'
     and v_dem.demandee_par = v_dem.user_id then
    raise exception 'AUTO_PROMOTION_PAR_DEMANDE_INTERDITE'
      using errcode = '42501';
  end if;
  if v_dem.expire_le < pg_catalog.now() then
    raise exception 'DEMANDE_EXPIREE' using errcode = 'P0001';
  end if;

  select sr.role, sr.actif
    into v_role_actuel, v_actif_actuel
    from public.staff_role sr
   where sr.user_id = v_dem.user_id
     for update;
  if not found then
    v_role_actuel := null;
    v_actif_actuel := false;
  end if;

  if v_dem.action = 'accorder' then
    if v_role_actuel = 'super_admin'
       and v_actif_actuel
       and v_dem.role <> 'super_admin'
       and (select pg_catalog.count(*)
              from public.staff_role sr
             where sr.role = 'super_admin'
               and sr.actif) <= 1 then
      raise exception 'DERNIER_SUPER_ADMIN_ACTIF'
        using errcode = '42501';
    end if;

    insert into public.staff_role
      (user_id, role, actif, accorde_par)
    values
      (v_dem.user_id, v_dem.role, true, v_uid)
    on conflict (user_id) do update
      set role = excluded.role,
          actif = true,
          accorde_par = excluded.accorde_par,
          accorde_le = pg_catalog.now();
  else
    if v_role_actuel is null or v_role_actuel is distinct from v_dem.role then
      raise exception 'ROLE_CIBLE_ABSENT_OU_MODIFIE' using errcode = 'P0002';
    end if;
    if v_role_actuel = 'super_admin'
       and v_actif_actuel
       and (select pg_catalog.count(*)
              from public.staff_role sr
             where sr.role = 'super_admin'
               and sr.actif) <= 1 then
      raise exception 'DERNIER_SUPER_ADMIN_ACTIF'
        using errcode = '42501';
    end if;

    update public.staff_role sr
       set actif = false,
           accorde_par = v_uid
     where sr.user_id = v_dem.user_id;
  end if;

  update public.staff_role_demande d
     set statut = 'acceptee',
         acceptee_par = v_uid,
         acceptee_le = pg_catalog.now()
   where d.id = p_demande_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    v_uid,
    'staff_role_change',
    v_dem.user_id::text,
    pg_catalog.jsonb_build_object('role', v_dem.role, 'action', v_dem.action,
                                  'demande_id', p_demande_id,
                                  'double_validation', true)
  );
end;
$function$;

create or replace function public.admin_desactiver_role(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_actif boolean;
begin
  if not public.admin_peut_gerer_postes() then
    raise exception 'Super-admin, AAL2 et réauthentification récente requis'
      using errcode = '42501';
  end if;
  if p_user_id is null then
    raise exception 'USER_ID_REQUIS' using errcode = '22023';
  end if;
  if p_user_id = v_uid then
    raise exception 'AUTO_DESACTIVATION_INTERDITE'
      using errcode = '42501';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(1297047124, 1094993225);

  select sr.role, sr.actif
    into v_role, v_actif
    from public.staff_role sr
   where sr.user_id = p_user_id
     for update;
  if not found then
    raise exception 'AUCUN_ROLE_DU_PERSONNEL' using errcode = 'P0002';
  end if;

  if v_role = 'super_admin'
     and v_actif
     and (select pg_catalog.count(*)
            from public.staff_role sr
           where sr.role = 'super_admin'
             and sr.actif) <= 1 then
    raise exception 'DERNIER_SUPER_ADMIN_ACTIF'
      using errcode = '42501';
  end if;

  update public.staff_role sr
     set actif = false,
         accorde_par = v_uid
   where sr.user_id = p_user_id;

  insert into public.admin_audit_log (admin_id, action, cible, details)
  values (
    v_uid,
    'staff_role_desactive',
    p_user_id::text,
    pg_catalog.jsonb_build_object('role', v_role, 'immediat', true)
  );
end;
$function$;

-- Only authenticated sessions may call the RPCs; the function bodies enforce
-- super_admin + AAL2 + recent TOTP independently of the global MFA toggle.
revoke all on function public.admin_roles_session_renforcee()
  from public, anon, authenticated;
revoke all on function public.admin_peut_gerer_postes() from public, anon;
revoke all on function public.admin_attribuer_poste(text, text) from public, anon;
revoke all on function public.admin_modifier_poste(uuid, text, text, text, text)
  from public, anon;
revoke all on function public.admin_retirer_poste(uuid) from public, anon;
revoke all on function public.admin_demander_role(uuid, text, text) from public, anon;
revoke all on function public.admin_accepter_role_demande(uuid) from public, anon;
revoke all on function public.admin_desactiver_role(uuid) from public, anon;

grant execute on function public.admin_peut_gerer_postes() to authenticated;
grant execute on function public.admin_attribuer_poste(text, text) to authenticated;
grant execute on function public.admin_modifier_poste(uuid, text, text, text, text)
  to authenticated;
grant execute on function public.admin_retirer_poste(uuid) to authenticated;
grant execute on function public.admin_demander_role(uuid, text, text)
  to authenticated;
grant execute on function public.admin_accepter_role_demande(uuid)
  to authenticated;
grant execute on function public.admin_desactiver_role(uuid) to authenticated;

-- Role assignments are readable only by a super_admin with a fresh AAL2 session.
drop policy if exists admin_roles_select on public.admin_roles;
create policy admin_roles_select on public.admin_roles
  for select to authenticated
  using (public.admin_peut_gerer_postes());

drop policy if exists admin_roles_select_own on public.admin_roles;
create policy admin_roles_select_own on public.admin_roles
  for select to authenticated
  using (user_id = (select auth.uid()) and public.is_admin());

revoke all on public.admin_roles from public, anon, authenticated;
grant select on public.admin_roles to authenticated;

commit;

-- Rollback (manual; do not execute as part of this migration):
-- 1. Restore the original function bodies from
--    20261204000001_admin_postes_tour_controle.sql and
--    20261108000023_r7_admin_mfa.sql.
-- 2. Restore the former admin_roles policy:
--    drop policy if exists admin_roles_select_own on public.admin_roles;
--    drop policy if exists admin_roles_select on public.admin_roles;
--    create policy admin_roles_select on public.admin_roles
--      for select to authenticated using (public.is_admin());
-- 3. Restore the former helper's default PUBLIC EXECUTE if required:
--    grant execute on function public.admin_peut_gerer_postes()
--      to public, anon, authenticated;
-- 4. Reapply the prior admin_roles table grants from the deployment's ACL
--    snapshot, then drop public.admin_roles_session_renforcee().
