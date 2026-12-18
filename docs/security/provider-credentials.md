# Provider credentials and activation policy

One cloud route is active: the owner-attested Gemini free tier from [ADR 0010](../adr/0010-owner-attested-gemini-free-tier.md). Storing any other credential does not activate discovery, provider verification, cloud inference, or billing. Repositories, APKs, logs, CI, and chat messages must contain no production credentials.

## Write-only credentials

- An authenticated account can replace its own Gemini or OpenRouter key with `PUT /v1/providers/{provider}/credential` or revoke it using `DELETE` on the same resource. The API returns 204 without a credential body. Provider status exposes only credential presence, the Gemini free-tier attestation and route availability.
- The optional `AVENELLE_PROVIDER_KEY_FILE` points to a secret-mounted file containing 32 random bytes in hex. Credential writes are disabled when the file is unset. Keep the file outside the repo and DB backups and restrict its permissions to the API service. Use HTTPS for submission. The key file is independent of the authentication rate-limit secret.
- PostgreSQL holds account ID, provider, revision and AES-256-GCM ciphertext. Each write uses a random 96-bit nonce. Authenticated associated data binds the record to the owning account, its provider and its revision. Replacement atomically writes a fresh revision, which invalidates any grant bound to the previous revision. Revocation removes the row and therefore requires fresh credential verification before reuse. Vendor-side revocation is a separate action at the provider.
- After migration 0003, the application role needs `SELECT, INSERT, UPDATE, DELETE` on `provider_credentials`. Limit API body sizes at the ingress and disable body, header and query logging. This migration's rollback removes stored keys. Operator key rotation and backup/restore procedures require approval before any live credentials are stored.

## Before registering a real provider

Approve a separate credential and privacy policy. Verify the account and region under the vendor terms, the credential's ownership and plan, the exact model and text operation, vendor and upstream retention, the endpoint, and each relevant price. Bind server-issued evidence to the credential revision and model. Reject missing or stale evidence and require explicit consent before sending conversation text. Make rotation and revocation invalidate cached grants. Enforce vendor quotas and keep provider failure on the selected route. Use authorized test accounts and synthetic text to verify cancellation, price guards, and redaction before enabling real inference.

## Gemini free-tier route

A Gemini key write may include `free_tier_attested: true`, the owner's confirmation that the key's Google project has no billing account. The flag is stored with that credential revision, is ignored for other providers, and is cleared by any replacement without it. Migration 0006 adds the column and needs no new grants. Each cloud generation loads the caller's own key and issues five-minute evidence only for an allowlisted free model, an attested revision and `allow_cloud` consent. Memory and voice conversation turns never use the route.

Mobile settings accept a Gemini key with the attestation checkbox, disclose that Google may use free-tier content to improve its products, and keep cloud chat off until the user turns it on. Signing in or out clears that choice. The code supplies no operator verification endpoint or production enable flag. Physical checks are tracked in the [provider validation record](../testing/android-provider-validation.md). Voice uses Android services through accepted ADR 0004. A text credential or eligibility record never allows audio, embeddings or live speech.

## Google billing verification

[ADR 0011](../adr/0011-google-oauth-billing-verification.md) adds an optional check. `POST /v1/providers/gemini/billing/checks` returns a Google sign-in URL for the caller's stored Gemini key. Google redirects to `/v1/providers/gemini/billing/callback`, which looks up the key's project with the API Keys API, reads its Cloud Billing information and records `free` or `billed` with the check time on that credential revision. Access tokens are discarded and no refresh token is stored. A `billed` result clears the attestation and blocks the route. Migration 0007 adds the result columns and the `google_billing_checks` table; the runtime role needs `SELECT, INSERT, UPDATE, DELETE` on that table.

Configure it with `AVENELLE_GOOGLE_OAUTH_FILE`, a secret-mounted file holding a Web OAuth client ID and secret on two lines, and `AVENELLE_PUBLIC_API_URL`, the API's public origin. Register `<origin>/v1/providers/gemini/billing/callback` as the client's redirect URI, enable the API Keys and Cloud Billing APIs in the client's project, and keep the consent screen in testing with named test users until Google verifies it. Voice uses Android services through accepted ADR 0004. A text credential or eligibility record never allows audio, embeddings or live speech.
