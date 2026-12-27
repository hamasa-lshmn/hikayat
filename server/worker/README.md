# Hikayat API Gateway (Cloudflare Workers + Neon + R2)

This Worker sits between the Android app and Neon PostgreSQL + Cloudflare R2 so the mobile APK never embeds database credentials or stores binary media inside Postgres `bytea` columns.

## Endpoints

| Method | Path | Auth | Purpose |
| --- | --- | --- | --- |
| `GET` | `/health` | None | Liveness probe |
| `POST` | `/v1/albums` | None (rate-limited) | Create a shared album & issue owner token |
| `POST` | `/v1/albums/join` | None (strictly rate-limited) | Join an album by 8-char invite code |
| `GET` | `/v1/album/state` | `Bearer <token>` | Fetch album metadata, members, photos, and stories |
| `POST` | `/v1/album/photos` | `Bearer <token>` | Upload binary photo (<= 5 MB, SHA-256 verified) to R2 |
| `GET` | `/v1/album/photos/:id` | `Bearer <token>` | Download binary photo from R2 |
| `DELETE` | `/v1/album/photos/:id` | `Bearer <token>` (owner) | Delete photo metadata + R2 objects |
| `POST` | `/v1/album/stories` | `Bearer <token>` | Upload binary voice story (<= 15 MB, SHA-256 verified) to R2 |
| `GET` | `/v1/album/stories/:id` | `Bearer <token>` | Download binary voice story from R2 |
| `DELETE` | `/v1/album/stories/:id` | `Bearer <token>` (owner) | Delete story metadata + R2 object |
| `POST` | `/v1/album/rotate-code` | `Bearer <token>` (owner) | Rotate invite code and reset expiry |
| `DELETE` | `/v1/album/members/:id` | `Bearer <token>` (owner) | Remove a member device from the album |

## Setup & Deploy

1. Apply `../schema.sql` and `../functions.sql` to your Neon database as the database owner (replacing `APP_PASSWORD_PLACEHOLDER` with a strong password for `hikayat_app`).
2. Install dependencies:
   ```bash
   cd server/worker
   npm install
   ```
3. Create the private R2 bucket:
   ```bash
   npx wrangler r2 bucket create hikayat-media
   ```
4. Store the least-privilege `hikayat_app` Neon connection string as a Worker secret:
   ```bash
   npx wrangler secret put NEON_DATABASE_URL
   ```
5. Deploy:
   ```bash
   npm run deploy
   ```
6. Configure the deployed `https://...` Worker URL as `HIKAYAT_API_URL` in GitHub Actions (or pass `--dart-define=HIKAYAT_API_URL=https://...` when building the APK).
