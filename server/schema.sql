-- Hikayat shared albums: schema for the Neon project (hikayat, Frankfurt).
-- No accounts: a member is a device with a token; the album is joined by code.

create extension if not exists pgcrypto;

create table if not exists albums (
  id            uuid primary key default gen_random_uuid(),
  title         text not null,
  side          text not null default 'family',      -- paternal | maternal | family
  invite_code   text not null unique,
  owner_member  uuid,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

create table if not exists members (
  id            uuid primary key default gen_random_uuid(),
  album_id      uuid not null references albums(id) on delete cascade,
  name          text not null,
  device_pubkey text not null,
  token_hash    text not null,
  joined_at     timestamptz not null default now(),
  last_seen_at  timestamptz not null default now(),
  removed_at    timestamptz,
  unique (album_id, device_pubkey)
);

create table if not exists photos (
  id            uuid primary key default gen_random_uuid(),
  album_id      uuid not null references albums(id) on delete cascade,
  caption       text,
  taken_at      timestamptz,
  added_by      uuid references members(id),
  created_at    timestamptz not null default now(),
  sha256        text not null,
  width         int,
  height        int,
  bytes         bigint,
  original_key  text,                                -- full quality, deleted once everyone holds it
  recovery_key  text not null,                       -- compressed copy, never deleted
  state         text not null default 'original_uploaded',
  unique (album_id, sha256)
);

create table if not exists photo_holds (
  photo_id      uuid not null references photos(id) on delete cascade,
  member_id     uuid not null references members(id) on delete cascade,
  has_original  boolean not null default false,
  downloaded_at timestamptz,
  primary key (photo_id, member_id)
);

create table if not exists stories (
  id            uuid primary key default gen_random_uuid(),
  album_id      uuid not null references albums(id) on delete cascade,
  photo_id      uuid references photos(id) on delete cascade,
  title         text,
  duration_ms   int not null,
  peaks         bytea,
  recorded_by   uuid references members(id),
  created_at    timestamptz not null default now(),
  sha256        text not null,
  storage_key   text not null,
  bytes         bigint,
  unique (album_id, sha256)
);

create index if not exists photos_album_idx  on photos(album_id, created_at);
create index if not exists stories_album_idx on stories(album_id, created_at);
create index if not exists members_token_idx on members(token_hash);

-- The app never connects with table rights. It calls these and nothing else.
-- Every function resolves the caller from its device token first.

create or replace function hikayat_me(p_token text)
returns members
language sql security definer as $$
  select * from members
   where token_hash = encode(digest(p_token, 'sha256'), 'hex')
     and removed_at is null
   limit 1;
$$;
