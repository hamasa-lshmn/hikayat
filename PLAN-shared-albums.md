# Shared albums — design note

Dec 26 2026. Decided by him: a shared album means everyone opens it and sees what
the family added, with no files and no WhatsApp. The file export stays as backup
and as a way to move an album to a new phone.

Not built yet. Nothing touches Supabase, Awtar or BANDROOM.

## What he asked for

- Everyone in the album adds photos; photos go up at full quality so others can
  take them at full quality.
- A phone that downloads a photo keeps it in its own storage, records the local
  path, and shows it from there from then on. The album never re-downloads what
  it already has.
- Once every member has a photo, the full-quality original is deleted from the
  server. A small compressed copy stays as the recovery copy, so one lost phone
  does not lose the photo for good.
- Opening a photo the phone no longer has asks to download it again, from the
  server if it is still there, or from a member who has it.
- Joining is an invite code: no email, no phone number, no sign-in.

## Hosting, with the numbers

- **Supabase is out.** Their free plan allows two projects across every
  organisation where he is owner, and both are used (bandroom, awtar). A third
  free project is not possible without pausing one of his.
- **Neon free, no card:** 1 GB Postgres per project, 5 GB egress a month,
  100 compute hours a month, and their pricing page lists 5 GB of object
  storage. One free project covers the database and the files.
- Capacity: a 1600px photo is about 300 KB, so 5 GB is about 16,000 photos.
  Audio at 64 kbps mono is about 480 KB a minute, so 1 GB is about 35 hours.
  With originals deleted once every member holds them, the steady state stays
  near the compressed copy.

## Data model (Postgres)

```
albums(id, title, side, invite_code unique, owner_member_id, created_at, updated_at)
members(id, album_id, name, device_pubkey unique, token_hash, joined_at, last_seen_at)
photos(id, album_id, caption, taken_at, added_by, created_at, sha256,
       width, height, original_key, recovery_key, bytes, state)
photo_holds(photo_id, member_id, has_original bool, downloaded_at)   -- who has what
stories(id, album_id, photo_id null, title, duration_ms, peaks bytea,
        recorded_by, created_at, sha256, storage_key, bytes)
```

`photos.state` walks `original_uploaded → all_members_have_it → original_deleted`.
The compressed recovery copy is never deleted.

## Access without accounts

- The phone makes a device keypair once. Joining with a code and a name creates a
  `members` row holding the public key and the hash of a random device token.
- The app never holds a database connection string with table rights. It
  connects as a role that can only EXECUTE a small set of Postgres functions,
  and every function resolves the caller from its device token first:
  `join_album(code, name, pubkey)`, `album_state(token)`, `add_photo(token, ...)`,
  `begin_download(token, photo_id)`, `confirm_hold(token, photo_id)`,
  `delete_original(photo_id)` (only when every hold is true), `add_story(...)`.
- A code is a key: it expires, the owner can reissue it, and the owner can
  remove a member.

## On the phone

- Every row keeps `sync_state`: `local` (only here), `waiting` (queued to go up),
  `synced`, `remote` (only on the server, not downloaded yet).
- The album screen shows a small marker per photo for those four states, and one
  line at the top: "كل حاجة متزامنة" or "فيه N مستنيين".
- Reading works offline from the phone's own files; the server is only asked for
  what is missing.

## Where it lives (created Dec 26 2026)

- Neon org `hikayat`, project `hikayat`, region AWS eu-central-1 (Frankfurt),
  branch `production`, services Postgres and Object storage. Free plan, no card.
- Object storage: bucket `hikayat`, private. Tested by uploading a 42-byte file
  through the console; the bucket lists it with a timestamp.
- Free limits seen in the console and docs: 1 GB Postgres per project (20 GB per
  account), 5 GB egress per project a month, 100 compute hours a month, compute
  sleeps after 5 minutes idle. The pricing page lists 5 GB of object storage.
- Schema: `server/schema.sql`.
- Not Supabase, not the awtar project, not BANDROOM.

## Open questions before building

1. Does Neon's free object storage work for photo and audio files through an
   API the app can use? Confirm before designing uploads around it.
2. Peak arrays for the tape drawing: store as bytea, small enough.
3. If two phones add the same photo, sha256 decides; the second becomes a hold,
   not a duplicate row.
