# Android voice interaction

The Action Engine is entered through the chat composer or the conversation drawer. The voice provider and recognition lifecycle cannot execute actions or manufacture approvals. A recognized draft can be edited before it is sent through the composer.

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

On-device recognition and synthesis retain their own capability checks. The composer submits reviewed text through the chat API. The backend answers with the mock provider by default, or with the cloud model the user has turned on. Voice transcripts then reach that model like typed messages, and audio never does ([ADR 0014](../adr/0014-cloud-voice-and-memory.md)). See [provider architecture](providers.md) for cloud privacy and eligibility controls.

## Conversational sessions

The voice screen opens an authenticated lease of at most five minutes on the selected conversation. A final local recognition event submits text automatically after the user starts the disclosed session. Android plays the completed SSE reply and rearms recognition after playback. The OS detects utterance endings where supported, and the UI offers Finish recording. Mute, Interrupt and Stop release audio. A network error pauses the session. Resume captures a fresh utterance and never replays a previous request. Backgrounding or locking ends the session. Standard push-to-talk still places an editable transcript in the composer.

## Mode comparison

Official references checked on 2026-12-09. Microphone behavior, latency, English accents and Palestinian Arabic quality are pending device validation.

| | Mode A · Hybrid, implemented | Mode B · Native audio, proposed |
|---|---|---|
| Audio and timing | Android recognition, Avenelle text SSE, installed Android TTS, in sequence. Tap Interrupt to cancel. | Bidirectional sessions can support speech interruption with VAD, echo processing, playback truncation and flow control. |
| Requirements | Compatible Android recognizer and installed Arabic or English models and voices. Quality varies with the engine and dialect. | Mic and playback, network stability, appropriate provider language coverage, and tested echo and focus behavior. |
| Data and cost | Only transcript text leaves the device. The mock provider answers by default; a cloud model the user has turned on receives the transcript. Existing quotas apply. | A provider may receive raw audio or audio tokens and derived transcripts. Audio price, regional eligibility, retention, provider authorization and consent require independent verification. |

- **Gemini Live** offers stateful native audio and voice activity detection. Check the specific Live model, modality and account conditions in its own pricing rows. [Live API](https://ai.google.dev/gemini-api/docs/live) · [Pricing](https://ai.google.dev/gemini-api/docs/pricing)
- **OpenAI Realtime** offers WebRTC and WebSocket transports, with model-specific audio pricing and turn detection. Browser and mobile media are candidates for WebRTC. [WebRTC](https://developers.openai.com/api/docs/guides/realtime-webrtc) · [VAD](https://developers.openai.com/api/docs/guides/realtime-vad) · [Pricing](https://openai.com/api/pricing/)
- **Deepgram Voice Agent** is a hosted alternative. Confirm exactly which speech and model providers process data, retention, Arabic dialect coverage and audio prices. [Voice Agent](https://developers.deepgram.com/docs/voice-agent) · [Pricing](https://deepgram.com/pricing)
- **Transport and Android**. WebRTC provides negotiated real-time media. WebSocket provides ordered messages and leaves pacing and bounded buffering to the application. Android `AudioRecord` and `AudioTrack` expose PCM capture and playback. Echo cancellation availability depends on the device and recording session. Audio focus and foreground lifecycle govern teardown. [WebRTC](https://www.w3.org/TR/webrtc/) · [WebSocket](https://www.rfc-editor.org/rfc/rfc6455) · [AudioRecord](https://developer.android.com/reference/android/media/AudioRecord) · [AudioTrack](https://developer.android.com/reference/android/media/AudioTrack) · [Echo cancellation](https://developer.android.com/reference/android/media/audiofx/AcousticEchoCanceler) · [Audio focus](https://developer.android.com/media/optimize/audio-focus)

The native boundary models 16-bit PCM with a 40 ms frame limit and at most 32 buffered frames per direction in memory. A full buffer signals backpressure. Mock interruption and close clear buffered frames. Codec, echo processing and voice activity detection are extension interfaces. This milestone registers no native cloud audio route.

## Avatar playback signal

The existing method channel forwards Android's utterance start for the current speech ID. Flutter clears the separate playback signal on completion, cancellation, native interruption, failure, or timeout. Capture status becomes active on recognition readiness. The avatar uses these signals and the voice lease's interaction state to drive presentation. Mouth motion is approximate and uses no PCM samples or text-range events. See [avatar architecture](avatar.md).
