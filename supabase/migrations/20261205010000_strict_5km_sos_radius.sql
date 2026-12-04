-- Strict 5 km (5,000 m) nearby SOS radius hardening.
-- Root causes fixed:
--   1. `find_nearby_sos_recipients` previously clamped p_radius_m up to 50,000 m
--      and queried 24-hour-old locations without accuracy checks, allowing
--      moved users 17+ km away to still receive proximity alerts.
--   2. Hard-locks max radius to 5,000.0 m, max staleness to 2 hours, rejects
--      null/(0,0) coordinates and accuracy_m > 1,500 m, and verifies exact
--      geodesic distance via Haversine after bounding-box index prefiltering.

create or replace function public.haversine_distance_m(
  p_lat1 double precision,
  p_lon1 double precision,
  p_lat2 double precision,
  p_lon2 double precision
)
returns double precision
language sql
immutable
strict
parallel safe
set search_path = ''
as $fn$
  select
    6371008.8 * 2.0 * asin(
      least(
        1.0,
        sqrt(
          power(sin(radians((p_lat2 - p_lat1) / 2.0)), 2) +
          cos(radians(p_lat1)) * cos(radians(p_lat2)) *
          power(sin(radians((p_lon2 - p_lon1) / 2.0)), 2)
        )
      )
    );
$fn$;

revoke all on function public.haversine_distance_m(double precision, double precision, double precision, double precision) from public, anon, authenticated;
grant execute on function public.haversine_distance_m(double precision, double precision, double precision, double precision) to service_role;

create or replace function public.find_nearby_sos_recipients(
  p_author_id uuid,
  p_lat double precision,
  p_lon double precision,
  p_radius_m double precision default 5000,
  p_max_age_hours integer default 2
)
returns table (
  user_id uuid,
  distance_m double precision
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  c_hard_max_radius_m constant double precision := 5000.0;
  c_hard_max_age_hours constant integer := 2;
  v_radius double precision := greatest(100.0, least(coalesce(p_radius_m, c_hard_max_radius_m), c_hard_max_radius_m));
  v_max_age_hours integer := greatest(1, least(coalesce(p_max_age_hours, c_hard_max_age_hours), c_hard_max_age_hours));
  v_dlat double precision := v_radius / 111000.0;
  v_dlon double precision;
  v_cutoff timestamptz := now() - make_interval(hours => v_max_age_hours);
begin
  if p_lat is null or p_lon is null
     or p_lat = 'NaN'::double precision or p_lon = 'NaN'::double precision
     or p_lat < -90 or p_lat > 90
     or p_lon < -180 or p_lon > 180
     or (abs(p_lat) < 0.0001 and abs(p_lon) < 0.0001) then
    return;
  end if;

  v_dlon := v_radius / (111000.0 * greatest(cos(radians(p_lat)), 0.01));

  return query
    with candidates as (
      select
        udl.user_id as uid,
        public.haversine_distance_m(p_lat, p_lon, udl.lat, udl.lon) as dist_m
      from public.user_device_locations udl
      where udl.updated_at >= v_cutoff
        and udl.lat is not null
        and udl.lon is not null
        and not (abs(udl.lat) < 0.0001 and abs(udl.lon) < 0.0001)
        and (udl.accuracy_m is null or (udl.accuracy_m >= 0 and udl.accuracy_m <= 1500))
        and udl.lat between (p_lat - v_dlat) and (p_lat + v_dlat)
        and udl.lon between (p_lon - v_dlon) and (p_lon + v_dlon)
        and (p_author_id is null or udl.user_id <> p_author_id)
    )
    select c.uid as user_id, c.dist_m as distance_m
    from candidates c
    where c.dist_m is not null
      and c.dist_m >= 0
      and c.dist_m <= v_radius
      and c.dist_m <= c_hard_max_radius_m
    order by c.dist_m asc
    limit 200;
end;
$fn$;

revoke all on function public.find_nearby_sos_recipients(uuid, double precision, double precision, double precision, integer) from public, anon, authenticated;
grant execute on function public.find_nearby_sos_recipients(uuid, double precision, double precision, double precision, integer) to service_role;
