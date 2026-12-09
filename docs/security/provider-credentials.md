# Provider credentials and activation policy

The API is mock-only. Storing a credential does not activate discovery, provider verification, cloud inference, or billing. Repositories, APKs, logs, CI, and chat messages must contain no production credentials.

## Write-only credentials

- An authenticated account can replace its own Gemini or OpenRouter key with `PUT /v1/providers/{provider}/credential` or revoke it using `DELETE` on the same resource. The API returns 204 without a credential body. Provider status exposes only credential presence.
- The optional `AVENELLE_PROVIDER_KEY_FILE` points to a secret-mounted file containing 32 random bytes in hex. Credential writes are disabled when the file is unset. Keep the file outside the repo and DB backups and restrict its permissions to the API service. Use HTTPS for submission. The key file is independent of the authentication rate-limit secret.
- PostgreSQL holds account ID, provider, revision and AES-256-GCM ciphertext. Each write uses a random 96-bit nonce. Authenticated associated data binds the record to the owning account, its provider and its revision. Replacement atomically writes a fresh revision, which invalidates any grant bound to the previous revision. Revocation removes the row and therefore requires fresh credential verification before reuse. Vendor-side revocation is a separate action at the provider.
- After migration 0003, the application role needs `SELECT, INSERT, UPDATE, DELETE` on `provider_credentials`. Limit API body sizes at the ingress and disable body, header and query logging. This migration's rollback removes stored keys. Operator key rotation and backup/restore procedures require approval before any live credentials are stored.

## Before registering a real provider

Approve a separate credential and privacy policy. Verify the account and region under the vendor terms, the credential's ownership and plan, the exact model and text operation, vendor and upstream retention, the endpoint, and each relevant price. Bind server-issued evidence to the credential revision and model. Reject missing or stale evidence and require explicit consent before sending conversation text. Make rotation and revocation invalidate cached grants. Enforce vendor quotas and keep provider failure on the selected route. Use authorized test accounts and synthetic text to verify cancellation, price guards, and redaction before enabling real inference.

The current code supplies no public grant issuer, operator verification endpoint, or production enable flag. Mobile shows provider status without credential entry. Voice uses Android services through accepted ADR 0004. A text credential or eligibility record never allows audio, embeddings or live speech.
