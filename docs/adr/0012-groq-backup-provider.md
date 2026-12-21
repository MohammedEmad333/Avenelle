# ADR 0012 — Opt-in Groq backup when Gemini is busy

**Date:** 2026-12-21  
**Status:** Proposed

## Context

The Gemini free tier often returns HTTP 503 "high demand", which ends typed chat with `provider_busy`. The owner has a Groq key on Groq's free plan. [ADR 0005](0005-provider-eligibility-and-credentials.md) rejects automatic vendor switching so that consent and error attribution stay clear.

Groq serves OpenAI-compatible streamed chat completions. A 2026-12-21 comparison with Avenelle's persona prompt (male address, Palestinian and Modern Standard Arabic messages) chose `openai/gpt-oss-120b`. It kept the dialect, the masculine address and Avenelle's feminine self-reference, and answered in about a second. `qwen/qwen3.8-27b` drifted between dialects and `allam-2-7b` broke persona.

## Decision

Add Groq as an opt-in backup for one cloud model, not as automatic switching.

- **Owner-attested free plan.** A Groq key is stored like a Gemini key, with an attestation that the account is on the free plan with no payment method. Groq has no billing check, so the attestation is the only evidence. Migration 0009 allows `groq` credentials.
- **Explicit per-request consent.** The app sends `backup_model` only when the user turned on "Use Groq when Gemini is busy" while Gemini is on. Turning it on shows that chat text is sent to Groq and that Groq's terms apply. The server ignores the backup when the account has no eligible Groq key, and refuses a backup that is not an allowlisted free model from a different provider.
- **One switch, only for busy failures.** Groq answers only when Gemini fails with overload, rate limit or timeout before any text. Other failures, and failures after text has streamed, never switch.
- **Visible attribution.** The stream emits a `provider` event naming the backup model, the generation records that model, and the app shows "Gemini was busy, so Groq answered."
- **Reasoning stays out.** Requests set `include_reasoning: false` and `reasoning_effort: low`.

## Alternatives considered

- **No backup.** Simplest, but busy periods leave typed chat unusable.
- **Groq as the main model.** Possible through the same route, but Gemini handled dialect more consistently.
- **OpenRouter free models.** Their availability changes often, and the route needs fresh per-endpoint proof.

## Consequences

This amends ADR 0005 for one case: a second vendor, chosen and disclosed in advance by the user, may answer when the first is busy. Replies can differ in style. In the comparison, gpt-oss-120b answered a short greeting more formally and used Markdown in English despite the prompt.

## Risks

- An attestation is a claim, not proof. A Groq account that adds a payment method could be charged.
- Groq's retention and training terms have not been reviewed here; the disclosure points to Groq's terms instead.
- Groq can change free-plan models and limits. Review the allowlist when Groq's model list changes.
