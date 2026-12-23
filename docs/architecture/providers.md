# Text inference providers

Verified against vendor documentation on 2026-12-09. Actual availability depends on the model, account, region, endpoint and terms. Arabic and English quality, including Palestinian Arabic phrasing, still need a representative evaluation before activation.

| Provider | Standard text and context | Free eligibility and quota | Auth, privacy, cancellation and voice |
|---|---|---|---|
| Google Gemini | The API provides streaming text and an OpenAI-compatible chat endpoint. Gemini 3.1 Flash-Lite is a multilingual candidate with a documented 1,048,576-token input and 65,536-token output limit. Avenelle applies much smaller limits. | The pricing table identifies individual free text operations. Quotas are per project and vary by model and tier. A paid project, cached content, or a separate feature can change cost. A model catalog response supplies capabilities and limits only. | API key. Free-tier content handling can include product improvement subject to regional and terms exceptions. Closing the HTTP stream ends Avenelle's request. The reviewed docs do not establish a universal upstream quota-refund guarantee. Live API is a separate API and requires a separate review. |
| OpenRouter | OpenAI-compatible streamed chat. Context and multilingual behavior are model-specific and inspected through model metadata. Use exact model IDs and evaluate both languages against the chosen upstream endpoint. | Reviewed free variants require no credits and have variable availability. Documented baseline is 20 requests/minute and 50/day without a qualifying credit purchase. Promotional allowances and $0 variants requiring a funded account are outside this policy. | Bearer API key. Provider retention and routing matter. Pin the endpoint, disable fallback, require zero data retention and deny data collection. OpenRouter documents client abort and notes that cancellation effectiveness depends on the upstream. Audio has independent model and pricing rules. |
| Groq | OpenAI-compatible streaming chat. The published Qwen3.8-27B entry lists 131,072 context and 16,384 completion tokens. Test both languages before selection. | Developer plan limits are per organization/model and expressed as request/token windows. Groq also publishes paid prices and a separate spending-limit mechanism. Avenelle has no reviewed proof that a particular key cannot cross into billable usage. | Bearer API key. Groq documents inference retention exceptions for service reliability and abuse and separate data controls. HTTP close alone cannot establish upstream billing behavior. Speech endpoints are separate. |
| Cloudflare Workers AI | REST or Workers binding, with streaming for compatible text models. Check context and language support against each model. | Workers Free has a 10,000-neuron daily allocation. Workers Paid can bill over that allocation, paid-method-only models exist, and AI Gateway credits have separate rules. Avenelle has no approved plan-verification path. | Account ID plus scoped API token for REST. Cloudflare documents no training on inputs and outputs, and retention exceptions for stateful operations, safety, security and legal obligations. Review service terms and model licenses. Abort closes the application stream. Separate speech, audio and any live features require independent authorization and eligibility. |

## Selection and availability

Gemini and OpenRouter have fixed-origin text adapters and model catalog parsers. The app registers the mock provider and, per request, the owner-attested Gemini free-tier route described in [ADR 0010](../adr/0010-owner-attested-gemini-free-tier.md). OpenRouter remains disabled. An adapter can produce a stream through the existing inference contract in mock transport tests. An operator policy that verifies plan and pricing, refreshes evidence, confirms credential ownership and privacy, and authorizes sending user text is required before registering any real route.

Gemini's catalog does not prove a free project. Google API key ownership and the project billing state must be independently verified using an approved Google authorization flow. OpenRouter requires fresh proof for the exact model, credential revision and endpoint. The catalog must report explicit zero prices, a free variant, and text input/output. The request pins an upstream, disallows provider fallback, excludes optional plugins, and caps prompt, completion and per-request prices at zero.

The parser normalizes bounded SSE frames to text deltas and treats truncation, vendor errors, redirects and malformed events as failures. The adapter only retries once when a connection was never established. It never changes providers and it will not retry after a response opens. Cancel or timeout closes the HTTP response. The existing Avenelle chat reservation applies per-account quota, character-based accounting and the database zero-cost constraint. The Android status page exposes the mock limit and omits unverified vendor quotas. A vendor token ledger would need verified usage semantics before live rollout.

## Failures and retry

Provider overload (HTTP 503 or a connection failure), rate limits (402 or 429) and timeouts that happen before any text arrives end the stream with the `provider_busy` error. Other failures, and any failure after text has streamed, end with `generation_failed`; the stream deadline ends with `timeout`. Raw provider errors are never returned.

A failed turn keeps the user's message. The app's Retry sends the same text with `retry: true`; the server accepts it only when the conversation's latest turn failed or timed out and its last message is that user message, then reuses the message instead of storing it again. Otherwise it returns 409.

Avenelle never switches providers on its own. The one exception is the opt-in Groq backup in [ADR 0012](../adr/0012-groq-backup-provider.md): when the user has turned it on and Gemini is busy before any text, Groq's `openai/gpt-oss-120b` answers once, the stream emits a `provider` event naming it, and the app says Groq answered.

## Persona, dialect and address

Cloud replies use one system prompt built from the request's tone and the account's address preference. Avenelle is female and refers to herself with feminine Arabic forms. Replies follow the language of the latest message. Arabic replies mirror the user's variety: a colloquial dialect such as Palestinian gets the same dialect, and Modern Standard Arabic gets Modern Standard Arabic. A short Palestinian example shows both rules.

Each account stores `address` as `unspecified`, `male` or `female` (migration 0008). It is read with `GET /v1/auth/me` and changed with `PATCH /v1/auth/me`. Male and female select second-person forms; unspecified asks the model to avoid gendered second-person forms, which it does not always manage. The preference is included in the prompt, so it reaches the selected cloud provider with the chat text. The mock provider ignores it.

## NOVA-AI review

Reviewed the private, same-owner NOVA-AI repository at [commit 88fa0aff](https://github.com/MohammedEmad333/NOVA-AI/tree/88fa0aff2179887d4af6c77c801acbd6e46fffa1). The inspected modules included `providers.py`, `discovery.py`, `free_models.py`, `google_billing.py`, `eligibility.py`, `gateway.py`, `security.py`, `turns.py`, `contracts.py`, and `main.py`. They cover explicit provider allowlists, Google OAuth project lookup and billing checks, model grants, authenticated internal gateway routing, AES-GCM owner binding, and bounded pre-output failover with quota, cooldown, usage, and sanitized errors.

The repository tree did not declare a source license. Avenelle independently implements the fixed-origin, exact-model, ownership-bound encryption and no-post-output-retry patterns. It uses direct adapters and omits NOVA-AI's gateway, OAuth code, deployed services, credential material, model allowlists and multi-provider failover.

## Official references

- Google [pricing](https://ai.google.dev/gemini-api/docs/pricing), [billing](https://ai.google.dev/gemini-api/docs/billing), [rate limits](https://ai.google.dev/gemini-api/docs/rate-limits), [terms](https://ai.google.dev/gemini-api/terms), [available regions](https://ai.google.dev/gemini-api/docs/available-regions), [OpenAI compatibility](https://ai.google.dev/gemini-api/docs/openai), [Flash-Lite](https://ai.google.dev/gemini-api/docs/models/gemini-3.1-flash-lite), and [Live API](https://ai.google.dev/gemini-api/docs/live).
- OpenRouter [free models](https://openrouter.ai/collections/free-models/), [provider routing](https://openrouter.ai/docs/guides/routing/provider-selection), [streaming](https://openrouter.ai/docs/api/reference/streaming), [data collection](https://openrouter.ai/docs/guides/privacy/data-collection), and [terms](https://openrouter.ai/terms).
- Groq [models](https://console.groq.com/docs/models), [rate limits](https://console.groq.com/docs/rate-limits), [spending limits](https://console.groq.com/docs/spend-limits), [data controls](https://console.groq.com/docs/your-data), and [terms](https://groq.com/terms-of-use).
- Cloudflare [pricing](https://developers.cloudflare.com/workers-ai/platform/pricing/), [REST API](https://developers.cloudflare.com/workers-ai/get-started/rest-api/), [models](https://developers.cloudflare.com/workers-ai/models/), [data usage](https://developers.cloudflare.com/workers-ai/platform/data-usage/), and [service terms](https://www.cloudflare.com/service-specific-terms-application-services/).

## Native voice eligibility

Voice-conversation turns accept only the mock text target. The PCM transport boundary has an in-memory mock. Google Gemini Live, OpenAI Realtime and other audio providers require separate proof for audio pricing, eligibility, retention and credentials, even when a text route qualifies. See the [dated voice comparison](voice.md#mode-comparison) and [ADR 0006](../adr/0006-realtime-voice-sessions.md).

## Memory context

Bounded approved synced memories may augment the model's context in an opted-in conversation: the mock provider's, or a cloud model's when the owner has also turned on **Share saved memories with Gemini** ([ADR 0014](../adr/0014-cloud-voice-and-memory.md)). For cloud models they are appended to the system prompt as data. Device-only records and unapproved proposals remain outside provider requests. Voice transcripts use the chosen cloud model like typed turns. See [memory architecture](memory.md).
