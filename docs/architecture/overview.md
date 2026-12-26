# Avenelle Architecture Overview

## Android actions

The companion has an independent Android action subsystem with requests read on the phone, encrypted account-scoped notes, and native reminder and launcher ports. See the [Action Engine](action-engine.md).


**Status:** Accepted (ADR 0001)  
**Product:** Avenelle  
**Tagline:** Your AI. Your world. Your companion.

## 1. Purpose and boundaries

Avenelle is an independent, Android-first AI companion and personal assistant. Its initial product direction includes text conversations, push-to-talk, spoken responses, real-time voice, user-controlled memory, a 2D animated assistant, and carefully permissioned Android integrations.

Avenelle must maintain its own application, backend, database, authentication, credentials, CI, and release lifecycle. It must not depend at runtime on NOVA-AI's production services, database, credentials, or deployment.

Existing repositories may be inspected for reusable components. Code reuse requires ownership, license, dependency, and security review before implementation.

## 2. High-level system

### Android application

Flutter provides the primary Android UI and application logic. Kotlin platform integrations provide access to native Android capabilities when Flutter APIs or maintained plugins are insufficient.

Responsibilities:

- Conversation and settings UI.
- Push-to-talk capture and playback.
- Real-time voice session UI.
- Local encrypted cache.
- Memory review and controls.
- 2D avatar rendering and presentation states.
- Runtime permission handling.
- Execution of explicitly authorized Android actions.

### Backend

Python and FastAPI provide Avenelle's independent service layer.

Responsibilities:

- Account authentication and session lifecycle.
- Conversation orchestration and persistence.
- AI provider adapters and routing.
- Memory synchronization and authorization.
- Voice session coordination and provider token brokering.
- Action authorization and audit events.
- Usage, rate, and cost controls.

The backend must not trust model-generated tool arguments or client-supplied ownership identifiers without server-side validation.

### Durable storage

PostgreSQL is the authoritative store for accounts and access sessions. Conversations, messages, and generation accounting use dedicated tables. Synchronized memory remains a separate roadmap item.

PostgreSQL also coordinates authentication rate limits across API instances. Redis remains an option for later transient coordination. See [ADR 0002](../adr/0002-postgresql-authentication.md) for session storage, migration ownership, and trade-offs.

### Backend foundation

Alembic controls schema upgrades and downgrades. The API validates environment configuration at startup and uses a bounded PostgreSQL connection pool. The liveness probe checks the API process. The readiness probe connects to PostgreSQL and checks the expected Alembic revision and authentication tables.

Registration stores an Argon2id password hash. Login creates an opaque access token and persists only its SHA-256 digest. Authenticated routes resolve the account from the session, and logout removes the session presented by the caller. The checked-in [OpenAPI contract](../../packages/contracts/openapi.json) is compared with the live FastAPI schema in CI.

### Chat and inference

The chat API authenticates every request and scopes conversations, messages, cancellations, and usage to the account resolved from the session. It persists each submitted user message and stores the assistant message atomically when generation completes. History offers a cursor by message ID. The API supplies the adapter with up to 20 messages and a 12,000-character context budget for the mock model.

The model capability registry associates each adapter with an execution target, a text streaming capability, context and response limits, and a maximum cost. Cloud permission and the zero-spending policy are evaluated before inference. The mock adapter is the default, and opt-in free cloud models are resolved per request ([ADR 0010](../adr/0010-owner-attested-gemini-free-tier.md)). Device routing is defined for a future integration. See [ADR 0003](../adr/0003-provider-streaming-architecture.md).

The Android client opens a POST response streamed as SSE and can cancel through a separate authenticated request. It displays assistant output as plain text. It keeps the short-lived access credential in memory and prompts for sign-in when it expires.

## 3. Hybrid AI architecture

The provider layer should support interchangeable cloud and on-device adapters.

### Cloud inference

Cloud models may provide advanced reasoning, complex conversation, multimodal processing, and multi-step task planning.

Provider credentials must never be embedded in the Android APK. The backend should broker provider access and enforce ownership, model eligibility, rate limits, privacy classification, and cost controls.

The initial billing and credential-ownership policy remains an open decision. No paid inference provider should be activated until the owner approves the billing model and spending limits.

### On-device capabilities

On-device processing may support selected offline or privacy-sensitive features, such as lightweight classification, local speech processing, and basic commands.

The runtime and model must be selected after testing supported Android devices, memory requirements, latency, thermal behavior, and licensing.

The system must not silently upload local-only information when a task is routed to the cloud. The user must be able to understand and control which information may leave the device.

### Routing

A provider router chooses a suitable local or cloud capability based on:

- Required capability and model support.
- Provider and device availability.
- User privacy settings.
- Network connectivity.
- Latency and resource constraints.
- Pricing and explicit user spending policy.

Routing decisions and provider failures should be observable without exposing credentials or unnecessary private content.

## 4. Voice architecture

Both push-to-talk and real-time voice are product requirements. Android push-to-talk and installed-voice playback are implemented. The [voice architecture](voice.md) documents capability checks, foreground audio lifecycle, and test coverage.

### Push-to-talk

1. The user taps the microphone and grants Android permission if prompted.
2. The on-device recognizer captures one foreground utterance in the selected Arabic or English locale.
3. Supported engines send partial results. Final text becomes an editable composer draft.
4. When the user sends the draft, the chat API streams the assistant reply.
5. The user can play a saved assistant message, or enable playback of completed replies using an installed local voice.
6. Stop, navigation, app pause, audio-focus loss during playback, and sign-out release the applicable speech resources.

### Real-time voice

A separate streaming transport supports:

- Bidirectional audio.
- Partial transcription and response events where supported.
- Streaming speech output.
- User interruption and cancellation.
- Session expiry and explicit termination.
- Reconnection and network failure handling.

WebSocket and WebRTC should remain replaceable transport adapters. Select the final transport after testing the chosen voice provider and Android networking requirements.

Raw audio must not be persisted by default. Microphone capture must be user-initiated, visibly indicated, and stopped when the session ends or the user revokes permission. Always-on wake-word capture is outside the initial MVP.

## 5. Memory architecture

Memory has a local cache and an independently authorized cloud store.

### Local cache

- Encrypted device storage.
- Short-lived cached context.
- Offline access to explicitly selected information.
- No plaintext provider credentials or long-lived secrets.

### Cloud memory

- Durable, synchronized, user-approved information.
- Preferences and useful context.
- Project and task context.
- Provenance and timestamps.
- User-controlled retention and deletion.

A memory record should identify its owner, category, source, approval state, creation and update times, and retention metadata.

Conversation transcripts and durable memories are separate data types. The assistant must not automatically turn every conversation into a permanent memory.

Users must be able to review, correct, export, and delete stored memories. Deletion must propagate to synchronized copies according to a documented retention policy.

## 6. Android action architecture

Android capabilities are exposed through a small, closed set of actions.

Initial candidate capabilities:

- Open an installed application.
- Create and manage notes.
- Create reminders through supported Android APIs.
- Open a user-supplied URL.
- Read selected device information after permission checks.

Actions are classified as:

1. **Read-only:** Retrieves permitted information.
2. **Reversible:** Changes local state that can be undone.
3. **Sensitive or externally consequential:** Can expose private data, communicate externally, delete important data, or create obligations.

Sensitive actions require clear user confirmation. Authorization must be enforced by application code and the backend where applicable, not merely by model instructions.

Unrestricted shell execution, arbitrary model-generated code execution, broad file access, and self-modifying application code are excluded from the MVP. Accessibility Service access is not required for the initial release.

## 7. Avatar architecture

The initial character is a 2D animated female assistant.

The avatar presentation layer should expose explicit states:

- Idle.
- Listening.
- Thinking.
- Speaking.
- Interrupted.
- Offline.
- Error.

Animation state must remain separate from AI reasoning and authorization state. The avatar must not imply that a task succeeded before the backend or device confirms success.

A runtime such as Rive may be evaluated in a prototype. Selection requires a licensing, accessibility, performance, and maintainability review.

Lip synchronization should use available audio timing or speech activity information. Do not claim phoneme-level accuracy unless verified.

## 8. Security boundaries

- HTTPS for backend traffic.
- Authenticated secure transports for real-time voice.
- Android Keystore-backed protection for local encryption keys.
- Authenticated encryption for server-side provider credentials and sensitive data.
- Strict tenant isolation on every user-owned resource.
- Short-lived, revocable sessions; remembered devices renew them with rotating refresh tokens ([ADR 0013](../adr/0013-remembered-devices.md)).
- Server-side action authorization.
- Explicit confirmation for sensitive operations.
- Rate limits, request-size limits, and bounded execution.
- Audit events that avoid raw credentials and unnecessary private content.
- No secrets in logs, CI artifacts, application binaries, or repository files.

See [permissions and privacy](../security/permissions-and-privacy.md) and [SECURITY.md](../../SECURITY.md).

## 9. Proposed repository layout

- `apps/android` — Flutter application and native Android integrations.
- `services/api` — independent FastAPI backend.
- `packages/contracts` — shared API and event contracts.
- `tests` — backend, mobile, integration, and security tests.
- `infrastructure` — development and deployment configuration.
- `docs` — architecture, security, glossary, setup, and ADR history.

The layout may evolve as implementation evidence emerges.

## 10. MVP scope

The first release targets:

1. Arabic and English text conversations.
2. Push-to-talk.
3. Spoken assistant responses.
4. Real-time voice sessions.
5. User-controlled persistent memory.
6. Customizable assistant personality.
7. Basic, permissioned Android actions.
8. A simple animated 2D avatar.
9. Hybrid cloud and local capability routing.
10. Security, privacy, and usage controls.

Always-on wake word, broad screen automation, unrestricted device control, self-modifying code, and a full 3D character are outside the initial MVP.

## 11. Verification requirements

- Authentication and tenant-isolation tests.
- Memory authorization, synchronization, and deletion tests.
- Microphone permission and session-lifecycle tests.
- Voice interruption, cancellation, and reconnect tests.
- Android action authorization and confirmation tests.
- Offline and cloud-routing tests.
- Provider billing and spending-control tests.
- Database migration tests.
- Dependency and secret scanning.
- Android debug build and physical-device acceptance tests.

Live provider calls must be isolated from ordinary CI and use separately approved test credentials.

## 12. Open architectural decisions

The following require separate technical validation and, where significant, ADRs:

- Cloud inference billing and credential-ownership model.
- On-device model runtime and supported device baseline.
- Real-time voice provider and transport.
- Speech recognition and synthesis providers.
- Avatar rendering technology.
- Memory retention, export, and synchronization conflict policy.
- Production hosting, backups, and recovery.
- Android background execution requirements.

No production infrastructure, paid service, or external billing is enabled by this architecture document.

## Cloud text providers

The API registers the mock provider by default. Gemini's free tier and a Groq backup are opt-in; the OpenRouter adapter is disabled. Review [provider routing and eligibility](providers.md) and [ADR 0005](../adr/0005-provider-eligibility-and-credentials.md).

## Conversational voice

Android alternates local recognition and synthesis around the authenticated text SSE route. A bounded voice lease scopes turns to one account, login and conversation. See the [voice architecture](voice.md) and proposed [ADR 0006](../adr/0006-realtime-voice-sessions.md).

## Memory

Device-only notes use Android Keystore-backed storage. Opted-in cloud records use PostgreSQL and a separate server encryption key. Retrieval is opt-in per conversation. See [ADR 0007](../adr/0007-encrypted-memory-and-synchronization.md) and the [memory architecture](memory.md).

## Avatar presentation

Flutter projects chat and native audio activity into a read-only portrait state. The renderer runs locally with a bundled original vector prototype and supports static reduced-motion and icon fallback modes. See [avatar architecture](avatar.md) and [ADR 0008](../adr/0008-flutter-avatar-rendering.md).
