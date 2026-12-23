-- Storage for the companion relay. No column here can hold message content.
-- device: SHA-256 (hex) of the anonymous device id.

create table public.companion_challenges (
  device text not null check (device ~ '^[0-9a-f]{64}$'),
  challenge text not null check (challenge ~ '^[0-9a-f]{64}$'), -- SHA-256 of the challenge
  expires_at timestamptz not null,
  primary key (device, challenge)
);
create index on public.companion_challenges (expires_at);

create table public.companion_keys (
  key_id text primary key check (length(key_id) = 44),
  device text not null check (device ~ '^[0-9a-f]{64}$'),
  public_key text not null check (length(public_key) = 88),
  counter bigint not null default 0
);

create table public.companion_usage (
  device text not null check (device ~ '^[0-9a-f]{64}$'),
  day date not null,
  count integer not null check (count >= 0),
  primary key (device, day)
);
create index on public.companion_usage (day);

create table public.companion_requests (
  device text not null check (device ~ '^[0-9a-f]{64}$'),
  request_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (device, request_id)
);
create index on public.companion_requests (created_at);

-- RLS on with no policies: only the service role gets in.
alter table public.companion_challenges enable row level security;
alter table public.companion_keys enable row level security;
alter table public.companion_usage enable row level security;
alter table public.companion_requests enable row level security;

create function public.companion_add_challenge(p_device text, p_challenge text, p_expires timestamptz)
returns void language sql set search_path = '' as $$
  delete from public.companion_challenges where expires_at <= now();
  insert into public.companion_challenges (device, challenge, expires_at)
  values (p_device, p_challenge, p_expires);
$$;

create function public.companion_take_challenge(p_device text, p_challenge text)
returns boolean language sql set search_path = '' as $$
  with taken as (
    delete from public.companion_challenges
    where device = p_device and challenge = p_challenge
    returning expires_at
  )
  select exists (select 1 from taken where expires_at > now());
$$;

-- False when the key belongs to another device. An existing counter is never reset.
create function public.companion_add_key(p_device text, p_key text, p_public_key text)
returns boolean language plpgsql set search_path = '' as $$
begin
  insert into public.companion_keys (key_id, device, public_key)
  values (p_key, p_device, p_public_key)
  on conflict (key_id) do nothing;
  return exists (select 1 from public.companion_keys where key_id = p_key and device = p_device);
end;
$$;

create function public.companion_get_key(p_device text, p_key text)
returns text language sql stable set search_path = '' as $$
  select public_key from public.companion_keys where key_id = p_key and device = p_device;
$$;

-- Compares and writes in one statement, so two copies of a request cannot both pass.
create function public.companion_advance_counter(p_device text, p_key text, p_counter bigint)
returns boolean language plpgsql set search_path = '' as $$
begin
  update public.companion_keys set counter = p_counter
  where key_id = p_key and device = p_device and counter < p_counter;
  return found;
end;
$$;

create function public.companion_claim(p_device text, p_request uuid, p_day date, p_limit integer)
returns text language plpgsql set search_path = '' as $$
begin
  delete from public.companion_requests where created_at < now() - interval '2 days';
  delete from public.companion_usage where day < p_day - 7;

  insert into public.companion_requests (device, request_id)
  values (p_device, p_request)
  on conflict do nothing;
  if not found then
    return 'replay';
  end if;

  insert into public.companion_usage as u (device, day, count)
  select p_device, p_day, 1 where p_limit > 0
  on conflict (device, day) do update set count = u.count + 1 where u.count < p_limit;
  if not found then
    delete from public.companion_requests where device = p_device and request_id = p_request;
    return 'limit';
  end if;
  return 'ok';
end;
$$;

-- Frees the request id too, and only counts down if it was still held.
create function public.companion_refund(p_device text, p_request uuid, p_day date)
returns void language plpgsql set search_path = '' as $$
begin
  delete from public.companion_requests where device = p_device and request_id = p_request;
  if found then
    update public.companion_usage set count = count - 1
    where device = p_device and day = p_day and count > 0;
  end if;
end;
$$;

revoke all on public.companion_challenges, public.companion_keys, public.companion_usage, public.companion_requests
  from public, anon, authenticated;
grant select, insert, update, delete
  on public.companion_challenges, public.companion_keys, public.companion_usage, public.companion_requests
  to service_role;

revoke execute on function
  public.companion_add_challenge(text, text, timestamptz),
  public.companion_take_challenge(text, text),
  public.companion_add_key(text, text, text),
  public.companion_get_key(text, text),
  public.companion_advance_counter(text, text, bigint),
  public.companion_claim(text, uuid, date, integer),
  public.companion_refund(text, uuid, date)
  from public, anon, authenticated;
grant execute on function
  public.companion_add_challenge(text, text, timestamptz),
  public.companion_take_challenge(text, text),
  public.companion_add_key(text, text, text),
  public.companion_get_key(text, text),
  public.companion_advance_counter(text, text, bigint),
  public.companion_claim(text, uuid, date, integer),
  public.companion_refund(text, uuid, date)
  to service_role;
