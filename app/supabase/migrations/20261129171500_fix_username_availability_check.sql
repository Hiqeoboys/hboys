-- ============================================================================
-- Migration: Fix username availability check, false-positive blocked_terms
-- matching, and expose boolean is_username_available + check_username_available
-- ============================================================================

-- 1. Ensure case-insensitive unique index on non-null usernames
create unique index if not exists idx_profiles_username_lower_unique
  on public.profiles (lower(username))
  where username is not null;

-- 2. Verified official account helper & moderation normalization
create or replace function public.is_verified_official_email(p_uid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p_uid is null then false
    else exists (
      select 1
      from auth.users u
      where u.id = p_uid
        and lower(coalesce(u.email, '')) = 'hiqeoofficial@gmail.com'
        and u.email_confirmed_at is not null
    )
  end;
$$;

revoke all on function public.is_verified_official_email(uuid) from public, anon, authenticated;

create or replace function public.normalize_username_moderation(p_raw text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_lower text := lower(coalesce(p_raw, ''));
  v_mapped text;
  v_len integer;
  v_i integer := 1;
  v_ch text;
  v_prev text := '';
  v_out text := '';
begin
  v_mapped := translate(
    v_lower,
    '013457@$',
    'oieastas'
  );
  v_mapped := regexp_replace(v_mapped, '[._\-\s]+', '', 'g');
  v_len := char_length(v_mapped);
  if v_len = 0 then
    return '';
  end if;
  while v_i <= v_len loop
    v_ch := substr(v_mapped, v_i, 1);
    if v_ch <> v_prev then
      v_out := v_out || v_ch;
      v_prev := v_ch;
    end if;
    v_i := v_i + 1;
  end loop;
  return v_out;
end;
$$;

revoke all on function public.normalize_username_moderation(text) from public, anon;

-- 3. Respect blocked_terms.match_mode strictly ('exact' vs 'substring')
create or replace function public.is_username_reserved_or_blocked(
  p_clean text,
  p_uid uuid
)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_mod text := public.normalize_username_moderation(p_clean);
  v_is_official boolean := public.is_verified_official_email(p_uid);
  v_reserved text[] := array[
    'admin', 'administrator', 'hiqeo', 'hiqeoid', 'hiqeo_id', 'hiqeo.id',
    'hiqeo_official', 'hiqeofficial', 'timhiqeo', 'support', 'bantuan',
    'layanan', 'moderator', 'mod', 'official', 'resmi', 'staff', 'system',
    'sistem', 'root', 'help', 'security', 'keamanan', 'info', 'api', 'bot',
    'owner', 'founder', 'null', 'undefined', 'test', 'testing', 'basarnas',
    'sar', 'polisi', 'darurat', 'sos'
  ];
  v_has_match_mode boolean := false;
  v_blocked_hit boolean := false;
begin
  if v_is_official and p_clean = 'hiqeo' then
    return false;
  end if;

  if p_clean = any(v_reserved) or v_mod = any(v_reserved) then
    return true;
  end if;

  if not v_is_official
     and (position('hiqeo' in p_clean) > 0 or position('hiqeo' in v_mod) > 0) then
    return true;
  end if;

  if to_regclass('public.blocked_terms') is not null then
    select exists (
      select 1
      from information_schema.columns c
      where c.table_schema = 'public'
        and c.table_name = 'blocked_terms'
        and c.column_name = 'match_mode'
    ) into v_has_match_mode;

    if v_has_match_mode then
      execute $sql$
        select exists (
          select 1
          from public.blocked_terms bt
          where bt.term is not null
            and btrim(bt.term::text) <> ''
            and (
              (
                coalesce(bt.match_mode, 'exact') = 'exact'
                and (
                  $1 = lower(btrim(bt.term::text))
                  or (
                    public.normalize_username_moderation(bt.term::text) <> ''
                    and $2 = public.normalize_username_moderation(bt.term::text)
                  )
                )
              )
              or (
                bt.match_mode = 'substring'
                and char_length(public.normalize_username_moderation(bt.term::text)) >= 3
                and position(public.normalize_username_moderation(bt.term::text) in $2) > 0
              )
            )
        )
      $sql$
      into v_blocked_hit
      using p_clean, v_mod;
    else
      execute $sql$
        select exists (
          select 1
          from public.blocked_terms bt
          where bt.term is not null
            and btrim(bt.term::text) <> ''
            and (
              (
                char_length(lower(btrim(bt.term::text))) < 5
                and (
                  $1 = lower(btrim(bt.term::text))
                  or (
                    public.normalize_username_moderation(bt.term::text) <> ''
                    and $2 = public.normalize_username_moderation(bt.term::text)
                  )
                )
              )
              or (
                char_length(lower(btrim(bt.term::text))) >= 5
                and char_length(public.normalize_username_moderation(bt.term::text)) >= 5
                and position(public.normalize_username_moderation(bt.term::text) in $2) > 0
              )
            )
        )
      $sql$
      into v_blocked_hit
      using p_clean, v_mod;
    end if;
  end if;

  return coalesce(v_blocked_hit, false);
end;
$$;

revoke all on function public.is_username_reserved_or_blocked(text, uuid) from public, anon;

-- 4. Detailed availability check RPC (SECURITY DEFINER, bypasses owner-only RLS safely)
create or replace function public.check_username_available(p_username text)
returns table (
  available boolean,
  reason text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_clean text := lower(btrim(regexp_replace(btrim(coalesce(p_username, '')), '^@+', '')));
  v_taken boolean := false;
begin
  if v_uid is null then
    raise exception 'AUTH_REQUIRED' using errcode = '28000';
  end if;

  if v_clean = ''
     or char_length(v_clean) < 3
     or char_length(v_clean) > 20
     or v_clean !~ '^[a-z0-9_.]+$'
     or v_clean ~ '^[._]|[._]$'
     or v_clean ~ '\.\.' then
    return query select false, 'invalid_format'::text;
    return;
  end if;

  if public.is_username_reserved_or_blocked(v_clean, v_uid) then
    return query select false, 'blocked'::text;
    return;
  end if;

  select exists (
    select 1
    from public.profiles p
    where p.username is not null
      and lower(p.username) = v_clean
      and p.id <> v_uid
  ) into v_taken;

  if v_taken then
    return query select false, 'taken'::text;
    return;
  end if;

  return query select true, null::text;
end;
$$;

revoke all on function public.check_username_available(text) from public, anon;
grant execute on function public.check_username_available(text) to authenticated, service_role;

-- 5. Boolean helper RPC returning only true/false without leaking profile rows
create or replace function public.is_username_available(p_username text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select c.available from public.check_username_available(p_username) c limit 1),
    false
  );
$$;

revoke all on function public.is_username_available(text) from public, anon;
grant execute on function public.is_username_available(text) to authenticated, service_role;

notify pgrst, 'reload schema';
