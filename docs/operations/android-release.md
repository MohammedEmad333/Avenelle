# Android release builds

Release APKs are signed with Avenelle's own release key. Every future update must be signed with the **same key**, or Android refuses to install it over the existing app.

## The key

- Keystore: `~/Projects/Secrets/avenelle-release.jks` (PKCS12, alias `avenelle`, RSA 4096, valid until 2054).
- Passwords and path: `~/Projects/Secrets/avenelle-release.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`), mode 600.
- Certificate SHA-256: `22:EE:D1:0E:B1:36:AA:84:05:5B:35:8A:CA:81:1C:F8:E6:0E:B1:61:72:BF:26:D3:0D:CC:B9:63:63:F5:68:3A`.
- Neither file is in the repository: `*.jks` and `key.properties` are ignored.
- **Back up both files** somewhere off this computer, such as an encrypted password manager. If the key is lost, the app can only be reinstalled from scratch, which clears its data on the phone.

## Build

```bash
cd apps/android
AVENELLE_SIGNING_PROPERTIES=~/Projects/Secrets/avenelle-release.properties \
  flutter build apk --release \
  --dart-define=AVENELLE_API_URL=https://avenelle.edubridge.win \
  --dart-define=AVENELLE_OPEN_REGISTRATION=false
```

Without `AVENELLE_SIGNING_PROPERTIES` (or an ignored `android/key.properties`), a release build stops with "Release signing is not configured". It never falls back to the debug key. Debug builds and CI are not affected.

Check the signer before sharing an APK:

```bash
apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk
```

The SHA-256 digest must match the one above.

## Versions

Raise `version:` in `apps/android/pubspec.yaml` for every release: the number after `+` is the Android version code and must increase, or Android refuses to install the update.

## Moving from a debug build

A debug build is signed with the local debug key, so a release build cannot be installed over it. The debug app must be uninstalled first. That removes its data on the phone: the remembered sign-in, saved settings, Gemini and Groq switches, and device-only memory notes. Synced memories, conversations and provider keys stay on the server. After that, release updates install over each other with `adb install -r` and keep the data.

## Avenelle Test

GitHub Actions also builds **Avenelle Test**, a copy for trying changes on a phone without the release key. It has its own name and application ID (`com.mohammedemad333.avenelle.test`), so it installs beside the real app and does not touch its data. It uses the live server, so sign-ins, chats and synced memories there are real.

- **Get it:** open a finished run on `main`, or a manually started run on any branch, and download the `avenelle-test-…` artifact. Artifacts are kept for 14 days.
- **Phones:** 64-bit ARM only, which keeps the download small.
- **Build type:** Flutter's profile mode, which runs close to release speed.
- **Updating:** each run signs with a new temporary key. Uninstall the old Avenelle Test before installing a newer one. Leave the real Avenelle installed.

GitHub's copy has no 3D character, because her model is private. To include her, add the model as described in the [3D page notes](../../apps/android/avatar3d/README.md) and build locally.

It is not a release. Real updates still need the release key and the steps above.
