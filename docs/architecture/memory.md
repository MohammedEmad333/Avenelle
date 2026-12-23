# Memory architecture

## Data boundaries

| Data | Lifetime and access |
|---|---|
| Conversation history | Ordinary account-owned messages, independent of memory settings. |
| Temporary context | Bounded history for one generation, without a new durable memory record. |
| Device-only memory | User-authored Android record, usable offline, outside cloud sync and server prompts. |
| Cloud memory | Account-owned approved record or pending proposal. Only opted-in records synchronize. |
| Proposal | Deterministic preference generated from a curated cue. Rejection erases the content. Approval can edit the content first. |
| Preferences | Feature, sync and conversation retrieval controls. Changing one control does not silently enable another. |

The first categories are communication, interests, project, learning, user facts and useful task context. The mock proposal port accepts predefined cues instead of scanning chats or extracting profiles. Equivalent normalized text is rejected, and at most one pending mock proposal per category is kept. Semantic contradictions and multilingual equivalence are outside the initial matcher. Users review and correct records explicitly.

## Sync

Android saves the record and pending operation together in an atomic encrypted snapshot before sending. The cloud protocol accepts one optional operation and returns up to 100 changes in increasing account revision order. A successful retry with the same operation ID and body has no second effect, including when the first response was lost. An existing operation ID with another body fails. Stop after a conflict, preserve an edited draft as device-only where possible, and reread the authoritative cloud copy. An older clear epoch is rejected and its queued changes are discarded. The app only syncs from explicit controls. It does not schedule background uploads.

Epochs reset only on destructive cloud clear. Within an epoch, item and change revisions increase monotonically. Individual delete retains metadata and rejects reuse of the stable ID. The account caps active cloud records at 100, item identities at 1,000 and operation IDs at 5,000 per epoch. A mutation request is limited to 16 KiB before JSON parsing, and one operation holds at most 300 characters of text. Proposed content initially expires after seven days. User records default to 90 days and the API allows one to 365 days.

## Retrieval

The server decrypts bounded active account records and intersects Unicode word tokens against the current question. At most two records enter the existing context budget as JSON reference data under an explicit untrusted memory role. Proposals, expired and deleted records are excluded. There is no persistent retrieval cache. Per-conversation retrieval and each request's consent flag default off. Open Memory after signing in to restore the device's saved consent. Cloud sync alone does not authorize external provider sharing: a cloud model receives the block only when the owner has also turned on **Share saved memories with Gemini**, and then inside the system prompt as data ([ADR 0014](../adr/0014-cloud-voice-and-memory.md)).

PostgreSQL full-text search offers indexed lexemes and ranking. Indexing plaintext or derived lexemes would reveal information currently absent from the database, and language stemming would require separate Arabic/English validation. A bounded decrypt-and-match pass meets this milestone's size limits. [PostgreSQL text search](https://www.postgresql.org/docs/current/textsearch-intro.html)

## Reuse review

Reviewed MohammedEmad333-owned Masari at `cd3abe7238f95267099b113e5565d3c142deb00f`, including its passphrase-based AES-GCM calendar codec and periodic background sync. Its backup/key model and unattended polling do not fit Avenelle's manual opt-in policy. A source license was not evident in the inspected tree, so no source was reused. NOVADownloader at `4c605d75b93aeece6010fc5ca5f17968c8493e77` declares MIT and shares ownership, but its storage does not supply a compatible account memory protocol. Avenelle is independent of NOVA-AI.

See [ADR 0007](../adr/0007-encrypted-memory-and-synchronization.md) and [privacy and retention](../security/memory-and-data-retention.md).

Android action notes are private records in a separate account-scoped store. They enter neither memory synchronization nor model context through the Action Engine. See [Action Engine](action-engine.md).
