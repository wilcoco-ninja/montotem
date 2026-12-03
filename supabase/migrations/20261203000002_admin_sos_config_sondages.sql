-- ============================================================================
-- 20261203000002 — Backoffice : supervision SOS + règles du mode nuit + sondages
--
--   Le backoffice doit pouvoir piloter le système en production. Trois trous
--   étaient constatés côté console admin :
--
--   1. sos_interventions (alertes terrain avec GPS exact) n'avait AUCUNE
--      policy admin : la console ne voyait aucune alerte. On ajoute la
--      lecture admin (is_admin()).
--   2. Les règles du protocole nuit (21 h – 5 h) étaient figées dans le code
--      client. On les rend pilotables via app_config (clé/valeur déjà
--      administrable par admin_set_config, migration 063) avec les valeurs
--      par défaut semées ici.
--   3. fun_sondage (mini-sondages communautaires) n'était gérable QUE via
--      SQL Editor : aucune policy de lecture, aucun RPC d'administration.
--      On ajoute la lecture admin et deux RPC réservés aux admins
--      (créer un sondage, clôturer le sondage actif).
--
-- Idempotent : policies créées après drop if exists, fonctions supprimées
-- toutes surcharges confondues avant création (create or replace refuse de
-- changer un type de retour — SQLSTATE 42P13), grain de config en
-- on conflict do nothing. Transactionnel : tout ou rien.
-- ============================================================================

begin;

set local search_path = public, extensions;

-- ---------------------------------------------------------------------------
-- 1. Supervision SOS : la console admin lit toutes les alertes terrain
--    (GPS exact, identité du client, véhicule, panne, statut, repère).
-- ---------------------------------------------------------------------------
drop policy if exists sos_interventions_admin on public.sos_interventions;
create policy sos_interventions_admin on public.sos_interventions
  for select to authenticated
  using (public.is_admin());

-- ---------------------------------------------------------------------------
-- 2. Règles du mode nuit dans app_config (pilotables depuis la console,
--    audit trail automatique via les déclencheurs CONFIG_CREEE/MODIFIEE).
-- ---------------------------------------------------------------------------
insert into public.app_config (key, value_int, note) values
  ('nuit_debut_heure', 21, 'Protocole nuit : heure de début (0-23)'),
  ('nuit_fin_heure', 5, 'Protocole nuit : heure de fin (0-23)')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- 3. Sondages communautaires : lecture admin + RPC d'administration
-- ---------------------------------------------------------------------------
drop policy if exists fun_sondage_select on public.fun_sondage;
create policy fun_sondage_select on public.fun_sondage
  for select to authenticated
  using (actif or public.is_admin());

drop policy if exists fun_sondage_option_select on public.fun_sondage_option;
create policy fun_sondage_option_select on public.fun_sondage_option
  for select to authenticated
  using (public.is_admin());

do $$
declare
  r record;
begin
  for r in
    select oid::regprocedure as fn
      from pg_proc
     where proname in ('admin_sondage_creer', 'admin_sondage_clore')
       and pronamespace = 'public'::regnamespace
  loop
    execute format('drop function if exists %s', r.fn);
  end loop;
end
$$;

-- Créer un sondage : désactive le sondage actif, insère le nouveau et ses
-- 2 à 6 options. Retourne l'identifiant du sondage créé.
create or replace function public.admin_sondage_creer(
  p_question text,
  p_options  text[]
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $func$
declare
  v_uid uuid := auth.uid();
  v_id  uuid;
  v_opt text;
  v_pos int := 0;
begin
  if v_uid is null or not public.is_admin() then
    raise exception 'Reserves aux administrateurs MonTotem.';
  end if;
  if btrim(p_question) is null or length(btrim(p_question)) < 6
     or length(btrim(p_question)) > 200 then
    raise exception 'Question invalide (6 a 200 caracteres).';
  end if;
  if p_options is null or cardinality(p_options) < 2
     or cardinality(p_options) > 6 then
    raise exception 'Un sondage demande de 2 a 6 options.';
  end if;

  update public.fun_sondage set actif = false where actif;

  insert into public.fun_sondage (question, actif)
  values (btrim(p_question), true)
  returning id into v_id;

  foreach v_opt in array p_options loop
    if btrim(v_opt) is not null and length(btrim(v_opt)) between 1 and 80 then
      v_pos := v_pos + 1;
      insert into public.fun_sondage_option (sondage_id, libelle, position)
      values (v_id, btrim(v_opt), v_pos);
    end if;
  end loop;

  if v_pos < 2 then
    raise exception 'Un sondage demande au moins deux options valides.';
  end if;

  return v_id;
end;
$func$;

-- Clôturer un sondage (actif = false). Retourne true si une ligne a change.
create or replace function public.admin_sondage_clore(p_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $func$
declare
  v_uid uuid := auth.uid();
  v_id  uuid;
begin
  if v_uid is null or not public.is_admin() then
    raise exception 'Reserves aux administrateurs MonTotem.';
  end if;
  update public.fun_sondage set actif = false
   where id = p_id and actif
   returning id into v_id;
  return v_id is not null;
end;
$func$;

grant execute on function public.admin_sondage_creer(text, text[])
  to authenticated;
grant execute on function public.admin_sondage_clore(uuid)
  to authenticated;

commit;

-- ---------------------------------------------------------------------------
-- Contrôles (à exécuter après le commit) :
--   select count(*) from pg_policies
--    where tablename = 'sos_interventions' and policyname = 'sos_interventions_admin';
--   select key, value_int from public.app_config
--    where key in ('nuit_debut_heure','nuit_fin_heure') order by key;
--   select proname from pg_proc
--    where proname in ('admin_sondage_creer','admin_sondage_clore');
-- ---------------------------------------------------------------------------
