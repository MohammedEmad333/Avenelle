# ADR 0007 — Encrypted memory and synchronization

**Date:** 2026-12-09  
**Status:** Accepted

## Context

Conversation history is not a memory profile. Users need to inspect, correct and delete durable facts. An offline Android device must be able to retain its own notes without transmitting them. Synchronizing an account introduces new encryption, consistency and backup responsibilities.

## Decision

Memory and cloud sync have separate disabled defaults. Android stores an account-scoped encrypted snapshot and outbox using Android Keystore AES-256-GCM and an atomic, non-backup app file. Local-only records are outside the sync protocol. Reauthentication links the device store to the same account after app restart.

PostgreSQL stores opted-in memory content encrypted with a separate server key, with account ID, stable ID and revision bound as authenticated data. Cloud memory is server-decryptable. Explicit user-authored records are approved on creation. Curated mock proposals are pending until approved and can be edited or rejected. Sources and timestamps remain visible.

Incremental pull uses an account epoch and ordered revisions. Each write names a stable ID, expected revision and operation ID. Mismatches fail rather than overwrite. Android preserves a conflicting edit as a new local-only record when there is room. Deletion removes ciphertext and leaves a tombstone. Clear-cloud rotates the epoch and physically deletes records and the operation ledger. The client drops older-epoch operations.

Only approved relevant cloud memories may enter a bounded, untrusted reference block for the mock text adapter, after both cloud controls and conversation retrieval are enabled. The selected local-only notes are never part of this process.

## Alternatives and consequences

- PostgreSQL full-text search would require searchable terms or a separate index that leaks content information. A bounded per-account decrypt-and-match pass preserves encrypted content and avoids embeddings. Arabic stemming and semantic ranking are deferred.
- End-to-end encrypted sync would deny the backend access to memory plaintext and protect against a compromised server. It would require key enrollment, recovery and device-side retrieval. Revisit before any claim of end-to-end encryption.
- Last-write-wins timestamps could silently overwrite offline edits. Revisions and explicit conflicts require UI feedback and retain tombstone metadata.
- An always-on provider extractor would increase costs and collect unnecessary personal information. Deterministic, user-invoked proposal cues avoid both.

## References

- [Memory architecture](../architecture/memory.md)
- [Memory and data retention](../security/memory-and-data-retention.md)
- [ADR 0002](0002-postgresql-authentication.md)
- [ADR 0005](0005-provider-eligibility-and-credentials.md)
