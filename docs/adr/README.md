# Architecture Decision Records

This directory stores Avenelle's architectural decision history.

Accepted decisions are historical records. Do not silently rewrite an accepted decision. Create a new sequential ADR and mark the previous ADR as Superseded when a material decision changes.

| ADR | Decision | Status |
|---|---|---|
| [0001](0001-android-first-hybrid-architecture.md) | Android-first hybrid AI architecture | Accepted |
| [0002](0002-postgresql-authentication.md) | PostgreSQL and revocable authentication sessions | Accepted |
| [0003](0003-provider-streaming-architecture.md) | Independent provider interfaces and streaming chat | Accepted |
| [0004](0004-android-voice-lifecycle.md) | Android speech and foreground audio lifecycle | Accepted |
| [0005](0005-provider-eligibility-and-credentials.md) | Provider eligibility and credential ownership | Accepted |
| [0006](0006-realtime-voice-sessions.md) | Conversational voice leases and audio transport boundaries | Accepted |
| [0007](0007-encrypted-memory-and-synchronization.md) | Encrypted memory and synchronization | Accepted |
| [0008](0008-flutter-avatar-rendering.md) | Flutter avatar rendering | Accepted |
| [0009](0009-android-action-engine.md) | Controlled Android action execution | Accepted |
| [0010](0010-owner-attested-gemini-free-tier.md) | Owner-attested Gemini free-tier text route | Proposed |
| [0011](0011-google-oauth-billing-verification.md) | Google OAuth billing verification for Gemini keys | Proposed |
| [0012](0012-groq-backup-provider.md) | Opt-in Groq backup when Gemini is busy | Proposed |
| [0013](0013-remembered-devices.md) | Remembered devices with rotating refresh tokens | Proposed |
| [0014](0014-cloud-voice-and-memory.md) | Voice transcripts and saved memories on the consented cloud model | Proposed |
| [0015](0015-actions-in-the-chat.md) | Actions handled in the chat | Proposed |
| [0016](0016-3d-character-in-a-webview.md) | 3D character in a local WebView | Proposed |

## Status definitions

- **Proposed:** Under review; not yet accepted.
- **Accepted:** Approved and adopted.
- **Deprecated:** No longer recommended.
- **Superseded:** Replaced by a newer ADR.

## Rules

1. Use sequential four-digit numbers.
2. Use descriptive lowercase filenames.
3. Record significant architectural decisions, not trivial implementation details.
4. Include context, decision, rationale, alternatives, consequences, and risks.
5. Link related ADRs and implementation documentation.
6. Update this index whenever an ADR is added or its status changes.
7. Never rewrite accepted decision history to conceal a change.
