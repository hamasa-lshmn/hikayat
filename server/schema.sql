-- Hikayat shared albums: PostgreSQL schema for Neon.
-- Accessed ONLY by the server-side API Gateway (server/worker) using a
-- least-privilege role (`hikayat_app`) with no direct table rights.
-- Photos and audio live in Cloudflare R2 object storage; PostgreSQL stores
-- metadata, SHA-256 content hashes, and object keys.

create extension if not exists pgcrypto;

create table if not exists public.albums (
  id                uuid primary key default gen_random_uuid(),
  title             text not null check (length(trim(title)) between 1 and 120),
  side              text not null default 'family'
                      check (side in ('paternal', 'maternal', 'family')),
  invite_code       text not null unique,
  invite_expires_at timestamptz default (now() + interval '30 days'),
  owner_member      uuid,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);

create table if not exists public.members (
  id            uuid primary key default gen_random_uuid(),
  album_id      uuid not null references public.albums(id) on delete cascade,
  name          text not null check (length(trim(name)) between 1 and 80),
  device_pubkey text not null check (length(device_pubkey) between 32 and 128),
  token_hash    text not null,
  joined_at     timestamptz not null default now(),
  last_seen_at  timestamptz not null default now(),
  removed_at    timestamptz,
  unique (album_id, device_pubkey)
);

create table if not exists public.photos (
  id            uuid primary key default gen_random_uuid(),
  album_id      uuid not null references public.albums(id) on delete cascade,
  caption       text check (caption is null or length(caption) <= 1000),
  taken_at      timestamptz,
  added_by      uuid references public.members(id) on delete set null,
  created_at    timestamptz not null default now(),
  sha256        text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  width         int check (width is null or (width >= 0 and width <= 20000)),
  height        int check (height is null or (height >= 0 and height <= 20000)),
  bytes         bigint check (bytes is null or (bytes > 0 and bytes <= 5242880)),
  original_key  text,
  recovery_key  text not null,                       -- R2 object key
  state         text not null default 'stored',
  unique (album_id, sha256)
);

create table if not exists public.photo_holds (
  photo_id      uuid not null references public.photos(id) on delete cascade,
  member_id     uuid not null references public.members(id) on delete cascade,
  has_original  boolean not null default false,
  downloaded_at timestamptz,
  primary key (photo_id, member_id)
);

create table if not exists public.stories (
  id            uuid primary key default gen_random_uuid(),
  album_id      uuid not null references public.albums(id) on delete cascade,
  photo_id      uuid references public.photos(id) on delete cascade,
  title         text check (title is null or length(title) <= 200),
  duration_ms   int not null check (duration_ms > 0 and duration_ms <= 3600000),
  peaks         bytea check (peaks is null or octet_length(peaks) <= 8192),
  recorded_by   uuid references public.members(id) on delete set null,
  created_at    timestamptz not null default now(),
  sha256        text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  storage_key   text not null,                       -- R2 object key
  bytes         bigint check (bytes is null or (bytes > 0 and bytes <= 15728640)),
  unique (album_id, sha256)
);

create index if not exists photos_album_idx   on public.photos(album_id, created_at);
create index if not exists stories_album_idx  on public.stories(album_id, created_at);
create index if not exists members_token_idx  on public.members(token_hash);
create index if not exists albums_invite_idx  on public.albums(invite_code);
