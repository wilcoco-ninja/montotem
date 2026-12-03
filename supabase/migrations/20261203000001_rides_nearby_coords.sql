-- 20261203000001 — RIDES NEARBY : coordonnées des points de prise en charge
-- et de destination.
-- L'écran principal opérationnel du conducteur propose une action rapide
-- « Itinéraire » en 1 clic : elle ouvre le GPS externe du téléphone et a
-- donc besoin des coordonnées réelles (rides_nearby ne renvoyait que les
-- adresses texte). Rien ne change pour l'appelant existant : 4 colonnes
-- supplémentaires en fin de table retournée.
begin;

-- Le type de retour change (4 colonnes ajoutées) : create or replace seul
-- refuse (SQLSTATE 42P13). On dépose puis recrée dans la même transaction —
-- en cas d'échec, l'ancienne version est intégralement restaurée.
drop function if exists public.rides_nearby(
  double precision, double precision, numeric
);

create function public.rides_nearby(
  p_lat double precision, p_lng double precision, p_radius_km numeric default 5
) returns table (
  id                     uuid,
  service_kind           text,
  pickup_address         text,
  dropoff_address        text,
  fare_fcfa              integer,
  payment_method         text,
  distance_to_pickup_m   integer,
  trip_distance_m        integer,
  created_at             timestamptz,
  pickup_lat             double precision,
  pickup_lng             double precision,
  dropoff_lat            double precision,
  dropoff_lng            double precision
)
language plpgsql stable security definer set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
  v_kind text;
  v_blocked boolean;
  v_user_location geography;
begin
  if v_uid is null then raise exception 'NON_CONNECTE' using errcode = '28000'; end if;
  select blocked into v_blocked from public.wallets where provider_id = v_uid;
  if coalesce(v_blocked, false) then return; end if;
  select provider_kind into v_kind from public.providers where id = v_uid;
  if v_kind is null or v_kind not in ('zemidjan','tricycle_passenger','tricycle_fret') then
    return;
  end if;

  v_user_location := st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography;

  return query
  select r.id, r.service_kind, r.pickup_address, r.dropoff_address,
         r.fare_fcfa, r.payment_method,
         round(st_distance(r.pickup, v_user_location))::integer,
         r.distance_m, r.created_at,
         st_y(r.pickup::geometry), st_x(r.pickup::geometry),
         st_y(r.dropoff::geometry), st_x(r.dropoff::geometry)
  from public.rides r
  where r.status = 'requested'
    and r.service_kind = v_kind
    and st_dwithin(r.pickup, v_user_location, p_radius_km * 1000)
  order by st_distance(r.pickup, v_user_location) asc;
end;
$$;

revoke all on function public.rides_nearby(double precision, double precision, numeric)
  from public, anon;
grant execute on function public.rides_nearby(double precision, double precision, numeric)
  to authenticated;

commit;
