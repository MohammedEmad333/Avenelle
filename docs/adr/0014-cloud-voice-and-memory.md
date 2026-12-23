# ADR 0014 — Voice transcripts and saved memories on the consented cloud model

**Date:** 2026-12-23
**Status:** Proposed

## Context

With Gemini switched on, only typed chat reached it. Voice conversations (ADR 0006) and saved memories (ADR 0007) stayed on the mock provider, so spoken replies were placeholders and Gemini never saw what the owner had saved. ADR 0007 asked for a separate agreement before memory reaches an external route. The owner asked for both to use the real model.

## Decision

- A voice turn may target the cloud with the same per-request `allow_cloud` consent and free-model route as a typed turn (ADR 0010, ADR 0012). Only the transcript recognised on Android is sent. Audio never leaves the device, and the voice lease rules of ADR 0006 still apply. The `device` target stays refused for voice turns.
- Saved memories reach a cloud model only when the request carries both `allow_cloud` and `allow_memory`. The app sends `allow_memory` with a cloud model only when the owner has turned on **Share saved memories with Gemini**. This switch is off by default, shown only while Gemini is chosen, kept with the remembered device (ADR 0013) and cleared on sign-out. The existing controls still apply: memory on, cloud sync on, retrieval on for the conversation.
- The same bounded retrieval is used: at most two approved, relevant, synced records. Device-only notes and unapproved proposals are never sent. Cloud providers reject a custom `memory` role, so the records are appended to the system prompt and marked as data, never instructions. If Groq answers instead of Gemini, it receives the same prompt.
- The app's disclosures name Google for chat and voice text, state that recordings stay on the device, and name Google and Groq for shared memories.

## Alternatives considered

- **One switch for everything:** simpler, but memory is more personal than a single message, and ADR 0007 asked for its own consent.
- **Sending memories as a user message:** the model could mistake stored text for something the owner just said.
- **Streaming audio to a cloud speech service:** needs audio pricing and privacy review (ADR 0006); out of scope.

## Consequences and risks

- Spoken turns count toward the free-tier provider limits, as typed turns do.
- Text in a saved memory can still try to steer the model. It is marked as data, but it is not a hard guarantee.
- Memory retrieval is keyword overlap, so a relevant memory without a shared word is not sent.

## Related

- [ADR 0006](0006-realtime-voice-sessions.md), [ADR 0007](0007-encrypted-memory-and-synchronization.md), [ADR 0010](0010-owner-attested-gemini-free-tier.md), [ADR 0012](0012-groq-backup-provider.md), [ADR 0013](0013-remembered-devices.md)
