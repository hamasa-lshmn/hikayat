# Hikayat Architecture

## Layer Overview

Dependencies point strictly downward and are enforced in CI by [`tools/check_arch.dart`](../tools/check_arch.dart) (max 500 lines per file under `lib/`).

```mermaid
flowchart TD
  UI["lib/ui (Modular Screens & Widgets)"]
  APP["lib/application (Riverpod Providers & SyncController)"]
  DATA["lib/data (SQLite Repo, Worker HTTP Client, Archive/EXIF Storage)"]
  DOMAIN["lib/domain (Pure Dart Models & Repository Interfaces)"]
  UI --> APP
  UI --> DOMAIN
  APP --> DOMAIN
  APP --> DATA
  DATA --> DOMAIN
```

| Layer | Path | Responsibilities |
|---|---|---|
| **Domain (Pure Dart)** | `lib/domain/` | `Album`, `Photo`, `Story`, `AlbumCard`, `FamilyRepository`, `SyncEngine`, `SyncPhase`, `SyncOutcome`. Zero Flutter / `sqflite` / `dart:io` imports. |
| **Data** | `lib/data/` | `Repo implements FamilyRepository` (SQLite), `cloud.dart` + `cloud_dtos.dart` (Cloudflare Worker gateway client), `storage.dart` + `storage_archive.dart` + `storage_exif.dart` (media files, zip packages, EXIF parser), `sync.dart` (pull/push delta sync). |
| **Application (Riverpod)** | `lib/application/` | `providers.dart` (`familyRepositoryProvider`, `syncEngineProvider`, `albumCardsProvider`, `syncControllerProvider`), `SyncController` (per-album sync phase + offline retry queue). |
| **UI** | `lib/ui/`, `lib/app.dart`, `lib/main.dart` | Modular screens and widgets (each ≤ 500 lines): `album/` (`album_body.dart`, `album_widgets.dart`), `home/` (`home_widgets.dart`), `record/` (`record_view.dart`), `story_tape.dart`. |
| **Server Gateway** | `server/worker/`, `server/functions.sql`, `server/schema.sql` | Cloudflare Worker + R2 + hardened Neon Postgres RPCs (no DB credentials in client). |

## Architecture Decision Records (ADRs)

### ADR-01: Domain Repository Interfaces + Shared Contract Tests
- **Context:** `AppState`, tests, and screens previously depended directly on the concrete SQLite `Repo` class.
- **Decision:** Define `FamilyRepository` and `SyncEngine` in `lib/domain/repositories.dart`; `Repo implements FamilyRepository`, `AppState` accepts `FamilyRepository`, and `test/architecture_test.dart` runs the exact same contract suite against both SQLite `Repo` and an in-memory fake.

### ADR-02: Split Media Storage, Archive Packaging, and EXIF Parsing
- **Context:** `lib/data/storage.dart` (906 lines) and `lib/data/cloud.dart` (612 lines) bundled unrelated concerns.
- **Decision:** Split storage into `storage.dart` (media files & path security), `storage_archive.dart` (`.hikayat` zip export/import), and `storage_exif.dart` (JPEG/TIFF EXIF date & dimensions); split cloud into `cloud_dtos.dart` (pure DTOs) and `cloud.dart` (HTTP transport).

### ADR-03: Riverpod `SyncController` & Automated 500-Line Gate
- **Context:** Sync status lived inside `_AlbumPageState` and large UI files (`album.dart` 903 lines, `widgets.dart` 707, `home.dart` 697) mixed layout with orchestration.
- **Decision:** Introduce `SyncController` in `lib/application/sync_controller.dart` with explicit `SyncPhase` and pending queue, split every UI file to ≤ 500 lines, and enforce boundaries automatically in CI with `dart tools/check_arch.dart`.
