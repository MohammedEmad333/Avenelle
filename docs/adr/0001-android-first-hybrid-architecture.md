# ADR 0001: Android-First Hybrid AI Architecture

- **Date:** 2026-12-09
- **Status:** Accepted
- **Decision owners:** Avenelle project owner

## Context

Avenelle is an independent Android-first AI companion and personal assistant. It must support text conversations, push-to-talk, spoken responses, real-time voice, user-controlled memory, a 2D animated assistant, and carefully permissioned Android integrations.

The architecture should combine cloud intelligence with selected on-device capabilities while keeping NOVA-AI's runtime services, database, credentials, and deployment separate.

Existing repositories may provide reusable patterns, but any code reuse requires ownership, license, dependency, and security review.

## Decision

1. Build the Android application with Flutter and use Kotlin for native Android integrations when required.
2. Build an independent FastAPI backend.
3. Use PostgreSQL for durable application data.
4. Introduce Redis only for short-lived coordination and rate limiting where needed.
5. Use interchangeable cloud and on-device AI provider adapters.
6. Use SSE for incremental text responses.
7. Use a replaceable WebSocket or WebRTC adapter for real-time voice.
8. Use encrypted local memory caching and an independently authorized cloud memory store.
9. Begin with a 2D animated assistant.
10. Require explicit authorization and confirmation for sensitive Android actions.
11. Keep inference credentials outside the Android application binary.
12. Exclude unrestricted shell execution, arbitrary model-generated code execution, and self-modifying application code from the MVP.

## Rationale

This approach preserves an independent product lifecycle while reusing proven implementation patterns from the owner's repositories. Flutter supports rapid Android UI development, Kotlin remains available for native platform features, and FastAPI provides a replaceable service boundary for inference, memory, and actions.

The hybrid model avoids making basic selected capabilities entirely dependent on connectivity without assuming that a phone can run every advanced model locally.

## Alternatives considered

### Native Kotlin-only application

Advantages:
- Direct Android integration.
- Native platform APIs and lifecycle control.

Disadvantages:
- Less reuse of existing Flutter implementation patterns.
- Separate UI and domain implementation effort.

### Reuse NOVA-AI backend directly

Rejected because it would couple two independent products, databases, credentials, deployment lifecycles, and security boundaries.

### Cloud-only AI

Rejected as the only architecture because basic selected capabilities should remain useful during connectivity interruptions.

### Local-only AI

Rejected as the only architecture because advanced reasoning and real-time model capabilities may exceed supported Android device resources.

### Unrestricted autonomous agent

Rejected because arbitrary generated code and unrestricted device access create unacceptable security risks.

## Consequences and trade-offs

Positive:
- Independent product lifecycle and security boundaries.
- Replaceable AI providers.
- Offline flexibility for selected capabilities.
- Reusable Flutter and Kotlin integration patterns.
- Explicit privacy and action-permission boundaries.

Trade-offs:
- Maintaining mobile and backend systems.
- More complex real-time voice infrastructure.
- Memory synchronization and conflict resolution.
- Device-dependent local model performance.
- Additional cost, privacy, and provider-eligibility work for cloud inference.

## Risks

- Provider pricing, availability, and policies can change.
- Real-time voice may require additional infrastructure and paid services.
- Android background execution is subject to platform restrictions.
- Local inference performance varies by hardware and thermal conditions.
- Memory synchronization can produce stale or conflicting state.
- Reused components may introduce license or security obligations.

## Follow-up decisions

Separate ADRs may be required for:

- Cloud inference billing and credential ownership.
- On-device model runtime.
- Voice provider and streaming transport.
- Memory retention and synchronization.
- Avatar rendering technology.
- Production infrastructure, backups, and recovery.

## References

- [Architecture overview](../architecture/overview.md)
- [Repository setup](../REPOSITORY_SETUP.md)
- [Glossary](../GLOSSARY.md)
- [Permissions and privacy](../security/permissions-and-privacy.md)

Related products studied: NOVA-AI and Brahma Evo. No third-party implementation is incorporated by this ADR.
