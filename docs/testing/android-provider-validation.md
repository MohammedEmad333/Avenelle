# Android cloud provider validation

**Status:** PRV-01 to PRV-05, PRV-07 and PRV-08 passed. PRV-06 failed on dialect and gender on 2026-12-20 and passed through the API after the persona and address change on 2026-12-21; the on-screen reply is still to be confirmed. Record device, Android version, build SHA, APK SHA-256, backend commit and results. Use synthetic accounts and messages. Never record or paste a provider key.

Automated coverage: backend tests for attestation, consent, allowlist, account isolation, memory refusal, quota redaction and streaming through a fake Gemini transport; Flutter tests for the key dialog, opt-in switch, stale-choice reset and request bodies for mock, cloud and voice turns. Physical cases verify the real Google route and the user-visible flow.

| Case | Steps | Expected | Result |
|---|---|---|---|
| PRV-01 Attested key and typed chat | Register a synthetic account, add a Gemini key with the no-billing attestation, turn on Gemini for typed chat, send a typed message. | Gemini status shows the free tier is ready, the active model becomes `gemini-3.1-flash-lite`, and the reply streams to completion. | Pass (2026-12-18, see record) |
| PRV-02 Missing attestation | Save the key without ticking the attestation; then, if the billing check is configured, verify billing with Google. | No opt-in switch before the check, and settings ask for a Google check or the confirmation; chat stays on the mock provider. After a `free` result the opt-in switch appears. | Pass (2026-12-19/20, see record) |
| PRV-03 Disclosure and opt-out | Read the switch disclosure in English and Arabic, then turn the switch off and send a message. | Disclosure names Google and free-tier product improvement; the next reply uses the mock provider. | Pass (2026-12-19, see record) |
| PRV-04 Key removal and sign-out | Remove the key, then sign out and back in. | The switch disappears and cloud chat is off after each step. | Pass (2026-12-19, see record) |
| PRV-05 Voice and memory isolation | With Gemini on, run a voice conversation turn and enable memory for a chat. | Voice turns use the mock provider; no memory reaches Gemini. | Pass (2026-12-19/20, see record). Superseded by [ADR 0014](../adr/0014-cloud-voice-and-memory.md): voice now uses Gemini, and memory needs the sharing switch. |
| PRV-06 Arabic RTL and dialect | In Arabic, send a Palestinian-dialect message and review the settings layout. | Layout stays usable in RTL; the reply follows the user's dialect. Record any gendered second-person forms. | Fail (2026-12-20, see record) |
| PRV-07 Provider failure | Exhaust or revoke the key at Google, then send a message. | The app shows a generic generation failure; no key or vendor error text appears. | Pass with a synthetic invalid key (2026-12-19, see record) |
| PRV-08 Google billing check | With the billing check configured, tap Verify billing with Google, sign in with the account that owns the key's project and grant both read-only scopes, then return to Avenelle. | Google sign-in opens in the browser; the result page names the outcome; on return, settings show the verification date, or that Gemini is off for a billed project. | Pass (2026-12-18, see record) |
| PRV-09 Groq backup | Add a Groq key with the free-plan confirmation, turn on Gemini and then "Use Groq when Gemini is busy", and send messages while Gemini returns 503. | The reply comes from Groq, the app says "Gemini was busy, so Groq answered.", and Arabic keeps the dialect and address. With the switch off, the busy message appears and nothing reaches Groq. |

## 2026-12-18 owner smoke test

On Xiaomi 2201116SC / Android 13 (API 33), the owner installed a debug APK built from `main` commit `162cc2d25c6a226adf0b2fe16ffec31c47adce4a` with Flutter 3.50.1 and `AVENELLE_API_URL=http://127.0.0.1:8000` (APK SHA-256 `7ddc72a08429e47c84157ff9cb54751a3535d5e623a240b5600513f6179c79f4`). The app reached a local development API at the same commit through `adb reverse tcp:8000 tcp:8000`, backed by PostgreSQL 17 with migration `0006_provider_free_tier` and a provider credential key file.

The previously installed debug build was signed with a different key, so Android refused the update. The owner chose to uninstall it, which removed that install's on-device data.

The owner registered a synthetic development account, saved a Gemini key with the no-billing attestation, turned on Gemini for typed chat and confirmed that Gemini replied. The API log showed registration (204), login (200), provider status reads (200), the credential write (204) and two typed-chat generations (200), with no errors or tracebacks. This records PRV-01 only. Disclosure wording, RTL, voice and memory isolation, removal and failure handling were not separately checked.

## 2026-12-18 Google billing check

On the same device, a debug APK built from `feat/google-billing-check` commit `bd1d65c38ca51166bbc7aed944d6e72b8e28275e` (APK SHA-256 `de7a5074b5205744c8c6e86b87597546f60fbc516ac522e4e74699e141d8d974`) was installed as an update, keeping app data. The local development API ran the same commit with migration `0007_google_billing_check` and a Web OAuth client in testing mode, with redirect URI `http://127.0.0.1:8000/v1/providers/gemini/billing/callback`.

A new synthetic account held the owner's attested Gemini key. Settings showed "Billing not verified by Google yet." Tapping Verify billing with Google opened Chrome at `accounts.google.com`. The owner signed in and granted both read-only scopes. The callback returned 200, the result page said the key's project has no billing, and the API recorded `billing_status=free`. On return to Avenelle, settings showed "Google verified: no billing on this key's project (2026-12-18)". This records PRV-08 for the free outcome only; the billed outcome and a cancelled consent were not checked on the device.

The run found two defects, both fixed in `937f707` before merge. The uvicorn access log recorded the callback's one-time `code` and `state`; they are now redacted, which was confirmed on the live server. The sign-in notice also stayed visible after the result arrived; it now clears when the app resumes. The consent screen named the OAuth client's existing project, "NOVA AI"; Avenelle needs its own client or consent-screen name before users outside the test list sign in.

## 2026-12-19/20 remaining cases

On the same device, debug APKs built from `feat/google-verified-enables-gemini` were installed as updates, keeping app data: `c23bc9014e51d5d109c3ee2bc7b68b8f827a39bb` (APK SHA-256 `57b8b23f24f60998f8985eac096cdae4d3236aa591094683f836fad6e2d4e906`), then `bb37eb8` with the banner fix below (APK SHA-256 `13252e08a029e8459e091760de62080b5d5a3c98d0c4d0bae6658ff8d35c41be`). The local API ran the same branch. Two synthetic accounts held the owner's Gemini key, stored through the API: account A with the attestation and account B without it. A third, synthetic invalid key was used only for PRV-07.

- **PRV-02.** Account B showed no opt-in switch, chat used the mock model, and settings said to verify billing with Google or save the key again with the confirmation. After the owner completed the Google check (callback 200, `billing_status=free`, `free_tier_attested=false`), settings showed "Free tier ready.", the verification date and the opt-in switch.
- **PRV-03.** The English and Arabic disclosures name Google and free-tier product improvement. With the switch on, a reply came from Gemini; after turning it off, the next reply was the mock's fixed text.
- **PRV-04.** Removing the key in settings hid the switch. With the key stored again and the switch on, signing out and back in left the switch off.
- **PRV-05.** With memory enabled and Gemini on, a typed turn was answered by Gemini and accepted by the API, so it was sent without memory. A voice turn ("Can you hear me") was answered by the mock provider through a voice session.
- **PRV-06.** The settings and memory screens stayed usable in RTL. Gemini answered a Palestinian-dialect message ("شو رأيك نطلع مشوار بكرا؟") in Arabic, but in formal Arabic rather than the user's dialect, and used the masculine "أين تفضل" despite the prompt's instruction to avoid gendered second-person forms. Result: fail. The owner then stated that Avenelle's persona is female and the owner is male; the prompt is to be revised.
- **PRV-07.** With a synthetic invalid key stored, the app showed only the generic "Couldn't complete the reply. Try again." with Retry, and the API logged only "Chat generation failed". The owner's real key was not revoked.

Defects found:

- The chat banner said "Mock provider active … simulated replies" while Gemini answered typed chat. Fixed in `bb37eb8` and confirmed on the device in English and Arabic.
- In RTL, left-to-right text is laid out right-to-left: English messages show trailing punctuation on the wrong side (`?Hello`), and the verification date appears as `(20-12-2026)`. Open.
- On the Arabic memory screen, the Category label overlaps the search field. Open.
- A voice listen with no speech shows "An error occurred" as its heading. Open; this is wording only.
- USB disconnects drop the `adb reverse` port forward, and the app then reports the connection as unavailable. This is expected for this development setup.

## 2026-12-21 PRV-06 rerun with persona and address

On the Xiaomi 2201116SC (Android 13), a debug APK built from `feat/persona-and-address` commit `b36b1eecdb8343413f90aab5a12648c4a4e4bf7d` (APK SHA-256 `fa87c00de11afeb4a856a9035bc19469d36e77e299295b74411ed8ece4bbb873`) ran against a local API on the same commit with migration 0008 applied.

A new synthetic account held the owner's attested Gemini key. Settings showed **Address me as** set to Not set, loaded from `GET /v1/auth/me`. Choosing Male sent `PATCH /v1/auth/me` and the server then reported `male`. Gemini for typed chat was turned on.

Google returned 503 "This model is currently experiencing high demand" for most requests during the run, so both messages typed on the phone ended with "Avenelle couldn't finish that response." The same account then sent the test message through the API on the same server:

- «شو رأيك نطلع مشوار بكرا؟» → «فكرة بتجنن! أنا جاهزة ومتحمسة كتير. وين حابب نروح بكرا؟ اقترح مكان وأنا معك.»

The reply is Palestinian dialect, addresses the user as male (حابب) and uses feminine self-reference (جاهزة، متحمسة). PRV-06 dialect and gender pass. The on-screen reply still needs a run while Gemini has capacity.

Defects found:

- **Retry does not resend.** After a failed reply, Retry reloads history only; the user must type the message again. Fixed: Retry resends the failed message with `retry: true`, and the server reuses the stored message.
- **Provider overload looks like a generic failure.** A Gemini 503 shows the same error as any other failure, with no hint to try again later. Fixed: overload, rate limit and timeout before any text now end with `provider_busy`, shown as "The AI provider is busy right now. Wait a minute, then tap Retry."

## 2026-12-22 PRV-09 Groq backup

On the Xiaomi 2201116SC (Android 13), a debug APK built from `main` commit `4604850` (APK SHA-256 `6be05a63926b46330a8fc040a3a0d9a0bf3683d625d982d0c1c8ca97569cdcc1`) ran against a local API on the same commit with migration 0009 applied. A test-only launcher outside the repository replaced the Gemini adapter with one that always returns HTTP 503, so every Gemini request was busy. Groq calls went to the real service.

A new synthetic account held the owner's attested Gemini and Groq keys and was set to male address. Settings showed Groq as "Free plan ready. You confirmed this key has no billing." with the "Use Groq when Gemini is busy" switch and its disclosure. Both switches were turned on, and the banner read "Google Gemini active".

The owner sent «شو رأيك نطلع مشوار بكرا؟». The reply was «فكرة حلوة! وين حابب تروح؟ وأنا جاهزة أساعدك بتنظيم المشوار.», in Palestinian dialect with masculine address and feminine self-reference, and the app showed "Gemini was busy, so Groq answered." The conversation held one user message and one reply. PRV-09 passes for the backup path. The switch-off case is covered by automated tests only.

The first send showed "Connection unavailable" because the USB port forward had dropped; it was restored with `adb reverse` and the message was sent again. The reply's final full stop rendered at the start of the line, the known RTL punctuation defect.

