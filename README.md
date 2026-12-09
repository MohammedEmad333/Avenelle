# Avenelle

**Your AI. Your world. Your companion.**

Avenelle is an independent, Android-first hybrid AI companion and personal assistant. The product direction combines text and voice conversations, user-controlled memory, selected on-device capabilities, cloud reasoning, a 2D animated assistant, and permissioned Android integrations.

## Product principles

- Android-first experience with Flutter and Kotlin platform integrations.
- Independent FastAPI backend and data lifecycle.
- Hybrid cloud and on-device AI through replaceable adapters.
- Push-to-talk and explicitly initiated real-time voice sessions.
- User-reviewed, encrypted memory with export and deletion controls.
- Explicit authorization for sensitive Android actions.
- No unrestricted model-generated code execution.

## Proposed technology

| Component | Proposed technology |
|---|---|
| Android application | Flutter / Dart |
| Native Android integrations | Kotlin |
| Backend API | Python / FastAPI |
| Durable database | PostgreSQL |
| Temporary coordination | Redis, where required |
| Text streaming | Server-Sent Events |
| Real-time voice | Replaceable WebSocket / WebRTC adapter |
| API contracts | OpenAPI |

Technology selections remain subject to implementation validation and the relevant ADRs.

## Repository layout

- `apps/android` — Android application.
- `services/api` — independent Avenelle backend.
- `packages/contracts` — shared API and event contracts.
- `tests` — automated verification.
- `infrastructure` — development and deployment configuration.
- `docs` — architecture, security, glossary, setup, and ADR history.

## Documentation

- [Architecture overview](docs/architecture/overview.md)
- [Repository setup checklist](docs/REPOSITORY_SETUP.md)
- [Glossary](docs/GLOSSARY.md)
- [Architecture Decision Records](docs/adr/README.md)
- [Permissions and privacy](docs/security/permissions-and-privacy.md)
- [Security policy](SECURITY.md)

## Development status

Early development. Architecture ADR 0001 is accepted. The initial Flutter shell and FastAPI health endpoints are implemented; authentication, inference, voice, memory, and Android actions remain future work.

No production deployment, paid service activation, or public release is authorized by this status.
