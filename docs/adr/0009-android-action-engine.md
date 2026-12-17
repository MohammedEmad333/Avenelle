# ADR 0009 — Controlled Android action execution

**Date:** 2026-12-10  
**Status:** Accepted

Accepted on 2026-12-12 with the merge of the integrated avatar and Android Action Engine build.

## Context

Avenelle needs useful Android actions without giving an AI provider access to platform capabilities. It also needs account boundaries and truthful outcomes when the device API cannot prove completion.

## Decision

Declare a closed capability registry with typed input, output, risk, permission, timeout, availability and confirmation. Keep planning, permission, review, execution and audit separate. Read-only operations run after capability consent. Writes and Android handoffs require review. Deleting a note is a sensitive local operation. The Android screen grants a short-lived, single-use authorization for the exact in-memory proposal. Validate assistant-proposed handoffs on the authenticated server and confirm on Android. Keep local notes and reminder labels outside memory and backend requests.

Use immutable Android launcher and reminder ports over a constrained platform channel. Keep encrypted account-owned notes, decisions and history. Retain only minimal scheduler metadata for boot recovery. Treat unknown external outcomes as uncertain and retry only with fresh approval.

## Alternatives and trade-offs

Provider tool-call execution would require a hardened provider contract and independent tool routing. The first-party command planner bounds the MVP and asks the user for missing inputs. A server approval database would support cross-device grants but would add remote state and reduce offline availability. Local grants expire on session, lifecycle and process boundaries. Inexact alarms avoid exact-alarm privileges and can deliver late.

Reference review found a fixed provider registry in NOVA-AI, unique scheduling and explicit recovery in MIT-licensed NOVADownloader, and scoped launcher visibility in AdBlocker. The implementation uses original code and the existing Avenelle storage conventions. It incorporates no external repository source or runtime dependency.

## References

- [Action architecture](../architecture/action-engine.md)
- [Action authorization](../security/action-authorization.md)
- [Android validation](../testing/android-action-validation.md)
- [ADR 0007](0007-encrypted-memory-and-synchronization.md)
