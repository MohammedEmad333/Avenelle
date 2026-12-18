# Android cloud provider validation

**Status:** Initial owner smoke test passed; the remaining cases are pending. Record device, Android version, build SHA, APK SHA-256, backend commit and results. Use synthetic accounts and messages. Never record or paste a provider key.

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

## 2026-12-18 owner smoke test

On Xiaomi 2201116SC / Android 13 (API 33), the owner installed a debug APK built from `main` commit `162cc2d25c6a226adf0b2fe16ffec31c47adce4a` with Flutter 3.50.1 and `AVENELLE_API_URL=http://127.0.0.1:8000` (APK SHA-256 `7ddc72a08429e47c84157ff9cb54751a3535d5e623a240b5600513f6179c79f4`). The app reached a local development API at the same commit through `adb reverse tcp:8000 tcp:8000`, backed by PostgreSQL 17 with migration `0006_provider_free_tier` and a provider credential key file.

The previously installed debug build was signed with a different key, so Android refused the update. The owner chose to uninstall it, which removed that install's on-device data.

The owner registered a synthetic development account, saved a Gemini key with the no-billing attestation, turned on Gemini for typed chat and confirmed that Gemini replied. The API log showed registration (204), login (200), provider status reads (200), the credential write (204) and two typed-chat generations (200), with no errors or tracebacks. This records PRV-01 only. Disclosure wording, RTL, voice and memory isolation, removal and failure handling were not separately checked.
