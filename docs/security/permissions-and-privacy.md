# Permissions and Privacy

Android actions introduce narrowly scoped launcher discovery, notification permission and boot restoration for saved reminders. Android asks for notification permission with the first reminder. Review the [Action authorization](action-authorization.md) and [physical checks](../testing/android-action-validation.md).

**Status:** Proposed security requirements for the Avenelle MVP.

## 1. Privacy principles

- Collect only information required for a user-requested feature.
- Explain permission requests in context.
- Make microphone and other sensitive activity visible.
- Separate conversation history from durable memory.
- Do not persist raw voice recordings by default.
- Provide controls to review, correct, export, and delete stored memories.
- Do not silently move local-only information to a cloud provider.
- Document data retention and deletion behavior before production release.

## 2. Android permissions

- Request runtime permissions only when the relevant feature is invoked.
- Microphone permission is requested when the user starts a voice feature.
- Camera, contacts, notifications, location, and broad file access are not blanket MVP permissions.
- Prefer Android intents, scoped storage, and standard platform APIs over broad access.
- Accessibility Service is not required for the initial MVP.
- Background microphone capture and always-on wake-word detection are excluded from the initial MVP.

## 3. Voice data

- Push-to-talk capture ends when the request is submitted or cancelled.
- Real-time voice capture is limited to an explicitly initiated session.
- Show a clear recording/session indicator.
- Provide an immediate stop control.
- Raw audio is not persisted by default.
- Any future audio retention feature requires a separate documented purpose, retention period, and explicit opt-in.
- Transcripts are conversation data and follow conversation retention controls.

### Implemented Android voice flow

- A visible microphone control initiates permission and capture. The UI shows microphone startup, listening, and transcription, and permits cancellation. Tab or app navigation, sign-out, and unsupported lifecycle states release audio.
- Avenelle uses Android's on-device recognizer and filters network-required or uninstalled TTS voices. Recognition, raw audio, and local TTS requests stay out of the backend. With push-to-talk, the composer sends a transcript only after the user reviews and submits it. A voice conversation sends each final transcript automatically after the user starts the disclosed session. If a cloud model is on, the backend forwards that text to it ([ADR 0014](../adr/0014-cloud-voice-and-memory.md)).
- The app keeps interim transcripts and voice settings in memory, and neither the app nor backend logs raw audio or interim speech text. Submitted messages follow ordinary chat storage rules.
- The installed OS speech service and installed TTS engine are trusted platform components. Their capabilities and privacy behavior vary by vendor. The project does not enable a network fallback or paid speech provider.
- Playback is opt-in per message or through the automatic playback setting. The assistant identifies as an AI tool. Voice interaction adds no relationship framing, dependency incentives, or engagement targets.

## 4. Memory

- Durable memories require user approval or an explicitly enabled, understandable memory policy.
- Store provenance, category, timestamps, and approval state.
- Do not store sensitive information unless the feature has a clearly justified purpose and suitable protections.
- Enforce owner authorization on all memory reads, updates, exports, and deletions.
- Deletion must propagate to synchronized copies according to the published retention policy.
- Local cache encryption keys must be protected using Android Keystore-backed mechanisms.

## 5. Provider credentials and cloud inference

- Provider credentials must never be embedded in the APK or exposed to the mobile client after submission.
- Encrypt server-side credentials using authenticated encryption.
- Keep encryption keys outside the database and source repository.
- Never log secrets, authorization headers, or raw provider request credentials.
- Enforce per-user provider ownership and usage limits.
- Display applicable pricing and require an approved billing model before enabling paid services.
- Do not send local-only data to a cloud provider without user authorization.

## 6. Android actions

Keep a small, closed set of actions that only the user can start.

Action classes:

1. Read-only actions.
2. Reversible local actions.
3. Sensitive or externally consequential actions.

Sensitive actions require explicit confirmation that describes the operation and its target. The model's request alone is not authorization.

The MVP excludes unrestricted shell commands, arbitrary generated code execution, broad file access, and self-modifying code.

## 7. Network and backend

- Require HTTPS for API traffic.
- Authenticate real-time voice transports.
- Use short-lived, revocable sessions.
- Enforce tenant isolation on every user-owned resource.
- Validate input sizes, schemas, origins, and authorization.
- Apply rate limits and bounded execution.
- Keep audit events free of raw credentials and unnecessary private content.

## 8. Testing requirements

- Verify permission-denied and permission-revoked behavior.
- Verify microphone capture stops when a session ends.
- Verify no raw audio is persisted by default.
- Test memory isolation, export, and deletion.
- Test provider credential encryption and ownership.
- Test action confirmation bypass attempts.
- Test unauthorized cross-account access.
- Test logging and error responses for secret leakage.

## 9. Release gates

Before release, document:

- Data inventory and purposes.
- Retention and deletion periods.
- Cloud provider data handling.
- Memory synchronization behavior.
- Voice provider retention behavior.
- Android permission rationale.
- Incident response and account recovery.

Production deployment and public distribution require separate owner approval.

## Authentication and PostgreSQL

- Avenelle treats email addresses as case-insensitive identifiers. Registration returns the same HTTP 204 for a new or existing address. Login requires the password and returns the same HTTP 401 for unknown email addresses and incorrect passwords. Account recovery and email ownership verification are future capabilities. An email address is currently a sign-in identifier and does not prove mailbox ownership.
- Passwords have a 15 to 128 character length range and are stored as salted Argon2id hashes. Access tokens use 32 random bytes. PostgreSQL stores only a SHA-256 digest and expiration. Tokens expire after 15 minutes by default. Logout immediately removes the session corresponding to the presented token. The current account comes from the authenticated session. Client-supplied account identifiers cannot select a different account.
- Login allows 30 attempts per client IP and 10 per normalized email per minute. Registration allows 10 per IP and 5 per email per minute. PostgreSQL updates counters atomically and stores the keys as HMAC digests. All API instances must share the same `AVENELLE_RATE_LIMIT_SECRET`. Successful logins and auth attempts opportunistically remove expired session and rate limit rows respectively.
- Run the public API behind an HTTPS ingress with request size limits. Disable query, header, and request-body logging at ingress, and disable Uvicorn access logs. Use `--no-proxy-headers` for direct access, or configure `--forwarded-allow-ips` with the exact trusted ingress addresses and have the ingress replace incoming forwarded headers. Rate limits use the trusted ASGI client address.
- Set `AVENELLE_ENV=production` and supply the PostgreSQL URL and rate-limit secret through managed environment injection. Production database connections require hostname-verified TLS and a trusted CA bundle configured with `AVENELLE_DB_SSL_ROOT_CERT`. Database connectivity and request failures use redacted HTTP and log messages.
- Run Alembic with a dedicated schema owner. Give the runtime role schema usage, account `SELECT` and `INSERT` plus `UPDATE` on the `address` column only (migration 0008), session `SELECT`, `INSERT` and `DELETE`, remembered-device (`device_sessions`, migration 0010) `SELECT`, `INSERT`, `UPDATE` and `DELETE`, rate-limit `SELECT`, `INSERT`, `UPDATE` and `DELETE`, and `SELECT` on `alembic_version`. Apply these grants after migrations; `python -m avenelle.runtime_grants ROLE` applies the full list, which the runtime-role test also uses ([Oracle deployment](../operations/oracle-deployment.md)). Keep schema ownership, migration credentials, and database administration privileges out of the runtime configuration. Test rollback on disposable data because downgrade to base drops the authentication tables.

## Chat and inference

- Email ownership verification and account recovery are public registration release blockers. The API refuses registration under production configuration.
- The API derives chat ownership from the bearer session. It authorizes history and cancellation through the owning conversation and rechecks the session and generation while streaming. The Android app stores its access credential in memory and uses HTTPS for release endpoints.
- The mock adapter runs in Avenelle's backend without provider credentials. The mobile client uses the mock model until the user chooses a cloud model, and shows which one is active. Cloud routing requires explicit permission on each request, and the active policy allows zero spending.
- Treat messages and model output as untrusted text. Display responses as text and omit them from request logs. The chat API provides no execution or action tools.
- Keep one active generation per account and cap reservations at 50 per UTC day. A cancelled or failed generation still consumes its reservation. Usage counts characters, including context and any streamed partial output available at finalization. Completed replies and submitted messages remain in owned history. Partial assistant replies stay out of durable history.
- In addition to the authentication grants, give the runtime role `SELECT, INSERT, UPDATE` on `conversations` and `generations`, and `SELECT, INSERT` on `messages`. Apply these grants after migration 0002.

## Provider credentials and cloud text

Three inference paths are active: the mock provider (the default), the opt-in Gemini free tier ([ADR 0010](../adr/0010-owner-attested-gemini-free-tier.md)), and an opt-in Groq backup ([ADR 0012](../adr/0012-groq-backup-provider.md)). Nothing goes to Google or Groq until the user stores an eligible key and turns Gemini on.

| Data | Gemini | Groq |
|---|---|---|
| Typed messages and voice transcripts | When Gemini is on | Only if the backup is also on and Gemini is busy |
| Recent history of the same conversation, including earlier voice and mock turns | Sent with each message | Same as above |
| Tone and form-of-address preference | Sent with each message | Same as above |
| Saved memories | Only if **Share saved memories with Gemini** is also on: at most two relevant, approved, synced records per message | Receives the same records when it answers |
| Device-only notes, unapproved memory proposals | Never | Never |
| Voice recordings | Never | Never |

Google may use free-tier content to improve its products. Groq's own terms apply to text it receives. The cloud, backup and memory-sharing choices are off by default. A remembered device keeps them across app restarts, and signing out clears them ([ADR 0013](../adr/0013-remembered-devices.md), [ADR 0014](../adr/0014-cloud-voice-and-memory.md)).

Credential status omits secrets, and optional credential writes use account-owned encrypted storage. See the [provider credential policy](provider-credentials.md). Speech recognition and playback remain on-device.

## Conversational voice

Starting the disclosed mode authorizes automatic text submission of each final utterance. Audio stays on the device. The transcript goes to the Avenelle backend and, when Gemini is on, to the cloud model under the rules above. The lease is tied to the account, login and conversation, expires within five minutes and is revoked when the login is removed. Stop and backgrounding release local audio. The app pauses after a transport error. Submitted transcripts follow ordinary account-owned chat retention.

Migration 0004 requires the runtime role to have `SELECT, INSERT, UPDATE, DELETE` on `voice_sessions`. The table holds identifiers and expiry metadata. Future audio transmission needs a separate audio capability grant, price validation and privacy approval.

## Memory controls

Device and cloud memory have distinct opt-in settings. Android device-only notes never enter the cloud outbox or a model prompt. The backend applies account ownership, retention, and per-conversation controls before adding memories to a model's context. Sync alone does not share memories with a cloud model: that needs the separate **Share saved memories with Gemini** choice ([ADR 0014](../adr/0014-cloud-voice-and-memory.md)). See the [memory and retention policy](memory-and-data-retention.md).

## Animated avatar

The portrait receives presentation states and approximate playback activity from the existing voice bridge. Its assets and rendering stay on the device and introduce no camera, microphone, network, or storage permissions. The avatar does not receive recordings, transcripts, memory records, account identifiers, or provider credentials. Visibility and motion preferences only control the portrait.
