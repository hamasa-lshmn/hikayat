-- Hikayat shared albums: the only surface the app can touch.
-- The app connects as hikayat_app, which has no table rights at all and can
-- only execute these functions. Every function resolves the caller from its
-- device token before it does anything.

alter table photos alter column recovery_key drop not null;
alter table photos add column if not exists recovery_blob bytea;
alter table stories add column if not exists audio_blob bytea;

create or replace function hk_new_code() returns text
language sql volatile as $$
  select string_agg(
           substr('23456789ABCDEFGHJKLMNPQRSTUVWXYZ',
                  (floor(random() * 32) + 1)::int, 1), '')
  from generate_series(1, 8);
$$;

create or replace function hk_me(p_token text) returns members
language sql security definer stable as $$
  select * from members
   where token_hash = encode(digest(p_token, 'sha256'), 'hex')
     and removed_at is null
   limit 1;
$$;

create or replace function hk_create_album(
  p_name text, p_pubkey text, p_title text, p_side text default 'family')
returns jsonb language plpgsql security definer as $$
declare v_album albums; v_member members; v_token text; v_code text; i int := 0;
begin
  loop
    v_code := hk_new_code();
    i := i + 1;
    exit when not exists (select 1 from albums where invite_code = v_code) or i > 20;
  end loop;
  insert into albums(title, side, invite_code)
    values (coalesce(nullif(trim(p_title), ''), 'حكايات'), p_side, v_code)
    returning * into v_album;
  v_token := encode(gen_random_bytes(24), 'hex');
  insert into members(album_id, name, device_pubkey, token_hash)
    values (v_album.id, p_name, p_pubkey, encode(digest(v_token, 'sha256'), 'hex'))
    returning * into v_member;
  update albums set owner_member = v_member.id where id = v_album.id;
  return jsonb_build_object('album_id', v_album.id, 'title', v_album.title,
    'side', v_album.side, 'invite_code', v_code, 'member_id', v_member.id, 'token', v_token);
end $$;

create or replace function hk_join(p_code text, p_name text, p_pubkey text)
returns jsonb language plpgsql security definer as $$
declare v_album albums; v_member members; v_token text;
begin
  select * into v_album from albums
   where invite_code = upper(replace(replace(trim(p_code), ' ', ''), '-', ''))
   limit 1;
  if v_album.id is null then
    return jsonb_build_object('error', 'code');
  end if;
  v_token := encode(gen_random_bytes(24), 'hex');
  select * into v_member from members
   where album_id = v_album.id and device_pubkey = p_pubkey limit 1;
  if v_member.id is null then
    insert into members(album_id, name, device_pubkey, token_hash)
      values (v_album.id, p_name, p_pubkey, encode(digest(v_token, 'sha256'), 'hex'))
      returning * into v_member;
  else
    update members set name = p_name,
      token_hash = encode(digest(v_token, 'sha256'), 'hex'),
      last_seen_at = now()
     where id = v_member.id;
  end if;
  return jsonb_build_object('album_id', v_album.id, 'title', v_album.title,
    'side', v_album.side, 'invite_code', v_album.invite_code,
    'member_id', v_member.id, 'token', v_token);
end $$;

create or replace function hk_state(p_token text)
returns jsonb language plpgsql security definer as $$
declare v_me members; v_out jsonb;
begin
  select * into v_me from hk_me(p_token);
  if v_me.id is null then
    return jsonb_build_object('error', 'token');
  end if;
  update members set last_seen_at = now() where id = v_me.id;
  select jsonb_build_object(
    'album', (select jsonb_build_object('id', a.id, 'title', a.title,
                       'side', a.side, 'code', a.invite_code)
                from albums a where a.id = v_me.album_id),
    'me', jsonb_build_object('id', v_me.id, 'name', v_me.name),
    'members', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'name', m.name)
                  order by m.joined_at), '[]')
                from members m where m.album_id = v_me.album_id and m.removed_at is null),
    'photos', (select coalesce(jsonb_agg(jsonb_build_object(
                    'id', p.id, 'sha256', p.sha256, 'caption', p.caption,
                    'taken_at', p.taken_at, 'created_at', p.created_at,
                    'width', p.width, 'height', p.height,
                    'added_by', (select name from members where id = p.added_by),
                    'has_blob', p.recovery_blob is not null,
                    'blob_bytes', coalesce(length(p.recovery_blob), 0))
                  order by p.created_at), '[]')
                from photos p where p.album_id = v_me.album_id),
    'stories', (select coalesce(jsonb_agg(jsonb_build_object(
                    'id', s.id, 'photo_id', s.photo_id, 'title', s.title,
                    'duration_ms', s.duration_ms,
                    'peaks', encode(s.peaks, 'base64'),
                    'recorded_by', (select name from members where id = s.recorded_by),
                    'created_at', s.created_at,
                    'audio_bytes', coalesce(length(s.audio_blob), 0))
                  order by s.created_at), '[]')
                from stories s where s.album_id = v_me.album_id)
  ) into v_out;
  return v_out;
end $$;

create or replace function hk_add_photo(
  p_token text, p_sha text, p_w int, p_h int, p_caption text,
  p_taken_at timestamptz, p_blob_b64 text)
returns jsonb language plpgsql security definer as $$
declare v_me members; v_id uuid; v_blob bytea;
begin
  select * into v_me from hk_me(p_token);
  if v_me.id is null then return jsonb_build_object('error', 'token'); end if;
  v_blob := decode(p_blob_b64, 'base64');
  insert into photos(album_id, caption, taken_at, added_by, sha256, width, height,
                     bytes, recovery_blob, recovery_key)
    values (v_me.album_id, p_caption, p_taken_at, v_me.id, p_sha, p_w, p_h,
            coalesce(length(v_blob), 0), v_blob, 'inline')
    on conflict (album_id, sha256) do nothing
    returning id into v_id;
  insert into photo_holds(photo_id, member_id, has_original, downloaded_at)
    select p.id, v_me.id, true, now() from photos p
     where p.album_id = v_me.album_id and p.sha256 = p_sha
    on conflict do nothing;
  return jsonb_build_object('id', coalesce(v_id,
    (select id from photos where album_id = v_me.album_id and sha256 = p_sha)));
end $$;

create or replace function hk_get_photo(p_token text, p_photo_id uuid)
returns jsonb language plpgsql security definer as $$
declare v_me members; v_row photos;
begin
  select * into v_me from hk_me(p_token);
  if v_me.id is null then return jsonb_build_object('error', 'token'); end if;
  select * into v_row from photos where id = p_photo_id and album_id = v_me.album_id;
  if v_row.id is null then return jsonb_build_object('error', 'notfound'); end if;
  insert into photo_holds(photo_id, member_id, downloaded_at)
    values (v_row.id, v_me.id, now())
    on conflict (photo_id, member_id) do update set downloaded_at = now();
  return jsonb_build_object('id', v_row.id, 'sha256', v_row.sha256,
    'width', v_row.width, 'height', v_row.height,
    'blob_b64', encode(v_row.recovery_blob, 'base64'));
end $$;

create or replace function hk_add_story(
  p_token text, p_photo_id uuid, p_title text, p_duration_ms int,
  p_peaks_b64 text, p_audio_b64 text, p_sha text)
returns jsonb language plpgsql security definer as $$
declare v_me members; v_id uuid;
begin
  select * into v_me from hk_me(p_token);
  if v_me.id is null then return jsonb_build_object('error', 'token'); end if;
  insert into stories(album_id, photo_id, title, duration_ms, peaks, recorded_by,
                      sha256, storage_key, bytes, audio_blob)
    values (v_me.album_id, p_photo_id, p_title, p_duration_ms,
            case when p_peaks_b64 is null then null else decode(p_peaks_b64, 'base64') end,
            v_me.id, p_sha, 'inline',
            length(decode(p_audio_b64, 'base64')), decode(p_audio_b64, 'base64'))
    on conflict (album_id, sha256) do nothing
    returning id into v_id;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function hk_get_story(p_token text, p_story_id uuid)
returns jsonb language plpgsql security definer as $$
declare v_me members; v_row stories;
begin
  select * into v_me from hk_me(p_token);
  if v_me.id is null then return jsonb_build_object('error', 'token'); end if;
  select * into v_row from stories where id = p_story_id and album_id = v_me.album_id;
  if v_row.id is null then return jsonb_build_object('error', 'notfound'); end if;
  return jsonb_build_object('id', v_row.id, 'audio_b64', encode(v_row.audio_blob, 'base64'));
end $$;

-- The app's role: no tables, only the functions above.
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'hikayat_app') then
    execute format('create role hikayat_app login password %L', 'APP_PASSWORD_PLACEHOLDER');
  else
    execute format('alter role hikayat_app with password %L', 'APP_PASSWORD_PLACEHOLDER');
  end if;
end $$;

grant usage on schema public to hikayat_app;
revoke all on all tables in schema public from hikayat_app;
grant execute on function hk_create_album(text, text, text, text) to hikayat_app;
grant execute on function hk_join(text, text, text) to hikayat_app;
grant execute on function hk_state(text) to hikayat_app;
grant execute on function hk_add_photo(text, text, int, int, text, timestamptz, text) to hikayat_app;
grant execute on function hk_get_photo(text, uuid) to hikayat_app;
grant execute on function hk_add_story(text, uuid, text, int, text, text, text) to hikayat_app;
grant execute on function hk_get_story(text, uuid) to hikayat_app;
