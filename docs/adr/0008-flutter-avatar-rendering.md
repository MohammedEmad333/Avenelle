# ADR 0008 — Flutter avatar rendering

**Date:** 2026-12-10  
**Status:** Accepted

Accepted on 2026-12-12 with the merge of the integrated avatar and Android action build. Acceptance covers the Flutter rendering architecture and its current provisional implementation; it does not constitute final approval of the character artwork.

## Context

Avenelle needs a small Android-first character that works without a network connection and reflects the existing chat, recognition, and speech playback lifecycle. The final character design is pending owner approval.

## Decision

Use Flutter CustomPainter with original vector paths, a small bundled palette, and an Avatar Renderer interface. Derive Avatar Activity from the existing interaction and audio signals in Flutter. Keep appearance preferences and expressions in presentation state. Only an utterance-scoped Android TTS start callback enables animated speech.

A single controller per mounted portrait drives active motion and an occasional idle blink. Covered routes, backgrounding, hidden portraits and reduced-motion preferences suspend it. Use status text and a static icon when the portrait is hidden or the palette is unavailable.

## Alternatives and consequences

Rive offers the most direct path to an artist-authored state machine and facial rig if the final character outgrows hand-authored paths. Lottie suits fixed motion clips. Live2D offers deformable facial rigs with additional Android integration and release licensing. Sprite atlases suit frame-by-frame art, with texture memory and expression variants to manage. The [avatar architecture](../architecture/avatar.md) records the full evaluation.

Native vectors remove third-party runtime and authoring dependencies from the MVP. Code changes are needed to revise the prototype geometry or expression poses. Device performance and actual playback alignment require separate measurements. The Android start callback is approximate, and the mouth pattern uses no audio samples or phoneme data.

## References

- [ADR 0004](0004-android-voice-lifecycle.md)
- [ADR 0006](0006-realtime-voice-sessions.md)
- [Character identity](../design/character-identity.md)
- [Android validation](../testing/android-avatar-validation.md)
