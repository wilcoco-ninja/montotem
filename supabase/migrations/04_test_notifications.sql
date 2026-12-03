-- =============================================================================
-- MONTOTEM : Script 04 - Test de déclenchement d'une notification utilisateur
-- Fichier  : 04_test_notifications.sql
-- =============================================================================

begin;

-- 1. Création sécurisée de la table des notifications si elle n'existe pas encore
create table if not exists public.notifications (
  id           uuid primary key default gen_random_uuid(),
  recipient_id uuid references auth.users (id) on delete cascade,
  admins_only  boolean not null default false,
  type         text not null,
  title        text not null,
  body         text,
  payload      jsonb not null default '{}'::jsonb,
  read_at      timestamptz,
  created_at   timestamptz not null default now()
);

-- 2. La fonction notify_user est déjà créée par la migration 011 (avec
--    p_body default null). Ne jamais faire create or replace avec une
--    signature différente : PostgreSQL refuse de retirer un DEFAULT
--    existant (SQLSTATE 42P13). On ne crée que si elle manque, avec la
--    même signature que 011.
do $do$
begin
  if not exists (
    select 1
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = 'notify_user'
  ) then
    create function public.notify_user(
      p_user uuid, p_type text, p_title text,
      p_body text default null, p_data jsonb default '{}'::jsonb
    ) returns void
    language sql
    security definer
    set search_path = ''
    as $fn$
      insert into public.notifications (recipient_id, admins_only, type, title, body, payload)
      values (p_user, false, p_type, p_title, p_body, coalesce(p_data, '{}'::jsonb));
    $fn$;
  end if;
end
$do$;

commit;

-- 3. Envoi de la notification de test : À LANCER MANUELLEMENT (SQL Editor)
--    avec un identifiant utilisateur réel — un UUID codé en dur viole la
--    clé étrangère sur une base fraîche (SQLSTATE 23503).
--
-- select public.notify_user(
--   '<uuid_utilisateur_reel>',
--   'provider_approved',
--   'Test MONTOTEM',
--   'Si vous lisez ceci, les notifications push fonctionnent.',
--   '{}'::jsonb
-- );