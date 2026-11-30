-- ============================================================================
-- MonTotem — F-30 : CORRECTIF STAMP ZONE/DEVISE (devise_pays_v2)
-- ============================================================================
-- Intention : garantir que le déclencheur stamp_zone_devise obtient toujours
-- EXACTEMENT 1 résultat (zone, devise) — repli Bénin/XOF si le pays du profil
-- n'a pas de zone active — et des colonnes explicitement typées.
--
-- Cause corrigée : la version initiale de devise_pays (F-26) déclarait
-- `returns record` sans search_path ni typage explicite ; combinée au
-- `select * into r` du déclencheur, une insertion pouvait se retrouver avec
-- zone_code/currency_code nuls ou l'insertion échouait.
--
-- Correctif : nouvelle fonction devise_pays_v2 (returns table typé,
-- set search_path = public, casts ::text) et le déclencheur appelle v2.
-- La fonction historique devise_pays n'est PAS supprimée (règle additive) :
-- elle n'est simplement plus appelée.
--
-- Idempotent (create or replace) : rejouable sans risque sur une base où
-- F-26 a déjà été exécuté, avant ou après l'installation du correctif.
-- Les déclencheurs de F-26 (trg_missions_zone, trg_rides_zone,
-- trg_providers_zone, trg_wallets_zone) pointent sur stamp_zone_devise :
-- en remplaçant la fonction, ils passent automatiquement à v2.
-- ============================================================================

begin;

-- ---------------------------------------------------------------------------
-- 1. devise_pays_v2 : toujours exactement 1 ligne, colonnes typées
-- ---------------------------------------------------------------------------
create or replace function public.devise_pays_v2(p_pays text)
returns table (zone text, devise text)
language sql
stable
set search_path = public
as $func$
  -- La ligne fantôme garantit TOUJOURS exactement 1 résultat
  -- (repli Bénin/XOF si le pays n'a pas de zone active).
  select coalesce(z.code, 'BJ')::text,
         coalesce(z.devise_code, 'XOF')::text
  from (select 1) as d
  left join public.zones z
    on z.code = upper(btrim(coalesce(p_pays, ''))) and z.actif;
$func$;

-- ---------------------------------------------------------------------------
-- 2. stamp_zone_devise : même logique, appel redirigé vers devise_pays_v2
-- ---------------------------------------------------------------------------
create or replace function public.stamp_zone_devise()
returns trigger
language plpgsql
security definer
set search_path = public
as $func$
declare
  v_uid  uuid;
  v_pays text;
  r      record;
begin
  -- to_jsonb(new) : les 4 tables n'ont pas les mêmes colonnes (providers
  -- n'a pas client_id, wallets n'a pas client_id). On lit génériquement.
  v_uid := (coalesce(
    to_jsonb(new) ->> 'client_id',
    to_jsonb(new) ->> 'provider_id',
    to_jsonb(new) ->> 'id'))::uuid;
  if v_uid is null then v_uid := '00000000-0000-0000-0000-000000000000'; end if;
  v_pays := (select c.country_code from public.profiles c
              where c.id = v_uid);
  if v_pays is null then v_pays := 'BJ'; end if;
  select * into r from public.devise_pays_v2(v_pays);
  new.zone_code     := coalesce(r.zone, 'BJ');
  new.currency_code := coalesce(r.devise, 'XOF');
  return new;
end;
$func$;

-- ---------------------------------------------------------------------------
-- 3. Vérifications (exécutées par le script lui-même)
-- ---------------------------------------------------------------------------
-- Attendu : 1 ligne « BJ | XOF ».
select * from public.devise_pays_v2('BJ');

-- Attendu : declencheur_corrige = true.
select (position('devise_pays_v2' in pg_get_functiondef(
  'public.stamp_zone_devise()'::regprocedure)) > 0) as declencheur_corrige;

do $verif$
begin
  if (select position('devise_pays_v2' in pg_get_functiondef(
        'public.stamp_zone_devise()'::regprocedure))) = 0 then
    raise exception 'ECHEC : le déclencheur stamp_zone_devise n''appelle pas devise_pays_v2';
  end if;
end
$verif$;

commit;

-- ---------------------------------------------------------------------------
-- Contrôles (à exécuter après le script, sur la base)
-- ---------------------------------------------------------------------------
-- SELECT * FROM public.devise_pays_v2('BJ');          -- attendu : BJ | XOF
-- SELECT * FROM public.devise_pays_v2('CI');          -- pays sans zone active : BJ | XOF
-- SELECT zone_code, currency_code FROM public.missions WHERE zone_code IS NULL;
--                                                     -- attendu : 0 ligne
-- Non-régression automatisée : supabase/tests/rls_isolation_test.sql
-- (assertion zone_code = 'BJ' et currency_code = 'XOF' à l'insertion d'une
-- mission, dans la transaction annulée à la fin).
