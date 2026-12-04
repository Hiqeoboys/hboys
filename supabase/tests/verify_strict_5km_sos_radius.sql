-- Transactional SQL verification for strict 5,000 m SOS proximity radius.
-- Safe to run in Supabase SQL Editor: rolls back all fixture rows at the end.

begin;

do $$
declare
  v_sender uuid := gen_random_uuid();
  v_user_4_9km uuid := gen_random_uuid();
  v_user_5_1km uuid := gen_random_uuid();
  v_user_17km uuid := gen_random_uuid();
  v_user_stale uuid := gen_random_uuid();
  v_user_coarse uuid := gen_random_uuid();

  -- Base coordinate: Gunung Merbabu summit area (-7.454000, 110.440000)
  v_lat0 double precision := -7.454000;
  v_lon0 double precision := 110.440000;

  -- ~111,195 m per degree latitude
  v_lat_4_9km double precision := v_lat0 + (4900.0 / 111195.0);
  v_lat_5_1km double precision := v_lat0 + (5100.0 / 111195.0);
  v_lat_17km  double precision := v_lat0 + (17000.0 / 111195.0);

  v_found_ids uuid[];
begin
  -- Verify raw geodesic formula boundaries first
  assert public.haversine_distance_m(v_lat0, v_lon0, v_lat_4_9km, v_lon0) between 4850 and 4950,
    '4.9 km fixture distance mismatch';
  assert public.haversine_distance_m(v_lat0, v_lon0, v_lat_5_1km, v_lon0) between 5050 and 5150,
    '5.1 km fixture distance mismatch';
  assert public.haversine_distance_m(v_lat0, v_lon0, v_lat_17km, v_lon0) between 16900 and 17100,
    '17.0 km fixture distance mismatch';

  -- Bypass FK only if profiles exists; insert minimal test profiles if needed
  insert into auth.users (id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values
    (v_sender, 'authenticated', 'authenticated', 'sos_test_sender@example.invalid', '{}'::jsonb, '{}'::jsonb, now(), now()),
    (v_user_4_9km, 'authenticated', 'authenticated', 'sos_test_49@example.invalid', '{}'::jsonb, '{}'::jsonb, now(), now()),
    (v_user_5_1km, 'authenticated', 'authenticated', 'sos_test_51@example.invalid', '{}'::jsonb, '{}'::jsonb, now(), now()),
    (v_user_17km, 'authenticated', 'authenticated', 'sos_test_17@example.invalid', '{}'::jsonb, '{}'::jsonb, now(), now()),
    (v_user_stale, 'authenticated', 'authenticated', 'sos_test_stale@example.invalid', '{}'::jsonb, '{}'::jsonb, now(), now()),
    (v_user_coarse, 'authenticated', 'authenticated', 'sos_test_coarse@example.invalid', '{}'::jsonb, '{}'::jsonb, now(), now())
  on conflict do nothing;

  insert into public.profiles (id, full_name)
  values
    (v_sender, 'Sender'),
    (v_user_4_9km, 'Near 4.9km'),
    (v_user_5_1km, 'Out 5.1km'),
    (v_user_17km, 'Out 17km'),
    (v_user_stale, 'Stale 3h'),
    (v_user_coarse, 'Coarse GPS')
  on conflict do nothing;

  insert into public.user_device_locations (user_id, lat, lon, accuracy_m, updated_at)
  values
    (v_user_4_9km, v_lat_4_9km, v_lon0, 25, now()),
    (v_user_5_1km, v_lat_5_1km, v_lon0, 25, now()),
    (v_user_17km,  v_lat_17km,  v_lon0, 25, now()),
    (v_user_stale, v_lat_4_9km, v_lon0, 25, now() - interval '3 hours'),
    (v_user_coarse, v_lat_4_9km, v_lon0, 2500, now());

  -- Even if caller attempts to pass 25,000 m and 24 hours, hard cap must reject > 5,000 m & > 2 hours.
  select coalesce(array_agg(r.user_id), array[]::uuid[])
  into v_found_ids
  from public.find_nearby_sos_recipients(v_sender, v_lat0, v_lon0, 25000, 24) r;

  assert v_user_4_9km = any(v_found_ids), 'Expected 4.9 km user to receive SOS alert';
  assert not (v_user_5_1km = any(v_found_ids)), 'Expected 5.1 km user to be REJECTED';
  assert not (v_user_17km = any(v_found_ids)), 'Expected 17.0 km user to be REJECTED';
  assert not (v_user_stale = any(v_found_ids)), 'Expected stale (>2h) user to be REJECTED';
  assert not (v_user_coarse = any(v_found_ids)), 'Expected coarse (>1500m) user to be REJECTED';

  raise notice 'STRICT 5KM SOS VERIFICATION PASSED: 4.9 km delivered; 5.1 km / 17.0 km / stale / coarse rejected.';
end;
$$;

rollback;
