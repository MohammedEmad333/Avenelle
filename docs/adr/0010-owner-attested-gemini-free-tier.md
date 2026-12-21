# ADR 0010 — Owner-attested Gemini free-tier text route

**Date:** 2026-12-18  
**Status:** Proposed

## Context

[ADR 0005](0005-provider-eligibility-and-credentials.md) keeps runtime routing mock-only until a provider's zero cost, credential ownership and privacy can be verified. A live review on 2026-12-18 tested every free text route available to the owner:

| Route | Zero-cost proof | Privacy | Observed availability |
|---|---|---|---|
| OpenRouter `z-ai/glm-5.3:free` through Decart | Key reports free tier, zero limit and zero credits | Zero data retention, data collection denied | 10 of 12 requests rate-limited upstream; the remaining 2 spent the token budget on mandatory reasoning and returned no text |
| Z.ai `glm-4.7-flash` and `glm-4.5-flash` | Vendor lists $0 | Retention unverified | `glm-4.7-flash` 0 of 4; `glm-4.5-flash` 2 of 4 with 9–29 s to first text |
| Gemini `gemini-3.1-flash-lite` | An API key cannot show the project's billing state | Free-tier content may be used to improve Google products | 4 of 4 with 0.8–3.2 s to first text and usable English, Modern Standard Arabic and Palestinian Arabic |

The only route meeting every ADR 0005 condition is unusable in practice. Gemini is reliable but cannot prove zero cost automatically and does not meet the zero-retention preference.

## Decision

Enable one cloud text route: Gemini free-tier models on an explicit allowlist, initially `gemini-3.1-flash-lite`. On 2026-12-18 Google's pricing page listed this model's free-tier input and output as free of charge, with free-tier content used to improve Google products. Google moves a project from the free tier to paid usage only after billing is set up for it, and rate limits apply per project rather than per key.

- **Billing evidence by owner attestation.** When saving a Gemini key, the owner confirms that the key's Google project has no billing account. The attestation is stored with the credential revision. Replacing the key creates a new revision without it, and only Gemini accepts it.
- **Per-request eligibility.** Each cloud generation loads the caller's own credential and builds ADR 0005 evidence valid for five minutes. It requires the attestation (or, since [ADR 0011](0011-google-oauth-billing-verification.md), a Google check reporting no billing), an allowlisted model and the request's `allow_cloud` consent. Any missing condition returns 403 before any network request.
- **Disclosure instead of zero retention.** Android states that chat text goes to Google and that free-tier content may be used to improve Google products. Cloud use stays off until the user turns it on.
- **Scope limits.** Memory is never sent to the cloud route. Voice conversation turns stay on the mock provider. OpenRouter and other providers remain disabled.

The existing Avenelle daily generation limit, zero-cost database constraint, adapter retry rules and redacted errors apply unchanged.

## Alternatives

- **Strict OpenRouter only.** Meets every privacy condition, but most requests fail while the single zero-retention host is saturated.
- **OpenRouter with Z.ai fallback.** More replies, but Z.ai retention is unverified, latency is high, and ADR 0005 rejects automatic vendor switching.
- **Verify Gemini billing through Google OAuth.** Gives real proof, but needs an OAuth client, consent screen and Cloud Billing API access. This remains the preferred replacement for attestation.

## Consequences and risks

- An attestation is a claim, not proof. A project that gains billing could incur charges. Users must keep the key in a project without billing and should set a budget alert if billing is ever added.
- Google may use free-tier chat text to improve its products. This conflicts with the zero-retention preference and is accepted only with disclosure and opt-in.
- Google can change free-tier models, quotas or terms. The allowlist must be reviewed before adding models and when Google's pricing page changes.
- Prompting reduces but does not remove gendered Arabic forms in replies. Since migration 0008, accounts can choose male or female address, which the prompt uses instead of avoiding gendered forms (see [providers](../architecture/providers.md#persona-dialect-and-address)).

## References

- [ADR 0003](0003-provider-streaming-architecture.md)
- [ADR 0005](0005-provider-eligibility-and-credentials.md)
- [Provider architecture](../architecture/providers.md)
- [Provider credential policy](../security/provider-credentials.md)
- Google Gemini API [pricing](https://aistudio.google.com/docs/pricing), [rate limits](https://aistudio.google.com/docs/rate-limits) and [terms](https://ai.google.dev/gemini-api/terms)
