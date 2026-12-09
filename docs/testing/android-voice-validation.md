# Android voice device validation

**Release gate:** Pending physical-device verification. Record one copy of this checklist per device. Keep recordings, credentials, and personal conversation content out of the results.

| Build and device details | Actual |
|---|---|
| Tester, date, device model and Android version/API | Pending |
| APK commit and SHA-256 | Pending |
| Recognition service name/version and installed Arabic/English packs | Pending |
| TTS engine name/version and installed voice IDs | Pending |
| Network arrangement, headset or speaker, test environment | Pending |

## Install

1. Download the commit-named artifact from the successful `main` Actions run and extract it. Verify `COMMIT_SHA` and run `sha256sum -c SHA256SUMS` from the extracted directory.
2. On a test phone, enable USB debugging, connect it to your trusted development computer, and check that `adb devices` lists it as authorized. Run `adb install -r avenelle-debug.apk`. A signing mismatch requires a clean test device or removal of the previous test build, which clears its app data.
3. Run the local development API and PostgreSQL using the [README](../../README.md). Run `adb reverse tcp:8000 tcp:8000`. The artifact connects to the development API via the phone's loopback address. Register a disposable test account, then sign in. Use synthetic messages throughout.
4. Install the Arabic and English recognition packs and local TTS voices using Android settings before the first run. Record OS, installed components and model versions above.

## Device checks

| Check | Steps | Expected result | Actual result |
|---|---|---|---|
| Device and engines | Record Android version and API, service, TTS engine and each installed pack. Open Voice Settings and record advertised capabilities. | Availability matches installed components. Recognition announces unsupported devices and unavailable locales. | Pending |
| Grant and denial | In Android Settings revoke microphone permission. Return, tap the microphone, and deny. Repeat and grant. | No microphone use on denial. Capture starts only after an explicit tap and grant, or after a fresh tap if the app left the foreground during consent. | Pending |
| Palestinian Arabic | Select Arabic speech and Arabic UI. Read “بدي أروح عالسوق بكرة” and “وين أقرب مكتبة من هون؟”. Repeat twice per phrase. | RTL remains usable. Record recognized words, omissions, dialect substitutions and whether correction was needed. | Pending |
| English | Select English speech. Say “Where is the nearest library?” and “Please remind me tomorrow morning.” | A final editable draft appears. Record omissions and recognition errors. | Pending |
| Editable draft | Dictate, finish, inspect history, edit the transcript, then tap Send. | Dictation alone adds no chat message. Only the edited text is submitted. | Pending |
| Cancel and preserve draft | Type a draft. Start dictation, wait for partial text, then tap Cancel. | Typed draft stays intact. The microphone indicator clears and late results do not change the draft. | Pending |
| Playback | Play a saved assistant reply, stop it, and toggle automatic playback. Generate one reply with automatic playback enabled. | Manual playback works, Stop ends audio promptly, and opt-in playback reads only completed replies. | Pending |
| Rate and pitch | Play the same reply at 0.5, 1.0 and 1.5 for rate and pitch. | Audible changes match preferences within the selected engine's supported range. | Pending |
| Airplane mode | Sign in first. Enable airplane mode and turn Wi-Fi and mobile data off. Disconnect USB or remove the ADB reverse route. Dictate and play a saved reply. | Installed local speech works if supported by the engine; chat sending requires connectivity. Record any service error without claiming offline support for that engine. | Pending |
| Missing packs | Remove one recognition pack and one local TTS voice. Reopen settings and try that language. | App detects or reports unavailability, avoids a network speech fallback, and typing still works. | Pending |
| Audio interruption | Play a long reply and trigger a call or competing app audio that takes focus. Repeat while dictating. | Playback stops on focus loss. Capture terminates when the platform interrupts recognition or the app leaves the foreground. No operation silently resumes. | Pending |
| Background and resume | Start dictation, switch apps, then return. Repeat with playback and with a pending permission prompt. | Active audio stops. Resuming alone starts no new capture or playback. | Pending |
| Lock screen | Lock during dictation, then during playback. Unlock and return to the app. | Capture and playback stop and stay stopped after unlock. | Pending |
| Sign-out | While recording or playing speech, open Settings and sign out. Repeat for the other operation. | Navigation and sign-out release audio, clear private session state, and ignore late callbacks. | Pending |
| Repeat and alternate | Alternate at least 10 recognition and playback operations, including Cancel and Stop. | A single operation runs at a time. Each subsequent session can start. No microphone indicator or playback persists after stopping. | Pending |

Record pass/fail, observed behavior and steps to reproduce for each row. The device gate remains pending until an owner completes the required physical-device checks.

## Conversational sessions

Use the branch APK and synthetic phrases. Record the device, installed models and build as above.

| Check | Steps | Expected result | Actual result |
|---|---|---|---|
| Start and disclosure | Open Voice conversation and wait before tapping Start. | Microphone stays off before Start. Processing disclosure, session duration and mic status are visible. | Pending |
| Automatic turns | Try two turns in Palestinian Arabic and two in English, then repeat using Finish recording. | Transcripts submit automatically. Listening, thinking and speaking alternate. Playback ends before listening restarts. | Pending |
| Interrupt thinking | Tap Interrupt response during text generation. | The stream stops. Resume starts a fresh turn. | Pending |
| Interrupt audio | Tap Interrupt response during TTS and repeat with a call or another app taking audio focus. | Playback stops. Capture does not restart by itself. | Pending |
| Mute and stop | Mute while listening, say a phrase, then unmute. Stop during a separate response. | Muted speech is discarded. Stop releases audio and ends the lease. | Pending |
| Network interruption | Disconnect the development API while waiting for a reply, restore it, and tap Resume. | App reports the failure without replaying the transcript. A fresh utterance can be captured. | Pending |
| Background, lock and logout | Switch apps while listening, lock while playing, and sign out during a separate session. | Capture and output stop. Returning to the screen starts no audio. Logout invalidates the lease. | Pending |
| Expiration | Keep a session open for five minutes. | Audio ends. A fresh Start is required. | Pending |
| Permission and packs | Deny microphone permission, revoke it from Settings, and repeat with a missing local voice. | UI reports the issue and does not route speech over the network. | Pending |
