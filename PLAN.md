# حكايات (Hekayat) — family archive app. Plan.

Working name; he can rename. Dec 25 2026.

## 1. What he asked for

His words (Dec 25, 22:04): the family all share photos in one place and make a shared album; record stories in their own voices; one person can have more than one album — one for his father's family, one for his mother's family. Instinct's earlier framing he liked: photograph an old photo, record its story, so the album talks by itself.

## 2. The design in one line

An album is a box of photographs. Every photograph can carry a voice. The box lives on each phone, and sharing is a code, not an account.

## 3. Screens (slice 1)

- **Home — الكرتونة.** Albums as photo envelopes with a paper label taped on, stacked and slightly turned. Each envelope carries an ink stamp for the side of the family: أبي / أمي / العيلة.
- **Album.** Photos as prints on paper, two columns, taped corners, captions in a handwriting-adjacent Naskh. A bar at the bottom: "ضيف صور" and "احكيلنا حكاية" (album-level story).
- **Photo.** The print fills the screen, caption under it, a tape under that lists its voice stories. Big red record button.
- **Record.** Tap to record, real input level drawn as the tape reel, then a title and save. Attaches to the photo, or to the album.
- **About.** Version, commit, build time (as Awtar, so a bug report names a build).

## 4. Data model

SQLite (sqflite), files in app-private storage. No network in slice 1.

```
people(id, name, is_me, joined_at, pubkey, role)
albums(id, title, side[paternal|maternal|family], owner_person_id,
       created_at, updated_at, invite_code, cover_photo_id)
photos(id, album_id, rel_path, thumb_rel_path, width, height, caption,
       added_by, created_at, taken_at, sha256, sync_state)
stories(id, album_id, photo_id NULL, title, audio_rel_path, duration_ms,
        peaks BLOB, recorded_by, created_at, sha256, sync_state)
outbox(id, entity, entity_id, op, created_at, attempts)   -- empty in slice 1
```

Files: `photos/<album>/<photo>.jpg` (max 2048px, q85) + `<photo>_t.jpg` (480px); `audio/<story>.m4a` (AAC 64 kbps mono). Originals are kept only if he opts in per album.

Real sizes: photo ~350 KB, thumbnail ~40 KB, voice ~480 KB/min. A family album of 500 photos + 2 hours of voice ≈ 230 MB.

`peaks` is a real amplitude array captured while recording, so the tape shows the actual shape of the voice, not a decorative waveform.

## 5. Local-only versus synced

- **Always local:** original files, the database, audio, thumbnails, your name, the invite code.
- **Built to sync later:** album title and side, the 2048px photo, its thumbnail, story audio, captions, member display names.
- **Never synced:** full-resolution originals (unless he chooses it), EXIF GPS (stripped from anything shared), device identifiers.

## 6. How the family shares one album without an account

- The phone that creates the album is the **owner**. It makes an invite code (8 characters, e.g. `4F7K-2M9Q`) and a QR of the same.
- A family member installs the APK, types their name once ("عمتي نادية"), types the code. The phone generates a device keypair; that key is the member from then on.
- No email, no phone number, no password, no Google or Facebook sign-in. Nobody signs in as him. His identity is not part of the join at all.
- The owner sees the member list and can remove a device; removing it kills that key.
- The invite travels on WhatsApp: the APK link plus the code.
- **The risk, plainly:** a code is a key. Whoever holds it can join. Mitigations: codes expire after 7 days, the owner can reissue one, and every member appears by name in the owner's list.

Three sync tiers, so nothing is blocked on his decision:

- **Tier 0 — no server at all.** Export the album as one `.hky` file, send it on WhatsApp, the other phone imports and merges. Works today, no account, no cost, not live.
- **Tier 1 — no server, no account, no cost.** Same Wi-Fi: one phone opens "استقبل", the others scan a QR, photos and stories move over the local network only.
- **Tier 2 — a service, needs his decision.** Cloud sync so family in different cities stay in one album.

## 7. The two things that are his decision

**a. Where the family's photos and voices live (tier 2 only).**

| Option | Free limits | Needs from him |
| --- | --- | --- |
| Supabase | 1 GB storage, 500 MB database, 5 GB egress/month, project pauses after 7 days idle, 2 free projects, no card | an account in his name |
| Cloudflare R2 | 10 GB storage, egress free, card on file required | an account plus a card in his name |
| No server | tiers 0 + 1 only | nothing |

Recommendation: ship tiers 0 and 1 first, add tier 2 only once the family actually uses it. 1 GB of Supabase covers roughly 2,000 photos plus 15 hours of voice.

**b. Identity.** Confirm there is no sign-in anywhere: no email, no phone number, no Google account, nothing that carries his identity. If he wants a link that opens the album in a browser without installing the APK, that needs hosting plus a viewer identity, which is a different design.

## 8. Slices

- **Slice 1 (this build):** the local-first core. Albums, photos, voice stories, playback, export and import, Arabic RTL plus English, About. The Android manifest asks for no network permission.
- **Slice 2:** Wi-Fi sync and the QR invite.
- **Slice 3:** cloud sync behind an adapter, only after his decision on 7a.

## 9. Design

- Concept "كرتونة الصور": paper, tape, ink stamps, real print edges. Not cards on a grid, not a photo-app template.
- Type: IBM Plex Sans Arabic for UI, Noto Naskh Arabic for story and caption text, Aref Ruqaa for album labels and stamps. All OFL, bundled in the APK, never the system Arabic fallback.
- Colour: paper `#F3EBDD`, ink `#1B1815`, red pen `#B23A2E`, faded blue stamp `#2E5B76`, print white `#FFFDF7`.
- Motion: the envelope opens with a page flip, a photo lands with a tape-stick, the tape reel spins to the real playback position.
- RTL first. English behind one toggle. Every string in both languages, no half-translated screens.
- States designed: empty box, loading, error, microphone permission refused, delete confirmation.

## 10. Release

GitHub Actions builds a signed release APK: arm64 first, universal as fallback, in GitHub Releases, README download-first. About shows version, commit and build time.

## 11. Honest unknowns

- I cannot test on a phone here. He is the first real test.
- Voice recording varies by OEM; some phones kill the recorder when the app is backgrounded.
- Import merges by sha256, so the same photo added twice becomes one. Two people editing one caption: last writer wins, marked "آخر تعديل".
- Photo dates come from EXIF when present, otherwise the file date.
