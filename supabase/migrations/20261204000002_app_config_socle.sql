-- ============================================================================
-- 20261204000002 — Socle app_config complet (Tarifs & Prix, Finance & Commission)
--
--   Problème constaté en production : la table app_config n'était semée qu'avec
--   5 clés (003) et la migration 063 (RLS + admin_set_config) pouvait être
--   absente de la base. Résultat : les écrans admin « Tarifs & prix » et
--   « Finance & commission » s'affichaient vides ou en erreur.
--
--   Contenu, entièrement idempotent :
--     1. Table app_config (forme 003 : key, value_int, value_json, note).
--     2. RLS + policies 063 (lecture authenticated, écriture admin uniquement).
--     3. RPC admin_set_config(p_key, p_value_int, p_note) security definer
--        (drop de toutes les surcharges existantes avant recréation, 42P13).
--     4. Semis idempotent de TOUTES les clés lues par l'application :
--        11 tarifs courses/déplacement/SOS, plafonds wallet, commissions,
--        protocole nuit — on conflict do nothing, jamais d'écrasement.
--
--   Dart : ride_tariff.dart, admin_tariffs_screen.dart, admin_finance_screen.dart,
--   wallet_service.dart, wallet_model.dart, main.dart, admin_parametres_screen.dart.
-- ============================================================================

begin;

set local search_path = public, extensions;

-- ---------------------------------------------------------------------------
-- 1. Table (forme 003 — créée seulement si absente)
-- ---------------------------------------------------------------------------
create table if not exists public.app_config (
  key        text primary key,
  value_int  integer,
  value_json jsonb,
  note       text,
  updated_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- 2. RLS + policies (versions 063)
-- ---------------------------------------------------------------------------
alter table public.app_config enable row level security;

drop policy if exists app_config_read on public.app_config;
create policy app_config_read on public.app_config
  for select to authenticated
  using (true);

drop policy if exists app_config_insert_admin on public.app_config;
create policy app_config_insert_admin on public.app_config
  for insert to authenticated
  with check (public.is_admin());

drop policy if exists app_config_update_admin on public.app_config;
create policy app_config_update_admin on public.app_config
  for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

-- anon ne lit pas les tarifs internes de gestion et n’écrit jamais.
revoke insert, update, delete, truncate on public.app_config from anon;

-- ---------------------------------------------------------------------------
-- 3. RPC admin_set_config — drop de toutes les surcharges puis recréation
--    (create or replace refuse de changer un type de retour, SQLSTATE 42P13)
-- ---------------------------------------------------------------------------
do $$
declare
  r record;
begin
  for r in
    select oid::regprocedure as fn
      from pg_proc
     where proname = 'admin_set_config'
       and pronamespace = 'public'::regnamespace
  loop
    execute format('drop function if exists %s', r.fn);
  end loop;
end
$$;

create function public.admin_set_config(
  p_key       text,
  p_value_int integer,
  p_note      text default null
) returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not public.is_admin() then
    raise exception 'INTERDIT' using errcode = '42501';
  end if;
  if p_key is null or length(btrim(p_key)) = 0 then
    raise exception 'CLE_INVALIDE' using errcode = '22023';
  end if;

  insert into public.app_config (key, value_int, note, updated_at)
  values (btrim(p_key), p_value_int, p_note, now())
  on conflict (key) do update
    set value_int  = excluded.value_int,
        note       = coalesce(excluded.note, public.app_config.note),
        updated_at = now();
end;
$$;

revoke execute on function public.admin_set_config(text, integer, text)
  from anon, public;
grant execute on function public.admin_set_config(text, integer, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Semis complet des clés — on conflict do nothing : une valeur déjà
--    personnalisée par l’admin n’est JAMAIS écrasée par ce script.
-- ---------------------------------------------------------------------------
insert into public.app_config (key, value_int, note) values
  -- Courses — transport (défauts de ride_tariff.dart).
  ('ride_zemidjan_base_fcfa',        300, 'Zémidjan — prix de départ (FCFA)'),
  ('ride_zemidjan_per_km_fcfa',      150, 'Zémidjan — prix par km (officiel : 150 FCFA/km)'),
  ('ride_cloboto_base_fcfa',         500, 'Cloboto — prix de départ (FCFA)'),
  ('ride_cloboto_per_km_fcfa',       200, 'Cloboto — prix par km (officiel : 200 FCFA/km)'),
  ('ride_kloboto_base_fcfa',         700, 'Kloboto fret — prix de départ (FCFA)'),
  ('ride_kloboto_per_km_fcfa',       300, 'Kloboto fret — prix par km (officiel : 300 FCFA/km)'),
  -- Déplacement des prestataires (selon le type d’atelier).
  ('deplacement_atelier_fcfa_km',    100, 'Mécanicien, vulcanisateur, électricien ambulant — FCFA/km'),
  ('deplacement_garage_fcfa_km',     150, 'Déplacement du service garage — FCFA/km'),
  ('deplacement_station_fcfa_km',    100, 'Livraison de carburant par station — FCFA/km'),
  -- SOS express & remorquage.
  ('sos_deplacement_express_fcfa_km', 100, 'Déplacement express SOS — FCFA/km'),
  ('sos_remorquage_fcfa_km',          400, 'Dépanneuse / remorquage véhicules bloqués — FCFA/km'),
  -- Wallet & commissions (défauts 054 / 18).
  ('cash_credit_limit_fcfa',         5000, 'Plafond de crédit cash par prestataire (FCFA)'),
  ('wallet_block_threshold_fcfa',    2000, 'Prestataire bloqué quand solde wallet < -seuil (FCFA)'),
  ('commission_cash_pct',              10, 'Commission MONTOTEM (%) sur les courses payées en cash'),
  ('commission_momo_pct',              15, 'Commission MONTOTEM (%) sur les paiements Mobile Money'),
  ('commission_travel_pct',            15, 'Commission MONTOTEM (%) sur les frais de déplacement'),
  -- Protocole nuit (main.dart, admin_parametres_screen.dart).
  ('nuit_debut_heure',                 21, 'Protocole nuit : heure de début (0-23)'),
  ('nuit_fin_heure',                    5, 'Protocole nuit : heure de fin (0-23)')
on conflict (key) do nothing;

commit;

-- ============================================================================
-- Contrôles post-exécution (SQL Editor) :
--   select key, value_int from public.app_config order by key;  -- 18 clés attendues
--   select proname from pg_proc
--    where proname = 'admin_set_config' and pronamespace = 'public'::regnamespace;
-- ============================================================================
