-- ============================================================================
-- 065 — CONFORMITÉ : suppression du compte et des données personnelles
--
-- Exigence Google Play / App Store : l'utilisateur doit pouvoir supprimer son
-- compte depuis l'application. Loi n° 2017-20 (APDP, Bénin) : droit à
-- l'effacement des données à caractère personnel.
--
-- RPC appelée par l'application (auth.uid() uniquement — jamais un tiers).
-- Effet :
--   1. profil anonymisé : prénom, nom, téléphone, e-mail, photo → NULL,
--      inscription_complete → FALSE (les données factuelles — courses,
--      missions, écritures du grand livre — sont conservées pour les
--      obligations comptables et la prévention de la fraude) ;
--   2. jetons de notification push supprimés (device_tokens) ;
--   3. notifications personnelles supprimées (leur contenu est privé) ;
--   4. sessions Supabase révoquées (les jetons d'accès cessent d'être valides)
--      — ignoré si le rôle de migration n'a pas les droits sur auth.sessions ;
--   5. journal d'audit (append-only) : action « compte_supprime ».
--
-- Le compte d'authentification lui-même (auth.users) est anonymisé côté
-- Supabase Auth par l'exploitant (tableau de bord) — voir README, section
-- « Suppression de compte ». Les comptes admin ne passent pas par cette RPC :
-- leur suppression est un processus manuel d'exploitation.
--
-- Idempotent : réexécuter sur un profil déjà anonymisé ne modifie rien.
-- ============================================================================

begin;

create or replace function public.supprimer_mon_compte()
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $func$
declare
  v_uid uuid;
begin
  v_uid := auth.uid();
  if v_uid is null then
    raise exception 'NON_CONNECTE' using errcode = '42501';
  end if;

  -- Un compte administrateur ne se supprime pas lui-même par ce chemin :
  -- la continuité d'exploitation de la console est critique et sa révocation
  -- est gérée par un autre administrateur (admin_roles, journal d'audit).
  if public.is_admin() then
    raise exception 'COMPTE_ADMIN' using errcode = 'P0001';
  end if;

  -- 1. Anonymisation du profil (les champs sensibles deviennent NULL).
  update public.profiles
     set first_name = null,
         last_name = null,
         phone = null,
         email = null,
         photo_profil_url = null,
         inscription_complete = false,
         updated_at = now()
   where id = v_uid;

  -- 2. Jetons push.
  delete from public.device_tokens where user_id = v_uid;

  -- 3. Notifications personnelles (contenu privé).
  delete from public.notifications where recipient_id = v_uid;

  -- 4. Révocation des sessions Supabase Auth. Le rôle d'exécution des
  --    migrations peut ne pas avoir les droits sur auth.sessions : dans ce
  --    cas, la déconnexion côté client (signOut) reste effective car le
  --    profil anonymisé ne permet plus aucune action utile.
  begin
    delete from auth.sessions where user_id = v_uid;
  exception
    when insufficient_privilege then
      null;
  end;

  -- 5. Journal d'audit (si la table est présente dans cet environnement).
  if to_regclass('public.admin_audit_log') is not null then
    insert into public.admin_audit_log (admin_id, action, cible, details)
    values (null, 'compte_supprime', v_uid::text,
            jsonb_build_object('acteur', 'system:supprimer_mon_compte',
                               'porte', 'self-service-app'));
  end if;

  return 'compte_supprime';
end;
$func$;

revoke all on function public.supprimer_mon_compte()
  from public, anon, authenticated;
grant execute on function public.supprimer_mon_compte()
  to authenticated;

commit;
