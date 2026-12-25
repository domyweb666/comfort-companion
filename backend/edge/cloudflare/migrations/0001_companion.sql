-- Storage for the companion relay on Cloudflare D1. No column here can hold message content.
-- device: SHA-256 (hex) of the anonymous device id. Times are milliseconds since 1970.

create table companion_challenges (
  device text not null check (length(device) = 64),
  challenge text not null check (length(challenge) = 64), -- SHA-256 of the challenge
  expires_at integer not null,
  primary key (device, challenge)
);
create index companion_challenges_expires on companion_challenges (expires_at);

create table companion_keys (
  key_id text primary key check (length(key_id) = 44),
  device text not null check (length(device) = 64),
  public_key text not null check (length(public_key) = 88),
  counter integer not null default 0
);

create table companion_usage (
  device text not null check (length(device) = 64),
  day text not null check (length(day) = 10), -- YYYY-MM-DD in Taipei
  count integer not null check (count >= 0),
  primary key (device, day)
);
create index companion_usage_day on companion_usage (day);

create table companion_requests (
  device text not null check (length(device) = 64),
  request_id text not null,
  created_at integer not null,
  primary key (device, request_id)
);
create index companion_requests_created on companion_requests (created_at);
