# ADR 0013 — Remembered devices with rotating refresh tokens

**Date:** 2026-12-23
**Status:** Proposed

## Context

Access sessions last at most 15 minutes (ADR 0002), and the Android app kept its token only in memory. The owner had to type the password after every app start, after every reinstall, and whenever a session expired during use. ADR 0002 left refresh sessions as a separate product decision; the owner asked to stay signed in.

## Decision

- `POST /v1/auth/login` accepts `remember_device: true` and then also returns a `refresh_token`: 32 random bytes, stored on the server only as a SHA-256 digest in `device_sessions`. The Android app always asks for it.
- `POST /v1/auth/refresh` trades the device token for a new access token and a new device token. The old device token stops working, and only the device's newest access token stays valid.
- A replaced device token presented again means two parties hold the device's tokens. The server deletes the device session and, through the foreign key, all of its access sessions. Both holders must sign in with the password.
- A remembered device expires after 30 days without a refresh and 180 days after sign-in, whichever comes first. Signing out deletes it. Deleting the account deletes all of its devices.
- The app keeps the device token, the chosen chat model and the backup model in the existing Keystore-encrypted store (`noBackupFilesDir`, a key per store, app backups disabled). It never stores the access token or the password.
- At start-up the app restores the session before showing the sign-in form. On a 401 during use it renews once and retries the request. Only one renewal runs at a time, because two renewals with the same token would look like reuse.

## Alternatives considered

- **Longer access sessions:** simpler, but a leaked token would stay valid for days and could not be told apart from normal use.
- **Storing the password on the device:** rejected; it would expose the password itself, not a revocable token.
- **A grace period for reused tokens:** it would survive a lost refresh response, but would also let a copied token work for that window.

## Consequences and risks

- Someone who unlocks the phone and opens the app is signed in. The phone's screen lock is the protection. A biometric gate could be added later.
- If the refresh response is lost after the server rotated the token, the next start presents the old token and the device is signed out. The user signs in again; no data is lost.
- An extra `SELECT ... FOR UPDATE` and update per refresh, at most once per access session.
- A password change, account recovery and "sign out everywhere" do not exist yet; when they are added they should delete the account's device sessions.

## References

- [ADR 0002](0002-postgresql-authentication.md)
- [OWASP Session Management Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Session_Management_Cheat_Sheet.html)
- [OAuth 2.0 Security Best Current Practice, refresh token rotation (RFC 9700 §4.14)](https://www.rfc-editor.org/rfc/rfc9700#section-4.14)
