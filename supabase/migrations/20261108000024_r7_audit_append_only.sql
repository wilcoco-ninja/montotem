-- =============================================================================
-- 20261108000024 — R7 F : JOURNAL D'AUDIT APPEND-ONLY + DÉTECTION D'ANOMALIES
-- =============================================================================
-- Additif et idempotent.
--
--   1. admin_audit_log APPEND-ONLY : déclencheur BEFORE UPDATE OR DELETE qui
--      bloque TOUTE modification ou suppression (en complément des revoke
--      déjà posés par F-24). Chaque ouverture de pièce, chaque décision,
--      chaque changement de rôle reste une ligne immuable.
--   2. Table admin_alerte (RLS dès la création, écriture RPC-only) :
--        volume_pieces  — un administrateur ouvre plus de N pièces par heure
--                         (app_config admin.alerte.pieces_par_h, défaut 20) ;
--        hors_horaire   — ouverture en dehors des heures de service
--                         (app_config admin.alerte.heures_service, défaut
--                         '07-21', évaluée dans le fuseau EXPLICITE
--                         admin.alerte.fuseau, défaut 'Africa/Porto-Novo' —
--                         JAMAIS en UTC).
--      Détection NON BLOQUANTE en V1 : le trigger AFTER INSERT sur
--      admin_audit_log écrit une alerte, ne refuse jamais l'action.
-- =============================================================================

begin;
set local search_path = public, extensions;

-- -----------------------------------------------------------------------------
-- 1. app_config — seuils d'anomalie (valeurs à valider par l'exploitant)
-- -----------------------------------------------------------------------------
insert into public.app_config (key, value_int, value_json, note) values
  ('admin.alerte.pieces_par_h', 20, null,
   'R7-F : alerte (non bloquante) quand un administrateur ouvre plus de N pièces par heure.'),
  ('admin.alerte.heures_service', null, '"07-21"'::jsonb,
   'R7-F : heures de service (début-fin, heure locale du fuseau ci-dessous) ; ouverture hors horaires = alerte.'),
  ('admin.alerte.fuseau', null, '"Africa/Porto-Novo"'::jsonb,
   'R7-F : fuseau explicite d''évaluation des heures de service (jamais UTC).')
on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- 2. Append-only : aucun UPDATE ni DELETE ne passe, pour AUCUN rôle
-- -----------------------------------------------------------------------------
create or replace function public.admin_audit_log_immuable()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $func$
begin
  raise exception 'Le journal d''audit est en append-only : toute modification ou suppression est bloquée';
end;
$func$;

drop trigger if exists admin_audit_log_immuable_trg on public.admin_audit_log;
create trigger admin_audit_log_immuable_trg
  before update or delete on public.admin_audit_log
  for each row execute function public.admin_audit_log_immuable();

-- Ceinture et bretelles : revoke explicites (déjà posés par F-24).
revoke update, delete, truncate on public.admin_audit_log
  from authenticated, anon, public;

-- -----------------------------------------------------------------------------
-- 3. Table admin_alerte
-- -----------------------------------------------------------------------------
create table if not exists public.admin_alerte (
  id        bigint generated always as identity primary key,
  admin_id  uuid references public.profiles(id) on delete set null,
  type      text not null check (type in ('volume_pieces', 'hors_horaire')),
  details   jsonb,
  vue_le    timestamptz,
  cree_le   timestamptz not null default now()
);

create index if not exists admin_alerte_admin_idx
  on public.admin_alerte (admin_id, cree_le desc);
create index if not exists admin_alerte_type_idx
  on public.admin_alerte (type, cree_le desc);

alter table public.admin_alerte enable row level security;

drop policy if exists admin_alerte_lecture on public.admin_alerte;
create policy admin_alerte_lecture on public.admin_alerte
  for select to authenticated
  using (public.is_admin());

-- Écriture RPC-only (le trigger security definer insère) ; dédoublonnage :
-- pas plus d'une alerte du même type par administrateur et par heure.
revoke all on public.admin_alerte from public, anon, authenticated;
grant select on public.admin_alerte to authenticated;

-- -----------------------------------------------------------------------------
-- 4. Détection d'anomalies — NON BLOQUANTE (V1)
-- -----------------------------------------------------------------------------
create or replace function public.admin_detection_anomalie()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $func$
declare
  v_admin    uuid := new.admin_id;
  v_max      integer;
  v_horaires text;
  v_fuseau   text;
  v_nb       integer;
  v_debut    integer;
  v_fin      integer;
  v_hloc     integer;
begin
  -- Seules les ouvertures de pièces sont surveillées en V1.
  if v_admin is null or new.action <> 'admin_ouvrir_document' then
    return new;
  end if;

  -- a) Volume : plus de N ouvertures sur la dernière heure glissante.
  v_max := coalesce((select c.value_int from public.app_config c
                      where c.key = 'admin.alerte.pieces_par_h'), 20);
  if v_max > 0 then
    select count(*) into v_nb
      from public.admin_audit_log
     where admin_id = v_admin
       and action = 'admin_ouvrir_document'
       and created_at > now() - interval '1 hour';
    if v_nb > v_max
       and not exists (select 1 from public.admin_alerte
                        where admin_id = v_admin
                          and type = 'volume_pieces'
                          and cree_le > now() - interval '1 hour') then
      insert into public.admin_alerte (admin_id, type, details)
      values (v_admin, 'volume_pieces',
              jsonb_build_object('ouvertures', v_nb, 'seuil', v_max,
                                 'cible', new.cible));
    end if;
  end if;

  -- b) Hors horaires : heure LOCALE dans le fuseau explicite (jamais UTC).
  --    Un horaire ou un fuseau mal configuré n'empêche jamais l'action :
  --    l'évaluation est silencieusement ignorée (alerte = signal, pas garde).
  begin
    v_horaires := coalesce((select c.value_json #>> '{}' from public.app_config c
                             where c.key = 'admin.alerte.heures_service'), '07-21');
    v_fuseau := coalesce((select c.value_json #>> '{}' from public.app_config c
                           where c.key = 'admin.alerte.fuseau'), 'Africa/Porto-Novo');
    if v_horaires like '%-%' then
      v_debut := (split_part(v_horaires, '-', 1))::integer;
      v_fin   := (split_part(v_horaires, '-', 2))::integer;
      v_hloc  := extract(hour from (new.created_at at time zone v_fuseau))::integer;
      if v_hloc < v_debut or v_hloc >= v_fin then
        if not exists (select 1 from public.admin_alerte
                        where admin_id = v_admin
                          and type = 'hors_horaire'
                          and cree_le > now() - interval '1 hour') then
          insert into public.admin_alerte (admin_id, type, details)
          values (v_admin, 'hors_horaire',
                  jsonb_build_object('heure_locale', v_hloc,
                                     'heures_service', v_horaires,
                                     'fuseau', v_fuseau,
                                     'cible', new.cible));
        end if;
      end if;
    end if;
  exception when others then
    -- Fuseau ou horaire invalide : aucune alerte, aucune erreur.
    null;
  end;

  return new;
end;
$func$;

drop trigger if exists admin_anomalie_trg on public.admin_audit_log;
create trigger admin_anomalie_trg
  after insert on public.admin_audit_log
  for each row execute function public.admin_detection_anomalie();

commit;
