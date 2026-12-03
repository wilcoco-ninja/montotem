-- ============================================================================
-- 20261107000006 — VERROU ANTI-ESCALADE DE PRIVILÈGES SUR PROFILES (F-28)
-- ============================================================================
-- Conversion versionnée de supabase/scripts/F-28_verrou_profiles_escalade.sql
-- (correctif de sécurité critique appliqué en production) : un utilisateur ne
-- peut plus écrire role / is_suspended / star_points sur SA propre ligne
-- (GRANT par colonnes + déclencheur garde-fou en défense en profondeur).
-- Idempotent.
-- ============================================================================

begin;

-- ---------------------------------------------------------------------------
-- 1. Mise à jour par colonnes (protection principale)
-- ---------------------------------------------------------------------------
revoke update on public.profiles from authenticated, anon;

grant update (first_name, last_name, phone, email, photo_profil_url,
              inscription_complete, country_code)
  on public.profiles to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Déclencheur garde-fou (défense en profondeur)
-- ---------------------------------------------------------------------------
create or replace function public.profiles_verrou_champs_sensibles()
returns trigger
language plpgsql
security definer
set search_path = public
as $func$
begin
  -- Migrations, SQL Editor et fonctions security definer : elles s'exécutent
  -- sous le propriétaire (postgres / service_role), jamais sous le rôle
  -- 'authenticated'. Elles passent toujours.
  if current_user <> 'authenticated' then
    return new;
  end if;

  -- Un admin légitime peut modifier ces champs pour les AUTRES comptes.
  if public.is_admin() and old.id <> auth.uid() then
    return new;
  end if;

  -- Un utilisateur NON admin ne peut JAMAIS changer son propre rôle,
  -- son statut de suspension ni ses points d'étoiles.
  if to_jsonb(new) ->> 'role'            is distinct from to_jsonb(old) ->> 'role'
     or to_jsonb(new) ->> 'is_suspended' is distinct from to_jsonb(old) ->> 'is_suspended'
     or to_jsonb(new) ->> 'star_points'  is distinct from to_jsonb(old) ->> 'star_points' then
    raise exception 'CHAMP_PROTEGE : role, is_suspended et star_points ne sont pas modifiables directement'
      using errcode = '42501';
  end if;

  return new;
end;
$func$;

drop trigger if exists trg_profiles_verrou on public.profiles;
create trigger trg_profiles_verrou
  before update on public.profiles
  for each row execute function public.profiles_verrou_champs_sensibles();

commit;
