# ADR 0005 — Provider eligibility and credential ownership

**Date:** 2026-12-09  
**Status:** Proposed

## Context

Avenelle needs independently testable external text providers and must demonstrate that a request cannot spend money or cross account boundaries. Provider plan, model pricing and privacy claims can change independently. The mock adapter and on-device speech are already part of the accepted architecture.

## Decision

Prepare direct Gemini and OpenRouter adapters behind Avenelle's existing text-streaming contract. Models are discovered from bounded vendor catalogs. Keep runtime routing mock-only until a separate credential and privacy policy and verification mechanism are approved. The authorization contract binds fresh evidence to the owner, credential revision, provider, exact text model, and OpenRouter endpoint where applicable. Unknown pricing, expired evidence and non-text requests deny cloud inference.

Store write-only keys in PostgreSQL with AES-256-GCM and authenticated ownership binding. A dedicated secret-mounted key protects the ciphertext. Replacement changes the credential revision and revocation removes the saved row. Provider status redacts keys and does not infer vendor quota from Avenelle's own limits.

## Alternatives

- Reuse NOVA-AI's services or source. Direct adapters preserve independent operation and avoid copying code with unverified licensing.
- Offer accounts with general paid routing or funded credits. This would conflict with zero spending and add provider and modality eligibility ambiguity.
- Automatically switch upstream vendors. The first implementation selects one authorized route and preserves visible output, consent and error attribution.
- Store keys on-device. Android would then hold provider secrets and bypass server-side policy and accounting.

## Consequences and risks

Vendor metadata, terms and privacy still require regular review. Project billing and upstream policy proof are release gates and may leave candidates unavailable. Operator encryption-key rotation and approved live verification are pending. Avenelle's UI communicates mock and cloud capability separately, including disabled eligibility.

## References

- [Provider architecture and evaluation](../architecture/providers.md)
- [Provider credential policy](../security/provider-credentials.md)
- [ADR 0003](0003-provider-streaming-architecture.md)
- [ADR 0004](0004-android-voice-lifecycle.md)
