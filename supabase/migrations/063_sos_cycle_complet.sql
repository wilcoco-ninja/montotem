-- ============================================================================
-- MonTotem — Phase 4 / C3 : cycle SOS complet
-- demande → recherche → acceptation → suivi → fin → paiement → avis.
--
-- Chaque transition d'état est validée côté serveur (machine à états dans des
-- RPC `security definer` avec `set search_path = public`) et journalisée dans
-- mission_events.
--
-- Machine à états de sos_interventions.statut :
--   ENVOYEE   → ACCEPTEE (prestataire accepte) | ANNULEE (refus ou client)
--   ACCEPTEE  → EN_COURS (prestataire démarre le dépannage)
--   EN_COURS  → TERMINEE (prestataire clôture)
--   TERMINEE  → PAYEE    (client déclare le paiement, méthode validée)
--   PAYEE     → NOTEE    (client note l'intervention, table sos_reviews)
-- Valeurs héritées conservées pour compatibilité : ENVOYE, ATTACHEE
-- (ATTACHEE ≡ ACCEPTEE dans la lecture client).
--
-- Non destructif, idempotent. Prérequis : sos module (05-09), mission_events.
-- ============================================================================

begin;

-- ---------------------------------------------------------------------------
-- 1. Statuts étendus (conservation des valeurs héritées)
-- ---------------------------------------------------------------------------
alter table public.sos_interventions
  drop constraint if exists sos_interventions_statut_check;

alter table public.sos_interventions
  add constraint sos_interventions_statut_check
  check (statut in (
    'ENVOYE', 'ENVOYEE', 'ATTACHEE',
    'ACCEPTEE', 'EN_COURS', 'TERMINEE', 'PAYEE', 'NOTEE', 'ANNULEE'
  ));

-- ---------------------------------------------------------------------------
-- 2. mission_events : journal partagé missions + interventions SOS
-- ---------------------------------------------------------------------------
alter table public.mission_events
  alter column mission_id drop not null;

alter table public.mission_events
  add column if not exists sos_intervention_id uuid
  references public.sos_interventions (id) on delete cascade;

create index if not exists idx_mission_events_sos
  on public.mission_events (sos_intervention_id, created_at);

-- Le journal ne s'écrit QUE par RPC security definer.
revoke insert, update, delete, truncate on public.mission_events
  from anon, authenticated;

drop policy if exists mission_events_select on public.mission_events;
create policy mission_events_select on public.mission_events
  for select to authenticated
  using (
    public.is_admin()
    or exists (
      select 1 from public.missions m
      where m.id = public.mission_events.mission_id
        and (m.client_id = (select auth.uid())
             or m.provider_id = (select auth.uid()))
    )
    or exists (
      select 1 from public.sos_interventions si
      where si.id = public.mission_events.sos_intervention_id
        and (si.client_id = (select auth.uid())
             or si.prestataire_id = (select auth.uid()))
    )
  );

-- ---------------------------------------------------------------------------
-- 2.5 Bug corrigé : le client Dart envoie p_description mais l'ancienne RPC
--     ne l'acceptait pas (la commande SOS échouait). Colonne + paramètre.
-- ---------------------------------------------------------------------------
alter table public.sos_interventions
  add column if not exists description text;

create or replace function sos_demander_intervention(
  p_vehicule        text,
  p_panne           text,
  p_lat             double precision,
  p_lng             double precision,
  p_prestataire     uuid,
  p_niveau_securite text default null,
  p_repere_local    text default null,
  p_description     text default null
) returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $func$
declare
  v_client     uuid := auth.uid();
  v_vehicule   text := upper(btrim(p_vehicule));
  v_panne      text := upper(btrim(p_panne));
  v_niveau     text := nullif(upper(btrim(coalesce(p_niveau_securite, ''))), '');
  v_repere     text := nullif(btrim(coalesce(p_repere_local, '')), '');
  v_desc       text := nullif(btrim(coalesce(p_description, '')), '');
  v_match      jsonb;
  v_element    jsonb;
  v_devis      jsonb;
  v_trouve     boolean := false;
  v_id         uuid;
begin
  if v_client is null then
    raise exception 'NON_CONNECTE : vous devez être connecté pour commander une intervention';
  end if;

  -- Matching strict : le prestataire demandé doit figurer dans le résultat
  -- filtré (devis garanti recalculé côté serveur, jamais fourni par le client).
  v_match := sos_match_providers(v_vehicule, v_panne, p_lat, p_lng, 15, 20);

  if jsonb_typeof(v_match) is distinct from 'array' or v_match = '[]'::jsonb then
    raise exception 'AUCUN_PRESTATAIRE : aucun prestataire compatible autour de votre position';
  end if;

  for v_element in select * from jsonb_array_elements(v_match)
  loop
    if (v_element ->> 'id')::uuid = p_prestataire then
      v_devis  := v_element -> 'devis';
      v_trouve := true;
      exit;
    end if;
  end loop;

  if not v_trouve then
    raise exception 'PRESTATAIRE_INCOMPATIBLE : ce prestataire ne répond pas aux critères de votre panne';
  end if;

  insert into sos_interventions (
    client_id, prestataire_id, vehicule_code, panne_code,
    niveau_securite, gps_lat, gps_lng, repere_local, description, devis, statut
  ) values (
    v_client, p_prestataire, v_vehicule, v_panne,
    v_niveau, p_lat, p_lng, v_repere, v_desc, v_devis, 'ENVOYEE'
  )
  returning id into v_id;

  perform sos_event(v_id, 'SOS_DEMANDEE', jsonb_build_object('statut', 'ENVOYEE'));

  return v_id;
end;
$func$;

drop function if exists sos_demander_intervention(
  text, text, double precision, double precision, uuid, text, text
);
revoke all on function sos_demander_intervention(text, text, double precision, double precision, uuid, text, text, text)
  from public, anon;
grant execute on function sos_demander_intervention(text, text, double precision, double precision, uuid, text, text, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 3. sos_reviews : avis du client sur l'intervention (1 seul par intervention)
-- ---------------------------------------------------------------------------
create table if not exists public.sos_reviews (
  id               uuid primary key default gen_random_uuid(),
  intervention_id  uuid not null unique references public.sos_interventions (id)
                     on delete cascade,
  client_id        uuid not null references public.profiles (id)
                     on delete cascade,
  prestataire_id   uuid not null references public.providers (id)
                     on delete cascade,
  stars            integer not null check (stars between 1 and 5),
  comment          text,
  created_at       timestamptz not null default now()
);

create index if not exists idx_sos_reviews_prestataire
  on public.sos_reviews (prestataire_id, created_at desc);

alter table public.sos_reviews enable row level security;

revoke insert, update, delete, truncate on public.sos_reviews
  from anon, authenticated;

drop policy if exists sos_reviews_lecture on public.sos_reviews;
create policy sos_reviews_lecture on public.sos_reviews
  for select to authenticated
  using (
    public.is_admin()
    or client_id = (select auth.uid())
    or prestataire_id = (select auth.uid())
  );

-- ---------------------------------------------------------------------------
-- 4. sos_interventions : les transitions passent par les RPC.
--    Le prestataire ne met plus à jour la ligne en direct (ancienne policy
--    ATTACHEE/ANNULEE supprimée) ; le client garde l'annulation directe.
-- ---------------------------------------------------------------------------
drop policy if exists sos_interventions_prestataire
  on public.sos_interventions;

-- ---------------------------------------------------------------------------
-- 5. Journal interne (security definer uniquement)
-- ---------------------------------------------------------------------------
create or replace function sos_event(
  p_intervention uuid,
  p_kind         text,
  p_payload      jsonb default '{}'::jsonb
) returns void
language plpgsql
security definer
set search_path = public
as $func$
begin
  insert into public.mission_events (sos_intervention_id, actor_id, kind, payload)
  values (p_intervention, auth.uid(), p_kind, p_payload);
end;
$func$;

revoke all on function sos_event(uuid, text, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 6. RPC du cycle de vie
-- ---------------------------------------------------------------------------

-- 6a. Prestataire : accepte ou refuse la demande adressée.
create or replace function sos_repondre_intervention(
  p_id      uuid,
  p_accepter boolean
) returns text
language plpgsql
volatile
security definer
set search_path = public
as $func$
declare
  v_uid    uuid := auth.uid();
  v_row    public.sos_interventions;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE';
  end if;

  select * into v_row from public.sos_interventions where id = p_id;
  if not found then
    raise exception 'INTROUVABLE';
  end if;

  if v_row.prestataire_id is null or v_row.prestataire_id <> v_uid then
    raise exception 'PAS_DESTINATAIRE';
  end if;

  if not exists (
    select 1 from public.providers pv
    where pv.id = v_uid and pv.statut_validation = 'approved'
  ) then
    raise exception 'PRESTATAIRE_NON_VALIDE';
  end if;

  if v_row.statut not in ('ENVOYE', 'ENVOYEE') then
    raise exception 'TRANSITION_INVALIDE : demande deja %', v_row.statut;
  end if;

  if p_accepter then
    update public.sos_interventions
    set statut = 'ACCEPTEE', updated_at = now()
    where id = p_id;
    perform sos_event(p_id, 'SOS_ACCEPTEE', jsonb_build_object('statut', 'ACCEPTEE'));
    return 'ACCEPTEE';
  end if;

  update public.sos_interventions
  set statut = 'ANNULEE', updated_at = now()
  where id = p_id;
  perform sos_event(p_id, 'SOS_REFUSEE', jsonb_build_object('statut', 'ANNULEE', 'par', 'prestataire'));
  return 'ANNULEE';
end;
$func$;

-- 6b. Prestataire : démarre le dépannage (suivi).
create or replace function sos_demarrer_intervention(p_id uuid)
returns text
language plpgsql
volatile
security definer
set search_path = public
as $func$
declare
  v_uid uuid := auth.uid();
  v_statut text;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE';
  end if;

  select statut into v_statut from public.sos_interventions where id = p_id;
  if not found then
    raise exception 'INTROUVABLE';
  end if;
  if v_statut not in ('ACCEPTEE', 'ATTACHEE') then
    raise exception 'TRANSITION_INVALIDE : statut %, ACCEPTEE attendu', v_statut;
  end if;
  if not exists (
    select 1 from public.sos_interventions
    where id = p_id and prestataire_id = v_uid
  ) then
    raise exception 'PAS_DESTINATAIRE';
  end if;

  update public.sos_interventions
  set statut = 'EN_COURS', updated_at = now()
  where id = p_id;
  perform sos_event(p_id, 'SOS_EN_COURS', jsonb_build_object('statut', 'EN_COURS'));
  return 'EN_COURS';
end;
$func$;

-- 6c. Prestataire : clôture le dépannage.
create or replace function sos_terminer_intervention(p_id uuid)
returns text
language plpgsql
volatile
security definer
set search_path = public
as $func$
declare
  v_uid uuid := auth.uid();
  v_statut text;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE';
  end if;

  select statut into v_statut from public.sos_interventions where id = p_id;
  if not found then
    raise exception 'INTROUVABLE';
  end if;
  if v_statut <> 'EN_COURS' then
    raise exception 'TRANSITION_INVALIDE : statut %, EN_COURS attendu', v_statut;
  end if;
  if not exists (
    select 1 from public.sos_interventions
    where id = p_id and prestataire_id = v_uid
  ) then
    raise exception 'PAS_DESTINATAIRE';
  end if;

  update public.sos_interventions
  set statut = 'TERMINEE', updated_at = now()
  where id = p_id;
  perform sos_event(p_id, 'SOS_TERMINEE', jsonb_build_object('statut', 'TERMINEE'));
  return 'TERMINEE';
end;
$func$;

-- 6d. Client : déclare le paiement de l'intervention terminée.
create or replace function sos_payer_intervention(
  p_id     uuid,
  p_methode text
) returns text
language plpgsql
volatile
security definer
set search_path = public
as $func$
declare
  v_uid uuid := auth.uid();
  v_row public.sos_interventions;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE';
  end if;

  if p_methode not in ('cash', 'mtn', 'moov', 'celtiis') then
    raise exception 'METHODE_INVALIDE';
  end if;

  select * into v_row from public.sos_interventions where id = p_id;
  if not found then
    raise exception 'INTROUVABLE';
  end if;
  if v_row.client_id <> v_uid then
    raise exception 'PAS_LE_PROPRIETAIRE';
  end if;
  if v_row.statut <> 'TERMINEE' then
    raise exception 'TRANSITION_INVALIDE : statut %, TERMINEE attendu', v_row.statut;
  end if;

  update public.sos_interventions
  set statut = 'PAYEE', updated_at = now()
  where id = p_id;
  perform sos_event(
    p_id, 'SOS_PAYEE',
    jsonb_build_object('statut', 'PAYEE', 'methode', p_methode)
  );
  return 'PAYEE';
end;
$func$;

-- 6e. Client : note l'intervention payée (1 par intervention, garantie unique).
create or replace function sos_noter_intervention(
  p_id          uuid,
  p_note        integer,
  p_commentaire text default null
) returns text
language plpgsql
volatile
security definer
set search_path = public
as $func$
declare
  v_uid uuid := auth.uid();
  v_row public.sos_interventions;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE';
  end if;

  if p_note < 1 or p_note > 5 then
    raise exception 'NOTE_INVALIDE';
  end if;

  select * into v_row from public.sos_interventions where id = p_id;
  if not found then
    raise exception 'INTROUVABLE';
  end if;
  if v_row.client_id <> v_uid then
    raise exception 'PAS_LE_PROPRIETAIRE';
  end if;
  if v_row.statut not in ('PAYEE', 'NOTEE') then
    raise exception 'TRANSITION_INVALIDE : statut %, PAYEE attendu', v_row.statut;
  end if;
  if v_row.prestataire_id is null then
    raise exception 'PAS_DE_PRESTATAIRE';
  end if;

  insert into public.sos_reviews (intervention_id, client_id, prestataire_id, stars, comment)
  values (p_id, v_uid, v_row.prestataire_id, p_note, nullif(btrim(coalesce(p_commentaire, '')), ''))
  on conflict (intervention_id) do update
    set stars = excluded.stars,
        comment = excluded.comment;

  if v_row.statut <> 'NOTEE' then
    update public.sos_interventions
    set statut = 'NOTEE', updated_at = now()
    where id = p_id;
    perform sos_event(
      p_id, 'SOS_NOTEE',
      jsonb_build_object('statut', 'NOTEE', 'stars', p_note)
    );
  end if;
  return 'NOTEE';
end;
$func$;

-- 6f. Détails d'une intervention (participants + admin uniquement).
create or replace function sos_details(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $func$
declare
  v_uid uuid := auth.uid();
  v_row public.sos_interventions;
begin
  if v_uid is null then
    raise exception 'NON_CONNECTE';
  end if;

  select * into v_row from public.sos_interventions where id = p_id;
  if not found then
    raise exception 'INTROUVABLE';
  end if;
  if v_row.client_id <> v_uid
     and not public.is_admin()
     and (v_row.prestataire_id is null or v_row.prestataire_id <> v_uid) then
    raise exception 'NON_AUTORISE';
  end if;

  return jsonb_build_object(
    'id', v_row.id,
    'client_id', v_row.client_id,
    'prestataire_id', v_row.prestataire_id,
    'vehicule_code', v_row.vehicule_code,
    'panne_code', v_row.panne_code,
    'niveau_securite', v_row.niveau_securite,
    'gps_lat', v_row.gps_lat,
    'gps_lng', v_row.gps_lng,
    'repere_local', v_row.repere_local,
    'description', v_row.description,
    'devis', v_row.devis,
    'statut', v_row.statut,
    'created_at', v_row.created_at,
    'updated_at', v_row.updated_at,
    'avis', (
      select jsonb_build_object(
        'stars', r.stars, 'comment', r.comment, 'created_at', r.created_at
      )
      from public.sos_reviews r where r.intervention_id = p_id
    ),
    'events', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'kind', e.kind, 'payload', e.payload, 'created_at', e.created_at
      ) order by e.created_at), '[]'::jsonb)
      from public.mission_events e where e.sos_intervention_id = p_id
    )
  );
end;
$func$;

-- ---------------------------------------------------------------------------
-- 7. Droits d'exécution
-- ---------------------------------------------------------------------------
grant execute on function sos_repondre_intervention(uuid, boolean) to authenticated;
grant execute on function sos_demarrer_intervention(uuid) to authenticated;
grant execute on function sos_terminer_intervention(uuid) to authenticated;
grant execute on function sos_payer_intervention(uuid, text) to authenticated;
grant execute on function sos_noter_intervention(uuid, integer, text) to authenticated;
grant execute on function sos_details(uuid) to authenticated;

commit;
