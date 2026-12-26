# Where the shared album stands (Dec 26, evening)

## Working

- Neon project `hikayat` (Frankfurt, free, no card), bucket `hikayat` (private),
  a 42-byte test upload confirmed through the console.
- Schema and functions applied: albums, members, photos, photo_holds, stories,
  and hk_create_album / hk_join / hk_state / hk_add_photo / hk_get_photo /
  hk_add_story / hk_get_story. A query counted 9 hk_* functions afterwards.
- App code that compiles on CI: join by code, create a shared album and get a
  code, upload a photo on add, download anything missing on open, per-photo
  state fields carried in the rows.

## Blocked

The app's own database role cannot authenticate from outside.

- `hikayat_app` (created by SQL), `hikayat_app2` (created in the console).
- Passwords: alphanumeric only, so no URL-encoding problem; tried pooled and
  direct hosts, with `sslmode=require`; tried two clients (node `pg`,
  psycopg2/pg8000).
- Every attempt: "password authentication failed".
- The SQL editor does execute: a `select count(*) from pg_proc ...` returned 9,
  and `alter role ... password` reported success.
- Not yet tried: connecting as the owner role with the console's own connection
  string and reading `select rolname, rolcanlogin from pg_roles`, then
  `ALTER ROLE ... WITH LOGIN PASSWORD ...` from that same owner connection.
  That is the next step, and it is what main suggested.

## Next, in order

1. Owner connection from a script (direct host), verify `rolcanlogin` is true and
   the password hash is set for the app role.
2. Set the password from that connection, retest auth from the same script.
3. Grants: usage on schema, execute on the seven functions, no table rights.
4. Two-phone test: phone A adds a photo, phone B opens the album and sees it.
5. Only then release 0.1.3.

## Notes

- `NEON_DSN` is a GitHub Actions secret, used as `--dart-define`.
- The Neon console login is in the vault as "Neon console".
- Do not touch Supabase, the awtar project, or BANDROOM.
