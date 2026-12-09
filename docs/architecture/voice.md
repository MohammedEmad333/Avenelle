# Android voice interaction

Avenelle's voice feature is turn-based. Tap the microphone, speak, stop or let the recognizer detect the end, then review the draft in the composer. Only pressing Send submits text through the existing chat API. Partial transcripts appear in a separate listening indicator.

## Runtime layers

Flutter's `SpeechRecognition`, `SpeechSynthesis`, and `VoiceDiscovery` interfaces isolate the chat UI from the Android bridge. `VoiceController` owns one foreground voice session, applies language and playback preferences, ignores stale events, and serializes recognition and playback. An event ID ties partial text, final text, interruptions, completion, and errors to the current session. The Kotlin bridge also rejects concurrent operations and tears down audio independently when the activity pauses or detaches.

| Capability | Runtime behavior |
|---|---|
| Recognition | Android 12 and later use `createOnDeviceSpeechRecognizer` when an on-device service exists. Android 13 and later check the installed language list before listening. Android 12 requests the selected locale and maps service language errors. |
| Transcription | Explicit microphone permission, short foreground sessions, partial text when available, and a final editable draft. Finish requests a result, while Cancel discards callbacks and destroys the recognizer. |
| Playback | Android TextToSpeech enumerates voices for the selected language. Avenelle filters out voices that require a network or are flagged as uninstalled by their engine. |
| Audio focus | Playback requests transient focus and stops on focus loss, app pause, navigation, sign-out, or the Stop control. It resumes only on a new explicit action or a later completed reply when automatic playback is enabled. |
| Preferences | Arabic and English, device voice selection, automatic playback defaulting to off, and rate and pitch from 0.5 to 1.5. Voice preferences live in memory for the signed-in app session. |
| Connectivity | Supported installed speech packs can recognize or synthesize speech without network access. The chat API still requires connectivity. Service-reported network errors have a separate UI state. |

Recognition starts only through the microphone control. Cancel stays available while listening and discards the transcript while preserving the typed draft. If the app goes into the background during a microphone permission request, the user must tap the microphone again after returning. Automatic playback reads a completed assistant reply. The app uses the selected installed voice for both automatic and individual playback. If a language pack is absent, the user can continue typing and manage speech packs in Android settings. Audio quality, responsiveness, language dialect coverage, and available fonts or voices vary by OS image, speech service and engine. No per-device quality or latency benchmark has been established.

## Verification

Flutter tests inject mock speech adapters for permission denial, partial and final text, Arabic RTL, audio interruption, playback settings, lifecycle release, and UI integration. Android CI compiles the debug APK against the native APIs. Release validation also needs physical-device or audio-capable emulator checks with Arabic and English packs, permission denial, a network-disabled session, focus loss, and OEM-specific service behavior.

Use the [Android device validation checklist](../testing/android-voice-validation.md) to install the verified build and record physical results.

## Extension

A future bidirectional transport can supply new recognition, synthesis, and capability implementations. It will need a separate consent and transport review, streaming audio and interruption contracts, and a retention policy. The current Android bridge and controller own foreground turn-taking. See [ADR 0004](../adr/0004-android-voice-lifecycle.md).

## Voice and cloud text

On-device recognition and synthesis retain their own capability checks. The composer submits reviewed text through the chat API. This milestone keeps the text backend mock-only. See [provider architecture](providers.md) for cloud privacy and eligibility controls.
