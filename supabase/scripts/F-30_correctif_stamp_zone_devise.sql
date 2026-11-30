-- ============================================================================
-- MonTotem — F-30 : correctif de F-26 (déclencheur stamp_zone_devise)
-- Cause : devise_pays() renvoie « record » sans liste de colonnes ; un
-- « select * into r from devise_pays(...) » échoue donc à CHAQUE insertion
-- dans missions, rides, providers et wallets.
-- Correction additive (règle 3) : nouvelle fonction devise_pays_v2() typée
-- (returns table), puis le déclencheur est redéfini pour l'utiliser.
-- devise_pays() est conservée telle quelle (aucun DROP). Idempotent.
-- ============================================================================
begin;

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

create or replace function public.stamp_zone_devise()
returns trigger
language plpgsql
security definer
set search_path = public
as $func$
declare
  v_uid uuid;
  v_pays text;
  r record;
begin
  v_uid := (coalesce(
    to_jsonb(new) ->> 'client_id',
    to_jsonb(new) ->> 'provider_id',
    to_jsonb(new) ->> 'id'))::uuid;
  if v_uid is null then v_uid := '00000000-0000-0000-0000-000000000000'; end if;

  v_pays := (select c.country_code from public.profiles c where c.id = v_uid);
  if v_pays is null then v_pays := 'BJ'; end if;

  select * into r from public.devise_pays_v2(v_pays);
  new.zone_code := coalesce(r.zone, 'BJ');
  new.currency_code := coalesce(r.devise, 'XOF');
  return new;
end;
$func$;

revoke all on function public.devise_pays_v2(text) from public, anon;

commit;

-- Contrôle : select * from public.devise_pays_v2('BJ');  -- attendu : BJ | XOF
