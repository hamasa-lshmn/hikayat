# حكايات (Hekayat) — the family archive

**Download (Android 7+, arm64):** [hikayat-0.1.0-arm64.apk](https://github.com/hamasa-lshmn/hikayat/releases/latest) — 20.8 MB. Install it, allow installing from this source when the phone asks, and the only permission it wants is the microphone.

A native Android app for a family's photographs and the stories behind them.
Everyone puts photos in one shared box, and anyone can record a voice story on a
photo or on the whole box. One person can keep several boxes: one for their
father's family, one for their mother's family.

Arabic first, with a real English option. Offline first: photos and voices live
on the phone, and nothing leaves it unless you send it yourself.

## Status

First slice, test build (0.1.0). Signed with the project release key.

- Albums ("boxes") with a side of the family: father's, mother's, whole family
- Photos added from the phone, stored in app-private storage
- Voice stories recorded against a photo or an album, played back on a tape
  drawn from the real recorded levels
- One box exported as a single `.hky` file to send on WhatsApp, and imported
  back into another phone, merging by content hash
- Arabic RTL and English, bundled IBM Plex Sans Arabic, Noto Naskh Arabic and
  Aref Ruqaa

## Not in this slice

- Joining a box by invite code over the internet (needs a hosting decision)
- Wi-Fi sync between phones in the same room
- Anything that uploads a photo

## Build

Flutter 3.50, Android SDK 36, Java 17.

```
flutter pub get
flutter build apk --release --target-platform android-arm64
```

The Android manifest asks for the microphone and nothing else: no network
permission at all in this slice.
