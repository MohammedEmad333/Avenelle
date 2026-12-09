# Android memory validation

**Status:** Pending device validation. Record device, Android version, build SHA, both synthetic account IDs and results. Flutter tests use fake storage and cloud adapters. APK compilation does not test the Keystore on hardware.

| Check | Steps | Expected result | Actual |
|---|---|---|---|
| Default settings | Sign in on a clean install and open Memory. | Both controls off. No memory upload or retrieval. | Pending |
| Device-only use | Enable memory, add and edit a local note, disable networking, reopen Memory, and search by category. | Browse and edit succeed. No cloud request includes the note. | Pending |
| Restart and isolation | Restart and reauthenticate. Sign out and open Memory with another account. | Original account recovers its notes. Other account sees none. | Pending |
| Encryption | Inspect test app files and backup behavior on an approved test device. | No plaintext note or key is present in the data file or Android backup. | Pending |
| Enable sync | Turn on sync, add one note marked for sync, and tap Sync now. Inspect a second authorized device. | Only the marked note appears on the other device. | Pending |
| Interrupted sync | Disconnect after the server received a write and retry after reconnect. | No duplicate; the same operation succeeds idempotently. | Pending |
| Conflict | Edit the same record from two devices and sync both. | Latest accepted server revision wins. The rejected edit is visible as device-only if capacity allows. | Pending |
| Delete and clear | Delete from one device, then clear cloud while the second device is offline. Reconnect it. | Deletions propagate; obsolete queued writes cannot restore records. | Pending |
| Proposals | Suggest, edit, approve and reject a deterministic preference. | Pending and rejected proposals never augment generation. Source stays visible. | Pending |
| Conversation switch | Leave retrieval off, then enable on only one conversation. Test with relevant and unrelated mock turns. | Approved relevant synced memory can be selected only in the opted-in conversation. | Pending |
| Export and key loss | Export with synthetic content. Simulate missing test Keystore key and reset device storage. | Export is scoped. Key failure is explicit and destructive reset requires confirmation. | Pending |
| RTL and transport | Repeat browsing and controls in Arabic. Disable sync, then confirm no queued content sends. | Layout remains usable, and disabling sync stops device uploads. | Pending |
