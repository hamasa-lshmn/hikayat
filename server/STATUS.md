# Shared Albums Backend Status

## Architecture

Hikayat's mobile APK **never connects directly to PostgreSQL** and ships no database credentials.

```
Android App (HTTPS + Bearer token)
   │
   ▼
Cloudflare Workers API Gateway (server/worker/)
   ├── Neon PostgreSQL (NEON_DATABASE_URL stored as Worker Secret only)
   │     └── Least-privilege role `hikayat_app` -> hardened `hk_*` SECURITY DEFINER RPCs
   └── Cloudflare R2 (`HIKAYAT_MEDIA`)
         └── Binary photos (<= 5 MB) & voice stories (<= 15 MB), SHA-256 verified
```

When `HIKAYAT_API_URL` is omitted at build time, the mobile app runs cleanly in **local-only mode** (offline storage + WhatsApp `.hky` export/import).

## Deployment Checklist

1. **Rotate previously exposed Neon credentials & clean up old roles:**
   - Remove the `NEON_DSN` secret from GitHub Actions settings.
   - Rotate the password for `hikayat_app` in Neon (via the owner connection) and drop unused role `hikayat_app2` if still present.
   - Apply the hardened [schema.sql](schema.sql) and [functions.sql](functions.sql) (drops legacy `hikayat_me`, pins `search_path = pg_catalog, public`, adds `hk_rotate_code`, `hk_remove_member`, `hk_delete_photo`, `hk_delete_story`, revokes `PUBLIC` execute/temp privileges).
2. **Deploy the Cloudflare Workers Gateway (`server/worker/`):**
   - Create the R2 bucket `hikayat-media` (`wrangler r2 bucket create hikayat-media`).
   - Store the `hikayat_app` Neon connection string as a Worker Secret (`wrangler secret put NEON_DATABASE_URL`).
   - Deploy (`npm run deploy`) and verify `GET /health`.
3. **Configure GitHub Actions for shared-album builds:**
   - Set `HIKAYAT_API_URL` (e.g. `https://api.hikayat.example`) in GitHub Actions repository variables/secrets.
   - Ensure release keystore secrets (`KEYSTORE_B64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD`) are present; CI fails closed if the APK is debug-signed.
4. **Two-phone verification:**
   - Phone A creates a shared album, shares the 8-character invite code.
   - Phone B joins with the code, adds a photo and a voice story.
   - Both phones pull-to-refresh and verify photos, thumbnails, and audio playback.
