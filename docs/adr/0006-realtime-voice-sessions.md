# ADR 0006 — Conversational voice leases and audio transport boundaries

**Date:** 2026-12-09  
**Status:** Proposed

## Context

The Android push-to-talk experience supports an isolated utterance. Conversational voice needs foreground turn-taking, cancellation, and clear control over which data leaves the device. ADRs 0003 through 0005 establish authenticated chat, local Android speech, and zero-spending provider eligibility.

## Decision

Implement hybrid voice first. A user opens the voice screen and explicitly starts a disclosed session. Audio stays inside Android speech services. The final transcript is automatically sent as text to Avenelle's authenticated chat API. The mock provider streams a reply and installed local TTS reads the completed reply before the recognizer rearms. Android alternates listening and playback.

Store one voice lease per account, scoped to the initiating login and conversation. The lease lasts at most five minutes and never outlives authentication. Voice turns apply the existing quota and zero-cost accounting and reject cloud targets. Stop, expiry, and logout invalidate leased turns. Recovery needs an explicit action and never replays a submitted transcript.

Prepare separate transport interfaces for bounded PCM frames, encoding, speech activity, echo processing and cancellation. The mock raw-audio transport opens no network connection. Live audio requires a separate audio-scoped authorization, pricing and privacy review.

## Alternatives and consequences

Native bidirectional audio can reduce turn latency and support spoken barge-in, with additional echo, lifecycle, data and pricing obligations. Bundled on-device speech models would introduce download, CPU, battery and model licensing costs. Hybrid voice retains the platform packs and permits interruption via a control. Standard push-to-talk remains available for manual transcript review. Recognition quality, lifecycle behavior on real devices, and latency require physical validation.

## References

- [Voice architecture and vendor comparison](../architecture/voice.md)
- [Provider policy](../architecture/providers.md)
- [Android device validation](../testing/android-voice-validation.md)
- [ADR 0004](0004-android-voice-lifecycle.md)
- [ADR 0005](0005-provider-eligibility-and-credentials.md)
