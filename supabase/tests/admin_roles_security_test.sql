-- SECURITY REGRESSION TEST — RPCs and policies for administrator roles.
--
-- Run only against the remote Montotem project after applying
-- 20261209000003_admin_roles_mfa_hardening.sql. The transaction is rolled
-- back; this file is not executed as part of the migration.

begin;

set local role postgres;
set local search_path = public, extensions;

insert into auth.users (id, email, encrypted_password) values
  ('71111111-1111-1111-1111-111111111111', 'roles-client@test.local', 'x'),
  ('72222222-2222-2222-2222-222222222222', 'roles-provider@test.local', 'x'),
  ('73333333-3333-3333-3333-333333333333', 'roles-admin@test.local', 'x'),
  ('74444444-4444-4444-4444-444444444444', 'roles-super-admin@test.local', 'x'),
  ('75555555-5555-5555-5555-555555555555', 'roles-last-staff@test.local', 'x'),
  ('76666666-6666-6666-6666-666666666666', 'roles-second-super@test.local', 'x'),
  ('77777777-7777-7777-7777-777777777777', 'roles-other-target@test.local', 'x');

insert into public.profiles (id, role, email) values
  ('71111111-1111-1111-1111-111111111111', 'client', 'roles-client@test.local'),
  ('72222222-2222-2222-2222-222222222222', 'provider', 'roles-provider@test.local'),
  ('73333333-3333-3333-3333-333333333333', 'admin', 'roles-admin@test.local'),
  ('74444444-4444-4444-4444-444444444444', 'admin', 'roles-super-admin@test.local'),
  ('75555555-5555-5555-5555-555555555555', 'admin', 'roles-last-staff@test.local'),
  ('76666666-6666-6666-6666-666666666666', 'admin', 'roles-second-super@test.local'),
  ('77777777-7777-7777-7777-777777777777', 'client', 'roles-other-target@test.local');

insert into public.admin_roles (user_id, level) values
  ('73333333-3333-3333-3333-333333333333', 'finance'),
  ('74444444-4444-4444-4444-444444444444', 'super_admin'),
  ('76666666-6666-6666-6666-666666666666', 'super_admin');

-- This legacy staff-role super_admin is distinct from admin_roles and lets
-- the suite verify the last-active-staff-super_admin guards.
insert into public.staff_role (user_id, role, actif) values
  ('75555555-5555-5555-5555-555555555555', 'super_admin', true);

insert into public.staff_role_demande
  (id, user_id, role, action, demandee_par, expire_le)
values
  ('81111111-1111-1111-1111-111111111111',
   '74444444-4444-4444-4444-444444444444', 'super_admin', 'accorder',
   '73333333-3333-3333-3333-333333333333', now() + interval '1 day'),
  ('82222222-2222-2222-2222-222222222222',
   '75555555-5555-5555-5555-555555555555', 'finance', 'accorder',
   '73333333-3333-3333-3333-333333333333', now() + interval '1 day'),
  ('83333333-3333-3333-3333-333333333333',
   '75555555-5555-5555-5555-555555555555', 'super_admin', 'desactiver',
   '73333333-3333-3333-3333-333333333333', now() + interval '1 day');

-- Ordinary admin: helper returns false and every mutator raises 42501.
set local role authenticated;
set local "request.jwt.claims" =
  '{"sub":"73333333-3333-3333-3333-333333333333","role":"authenticated"}';
set local "request.jwt.claim.sub" = '73333333-3333-3333-3333-333333333333';

do $test$
declare
  v_query text;
  v_label text;
  v_denied boolean;
begin
  if public.admin_peut_gerer_postes() is distinct from false then
    raise exception 'ECHEC: admin non super_admin doit être refusé par le helper';
  end if;

  for v_query, v_label in
    select t.query, t.label
      from (values
        ('select public.admin_attribuer_poste(''roles-other-target@test.local'', ''support'')',
         'admin_attribuer_poste'),
        ('select public.admin_modifier_poste(''77777777-7777-7777-7777-777777777777''::uuid, ''support'', null, null, null)',
         'admin_modifier_poste'),
        ('select public.admin_retirer_poste(''77777777-7777-7777-7777-777777777777''::uuid)',
         'admin_retirer_poste'),
        ('select public.admin_demander_role(''77777777-7777-7777-7777-777777777777''::uuid, ''finance'', ''accorder'')',
         'admin_demander_role'),
        ('select public.admin_accepter_role_demande(''81111111-1111-1111-1111-111111111111''::uuid)',
         'admin_accepter_role_demande'),
        ('select public.admin_desactiver_role(''77777777-7777-7777-7777-777777777777''::uuid)',
         'admin_desactiver_role')
      ) as t(query, label)
  loop
    v_denied := false;
    begin
      execute v_query;
    exception when insufficient_privilege then
      v_denied := true;
    end;
    if not v_denied then
      raise exception 'ECHEC: % autorisé à un admin non super_admin', v_label;
    end if;
  end loop;

  if (select pg_catalog.count(*) from public.admin_roles) <> 1
     or not exists (
       select 1
         from public.admin_roles
        where user_id = '73333333-3333-3333-3333-333333333333'
     ) then
    raise exception 'ECHEC: un admin doit lire uniquement sa propre ligne admin_roles';
  end if;
end;
$test$;

-- Client.
set local "request.jwt.claims" =
  '{"sub":"71111111-1111-1111-1111-111111111111","role":"authenticated"}';
set local "request.jwt.claim.sub" = '71111111-1111-1111-1111-111111111111';

do $test$
declare
  v_query text;
  v_label text;
  v_denied boolean;
begin
  if public.admin_peut_gerer_postes() is distinct from false then
    raise exception 'ECHEC: client doit être refusé par le helper';
  end if;

  for v_query, v_label in
    select t.query, t.label
      from (values
        ('select public.admin_attribuer_poste(''roles-other-target@test.local'', ''support'')',
         'admin_attribuer_poste'),
        ('select public.admin_modifier_poste(''77777777-7777-7777-7777-777777777777''::uuid, ''support'', null, null, null)',
         'admin_modifier_poste'),
        ('select public.admin_retirer_poste(''77777777-7777-7777-7777-777777777777''::uuid)',
         'admin_retirer_poste'),
        ('select public.admin_demander_role(''77777777-7777-7777-7777-777777777777''::uuid, ''finance'', ''accorder'')',
         'admin_demander_role'),
        ('select public.admin_accepter_role_demande(''81111111-1111-1111-1111-111111111111''::uuid)',
         'admin_accepter_role_demande'),
        ('select public.admin_desactiver_role(''77777777-7777-7777-7777-777777777777''::uuid)',
         'admin_desactiver_role')
      ) as t(query, label)
  loop
    v_denied := false;
    begin
      execute v_query;
    exception when insufficient_privilege then
      v_denied := true;
    end;
    if not v_denied then
      raise exception 'ECHEC: % autorisé à un client', v_label;
    end if;
  end loop;

  if (select pg_catalog.count(*) from public.admin_roles) <> 0 then
    raise exception 'ECHEC: un client voit admin_roles';
  end if;
end;
$test$;

-- Provider.
set local "request.jwt.claims" =
  '{"sub":"72222222-2222-2222-2222-222222222222","role":"authenticated"}';
set local "request.jwt.claim.sub" = '72222222-2222-2222-2222-222222222222';

do $test$
declare
  v_query text;
  v_label text;
  v_denied boolean;
begin
  if public.admin_peut_gerer_postes() is distinct from false then
    raise exception 'ECHEC: prestataire doit être refusé par le helper';
  end if;

  for v_query, v_label in
    select t.query, t.label
      from (values
        ('select public.admin_attribuer_poste(''roles-other-target@test.local'', ''support'')',
         'admin_attribuer_poste'),
        ('select public.admin_modifier_poste(''77777777-7777-7777-7777-777777777777''::uuid, ''support'', null, null, null)',
         'admin_modifier_poste'),
        ('select public.admin_retirer_poste(''77777777-7777-7777-7777-777777777777''::uuid)',
         'admin_retirer_poste'),
        ('select public.admin_demander_role(''77777777-7777-7777-7777-777777777777''::uuid, ''finance'', ''accorder'')',
         'admin_demander_role'),
        ('select public.admin_accepter_role_demande(''81111111-1111-1111-1111-111111111111''::uuid)',
         'admin_accepter_role_demande'),
        ('select public.admin_desactiver_role(''77777777-7777-7777-7777-777777777777''::uuid)',
         'admin_desactiver_role')
      ) as t(query, label)
  loop
    v_denied := false;
    begin
      execute v_query;
    exception when insufficient_privilege then
      v_denied := true;
    end;
    if not v_denied then
      raise exception 'ECHEC: % autorisé à un prestataire', v_label;
    end if;
  end loop;

  if (select pg_catalog.count(*) from public.admin_roles) <> 0 then
    raise exception 'ECHEC: un prestataire voit admin_roles';
  end if;
end;
$test$;

-- Anonymous: function EXECUTE and table SELECT are revoked.
set local role anon;
set local "request.jwt.claims" = '{"role":"anon"}';
set local "request.jwt.claim.sub" = '';

do $test$
declare
  v_query text;
  v_label text;
  v_denied boolean;
begin
  for v_query, v_label in
    select t.query, t.label
      from (values
        ('select public.admin_peut_gerer_postes()',
         'admin_peut_gerer_postes'),
        ('select public.admin_attribuer_poste(''roles-other-target@test.local'', ''support'')',
         'admin_attribuer_poste'),
        ('select public.admin_modifier_poste(''77777777-7777-7777-7777-777777777777''::uuid, ''support'', null, null, null)',
         'admin_modifier_poste'),
        ('select public.admin_retirer_poste(''77777777-7777-7777-7777-777777777777''::uuid)',
         'admin_retirer_poste'),
        ('select public.admin_demander_role(''77777777-7777-7777-7777-777777777777''::uuid, ''finance'', ''accorder'')',
         'admin_demander_role'),
        ('select public.admin_accepter_role_demande(''81111111-1111-1111-1111-111111111111''::uuid)',
         'admin_accepter_role_demande'),
        ('select public.admin_desactiver_role(''77777777-7777-7777-7777-777777777777''::uuid)',
         'admin_desactiver_role'),
        ('select pg_catalog.count(*) from public.admin_roles',
         'SELECT admin_roles')
      ) as t(query, label)
  loop
    v_denied := false;
    begin
      execute v_query;
    exception when insufficient_privilege then
      v_denied := true;
    end;
    if not v_denied then
      raise exception 'ECHEC: % autorisé à anon', v_label;
    end if;
  end loop;
end;
$test$;

-- A real super_admin with AAL2 and a recent TOTP challenge passes the gate.
set local role authenticated;
select set_config(
  'request.jwt.claims',
  pg_catalog.jsonb_build_object(
    'sub', '74444444-4444-4444-4444-444444444444',
    'role', 'authenticated',
    'aal', 'aal2',
    'amr', pg_catalog.jsonb_build_array(
      pg_catalog.jsonb_build_object(
        'method', 'totp',
        'timestamp', extract(epoch from pg_catalog.now())::bigint
      )
    )
  )::text,
  true
);
set local "request.jwt.claim.sub" = '74444444-4444-4444-4444-444444444444';

do $test$
begin
  if not public.admin_peut_gerer_postes() then
    raise exception 'ECHEC: super_admin avec AAL2 et TOTP récent devrait passer la gate';
  end if;
  if (select pg_catalog.count(*) from public.admin_roles) <> 3 then
    raise exception 'ECHEC: super_admin avec session fraîche devrait lire admin_roles';
  end if;
end;
$test$;

-- Self-promotion and self-revocation are rejected through every relevant path.
do $test$
declare
  v_query text;
  v_label text;
  v_denied boolean;
begin
  for v_query, v_label in
    select t.query, t.label
      from (values
        ('select public.admin_attribuer_poste(''roles-super-admin@test.local'', ''super_admin'')',
         'auto-promotion par admin_attribuer_poste'),
        ('select public.admin_modifier_poste(''74444444-4444-4444-4444-444444444444''::uuid, ''support'', null, null, null)',
         'auto-promotion/demotion par admin_modifier_poste'),
        ('select public.admin_retirer_poste(''74444444-4444-4444-4444-444444444444''::uuid)',
         'retrait du dernier super_admin par admin_retirer_poste'),
        ('select public.admin_demander_role(''74444444-4444-4444-4444-444444444444''::uuid, ''super_admin'', ''accorder'')',
         'auto-promotion par demande'),
        ('select public.admin_accepter_role_demande(''81111111-1111-1111-1111-111111111111''::uuid)',
         'acceptation d''une demande ciblant le super_admin appelant'),
        ('select public.admin_desactiver_role(''74444444-4444-4444-4444-444444444444''::uuid)',
         'auto-désactivation du rôle du super_admin')
      ) as t(query, label)
  loop
    v_denied := false;
    begin
      execute v_query;
    exception when insufficient_privilege then
      v_denied := true;
    end;
    if not v_denied then
      raise exception 'ECHEC: % aurait dû échouer', v_label;
    end if;
  end loop;
end;
$test$;

-- Removing a second super_admin is allowed but must leave the caller as the
-- sole super_admin. A later attempt to remove that last account is denied.
select public.admin_retirer_poste('76666666-6666-6666-6666-666666666666'::uuid);
do $test$
begin
  if (select pg_catalog.count(*)
        from public.admin_roles ar
       where ar.level = 'super_admin') <> 1
     or not exists (
       select 1 from public.admin_roles ar
        where ar.user_id = '74444444-4444-4444-4444-444444444444'
          and ar.level = 'super_admin'
     ) then
    raise exception 'ECHEC: le dernier super_admin doit rester attribué';
  end if;
end;
$test$;

do $test$
declare
  v_denied boolean := false;
begin
  begin
    perform public.admin_retirer_poste(
      '74444444-4444-4444-4444-444444444444'::uuid
    );
  exception when insufficient_privilege then
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'ECHEC: le dernier super_admin ne peut pas être retiré';
  end if;
  if (select pg_catalog.count(*)
        from public.admin_roles ar
       where ar.level = 'super_admin') <> 1 then
    raise exception 'ECHEC: le dernier super_admin a été retiré';
  end if;
end;
$test$;

-- A permitted role/profile update must leave a durable audit record.
select public.admin_modifier_poste(
  '77777777-7777-7777-7777-777777777777'::uuid,
  'support',
  'Audit',
  null,
  '+22990000077'
);
do $test$
begin
  if not exists (
    select 1
      from public.profiles p
      join public.admin_roles ar on ar.user_id = p.id
     where p.id = '77777777-7777-7777-7777-777777777777'
       and p.role = 'admin'
       and ar.level = 'support'
  ) then
    raise exception 'ECHEC: admin_modifier_poste doit maintenir role=admin';
  end if;
  if not exists (
    select 1 from public.admin_audit_log l
     where l.action = 'ROLE_ADMIN_PROFIL_MODIFIE'
       and l.cible = '77777777-7777-7777-7777-777777777777'
       and l.details ->> 'telephone_modifie' = 'true'
  ) then
    raise exception 'ECHEC: la modification du profil doit être auditée';
  end if;
end;
$test$;

-- The legacy staff-role subsystem must also preserve its last active
-- super_admin on request, approval, and immediate deactivation.
do $test$
declare
  v_query text;
  v_label text;
  v_denied boolean;
begin
  for v_query, v_label in
    select t.query, t.label
      from (values
        ('select public.admin_demander_role(''75555555-5555-5555-5555-555555555555''::uuid, ''super_admin'', ''desactiver'')',
         'demande de désactivation du dernier staff super_admin'),
        ('select public.admin_accepter_role_demande(''82222222-2222-2222-2222-222222222222''::uuid)',
         'acceptation de la rétrogradation du dernier staff super_admin'),
        ('select public.admin_accepter_role_demande(''83333333-3333-3333-3333-333333333333''::uuid)',
         'acceptation de la désactivation du dernier staff super_admin'),
        ('select public.admin_desactiver_role(''75555555-5555-5555-5555-555555555555''::uuid)',
         'désactivation immédiate du dernier staff super_admin')
      ) as t(query, label)
  loop
    v_denied := false;
    begin
      execute v_query;
    exception when insufficient_privilege then
      v_denied := true;
    end;
    if not v_denied then
      raise exception 'ECHEC: % aurait dû échouer', v_label;
    end if;
  end loop;
end;
$test$;

do $test$
begin
  if not exists (
    select 1 from public.staff_role sr
     where sr.user_id = '75555555-5555-5555-5555-555555555555'
       and sr.role = 'super_admin'
       and sr.actif
  ) then
    raise exception 'ECHEC: le dernier staff super_admin doit rester actif';
  end if;
end;
$test$;

-- AAL2 without a recent TOTP challenge is insufficient, independently of the
-- global admin.mfa.exige kill switch.
select set_config(
  'request.jwt.claims',
  pg_catalog.jsonb_build_object(
    'sub', '74444444-4444-4444-4444-444444444444',
    'role', 'authenticated',
    'aal', 'aal1',
    'amr', pg_catalog.jsonb_build_array(
      pg_catalog.jsonb_build_object(
        'method', 'totp',
        'timestamp', extract(epoch from pg_catalog.now())::bigint
      )
    )
  )::text,
  true
);
do $test$
declare
  v_denied boolean := false;
begin
  if public.admin_peut_gerer_postes() is distinct from false then
    raise exception 'ECHEC: super_admin avec aal1 doit être refusé';
  end if;
  begin
    perform public.admin_modifier_poste(
      '77777777-7777-7777-7777-777777777777'::uuid, 'support', null, null, null
    );
  exception when insufficient_privilege then
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'ECHEC: admin_modifier_poste autorisé en aal1';
  end if;
end;
$test$;

select set_config(
  'request.jwt.claims',
  '{"sub":"74444444-4444-4444-4444-444444444444","role":"authenticated","aal":"aal2","amr":[{"method":"totp","timestamp":0}]}',
  true
);
do $test$
declare
  v_denied boolean := false;
begin
  if public.admin_peut_gerer_postes() is distinct from false then
    raise exception 'ECHEC: super_admin avec TOTP ancien doit être refusé';
  end if;
  begin
    perform public.admin_attribuer_poste(
      'roles-other-target@test.local', 'support'
    );
  exception when insufficient_privilege then
    v_denied := true;
  end;
  if not v_denied then
    raise exception 'ECHEC: admin_attribuer_poste autorisé après réauthentification ancienne';
  end if;
end;
$test$;

rollback;
