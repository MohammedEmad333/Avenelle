# Android cloud provider validation

**Status:** PRV-01 and PRV-08 passed; the remaining cases are pending. Record device, Android version, build SHA, APK SHA-256, backend commit and results. Use synthetic accounts and messages. Never record or paste a provider key.

Automated coverage: backend tests for attestation, consent, allowlist, account isolation, memory refusal, quota redaction and streaming through a fake Gemini transport; Flutter tests for the key dialog, opt-in switch, stale-choice reset and request bodies for mock, cloud and voice turns. Physical cases verify the real Google route and the user-visible flow.

| Case | Steps | Expected | Result |
|---|---|---|---|
| PRV-01 Attested key and typed chat | Register a synthetic account, add a Gemini key with the no-billing attestation, turn on Gemini for typed chat, send a typed message. | Gemini status shows the free tier is ready, the active model becomes `gemini-3.1-flash-lite`, and the reply streams to completion. | Pass (2026-12-18, see record) |
| PRV-02 Missing attestation | Save the key without ticking the attestation. | No opt-in switch; Gemini stays unavailable and chat stays on the mock provider. | Pending |
| PRV-03 Disclosure and opt-out | Read the switch disclosure in English and Arabic, then turn the switch off and send a message. | Disclosure names Google and free-tier product improvement; the next reply uses the mock provider. | Pending |
| PRV-04 Key removal and sign-out | Remove the key, then sign out and back in. | The switch disappears and cloud chat is off after each step. | Pending |
| PRV-05 Voice and memory isolation | With Gemini on, run a voice conversation turn and enable memory for a chat. | Voice turns use the mock provider; no memory reaches Gemini. | Pending |
| PRV-06 Arabic RTL and dialect | In Arabic, send a Palestinian-dialect message and review the settings layout. | Layout stays usable in RTL; the reply follows the user's dialect. Record any gendered second-person forms. | Pending |
| PRV-07 Provider failure | Exhaust or revoke the key at Google, then send a message. | The app shows a generic generation failure; no key or vendor error text appears. | Pending |
| PRV-08 Google billing check | With the billing check configured, tap Verify billing with Google, sign in with the account that owns the key's project and grant both read-only scopes, then return to Avenelle. | Google sign-in opens in the browser; the result page names the outcome; on return, settings show the verification date, or that Gemini is off for a billed project. | Pass (2026-12-18, see record) |

## 2026-12-18 owner smoke test

On Xiaomi 2201116SC / Android 13 (API 33), the owner installed a debug APK built from `main` commit `162cc2d25c6a226adf0b2fe16ffec31c47adce4a` with Flutter 3.50.1 and `AVENELLE_API_URL=http://127.0.0.1:8000` (APK SHA-256 `7ddc72a08429e47c84157ff9cb54751a3535d5e623a240b5600513f6179c79f4`). The app reached a local development API at the same commit through `adb reverse tcp:8000 tcp:8000`, backed by PostgreSQL 17 with migration `0006_provider_free_tier` and a provider credential key file.

The previously installed debug build was signed with a different key, so Android refused the update. The owner chose to uninstall it, which removed that install's on-device data.

The owner registered a synthetic development account, saved a Gemini key with the no-billing attestation, turned on Gemini for typed chat and confirmed that Gemini replied. The API log showed registration (204), login (200), provider status reads (200), the credential write (204) and two typed-chat generations (200), with no errors or tracebacks. This records PRV-01 only. Disclosure wording, RTL, voice and memory isolation, removal and failure handling were not separately checked.

## 2026-12-18 Google billing check

On the same device, a debug APK built from `feat/google-billing-check` commit `bd1d65c38ca51166bbc7aed944d6e72b8e28275e` (APK SHA-256 `de7a5074b5205744c8c6e86b87597546f60fbc516ac522e4e74699e141d8d974`) was installed as an update, keeping app data. The local development API ran the same commit with migration `0007_google_billing_check` and a Web OAuth client in testing mode, with redirect URI `http://127.0.0.1:8000/v1/providers/gemini/billing/callback`.

A new synthetic account held the owner's attested Gemini key. Settings showed "Billing not verified by Google yet." Tapping Verify billing with Google opened Chrome at `accounts.google.com`. The owner signed in and granted both read-only scopes. The callback returned 200, the result page said the key's project has no billing, and the API recorded `billing_status=free`. On return to Avenelle, settings showed "Google verified: no billing on this key's project (2026-12-18)". This records PRV-08 for the free outcome only; the billed outcome and a cancelled consent were not checked on the device.

The run found two defects, both fixed in `937f707` before merge. The uvicorn access log recorded the callback's one-time `code` and `state`; they are now redacted, which was confirmed on the live server. The sign-in notice also stayed visible after the result arrived; it now clears when the app resumes. The consent screen named the OAuth client's existing project, "NOVA AI"; Avenelle needs its own client or consent-screen name before users outside the test list sign in.

## 2026-12-21 PRV-06 rerun with persona and address

On the Xiaomi 2201116SC (Android 13), a debug APK built from `feat/persona-and-address` commit `b36b1eecdb8343413f90aab5a12648c4a4e4bf7d` (APK SHA-256 `fa87c00de11afeb4a856a9035bc19469d36e77e299295b74411ed8ece4bbb873`) ran against a local API on the same commit with migration 0008 applied.

A new synthetic account held the owner's attested Gemini key. Settings showed **Address me as** set to Not set, loaded from `GET /v1/auth/me`. Choosing Male sent `PATCH /v1/auth/me` and the server then reported `male`. Gemini for typed chat was turned on.

Google returned 503 "This model is currently experiencing high demand" for most requests during the run, so both messages typed on the phone ended with "Avenelle couldn't finish that response." The same account then sent the test message through the API on the same server:

- «شو رأيك نطلع مشوار بكرا؟» → «فكرة بتجنن! أنا جاهزة ومتحمسة كتير. وين حابب نروح بكرا؟ اقترح مكان وأنا معك.»

The reply is Palestinian dialect, addresses the user as male (حابب) and uses feminine self-reference (جاهزة، متحمسة). PRV-06 dialect and gender pass. The on-screen reply still needs a run while Gemini has capacity.

Defects found:

- **Retry does not resend.** After a failed reply, Retry reloads history only; the user must type the message again.
- **Provider overload looks like a generic failure.** A Gemini 503 shows the same error as any other failure, with no hint to try again later.
