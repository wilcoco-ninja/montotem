-- =============================================================================
-- 064 — Avis et étoiles : généralisation de mission_reviews aux courses
--
-- État avant migration (audit) :
--   mission_reviews (016) : mission_id UNIQUE, stars 1-5, comment sans borne,
--   client_id, provider_id. Une seule table d'avis : les courses (conducteurs)
--   n'ont aucun chemin de notation.
--   submit_review (036) : RPC security definer, avis uniquement sur mission
--   completed par le client, points d'étoiles via star_points_ledger,
--   note_moyenne du prestataire recalculée. Aucune policy d'écriture : les
--   écritures passent exclusivement par RPC (050).
--
-- Cette migration complète la table existante (aucune table `ratings`) :
--   1. un avis cible une mission OU une course, jamais les deux, jamais aucune ;
--   2. unicité conservée : un avis par mission, un avis par course ;
--   3. commentaire optionnel borné à 500 caractères (contrainte + RPC) ;
--   4. rides.reviewed pour l'écran de notation de fin de course ;
--   5. provider_review_stats : moyenne et nombre d'avis calculés côté serveur.
-- =============================================================================
begin;

-- 1. Cible mission ou course ---------------------------------------------------
alter table public.mission_reviews
  alter column mission_id drop not null;
alter table public.mission_reviews
  add column if not exists ride_id uuid references public.rides (id)
    on delete cascade;

-- L'unicité (mission) devenait une contrainte NOT NULL + UNIQUE : remplacée
-- par des index uniques partiels (une ligne par mission, une par course).
alter table public.mission_reviews
  drop constraint if exists mission_reviews_mission_id_key;
create unique index if not exists uq_mission_reviews_mission
  on public.mission_reviews (mission_id) where mission_id is not null;
create unique index if not exists uq_mission_reviews_ride
  on public.mission_reviews (ride_id) where ride_id is not null;

alter table public.mission_reviews
  add constraint chk_mission_reviews_cible
  check ((mission_id is null) <> (ride_id is null));

-- 2. Commentaire borné à 500 caractères ---------------------------------------
-- NOT VALID puis VALIDATE : compatible avec d'éventuels avis live plus longs.
alter table public.mission_reviews
  add constraint chk_mission_reviews_comment
  check (comment is null or char_length(btrim(comment)) <= 500) not valid;
alter table public.mission_reviews
  validate constraint chk_mission_reviews_comment;

-- 3. Marqueur d'avis sur les courses ------------------------------------------
alter table public.rides
  add column if not exists reviewed boolean not null default false;

-- Le journal de points référence la course notée (NULL pour un avis mission).
alter table public.star_points_ledger
  add column if not exists ride_id uuid references public.rides (id)
    on delete set null;

-- 4. ride_build_json : exposer reviewed ---------------------------------------
create or replace function public.ride_build_json(
  r public.rides, p_viewer uuid, p_admin boolean
) returns jsonb
language plpgsql stable security definer set search_path = public, extensions
as $$
declare
  v_reveal boolean := p_admin or r.status in
                ('accepted','arrived','in_progress','completed');
  v_cl public.profiles%rowtype;
  v_pf public.profiles%rowtype;
  v_pv public.providers%rowtype;
  v_momo jsonb := null;
begin
  select * into v_cl from public.profiles where id = r.client_id;
  select * into v_pf from public.profiles where id = r.provider_id;
  select * into v_pv from public.providers where id = r.provider_id;

  if v_reveal and r.payment_method <> 'cash'
     and v_pv.momo_numero is not null
     and v_pv.momo_operateur = r.payment_method
     and (p_admin or p_viewer = r.client_id) then
    v_momo := jsonb_build_object(
      'operateur', v_pv.momo_operateur,
      'numero',    v_pv.momo_numero,
      'titulaire', v_pv.momo_titulaire);
  end if;

  return jsonb_build_object(
    'id',              r.id,
    'status',          r.status,
    'service_kind',    r.service_kind,
    'payment_method',  r.payment_method,
    'client_id',       r.client_id,
    'provider_id',     r.provider_id,
    'fare_fcfa',       r.fare_fcfa,
    'final_fare_fcfa', r.final_fare_fcfa,
    'commission_fcfa', case when p_admin or p_viewer = r.provider_id
                            then r.commission_fcfa else null end,
    'distance_m',      r.distance_m,
    'pickup_lat',      st_y(r.pickup::geometry),
    'pickup_lng',      st_x(r.pickup::geometry),
    'dropoff_lat',     st_y(r.dropoff::geometry),
    'dropoff_lng',     st_x(r.dropoff::geometry),
    'pickup_address',  r.pickup_address,
    'dropoff_address', r.dropoff_address,
    'provider_lat',    r.provider_lat,
    'provider_lng',    r.provider_lng,
    'provider_pos_at', r.provider_pos_at,
    'accepted_at',     r.accepted_at,
    'arrived_at',      r.arrived_at,
    'started_at',      r.started_at,
    'completed_at',    r.completed_at,
    'cancelled_at',    r.cancelled_at,
    'cancel_reason',   r.cancel_reason,
    'created_at',      r.created_at,
    'reviewed',        r.reviewed,
    'client_name',     coalesce(nullif(btrim(coalesce(v_cl.first_name,'')||' '||coalesce(v_cl.last_name,'')),''),'Client'),
    'provider_name',   case when r.provider_id is null then null
                            else coalesce(nullif(btrim(v_pv.business_name),''),'Conducteur') end,
    'client_phone',    case when v_reveal and (p_admin or p_viewer = r.provider_id)
                            then v_cl.phone else null end,
    'provider_phone',  case when v_reveal and (p_admin or p_viewer = r.client_id)
                            then v_pf.phone else null end,
    'provider_momo',   v_momo
  );
end;
$$;
revoke all on function public.ride_build_json(public.rides, uuid, boolean)
  from public, anon, authenticated;

-- 5. submit_review : refus explicite au-delà de 500 caractères -----------------
create or replace function public.submit_review(
  p_mission uuid, p_stars integer, p_comment text default null
) returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_uid    uuid := auth.uid();
  m        public.missions%rowtype;
  v_pts    integer := 10;
  v_total  integer;
  v_notes  integer;
  v_note   numeric(3,2);
begin
  if v_uid is null then raise exception 'NON_CONNECTE' using errcode = '28000'; end if;
  if p_stars is null or p_stars not between 1 and 5 then
    raise exception 'NOTE_INVALIDE' using errcode = '22023';
  end if;
  if p_comment is not null and char_length(btrim(p_comment)) > 500 then
    raise exception 'COMMENT_TROP_LONG' using errcode = '22023';
  end if;
  select * into m from public.missions where id = p_mission for update;
  if not found or m.client_id <> v_uid then
    raise exception 'INTROUVABLE' using errcode = 'P0002';
  end if;
  if m.status <> 'completed' then
    raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.mission_reviews where mission_id = m.id) then
    raise exception 'AVIS_DEJA_DONNE' using errcode = 'P0001';
  end if;
  if p_comment is not null and char_length(btrim(p_comment)) >= 20 then
    v_pts := v_pts + 5;
  end if;
  insert into public.mission_reviews (mission_id, client_id, provider_id, stars, comment)
  values (m.id, v_uid, m.provider_id, p_stars,
          left(nullif(btrim(p_comment), ''), 500));
  insert into public.star_points_ledger (client_id, mission_id, delta, reason)
  values (v_uid, m.id, v_pts,
          case when v_pts > 10 then 'avis_detaille' else 'avis' end);
  update public.profiles set star_points = star_points + v_pts
   where id = v_uid returning star_points into v_total;
  update public.missions set reviewed = true where id = m.id;
  select count(*), avg(stars) into v_notes, v_note
    from public.mission_reviews where provider_id = m.provider_id;
  if v_notes > 0 then
    update public.providers set note_moyenne = round(v_note, 2)
     where id = m.provider_id;
  end if;
  if p_stars >= 4 then
    update public.providers set clients_satisfaits = clients_satisfaits + 1
     where id = m.provider_id;
  elsif p_stars <= 2 then
    update public.providers set clients_insatisfaits = clients_insatisfaits + 1
     where id = m.provider_id;
  end if;
  return jsonb_build_object('points', v_pts, 'total', v_total);
end;
$$;
revoke all on function public.submit_review(uuid, integer, text) from public, anon;
grant execute on function public.submit_review(uuid, integer, text) to authenticated;

-- 6. submit_ride_review : avis de fin de course (conducteur) --------------------
create or replace function public.submit_ride_review(
  p_ride uuid, p_stars integer, p_comment text default null
) returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_uid    uuid := auth.uid();
  r        public.rides%rowtype;
  v_pts    integer := 10;
  v_total  integer;
  v_notes  integer;
  v_note   numeric(3,2);
begin
  if v_uid is null then raise exception 'NON_CONNECTE' using errcode = '28000'; end if;
  if p_stars is null or p_stars not between 1 and 5 then
    raise exception 'NOTE_INVALIDE' using errcode = '22023';
  end if;
  if p_comment is not null and char_length(btrim(p_comment)) > 500 then
    raise exception 'COMMENT_TROP_LONG' using errcode = '22023';
  end if;
  select * into r from public.rides where id = p_ride for update;
  if not found or r.client_id <> v_uid or r.provider_id is null then
    raise exception 'INTROUVABLE' using errcode = 'P0002';
  end if;
  if r.status <> 'completed' then
    raise exception 'STATUT_INVALIDE' using errcode = 'P0001';
  end if;
  if r.reviewed
     or exists (select 1 from public.mission_reviews where ride_id = r.id) then
    raise exception 'AVIS_DEJA_DONNE' using errcode = 'P0001';
  end if;
  if p_comment is not null and char_length(btrim(p_comment)) >= 20 then
    v_pts := v_pts + 5;
  end if;
  insert into public.mission_reviews (ride_id, client_id, provider_id, stars, comment)
  values (r.id, v_uid, r.provider_id, p_stars,
          left(nullif(btrim(p_comment), ''), 500));
  insert into public.star_points_ledger (client_id, ride_id, delta, reason)
  values (v_uid, r.id, v_pts,
          case when v_pts > 10 then 'avis_detaille' else 'avis' end);
  update public.profiles set star_points = star_points + v_pts
   where id = v_uid returning star_points into v_total;
  update public.rides set reviewed = true where id = r.id;
  select count(*), avg(stars) into v_notes, v_note
    from public.mission_reviews where provider_id = r.provider_id;
  if v_notes > 0 then
    update public.providers set note_moyenne = round(v_note, 2)
     where id = r.provider_id;
  end if;
  if p_stars >= 4 then
    update public.providers set clients_satisfaits = clients_satisfaits + 1
     where id = r.provider_id;
  elsif p_stars <= 2 then
    update public.providers set clients_insatisfaits = clients_insatisfaits + 1
     where id = r.provider_id;
  end if;
  return jsonb_build_object('points', v_pts, 'total', v_total);
end;
$$;
revoke all on function public.submit_ride_review(uuid, integer, text)
  from public, anon;
grant execute on function public.submit_ride_review(uuid, integer, text)
  to authenticated;

-- 7. provider_review_stats : moyenne et nombre d'avis ---------------------------
-- Agrégat uniquement (aucune donnée personnelle), calculé côté serveur.
create or replace function public.provider_review_stats(p_provider uuid)
returns jsonb
language sql
stable
security definer
set search_path = public, extensions
as $$
  select jsonb_build_object(
    'nb_avis',      count(*)::int,
    'note_moyenne', coalesce(round(avg(stars), 2), 0)
  )
    from public.mission_reviews
   where provider_id = p_provider;
$$;
revoke all on function public.provider_review_stats(uuid) from public, anon;
grant execute on function public.provider_review_stats(uuid) to authenticated;

-- 8. provider_public_catalog : note et nombre d'avis sur la fiche publique ------
create or replace function public.provider_public_catalog(p_provider uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_pv public.providers%rowtype;
begin
  select pv.* into v_pv
    from public.providers pv
    join public.profiles  pf on pf.id = pv.id
   where pv.id = p_provider
     and pv.statut_validation = 'approved'
     -- fin_abonnement retirée (colonne supprimée par 056_drop_subscription)
     and not pf.is_suspended;
  if not found then
    return null;
  end if;

  return jsonb_build_object(
    'note_moyenne', v_pv.note_moyenne,
    'nb_avis', (
        select count(*)::int from public.mission_reviews mr
         where mr.provider_id = p_provider),
    'vehicle_types', to_jsonb(v_pv.vehicle_types),
    'skills', coalesce((
        select jsonb_agg(s.label order by s.created_at)
          from public.provider_skills s where s.provider_id = p_provider
      ), '[]'::jsonb),
    'tarif_km_fcfa', v_pv.tarif_km_fcfa,
    'frais_deplacement_min_fcfa', v_pv.frais_deplacement_min_fcfa,
    'rayon_max_km', v_pv.rayon_max_km,
    'services', coalesce((
        select jsonb_agg(
                 jsonb_build_object(
                   'nom', i.nom,
                   'categorie_vehicule', i.categorie_vehicule,
                   'mode_prix', i.mode_prix,
                   'prix_fcfa', i.prix_fcfa)
                 order by i.created_at, i.id)
          from public.provider_catalog_items i where i.provider_id = p_provider
      ), '[]'::jsonb),
    'id_document_type', v_pv.id_document_type,
    'photo_garage_url', v_pv.photo_garage_url,
    'garage_description', v_pv.garage_description
  );
end;
$$;

-- 9. Cartes de la carte/liste : nombre d'avis à côté de la note -----------------
-- Le type de retour gagne la colonne nb_avis : PostgreSQL refuse de
-- changer le type d'une fonction existante (SQLSTATE 42P13). On supprime
-- donc la version antérieure (045/08/16) avant de la recréer, puis on
-- rétablit les droits posés par 045.
drop function if exists public.providers_in_bounds(
  double precision, double precision, double precision, double precision, integer
);
create or replace function public.providers_in_bounds(
  p_min_lat double precision,
  p_min_lng double precision,
  p_max_lat double precision,
  p_max_lng double precision,
  p_limit   integer default 400
) returns table (
  id                   uuid,
  nom                  text,
  metier               text,
  latitude             double precision,
  longitude            double precision,
  telephone            text,
  photo_url            text,
  business_name        text,
  adresse              text,
  verifie              boolean,
  disponible           boolean,
  note_moyenne         numeric,
  clients_satisfaits   integer,
  clients_insatisfaits integer,
  missions_completees  integer,
  statut_mission       text,
  vehicle_types        text[],
  nb_avis              integer
)
language sql
stable
security definer
set search_path = public, extensions
as $$
  select pv.id,
         coalesce(nullif(btrim(coalesce(pf.first_name, '') || ' ' || coalesce(pf.last_name, '')), ''),
                  'Prestataire'),
         pv.metier,
         pv.latitude,
         pv.longitude,
         case when auth.uid() is not null then pf.phone end,
         pf.photo_profil_url,
         pv.business_name,
         pv.ville,
         true,
         pv.disponible,
         pv.note_moyenne,
         pv.clients_satisfaits,
         pv.clients_insatisfaits,
         pv.missions_completees,
         pv.statut_mission,
         pv.vehicle_types,
         (select count(*)::int from public.mission_reviews mr
           where mr.provider_id = pv.id)
    from public.providers pv
    join public.profiles  pf on pf.id = pv.id
   where pv.statut_validation = 'approved'
     and not pf.is_suspended
     and pv.latitude between p_min_lat and p_max_lat
     and case when p_min_lng <= p_max_lng
              then pv.longitude between p_min_lng and p_max_lng
              else (pv.longitude >= p_min_lng or pv.longitude <= p_max_lng)
         end
   order by (pv.palier = 'premium') desc nulls last, pv.note_moyenne desc
   limit least(greatest(coalesce(p_limit, 400), 1), 2000);
$$;
revoke all on function public.providers_in_bounds(
  double precision, double precision, double precision, double precision, integer
) from public, anon;
grant execute on function public.providers_in_bounds(
  double precision, double precision, double precision, double precision, integer
) to authenticated;

-- Même cause : providers_nearby gagne nb_avis dans son type de retour.
drop function if exists public.providers_nearby();
create or replace function public.providers_nearby()
returns table (
  id                   uuid,
  nom                  text,
  metier               text,
  latitude             double precision,
  longitude            double precision,
  telephone            text,
  photo_url            text,
  business_name        text,
  adresse              text,
  verifie              boolean,
  disponible           boolean,
  note_moyenne         numeric,
  clients_satisfaits   integer,
  clients_insatisfaits integer,
  missions_completees  integer,
  statut_mission       text,
  vehicle_types        text[],
  nb_avis              integer
)
language sql
stable
security definer
set search_path = public, extensions
as $$
  select * from public.providers_in_bounds(-90, -180, 90, 180, 2000);
$$;

commit;
