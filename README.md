# حكايات (Hekayat) — the family archive

A native Android app for a family's photographs and the stories behind them.
Everyone puts photos in one shared box, and anyone can record a voice story on a
photo or on the whole box. One person can keep several boxes: one for their
father's family, one for their mother's family.

Arabic first, with a real English option. Offline first: photos and voices live
on the phone, and can be shared either as a single `.hky` file over WhatsApp or
through an optional shared-album API gateway.

## Features

- Albums ("boxes") organized by side of the family: father's, mother's, whole family
- Photos added from the phone, compressed with thumbnails and EXIF capture dates
- Pinch-to-zoom full-aspect photo viewer with editable captions and contributor credits
- Two-step voice story recording (record -> listen & title -> save) with interactive
  waveform scrubbing and coordinated playback
- Single-file `.hky` export and import over WhatsApp with Zip-Slip protection,
  streaming zip I/O, and content-hash deduplication & merge
- Optional shared albums via an 8-character invite code backed by a Cloudflare Workers +
  Neon PostgreSQL + Cloudflare R2 gateway (`server/worker/`)
- Arabic RTL and English LTR with bundled IBM Plex Sans Arabic, Noto Naskh Arabic,
  and Aref Ruqaa

## Architecture & Security

- **Zero database credentials in the APK.** The Android client talks only over HTTPS
  (`Authorization: Bearer <token>`) to the API gateway configured via
  `--dart-define=HIKAYAT_API_URL=https://...`. Leaving `HIKAYAT_API_URL` unset
  runs the app in local-only mode.
- **Server-side Gateway (`server/worker/`):** Holds `NEON_DATABASE_URL` as a
  Cloudflare Worker Secret, stores binary photos (<= 5 MB) and voice audio (<= 15 MB)
  in Cloudflare R2 (`HIKAYAT_MEDIA`), verifies SHA-256 hashes, enforces rate limits,
  and calls hardened `SECURITY DEFINER` PostgreSQL RPCs (`server/schema.sql`,
  `server/functions.sql`) with pinned `search_path = pg_catalog, public`.

## Build & Test

Flutter 3.50+, Dart 3.8+, Android SDK 36, Java 17.

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

### Local-only Android APK

```bash
# Release builds require KEYSTORE_PATH, KEYSTORE_PASSWORD, and KEY_PASSWORD
# (or pass -PallowDebugReleaseSigning=true for local unsigned testing).
flutter build apk --release --target-platform android-arm64
```

### Shared-albums Android APK

```bash
flutter build apk --release --target-platform android-arm64 \
  --dart-define=HIKAYAT_API_URL="https://api.example.com" \
  --dart-define=HIKAYAT_VERSION="0.1.3" \
  --dart-define=HIKAYAT_COMMIT="$(git rev-parse --short HEAD)" \
  --dart-define=HIKAYAT_BUILT_AT="$(date -u +%Y-%m-%d)"
```

## License

MIT — see [LICENSE](LICENSE). Bundled fonts carry their own OFL licenses under `assets/fonts/`.
