# ADR 0004 — Android speech and foreground audio lifecycle

**Date:** 2026-12-09

**Status:** Proposed

## Context

The Android client needs Arabic and English push-to-talk and spoken replies. This milestone prioritizes local speech, no paid service, explicit capture, and predictable audio teardown. Real-time bidirectional voice will require additional audio transport and consent decisions.

## Decision

Use a Kotlin platform channel behind Flutter interfaces for recognition, synthesis, and capability discovery. Admit only the native on-device recognizer and installed Android TTS voices that the engine marks as working without a network. Recognition requires Android API 31 or later. Where available on API 33 and later, check installed model support before opening the microphone. Use the selected local locale on API 31–32 and handle recognizer errors. Keep speech preferences in the current signed-in app session.

Use a single active operation per controller and enforce mutual exclusion at the native bridge too. Associate events with an operation ID, cancel or destroy the recognizer on exit, and stop playback on audio-focus loss. Keep microphone buffers inside the Android speech service. Put only final recognized text into the editable composer. No new backend contract is required.

## Alternatives considered

| Option | Compatibility, maintenance and trade-offs |
|---|---|
| Android default `SpeechRecognizer` | Broad device compatibility. The default recognizer may send audio to a service and the offline preference is advisory. It does not meet the initial local-only policy. |
| Native on-device recognition and TextToSpeech through Kotlin | APIs ship with Android and add no speech package dependencies. Model availability and dialect quality depend on OEM engines and installed packs. TTS voice and focus APIs let the app filter network-required voices and stop on interruptions. The bridge requires Android-specific maintenance. |
| Flutter `speech_to_text` 7.5.0 | September 2026 release, BSD 3-Clause. Uses the on-device recognizer when requested and supported, but can create the default recognizer when on-device recognition is unavailable. Its locale discovery reports supported local languages. Avenelle requires a fail-closed installed-model check and its own teardown policy. |
| Flutter `flutter_tts` 4.2.5 | January 2026 release, MIT. Exposes voices, installed-language checks, rate, pitch, and an Android audio-focus request. Its Android focus listener does not suspend playback on focus changes. Avenelle needs local-voice policy and coordinated teardown across recognition and playback. |
| Bundled offline speech models | Could cover devices without a compatible Android service. Bundled recognition or synthesis introduces licensing review for engines and individual models, download size, CPU and battery costs, and separate Arabic and English quality validation. |

## Consequences and risks

The user needs a compatible recognizer and installed packs for local speech. Arabic dialect and English accent quality need real-device evaluation. APK and mocked tests cannot establish acoustic accuracy, vendor privacy behavior, model availability, or hardware audio latency. Android's TTS voice metadata is the engine's declaration. Vendor engine behavior is a residual trust dependency. Speech is foreground-only and automatic playback is opt-in.

## References

- [Android SpeechRecognizer](https://developer.android.com/reference/android/speech/SpeechRecognizer)
- [RecognitionSupport](https://developer.android.com/reference/android/speech/RecognitionSupport)
- [TextToSpeech voice metadata](https://developer.android.com/reference/android/speech/tts/Voice)
- [Android audio focus](https://developer.android.com/media/optimize/audio-focus)
- [speech_to_text 7.5.0](https://pub.dev/packages/speech_to_text/versions/7.5.0)
- [flutter_tts 4.2.5](https://pub.dev/packages/flutter_tts/versions/4.2.5)
- [Voice architecture](../architecture/voice.md)
