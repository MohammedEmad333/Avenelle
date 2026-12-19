# ADR 0011 — Google OAuth billing verification for Gemini keys

**Date:** 2026-12-18  
**Status:** Proposed

## Context

[ADR 0010](0010-owner-attested-gemini-free-tier.md) enables the Gemini free-tier route on the owner's attestation that the key's Google project has no billing account, and names OAuth verification as the preferred replacement. An API key alone cannot reveal its project's billing state.

Google exposes the needed facts through two read-only APIs. The API Keys API `keys:lookupKey` method returns the project that owns a key. The Cloud Billing API `projects/{project}/billingInfo` method returns whether billing is enabled and which billing account is linked. Both need an OAuth access token from a Google account with access to the key's project.

## Decision

Add an optional, owner-initiated Google check for the stored Gemini key.

- **Browser flow without new app dependencies.** Android asks the API to start a check and opens the returned `accounts.google.com` URL through the existing HTTPS handoff bridge. The client rejects any other host. Google redirects the browser to the API's callback.
- **Short-lived, single-use attempts.** Starting a check stores a SHA-256 digest of a random state, a PKCE verifier, the credential revision and a ten-minute expiry. The callback deletes the attempt before use, so a state cannot be replayed. Starting again replaces the account's earlier attempt.
- **Read-only scopes, no stored tokens.** The flow requests `cloud-platform.read-only` and `cloud-billing.readonly` with online access. The callback exchanges the code, looks up the key's project, reads its billing information, and discards the access token. No refresh token is requested or stored.
- **Recorded per credential revision.** The result is `free` when billing is disabled and no billing account is linked, otherwise `billed`. It is stored with the check time on the same credential revision. A replaced key clears it. A `billed` result also clears the attestation, and the route refuses billed keys even if attested again.
- **Disabled unless configured.** The operator supplies a Web OAuth client file and the API's public origin. The redirect URI is that origin plus `/v1/providers/gemini/billing/callback`. Production requires HTTPS; development allows `http://127.0.0.1` and `http://localhost`.

A `free` result enables the route on its own, so a key saved without the attestation becomes usable after a successful check. An attestation still enables the route while no check has run, and a `billed` result overrides it. Revised on 2026-12-19; before that, the attestation was always required.

## Alternatives

- **Android Google Sign-In or Credential Manager.** A native authorization flow, but it adds Play Services dependencies, an Android OAuth client per signing key and more platform code.
- **Store a refresh token and re-check periodically.** Keeps evidence fresh, but stores a long-lived Google credential. A later ADR can add this if periodic re-verification is required.
- **Call `lookupKey` over gRPC.** Avoids placing the key in a URL query, as NOVA-AI does, but adds the Google client libraries. Avenelle sends the query only to Google over TLS and never logs request URLs.

## Consequences and risks

- The check reflects billing at one point in time. Billing enabled afterwards is not detected until the owner checks again.
- Unverified OAuth apps using sensitive scopes are limited to listed test users until Google verifies the consent screen.
- The signed-in Google account needs permission to look up the key and read its project's billing information; otherwise the check fails without changing stored state.
- The API Keys and Cloud Billing APIs must be enabled in the OAuth client's project.

## References

- [ADR 0005](0005-provider-eligibility-and-credentials.md)
- [ADR 0010](0010-owner-attested-gemini-free-tier.md)
- [Provider credential policy](../security/provider-credentials.md)
- Google [API Keys API lookupKey](https://cloud.google.com/api-keys/docs/reference/rest/v2/keys/lookupKey), [Cloud Billing getBillingInfo](https://cloud.google.com/billing/docs/reference/rest/v1/projects/getBillingInfo) and [OAuth 2.0 for web server applications](https://developers.google.com/identity/protocols/oauth2/web-server)
