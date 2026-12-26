# Avenelle

**Your AI. Your world. Your companion.**

Avenelle is an independent, Android-first hybrid AI companion and personal assistant. The product direction combines text and voice conversations, user-controlled memory, selected on-device capabilities, cloud reasoning, a 2D animated assistant, and permissioned Android integrations.

## Product principles

- Android-first experience with Flutter and Kotlin platform integrations.
- Independent FastAPI backend and data lifecycle.
- Hybrid cloud and on-device AI through replaceable adapters.
- Push-to-talk and explicitly initiated real-time voice sessions.
- User-reviewed, encrypted memory with export and deletion controls.
- Explicit authorization for sensitive Android actions.
- No unrestricted model-generated code execution.

## Technology

| Component | Technology |
|---|---|
| Android application | Flutter / Dart |
| Native Android integrations | Kotlin |
| Backend API | Python / FastAPI |
| Durable database | PostgreSQL |
| Text streaming | Server-Sent Events |
| Speech recognition and playback | On-device Android services |
| Deployment | Docker Compose |
| API contracts | OpenAPI |

The [ADRs](docs/adr/README.md) record the reasons for these choices. Native real-time audio is proposed, not implemented.

## Repository layout

- `apps/android` — Android application.
- `services/api` — independent Avenelle backend.
- `services/api/tests`, `apps/android/test` — automated tests.
- `packages/contracts` — OpenAPI contract.
- `deploy/oracle` — Docker Compose deployment, secrets and backup scripts.
- `docs` — architecture, security, glossary, setup, and ADR history.

## Documentation

- [Architecture overview](docs/architecture/overview.md)
- [Android voice interaction](docs/architecture/voice.md)
- [Server deployment](docs/operations/oracle-deployment.md)
- [Android release builds](docs/operations/android-release.md)
- [Repository setup checklist](docs/REPOSITORY_SETUP.md)
- [Glossary](docs/GLOSSARY.md)
- [Architecture Decision Records](docs/adr/README.md)
- [Permissions and privacy](docs/security/permissions-and-privacy.md)
- [Security policy](SECURITY.md)

## Development status

Avenelle is a pre-release Android app (version 0.2.0) with its own backend. `main` includes:

- **Accounts:** English and Arabic sign-in, and remembered devices with rotating refresh tokens ([ADR 0013](docs/adr/0013-remembered-devices.md)).
- **Chat:** saved conversation history and streamed replies. The simulated mock provider is the default. Free Google Gemini models are opt-in, with an optional Groq backup.
- **Voice:** push-to-talk and turn-based voice conversations using on-device speech services.
- **Memory:** optional encrypted memory with separate choices for sync and for sharing with a cloud model.
- **Actions:** permissioned app and HTTPS handoffs, private notes, and inexact reminders.
- **Avatar:** an illustrated 2D portrait that blinks, changes expression and moves its mouth during playback. A 3D character is still in production.

Paid cloud inference and native cloud audio are not enabled. Physical-device validation is in progress: some reminder, storage, lifecycle, performance, and accessibility cases remain pending.

The backend has a [server deployment](docs/operations/oracle-deployment.md) with public registration turned off, and release APKs are signed with [Avenelle's own key](docs/operations/android-release.md). There is no public release.

## Development

### Android

Use Flutter 3.50.1 and an Android SDK. The debug application ID is `com.mohammedemad333.avenelle`.

```sh
cd apps/android
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug
flutter run --dart-define=AVENELLE_API_URL=http://10.0.2.2:8000
```

Start the development backend first. The Android emulator reaches the host at `10.0.2.2`. On a USB-connected device, run `adb reverse tcp:8000 tcp:8000` and use `http://127.0.0.1:8000` in the Dart define. Release builds require an HTTPS API address. Sign up with synthetic credentials in development. Settings let you change the interface language and assistant tone, and the device remembers them. Voice settings select Arabic or English speech, an installed local voice, and playback rate and pitch. Automatic playback defaults to off. Tap the microphone to request permission and start a foreground utterance. Review the final transcript before sending.

### Backend

Use Python 3.12 and PostgreSQL 17. Create a dedicated Avenelle development database and role. In `services/api`, install the pinned dependencies and set the variables shown in `.env.example`. Load local configuration into the environment before running Alembic or Uvicorn.

```sh
cd services/api
python3.12 -m venv .venv
. .venv/bin/activate
python -m pip install -r requirements.txt
export AVENELLE_ENV=development
export AVENELLE_RATE_LIMIT_SECRET="$(openssl rand -hex 32)"
# Export AVENELLE_DATABASE_URL using the format postgresql+psycopg://USER:PASSWORD@HOST:PORT/DB.
alembic upgrade head
uvicorn avenelle.main:app --no-access-log --no-proxy-headers
```

`GET /health/live` reports process liveness. `GET /health/ready` returns HTTP 503 until PostgreSQL and the expected migration are available.

Register through `POST /v1/auth/register`, then sign in through `POST /v1/auth/login`. Pass the returned token in `Authorization: Bearer <token>` for `GET /v1/auth/me` and `POST /v1/auth/logout`. The versioned [OpenAPI snapshot](packages/contracts/openapi.json) describes fields, statuses, and rate-limit responses.

The authenticated chat API lives under `/v1/chat`. Create a conversation, then POST a message with a client-generated UUID to `/v1/chat/conversations/{conversation}/generations`. The response emits `started`, `delta`, and a terminal `done` or `error` event. Send DELETE to the generation ID to stop it. List conversations and messages to reload saved history, or read `/v1/chat/usage` for the current UTC day. The mock adapter uses zero paid services. Production configuration blocks public registration; the owner creates accounts with `python -m avenelle.create_account`.

Use a **disposable** PostgreSQL instance for integration tests. The suite applies and reverses the schema, clears test rows, and creates a temporary PostgreSQL role to exercise runtime permissions. Use the test instance administrator for this suite.

```sh
# Set AVENELLE_TEST_DATABASE_URL to the disposable database, separate from AVENELLE_DATABASE_URL.
python -m pip install -r requirements-dev.txt
ruff check .
ruff format --check .
PYTHONPATH=. pytest -q
pip-audit --disable-pip --no-deps -r requirements.txt
```

Regenerate the checked-in API contract after an intentional contract change:

```sh
PYTHONPATH=. python -c 'import json; from avenelle.main import app; print(json.dumps(app.openapi(), indent=2))' > ../../packages/contracts/openapi.json
```

Production operators use a dedicated migration role and a restricted API runtime role. See [permissions and privacy](docs/security/permissions-and-privacy.md) for TLS, proxy trust, grants, and session policy.

## Cloud models

Replies are simulated until you turn on a cloud model. To use one, the server needs `AVENELLE_PROVIDER_KEY_FILE` (see `services/api/.env.example`), and you add your own key in the app.

- **Gemini:** only allowlisted free-tier models are available. You confirm that the key's Google project has no billing, or the server checks it with Google ([ADR 0010](docs/adr/0010-owner-attested-gemini-free-tier.md), [ADR 0011](docs/adr/0011-google-oauth-billing-verification.md)). Google may use free-tier content to improve its products.
- **Groq:** an optional backup that answers only when Gemini is busy. The app shows when Groq answered ([ADR 0012](docs/adr/0012-groq-backup-provider.md)).
- **What is sent:** typed messages and voice transcripts, with the recent conversation, your tone setting and your form-of-address preference. Saved memories are sent only if you also turn on **Share saved memories with Gemini**, and then Groq can receive them when it answers. Voice recordings stay on the device ([ADR 0014](docs/adr/0014-cloud-voice-and-memory.md)).

The OpenRouter adapter is present but disabled. See the [provider architecture](docs/architecture/providers.md), [credential policy](docs/security/provider-credentials.md), and [provider checklist](docs/testing/android-provider-validation.md).

## Conversational voice

Open **Voice conversation** from the chat toolbar and read the processing disclosure before tapping Start. Android captures one utterance at a time, the transcript goes to the Avenelle server and is answered by the selected model (mock by default, or Gemini if you turned it on), and an installed local voice reads the completed reply. Mute, Interrupt and Stop control the session. Standard push-to-talk keeps its editable draft and manual Send.

Use the [voice architecture](docs/architecture/voice.md) and [physical validation checklist](docs/testing/android-voice-validation.md). CI publishes a debug APK artifact for each push to `main`. Follow the checklist's USB and development API setup.


## Android actions

Open **Actions** from the conversation drawer. Choose the permissions you want to enable and review the exact details before opening an app or website, changing a note, or scheduling a reminder. The chat composer recognizes supported Arabic and English action commands. Read-only operations and private notes work offline within an authenticated session. See the [Action Engine](docs/architecture/action-engine.md) and [debug installation and validation](docs/testing/android-action-validation.md).

## Memory

The Memory section defaults to off. Enable device memory for on-device notes, and separately opt in to sync only selected notes. Sharing synced memories with a cloud model is a third, separate choice. A server key is optional in development and required for cloud memory. See [memory architecture](docs/architecture/memory.md), [retention and encryption](docs/security/memory-and-data-retention.md), and the [Android device checklist](docs/testing/android-memory-validation.md).

## Animated assistant

Avenelle's portrait uses small bundled images of the approved character. It is available on the assistant and voice screens with a preview and appearance controls in Settings. Playback animation follows local Android TTS events with approximate mouth motion. See the [avatar architecture](docs/architecture/avatar.md), [character design](docs/design/character-identity.md), and [Android avatar validation](docs/testing/android-avatar-validation.md).
