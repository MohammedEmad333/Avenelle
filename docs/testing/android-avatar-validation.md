# Android avatar validation

## Automated and debug build

The foundation CI runs PostgreSQL 17 API integration tests, migration and OpenAPI checks, Python lint and formatting, Flutter SDK 3.50.1 unit and widget tests, Dart formatting, static analysis, dependency audits, Gitleaks and an Android debug APK. Avatar tests use Flutter's widget test clock and simulated native events. They exercise state mapping, app lifecycle, resource disposal, asset failure, RTL, reduced motion, and utterance callback handling.

## Physical release gate

Use a midrange Android device with approximately 4 GB of RAM and a 60 Hz display, plus a second device from a different vendor with a different offline TTS engine. Record device model, OS and API version, installed offline recognizer and voice, build SHA, and whether Debug or Profile mode was used.

| Target | Method |
|---|---|
| APK growth under 100 KiB for the bundled avatar | Compare identical Flutter debug builds of the avatar commit and base with the same flags. |
| No continuous avatar frames while idle or backgrounded | Inspect Flutter DevTools Frame Timeline for 30 seconds idle and after backgrounding. Expect scheduled frames only during the short idle blink in foreground. |
| Active p95 Flutter build and raster phases each stay under 16.7 ms during a 60 Hz profile session | Record at least 30 seconds of voice and 30 seconds of streaming chat, with portrait visible and hidden. |
| Peak incremental memory under 10 MiB | Compare the same sequence with visible and hidden portrait, using DevTools and Android PSS. Repeat ten open-close cycles and confirm no growing retained renderer count. |
| Mouth stops within 100 ms of the Flutter cancellation event and animation follows the utterance start callback | Measure frame and event timestamps. Verify separately that physical sound stops and that speech cues look plausible on both TTS engines. |

Exercise Arabic RTL and English at 320 logical pixels and 200% text scaling. Verify TalkBack status announcements, Android Remove animations, manual motion and visibility settings, foreground recovery, headset interruption, denied microphone permission, unavailable local voices, and offline access. Confirm no new voice or network permissions are requested. Repeat the [voice](android-voice-validation.md) and [memory](android-memory-validation.md) physical checks.

Automated fixtures establish event behavior. Frame rate, battery, physical speech timing and memory measurements require physical-device runs.



### Integrated Listening-state observation

On Xiaomi 2201116SC / Android 13 (API 33), using integrated `main` build `8f319dcb35656540a3ea86ccd14b60466d40aa6b`, the owner started the microphone from the chat composer and confirmed that the avatar's movement changed when microphone listening began. This is an owner-confirmed basic Listening-state visual pass. No video, recognizer transcript, microphone-ready timestamp, or animation timing measurement was supplied; those detailed checks remain Pending.

### Integrated Speaking-state observation

On Xiaomi 2201116SC / Android 13 (API 33), using integrated `main` build `8f319dcb35656540a3ea86ccd14b60466d40aa6b`, the owner played an Avenelle assistant reply through the message speaker control and confirmed that the avatar's mouth moved during playback. Record this as a basic physical Speaking-state visual pass. Exact alignment to the Android TTS start callback, mouth-stop latency after playback ends or cancellation, and repeatability across local voices were not measured and remain Pending.

## Integrated main build smoke observation

On Xiaomi 2201116SC / Android 13 (API 33), the owner installed the integrated `main` debug APK at commit `8f319dcb35656540a3ea86ccd14b60466d40aa6b` (APK SHA-256 `39bdb7400bade0a3aa1602458235c4b7abcce9e72c32736b06b1b5e9810eb8b2`). The provisional avatar portrait was visible on the chat screen. This confirms that the avatar widget and artwork are present in the integrated build. The owner subsequently confirmed that idle movement is present during the 10-second idle check. Record this as a basic physical Idle-motion pass; no video was supplied, so blink cadence, frame timing, and performance were not measured. Basic Idle, Listening, and Speaking visual movement has now been owner-confirmed. Exact utterance-scoped timing and stop latency, reduced-motion behavior, TalkBack announcements, and frame/memory performance remain Pending.
