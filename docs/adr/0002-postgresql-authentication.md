# ADR 0002 — PostgreSQL and revocable authentication sessions

**Date:** 2026-12-09
**Status:** Accepted

## Context

Avenelle needs an independent account store and session lifecycle. The API must enforce account ownership, revoke sessions on logout, and share authentication rate limits across API instances. ADR 0001 selected PostgreSQL for durable application data.

## Decision

Use PostgreSQL with Alembic migrations and separate migration and runtime credentials. Store passwords with Argon2id. Issue opaque, randomly generated bearer tokens and store only their SHA-256 digests, account IDs, and expiry times. Resolve the owner from that server-side record on authenticated requests. Delete the record on logout. Use atomic PostgreSQL counters keyed by HMAC digests of account email and client IP for registration and login rate limits.

## Alternatives considered

- Self-contained signed JWTs would reduce database reads for authentication. Immediate revocation would still need shared state, and JWT verification would add signing key management.
- Redis would provide native expiry for rate limiting. The initial authentication volume and one-minute windows can use PostgreSQL and avoid operating a separate service.
- External identity providers could supply email verification and recovery. The milestone calls for an independent account system and can evaluate provider integration later.

## Consequences and risks

Each authenticated request needs a PostgreSQL lookup. Authentication depends on the database, and readiness reports database or schema failures. Fixed windows allow a burst across two adjacent windows, and users behind a shared IP share the IP budget. An account-email limit can temporarily affect access for that identifier. Keep rate-limit keys consistent across replicas and review thresholds with actual traffic. Email verification, account recovery, and refresh sessions are separate product decisions.

## References

- [ADR 0001](0001-android-first-hybrid-architecture.md)
- [Permissions and privacy](../security/permissions-and-privacy.md)
- [OWASP Password Storage Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html)
- [OWASP Session Management Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Session_Management_Cheat_Sheet.html)
