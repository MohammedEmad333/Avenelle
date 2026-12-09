# ADR 0003 — Independent provider interfaces and streaming chat

**Date:** 2026-12-09
**Status:** Accepted

## Context

Avenelle needs a chat contract that supports mock inference immediately and can accommodate cloud and on-device execution. The product requires explicit cloud permission, account ownership, cancellation, and a zero-spending policy for the initial integration.

## Decision

Represent model capabilities and execution targets in a registry behind a streaming adapter protocol. Resolve the requested model and target against its capabilities and enforce policy before constructing the inference context. Register Avenelle's mock adapter for this milestone. Cloud and on-device adapters will use the same capability and policy concepts when integrated.

Keep conversation history and generation reservations in PostgreSQL. Serialize reservations per account with a transaction-scoped advisory lock so that concurrent requests share a quota. The authenticated SSE response emits incremental text and a final status. An authenticated cancellation endpoint records cancellation in PostgreSQL so a different replica can service it. Close the inference stream after cancellation, session expiry, or timeout. Commit the assistant message and completed usage together.

## Alternatives considered

- A provider-specific SDK in the Android client would speed up initial integration, but would couple the UI to model behavior and complicate credential policy.
- A WebSocket could carry text and controls over one connection. SSE and an ordinary HTTP cancellation request fit one-way text streaming. Real-time voice can use a separate transport.
- An external queue could manage workers and replay. Direct streaming with durable reservations keeps this milestone small and gives the SDK-free mock adapter enough lifecycle control.

## Consequences and risks

The API can return partial text before a terminal failure. Only completed assistant replies are persisted. A process crash can delay reservation cleanup until the deadline and may lose the corresponding partial character count. PostgreSQL checks for cancellation and revocation make this design dependent on database availability during the stream. Clients use the same generation ID only to identify a single attempt. Reusing it returns a conflict.

A future cloud adapter requires explicit provider and billing approval as well as a validated usage contract. On-device execution requires a client adapter and a separate choice of model, privacy policy, and device requirements.

## References

- [ADR 0001](0001-android-first-hybrid-architecture.md)
- [ADR 0002](0002-postgresql-authentication.md)
- [Permissions and privacy](../security/permissions-and-privacy.md)
