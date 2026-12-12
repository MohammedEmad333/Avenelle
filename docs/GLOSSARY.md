# Avenelle Glossary

## Android actions

| Term | Definition |
|---|---|
| Action History | Account-owned audit records containing operation names, approval, status and outcome codes. |
| Action Proposal | An immutable capability ID and validated input prepared for user review. |
| Approval Grant | An account-scoped, single-use in-memory authorization for one immutable proposal. |
| Capability Registry | The closed set of actions and their input, output, platform, risk and permission requirements. |
| Handoff | Confirmation that Android accepted an intent to open a launcher or HTTPS destination. |
| Inexact Reminder | An Android notification scheduled for an instant that the OS may deliver later. |
| Uncertain Outcome | An execution state where the app could not verify the result and does not automatically repeat the action. |


Project terminology is listed alphabetically. Keep definitions concise and use the same terms consistently in code, APIs, UI, and documentation.

- **Access Session:** A server-side record binding a short-lived bearer token digest to an account and expiry.
- **Account:** An Avenelle identity identified by a UUID and registered with an email address and password.
- **Action Engine:** The controlled subsystem that validates, authorizes, and executes supported Android or backend actions.
- **AI Brain:** The orchestration layer responsible for conversation context, reasoning requests, planning, and tool selection. It is not an individual model.
- **Alembic:** The tool that versions and applies changes to the PostgreSQL schema.
- **Android Companion:** Avenelle's primary Android application.
- **Argon2id:** The memory-hard algorithm used to hash account passwords with a per-password salt.
- **Audio Focus:** Android coordination that allows an app to play audio and signals when it should stop or yield to another app.
- **Avatar:** The visual representation of the Avenelle assistant, including its animation and presentation states.
- **Bearer Token:** An opaque credential sent in the HTTP Authorization header. Its holder can use the corresponding access session until expiry or revocation.
- **Cloud Inference:** AI processing performed by a remote model provider.
- **Conversation:** A sequence of user and assistant messages. Conversation history is not automatically a durable memory.
- **FastAPI:** The Python web framework used for Avenelle's independent backend.
- **Generation Usage:** Request and character counts recorded with the cost in millionths of the billing currency. This milestone records zero cost.
- **Generation:** A request to produce an assistant response, with an ID, terminal status, and usage record.
- **Health Check:** A lightweight API endpoint that reports process liveness or service readiness.
- **Hybrid AI:** An architecture that combines cloud inference with selected on-device capabilities.
- **Inference:** Processing input through an AI model to produce an output.
- **Installed Voice:** An Android TTS engine voice for a specific locale. Avenelle uses voices the engine marks as local and installed.
- **Local Cache:** Encrypted application data retained temporarily on the Android device for performance or offline access.
- **Long-Term Memory:** User-approved information retained for use in later conversations or tasks.
- **MCP (Model Context Protocol):** A protocol for connecting AI applications to external tools and data sources.
- **Memory Synchronization:** The process of securely reconciling authorized local memory changes with the cloud store.
- **Mock Provider:** The built-in adapter that streams synthetic responses for development and tests.
- **Model Capability Registry:** The API catalog of model IDs, execution targets, streaming support, limits, and maximum cost.
- **On-Device Inference:** AI processing performed locally on the Android device.
- **On-Device Recognition:** Speech-to-text through the Android on-device service with an installed model. Avenelle does not fall back to the default network-capable recognizer.
- **Partial Transcript:** Interim recognition text shown during capture and replaced by the final result.
- **Provider Adapter:** A replaceable implementation that connects Avenelle to an AI, speech, or voice provider.
- **Rate Limit:** An authentication attempt budget per client address and account email in a one-minute window shared across API instances.
- **Real-Time Voice:** An explicitly initiated, bidirectional conversational audio session.
- **Routing Policy:** The rules that govern execution targets, cloud permission, capability compatibility, and allowed spend.
- **SSE (Server-Sent Events):** An HTTP streaming mechanism for delivering incremental server-to-client events, such as text deltas.
- **Tenant Isolation:** The security boundary that prevents one user's data from being accessed by another user.
- **TTS (Text-to-Speech):** Conversion of text into spoken audio.
- **Voice Session:** One foreground recognition or speech playback operation tracked by an ID and lifecycle state.
- **WebRTC:** A real-time communication technology that can carry low-latency audio and media.
- **WebSocket:** A persistent, bidirectional communication protocol suitable for interactive streaming.

## Terminology rules

- Use **Avenelle** for the product and assistant name.
- Use **AI Brain** for orchestration, not for a model provider.
- Distinguish conversation history from long-term memory.
- Distinguish local inference from cloud inference.
- Distinguish push-to-talk from real-time voice sessions.
- Do not describe a proposed or unverified capability as implemented.
- Update this glossary when new domain concepts, entities, or important technical terms are introduced.

## Provider integration

- **Credential revision** — An opaque record version that changes when an account replaces its provider key. Eligibility is bound to this value.
- **Eligibility evidence** — Time-limited proof of account, model, operation, price and privacy eligibility.
- **Provider catalog** — Model identifiers and capability metadata reported by a vendor.
- **Zero-data retention (ZDR)** — An upstream provider policy governing retention of submitted content.
- **Zero spending** — Avenelle's requirement that an operation be authorized only when all applicable costs are verified as zero.

## Conversational voice

- **Audio frame** — A bounded unit of PCM samples used by a transport.
- **Backpressure** — A full audio queue signaling that a producer must slow down or drop input.
- **Half-duplex turn-taking** — Sequential microphone capture and playback with no overlap.
- **Voice activity detection (VAD)** — Detection of speech or silence for utterance boundaries.
- **Voice lease** — An expiring record tying voice turns to an account, login and conversation.

## Memory

- **Approved memory** — An explicitly saved user note or a reviewed proposal accepted for retrieval.
- **Memory proposal** — A pending candidate that requires review before it can become active.
- **Outbox** — Encrypted local records of user-approved synchronization operations waiting to round-trip.
- **Sync cursor** — The latest ordered cloud change a device has applied.
- **Sync epoch** — The generation of one account's synchronization history, reset by cloud clear.
- **Tombstone** — A deleted record's identifier and revision that reject stale writes without retaining its text.

## Avatar

| Term | Definition |
|---|---|
| Animation Controller | Flutter controller that advances a visible portrait's animation phase and stops on interruption or loss of visibility. |
| Avatar Renderer | Replaceable local renderer that validates assets and draws the selected portrait frame. |
| Avatar State Machine | Presentation logic that maps current interaction and audio signals to a single avatar activity. |
| Expression | Neutral or cheerful visual pose selected by the interface. |
| Reduced Motion | System or user preference that disables movement while retaining static poses and textual status. |
| Speech Synchronization | Starting and stopping approximate mouth motion from the current native playback lifecycle. |
| Viseme | A visible mouth shape associated with one or more speech sounds. The prototype uses procedural movement without viseme input. |
