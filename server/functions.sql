-- Hikayat shared albums: hardened SECURITY DEFINER RPC surface.
-- Called ONLY by the server-side API Gateway (server/worker) connecting as
-- `hikayat_app`, which has zero direct table rights and can only execute the
-- explicitly granted functions below.
--
-- Security invariants:
-- 1. Every SECURITY DEFINER function pins `SET search_path = pg_catalog, public`
--    to block pg_temp object-shadowing privilege escalation.
-- 2. All EXECUTE privileges are revoked from PUBLIC and granted only to
--    `hikayat_app`.
-- 3. Invite codes use pgcrypto's CSPRNG (`gen_random_bytes`), never `random()`.
-- 4. Media binaries live in Cloudflare R2 (`recovery_key` / `storage_key`);
--    optional inline-blob fallbacks enforce strict size caps & SHA-256 verification.

-- Clean up legacy/stale functions and signatures so no unhardened overloads remain.
drop function if exists public.hikayat_me(text);
drop function if exists public.hk_join(text, text, text);
drop function if exists public.hk_add_photo(text, text, int, int, text, timestamptz, text);
drop function if exists public.hk_add_story(text, uuid, text, int, text, text, text);

-- Idempotent schema migrations for existing Neon databases.
alter table public.albums
  add column if not exists invite_expires_at timestamptz default (now() + interval '30 days');

do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'albums_side_check'
       and conrelid = 'public.albums'::regclass
  ) then
    alter table public.albums
      add constraint albums_side_check check (side in ('paternal', 'maternal', 'family'));
  end if;
end $$;

-- Keep optional legacy blob columns nullable if already present from v0.1.2,
-- while new writes store R2 object keys in recovery_key / storage_key.
alter table public.photos add column if not exists recovery_blob bytea;
alter table public.stories add column if not exists audio_blob bytea;

-- Cryptographically random 8-character invite code (32-char unambiguous alphabet).
-- `get_byte(v_bytes, i) & 31` has zero modulo bias because 256 = 8 * 32.
create or replace function public.hk_new_code() returns text
language plpgsql volatile
set search_path = pg_catalog, public as $$
declare
  v_alphabet constant text := '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  v_bytes    bytea := public.gen_random_bytes(8);
  v_out      text := '';
  i          int;
begin
  for i in 0..7 loop
    v_out := v_out || substr(v_alphabet, (get_byte(v_bytes, i) & 31) + 1, 1);
  end loop;
  return v_out;
end $$;

-- Resolve caller from bearer device token. Internal helper only (not granted to hikayat_app).
create or replace function public.hk_me(p_token text) returns public.members
language sql security definer stable
set search_path = pg_catalog, public as $$
  select * from public.members
   where p_token is not null
     and length(p_token) between 32 and 128
     and token_hash = encode(public.digest(p_token, 'sha256'), 'hex')
     and removed_at is null
   limit 1;
$$;

-- Lightweight auth check for the API gateway before writing binary media to R2.
create or replace function public.hk_whoami(p_token text)
returns jsonb language plpgsql security definer stable
set search_path = pg_catalog, public as $$
declare
  v_me public.members;
begin
  select * into v_me from public.hk_me(p_token);
  if v_me.id is null then
    return jsonb_build_object('error', 'token');
  end if;
  return jsonb_build_object(
    'album_id',  v_me.album_id,
    'member_id', v_me.id,
    'is_owner',  (select a.owner_member = v_me.id from public.albums a where a.id = v_me.album_id)
  );
end $$;

create or replace function public.hk_create_album(
  p_name   text,
  p_pubkey text,
  p_title  text,
  p_side   text default 'family'
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public as $$
declare
  v_album  public.albums;
  v_member public.members;
  v_token  text;
  v_code   text;
  v_name   text := trim(coalesce(p_name, ''));
  v_title  text := coalesce(nullif(trim(coalesce(p_title, '')), ''), 'حكايات');
  v_pubkey text := trim(coalesce(p_pubkey, ''));
  v_side   text := coalesce(nullif(trim(coalesce(p_side, '')), ''), 'family');
  i        int := 0;
begin
  if length(v_name) < 1 or length(v_name) > 80 then
    return jsonb_build_object('error', 'invalid_name');
  end if;
  if length(v_title) > 120 then
    return jsonb_build_object('error', 'invalid_title');
  end if;
  if v_side not in ('paternal', 'maternal', 'family') then
    return jsonb_build_object('error', 'invalid_side');
  end if;
  if v_pubkey !~ '^[0-9a-zA-Z_-]{32,128}$' then
    return jsonb_build_object('error', 'invalid_pubkey');
  end if;

  loop
    v_code := public.hk_new_code();
    i := i + 1;
    exit when not exists (select 1 from public.albums where invite_code = v_code);
    if i > 20 then
      return jsonb_build_object('error', 'code_generation_failed');
    end if;
  end loop;

  insert into public.albums(title, side, invite_code, invite_expires_at)
    values (v_title, v_side, v_code, now() + interval '30 days')
    returning * into v_album;

  v_token := encode(public.gen_random_bytes(32), 'hex');
  insert into public.members(album_id, name, device_pubkey, token_hash)
    values (v_album.id, v_name, v_pubkey, encode(public.digest(v_token, 'sha256'), 'hex'))
    returning * into v_member;

  update public.albums set owner_member = v_member.id where id = v_album.id;

  return jsonb_build_object(
    'album_id',          v_album.id,
    'title',             v_album.title,
    'side',              v_album.side,
    'invite_code',       v_code,
    'invite_expires_at', v_album.invite_expires_at,
    'member_id',         v_member.id,
    'is_owner',          true,
    'token',             v_token
  );
end $$;

create or replace function public.hk_join(
  p_code           text,
  p_name           text,
  p_pubkey         text,
  p_existing_token text default null
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public as $$
declare
  v_album  public.albums;
  v_member public.members;
  v_token  text;
  v_code   text := upper(replace(replace(trim(coalesce(p_code, '')), ' ', ''), '-', ''));
  v_name   text := trim(coalesce(p_name, ''));
  v_pubkey text := trim(coalesce(p_pubkey, ''));
begin
  if length(v_code) <> 8 or v_code !~ '^[2-9A-HJ-NP-Z]{8}$' then
    return jsonb_build_object('error', 'code');
  end if;
  if length(v_name) < 1 or length(v_name) > 80 then
    return jsonb_build_object('error', 'invalid_name');
  end if;
  if v_pubkey !~ '^[0-9a-zA-Z_-]{32,128}$' then
    return jsonb_build_object('error', 'invalid_pubkey');
  end if;

  select * into v_album from public.albums
   where invite_code = v_code
   limit 1;
  if v_album.id is null then
    return jsonb_build_object('error', 'code');
  end if;

  if v_album.invite_expires_at is not null and v_album.invite_expires_at < now() then
    return jsonb_build_object('error', 'expired');
  end if;

  select * into v_member from public.members
   where album_id = v_album.id and device_pubkey = v_pubkey
   limit 1;

  if v_member.id is not null then
    -- Refuse devices explicitly removed by the owner.
    if v_member.removed_at is not null then
      return jsonb_build_object('error', 'removed');
    end if;
    -- Never silently overwrite an active member's token unless they prove possession
    -- of the current token.
    if p_existing_token is null
       or v_member.token_hash <> encode(public.digest(p_existing_token, 'sha256'), 'hex') then
      return jsonb_build_object('error', 'already_member');
    end if;

    v_token := encode(public.gen_random_bytes(32), 'hex');
    update public.members
       set name = v_name,
           token_hash = encode(public.digest(v_token, 'sha256'), 'hex'),
           last_seen_at = now()
     where id = v_member.id;
  else
    v_token := encode(public.gen_random_bytes(32), 'hex');
    insert into public.members(album_id, name, device_pubkey, token_hash)
      values (v_album.id, v_name, v_pubkey, encode(public.digest(v_token, 'sha256'), 'hex'))
      returning * into v_member;
  end if;

  return jsonb_build_object(
    'album_id',          v_album.id,
    'title',             v_album.title,
    'side',              v_album.side,
    'invite_code',       v_album.invite_code,
    'invite_expires_at', v_album.invite_expires_at,
    'member_id',         v_member.id,
    'is_owner',          (v_album.owner_member = v_member.id),
    'token',             v_token
  );
end $$;

create or replace function public.hk_state(p_token text)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public as $$
declare
  v_me  public.members;
  v_out jsonb;
begin
  select * into v_me from public.hk_me(p_token);
  if v_me.id is null then
    return jsonb_build_object('error', 'token');
  end if;

  update public.members set last_seen_at = now() where id = v_me.id;

  select jsonb_build_object(
    'album', (
      select jsonb_build_object(
        'id',                a.id,
        'title',             a.title,
        'side',              a.side,
        'code',              a.invite_code,
        'invite_expires_at', a.invite_expires_at,
        'owner_member',      a.owner_member
      )
      from public.albums a
      where a.id = v_me.album_id
    ),
    'me', jsonb_build_object(
      'id',       v_me.id,
      'name',     v_me.name,
      'is_owner', (select a.owner_member = v_me.id from public.albums a where a.id = v_me.album_id)
    ),
    'members', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',        m.id,
        'name',      m.name,
        'is_owner',  (a.owner_member = m.id),
        'joined_at', m.joined_at
      ) order by m.joined_at), '[]'::jsonb)
      from public.members m
      join public.albums a on a.id = m.album_id
      where m.album_id = v_me.album_id and m.removed_at is null
    ),
    'photos', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',           p.id,
        'sha256',       p.sha256,
        'caption',      p.caption,
        'taken_at',     p.taken_at,
        'created_at',   p.created_at,
        'width',        p.width,
        'height',       p.height,
        'bytes',        coalesce(p.bytes, octet_length(p.recovery_blob), 0),
        'recovery_key', p.recovery_key,
        'added_by',     (select m.name from public.members m where m.id = p.added_by)
      ) order by p.created_at), '[]'::jsonb)
      from public.photos p
      where p.album_id = v_me.album_id
    ),
    'stories', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',          s.id,
        'photo_id',    s.photo_id,
        'sha256',      s.sha256,
        'title',       s.title,
        'duration_ms', s.duration_ms,
        'peaks',       case when s.peaks is null then null else encode(s.peaks, 'base64') end,
        'bytes',       coalesce(s.bytes, octet_length(s.audio_blob), 0),
        'storage_key', s.storage_key,
        'recorded_by', (select m.name from public.members m where m.id = s.recorded_by),
        'created_at',  s.created_at
      ) order by s.created_at), '[]'::jsonb)
      from public.stories s
      where s.album_id = v_me.album_id
    )
  ) into v_out;

  return v_out;
end $$;

create or replace function public.hk_add_photo(
  p_token        text,
  p_sha          text,
  p_w            int,
  p_h            int,
  p_caption      text,
  p_taken_at     timestamptz,
  p_recovery_key text,
  p_bytes        bigint,
  p_blob_b64     text default null
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public as $$
declare
  v_me     public.members;
  v_id     uuid;
  v_blob   bytea;
  v_sha    text := lower(trim(coalesce(p_sha, '')));
  v_bytes  bigint := p_bytes;
  v_key    text := trim(coalesce(p_recovery_key, ''));
  v_cap    text := case when p_caption is null then null else left(trim(p_caption), 1000) end;
  c_max    constant bigint := 5242880; -- 5 MB
begin
  select * into v_me from public.hk_me(p_token);
  if v_me.id is null then
    return jsonb_build_object('error', 'token');
  end if;

  if v_sha !~ '^[0-9a-f]{64}$' then
    return jsonb_build_object('error', 'invalid_sha256');
  end if;
  if (p_w is not null and (p_w < 0 or p_w > 20000))
     or (p_h is not null and (p_h < 0 or p_h > 20000)) then
    return jsonb_build_object('error', 'invalid_dimensions');
  end if;

  if p_blob_b64 is not null then
    -- Reject oversized base64 before decoding to prevent memory DoS.
    if length(p_blob_b64) > 7000000 then
      return jsonb_build_object('error', 'too_large');
    end if;
    v_blob := decode(p_blob_b64, 'base64');
    v_bytes := octet_length(v_blob);
    if v_bytes < 1 or v_bytes > c_max then
      return jsonb_build_object('error', 'too_large');
    end if;
    if encode(public.digest(v_blob, 'sha256'), 'hex') <> v_sha then
      return jsonb_build_object('error', 'hash_mismatch');
    end if;
    if v_key = '' then
      v_key := 'inline';
    end if;
  else
    if v_key = '' or length(v_key) > 512 or position('..' in v_key) > 0 then
      return jsonb_build_object('error', 'invalid_key');
    end if;
    if v_bytes is null or v_bytes < 1 or v_bytes > c_max then
      return jsonb_build_object('error', 'too_large');
    end if;
  end if;

  insert into public.photos(
    album_id, caption, taken_at, added_by, sha256, width, height,
    bytes, recovery_key, recovery_blob, state
  )
  values (
    v_me.album_id, v_cap, p_taken_at, v_me.id, v_sha, p_w, p_h,
    v_bytes, v_key, v_blob, 'stored'
  )
  on conflict (album_id, sha256) do nothing
  returning id into v_id;

  if v_id is null then
    select id into v_id from public.photos
     where album_id = v_me.album_id and sha256 = v_sha;
  end if;

  insert into public.photo_holds(photo_id, member_id, has_original, downloaded_at)
    values (v_id, v_me.id, true, now())
    on conflict do nothing;

  update public.albums set updated_at = now() where id = v_me.album_id;

  return jsonb_build_object('id', v_id, 'sha256', v_sha, 'recovery_key', v_key);
end $$;

create or replace function public.hk_get_photo(p_token text, p_photo_id uuid)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public as $$
declare
  v_me  public.members;
  v_row public.photos;
begin
  select * into v_me from public.hk_me(p_token);
  if v_me.id is null then
    return jsonb_build_object('error', 'token');
  end if;

  select * into v_row from public.photos
   where id = p_photo_id and album_id = v_me.album_id;
  if v_row.id is null then
    return jsonb_build_object('error', 'notfound');
  end if;

  insert into public.photo_holds(photo_id, member_id, downloaded_at)
    values (v_row.id, v_me.id, now())
    on conflict (photo_id, member_id) do update set downloaded_at = now();

  return jsonb_build_object(
    'id',           v_row.id,
    'sha256',       v_row.sha256,
    'width',        v_row.width,
    'height',       v_row.height,
    'bytes',        v_row.bytes,
    'recovery_key', v_row.recovery_key,
    'blob_b64',     case when v_row.recovery_blob is null then null
                         else encode(v_row.recovery_blob, 'base64') end
  );
end $$;

create or replace function public.hk_add_story(
  p_token       text,
  p_photo_id    uuid,
  p_title       text,
  p_duration_ms int,
  p_peaks_b64   text,
  p_sha         text,
  p_storage_key text,
  p_bytes       bigint,
  p_audio_b64   text default null
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public as $$
declare
  v_me    public.members;
  v_id    uuid;
  v_audio bytea;
  v_peaks bytea;
  v_sha   text := lower(trim(coalesce(p_sha, '')));
  v_bytes bigint := p_bytes;
  v_key   text := trim(coalesce(p_storage_key, ''));
  v_title text := case when p_title is null or trim(p_title) = '' then null
                       else left(trim(p_title), 200) end;
  c_max   constant bigint := 15728640; -- 15 MB
begin
  select * into v_me from public.hk_me(p_token);
  if v_me.id is null then
    return jsonb_build_object('error', 'token');
  end if;

  -- Prevent cross-album IDOR: parent photo must belong to caller's album.
  if p_photo_id is not null and not exists (
    select 1 from public.photos
     where id = p_photo_id and album_id = v_me.album_id
  ) then
    return jsonb_build_object('error', 'notfound');
  end if;

  if v_sha !~ '^[0-9a-f]{64}$' then
    return jsonb_build_object('error', 'invalid_sha256');
  end if;
  if p_duration_ms is null or p_duration_ms < 1 or p_duration_ms > 3600000 then
    return jsonb_build_object('error', 'invalid_duration');
  end if;

  if p_peaks_b64 is not null and p_peaks_b64 <> '' then
    if length(p_peaks_b64) > 12000 then
      return jsonb_build_object('error', 'invalid_peaks');
    end if;
    v_peaks := decode(p_peaks_b64, 'base64');
    if octet_length(v_peaks) > 8192 then
      return jsonb_build_object('error', 'invalid_peaks');
    end if;
  end if;

  if p_audio_b64 is not null then
    if length(p_audio_b64) > 21000000 then
      return jsonb_build_object('error', 'too_large');
    end if;
    -- Decode once (not twice) and verify SHA-256 against decoded audio bytes.
    v_audio := decode(p_audio_b64, 'base64');
    v_bytes := octet_length(v_audio);
    if v_bytes < 1 or v_bytes > c_max then
      return jsonb_build_object('error', 'too_large');
    end if;
    if encode(public.digest(v_audio, 'sha256'), 'hex') <> v_sha then
      return jsonb_build_object('error', 'hash_mismatch');
    end if;
    if v_key = '' then
      v_key := 'inline';
    end if;
  else
    if v_key = '' or length(v_key) > 512 or position('..' in v_key) > 0 then
      return jsonb_build_object('error', 'invalid_key');
    end if;
    if v_bytes is null or v_bytes < 1 or v_bytes > c_max then
      return jsonb_build_object('error', 'too_large');
    end if;
  end if;

  insert into public.stories(
    album_id, photo_id, title, duration_ms, peaks, recorded_by,
    sha256, storage_key, bytes, audio_blob
  )
  values (
    v_me.album_id, p_photo_id, v_title, p_duration_ms, v_peaks, v_me.id,
    v_sha, v_key, v_bytes, v_audio
  )
  on conflict (album_id, sha256) do nothing
  returning id into v_id;

  -- Coalesce existing ID on deduplication conflict.
  if v_id is null then
    select id into v_id from public.stories
     where album_id = v_me.album_id and sha256 = v_sha;
  end if;

  update public.albums set updated_at = now() where id = v_me.album_id;

  return jsonb_build_object('id', v_id, 'sha256', v_sha, 'storage_key', v_key);
end $$;

create or replace function public.hk_get_story(p_token text, p_story_id uuid)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public as $$
declare
  v_me  public.members;
  v_row public.stories;
begin
  select * into v_me from public.hk_me(p_token);
  if v_me.id is null then
    return jsonb_build_object('error', 'token');
  end if;

  select * into v_row from public.stories
   where id = p_story_id and album_id = v_me.album_id;
  if v_row.id is null then
    return jsonb_build_object('error', 'notfound');
  end if;

  return jsonb_build_object(
    'id',          v_row.id,
    'sha256',      v_row.sha256,
    'bytes',       v_row.bytes,
    'storage_key', v_row.storage_key,
    'audio_b64',   case when v_row.audio_blob is null then null
                        else encode(v_row.audio_blob, 'base64') end
  );
end $$;

-- Owner-only: rotate invite code and extend expiry by 30 days.
create or replace function public.hk_rotate_code(p_token text)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public as $$
declare
  v_me      public.members;
  v_album   public.albums;
  v_code    text;
  v_expires timestamptz := now() + interval '30 days';
  i         int := 0;
begin
  select * into v_me from public.hk_me(p_token);
  if v_me.id is null then
    return jsonb_build_object('error', 'token');
  end if;

  select * into v_album from public.albums where id = v_me.album_id;
  if v_album.owner_member is distinct from v_me.id then
    return jsonb_build_object('error', 'forbidden');
  end if;

  loop
    v_code := public.hk_new_code();
    i := i + 1;
    exit when not exists (select 1 from public.albums where invite_code = v_code);
    if i > 20 then
      return jsonb_build_object('error', 'code_generation_failed');
    end if;
  end loop;

  update public.albums
     set invite_code = v_code,
         invite_expires_at = v_expires,
         updated_at = now()
   where id = v_album.id;

  return jsonb_build_object('invite_code', v_code, 'invite_expires_at', v_expires);
end $$;

-- Owner-only: revoke a member's access (soft delete, blocks re-join with same device key).
create or replace function public.hk_remove_member(p_token text, p_member_id uuid)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public as $$
declare
  v_me    public.members;
  v_album public.albums;
  v_count int;
begin
  select * into v_me from public.hk_me(p_token);
  if v_me.id is null then
    return jsonb_build_object('error', 'token');
  end if;

  select * into v_album from public.albums where id = v_me.album_id;
  if v_album.owner_member is distinct from v_me.id then
    return jsonb_build_object('error', 'forbidden');
  end if;

  if p_member_id = v_me.id then
    return jsonb_build_object('error', 'cannot_remove_owner');
  end if;

  update public.members
     set removed_at = now()
   where id = p_member_id
     and album_id = v_me.album_id
     and removed_at is null;
  get diagnostics v_count = row_count;

  if v_count = 0 then
    return jsonb_build_object('error', 'notfound');
  end if;

  return jsonb_build_object('removed', true, 'member_id', p_member_id);
end $$;

-- Owner-only: delete a photo and return R2 keys to purge.
create or replace function public.hk_delete_photo(p_token text, p_photo_id uuid)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public as $$
declare
  v_me         public.members;
  v_album      public.albums;
  v_photo      public.photos;
  v_story_keys jsonb;
begin
  select * into v_me from public.hk_me(p_token);
  if v_me.id is null then
    return jsonb_build_object('error', 'token');
  end if;

  select * into v_album from public.albums where id = v_me.album_id;
  if v_album.owner_member is distinct from v_me.id then
    return jsonb_build_object('error', 'forbidden');
  end if;

  select * into v_photo from public.photos
   where id = p_photo_id and album_id = v_me.album_id;
  if v_photo.id is null then
    return jsonb_build_object('error', 'notfound');
  end if;

  select coalesce(jsonb_agg(s.storage_key), '[]'::jsonb)
    into v_story_keys
    from public.stories s
   where s.photo_id = v_photo.id and s.album_id = v_me.album_id;

  delete from public.photos where id = v_photo.id and album_id = v_me.album_id;
  update public.albums set updated_at = now() where id = v_me.album_id;

  return jsonb_build_object(
    'deleted',      true,
    'id',           v_photo.id,
    'recovery_key', v_photo.recovery_key,
    'story_keys',   v_story_keys
  );
end $$;

-- Owner-only: delete a story and return its R2 key to purge.
create or replace function public.hk_delete_story(p_token text, p_story_id uuid)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public as $$
declare
  v_me    public.members;
  v_album public.albums;
  v_story public.stories;
begin
  select * into v_me from public.hk_me(p_token);
  if v_me.id is null then
    return jsonb_build_object('error', 'token');
  end if;

  select * into v_album from public.albums where id = v_me.album_id;
  if v_album.owner_member is distinct from v_me.id then
    return jsonb_build_object('error', 'forbidden');
  end if;

  select * into v_story from public.stories
   where id = p_story_id and album_id = v_me.album_id;
  if v_story.id is null then
    return jsonb_build_object('error', 'notfound');
  end if;

  delete from public.stories where id = v_story.id and album_id = v_me.album_id;
  update public.albums set updated_at = now() where id = v_me.album_id;

  return jsonb_build_object(
    'deleted',     true,
    'id',          v_story.id,
    'storage_key', v_story.storage_key
  );
end $$;

-- ---------------------------------------------------------------------------
-- Role & privilege hardening
-- ---------------------------------------------------------------------------
-- Run this as the database owner in Neon (replace APP_PASSWORD_PLACEHOLDER
-- before applying; never commit real passwords).
--
-- Prevent untrusted roles from creating pg_temp objects on the database.
do $$
begin
  execute 'revoke temp on database neondb from public';
exception when insufficient_privilege or invalid_catalog_name then
  raise notice 'Skipping REVOKE TEMP ON DATABASE neondb (run as DB owner if needed).';
end $$;

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'hikayat_app') then
    execute format('create role hikayat_app login password %L', 'APP_PASSWORD_PLACEHOLDER');
  end if;
end $$;

grant usage on schema public to hikayat_app;
revoke all on all tables in schema public from public, hikayat_app;

-- Revoke PUBLIC execute on every Hikayat function.
revoke all on function public.hk_new_code() from public;
revoke all on function public.hk_me(text) from public;
revoke all on function public.hk_whoami(text) from public;
revoke all on function public.hk_create_album(text, text, text, text) from public;
revoke all on function public.hk_join(text, text, text, text) from public;
revoke all on function public.hk_state(text) from public;
revoke all on function public.hk_add_photo(text, text, int, int, text, timestamptz, text, bigint, text) from public;
revoke all on function public.hk_get_photo(text, uuid) from public;
revoke all on function public.hk_add_story(text, uuid, text, int, text, text, text, bigint, text) from public;
revoke all on function public.hk_get_story(text, uuid) from public;
revoke all on function public.hk_rotate_code(text) from public;
revoke all on function public.hk_remove_member(text, uuid) from public;
revoke all on function public.hk_delete_photo(text, uuid) from public;
revoke all on function public.hk_delete_story(text, uuid) from public;

-- Grant EXECUTE to the gateway role only on the public RPC functions.
grant execute on function public.hk_whoami(text) to hikayat_app;
grant execute on function public.hk_create_album(text, text, text, text) to hikayat_app;
grant execute on function public.hk_join(text, text, text, text) to hikayat_app;
grant execute on function public.hk_state(text) to hikayat_app;
grant execute on function public.hk_add_photo(text, text, int, int, text, timestamptz, text, bigint, text) to hikayat_app;
grant execute on function public.hk_get_photo(text, uuid) to hikayat_app;
grant execute on function public.hk_add_story(text, uuid, text, int, text, text, text, bigint, text) to hikayat_app;
grant execute on function public.hk_get_story(text, uuid) to hikayat_app;
grant execute on function public.hk_rotate_code(text) to hikayat_app;
grant execute on function public.hk_remove_member(text, uuid) to hikayat_app;
grant execute on function public.hk_delete_photo(text, uuid) to hikayat_app;
grant execute on function public.hk_delete_story(text, uuid) to hikayat_app;
