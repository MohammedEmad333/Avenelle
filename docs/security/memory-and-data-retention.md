# Memory and data retention

On Android, each authenticated account has an app-private, atomic encrypted file outside backup. Android Keystore provides a per-account non-exported AES-256 key. App uninstall, device reset and key loss can render device notes unrecoverable. Sign-out clears in-memory views and account bindings. The encrypted device file remains until the user clears it. Access after a restart requires sign-in. Device-specific hardware backing and vendor backup behavior remain physical test items. [Android Keystore](https://developer.android.com/privacy-and-security/keystore) · [Android backup](https://developer.android.com/identity/data/autobackup)

The server uses AES-256-GCM with an independent secret-mounted key from `AVENELLE_MEMORY_KEY_FILE`. Content is unavailable for sync when the key is absent and authentication binds the account. The server can decrypt approved memory, so this is encryption at rest, not end-to-end encryption. Keep the key separate from database snapshots, control access to the file, and require a planned re-encryption or deliberate content deletion before changing keys. Never log memory text, access tokens or encryption keys. Restrict account routes to HTTPS outside local debug testing.

| Action | Effect |
|---|---|
| Turn memory off | Stops context retrieval and local creation. Saved values remain. |
| Turn sync off | This device sends no queued content. The server setting changes when it acknowledges the request. Other devices may already hold copies, and an in-flight transfer may finish. Reconnect and set the control again if the server update fails. |
| Delete item | Deletes a local device-only record immediately. Cloud deletion queues a revision-checked tombstone and applies when the server receives it. |
| Clear device | Deletes this device's encrypted file, key and outbox. Cloud and history remain. |
| Clear cloud | Deletes server content and invalidates earlier sync operations. Other devices observe the change at their next sync. Device-only data remains. |
| Clear all copies | Clears cloud then this device. Other devices update when they sync. Conversation history is a separate data store. |
| Export | Shows the requested account's device or cloud memory as plaintext JSON for explicit user handling. |

Expired content is excluded immediately from active reads and generation inputs. The next active account browse, sync or explicit export clears expired ciphertext. Idle-row cleanup and production backup retention need an operational policy before rollout. Historical encrypted snapshots and offline device copies may persist until backup expiry or reconnect. Existing SSE requests cannot undo context already constructed before a deletion.

Migration 0005 grants the runtime role `SELECT, INSERT, UPDATE, DELETE` on `memory_settings`, `memories` and `memory_operations` in addition to the voice and chat grants. Cloud caps, retention and source labels limit what is stored. Memories reach a cloud model only with the separate cloud memory-sharing consent of [ADR 0014](../adr/0014-cloud-voice-and-memory.md). Do not enter credentials, identifiers or sensitive personal data as memory.
