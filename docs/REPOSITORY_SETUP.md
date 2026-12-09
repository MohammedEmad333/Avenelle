# Avenelle Repository Setup

## Repository identity

- Owner: `MohammedEmad333`
- Repository: `Avenelle`
- Visibility: Private
- Default branch: `main`
- Foundation branch: `feat/foundation-documentation`
- Product tagline: **Your AI. Your world. Your companion.**

Avenelle is an independent product. It must not depend on NOVA-AI's production backend, database, credentials, deployment, or release process.

## GitHub setup checklist

The following are desired settings, not claims that they are already enabled.

- [ ] Restrict repository access to authorized collaborators.
- [ ] Protect `main` from force pushes and deletion.
- [ ] Require pull requests for changes to `main`.
- [ ] Require successful CI checks before merging once workflows exist.
- [ ] Enable Dependabot alerts and security updates where available.
- [ ] Enable secret scanning and push protection where available.
- [ ] Add Gitleaks to CI.
- [ ] Set GitHub Actions workflow permissions to the minimum required.
- [ ] Review Actions secrets and environments before adding deployment workflows.
- [ ] Decide on a distribution license before any public distribution.

Branch protection and repository rulesets were not verifiable through the connected GitHub API during initial setup. Configure and verify them in GitHub repository settings.

## Initial repository layout

- `apps/android` — Flutter application and native Android integrations.
- `services/api` — independent FastAPI backend.
- `packages/contracts` — shared API and event contracts.
- `tests` — automated backend, mobile, integration, and security tests.
- `infrastructure` — development and deployment configuration.
- `docs` — architecture, security, glossary, setup, and ADR history.
- `.github/workflows` — CI and later release automation.

The layout is a starting convention. Adjust it when the first implementation demonstrates a better fit; document material architecture changes.

## Proposed technology foundation

- Flutter/Dart for the Android application.
- Kotlin for native Android integrations that need platform APIs.
- Python/FastAPI for the independent backend.
- PostgreSQL for durable application data.
- Redis only where short-lived coordination, rate limiting, or transient session state requires it.
- OpenAPI for HTTP contracts.
- Server-Sent Events (SSE) for incremental text responses.
- A replaceable WebSocket or WebRTC adapter for real-time voice.

Exact dependency versions and runtime choices must be selected, pinned, and tested during implementation. The proposed stack is not a substitute for a dependency review.

## Initial CI requirements

- Flutter formatting, static analysis, unit tests, and widget tests.
- Android debug build.
- Python linting, formatting, and configured type checks.
- Backend unit and integration tests.
- Database migration validation against disposable test databases.
- OpenAPI contract validation.
- Dependency vulnerability scanning.
- Secret scanning with Gitleaks.
- Mock external AI and voice providers in ordinary CI.

Live provider calls must not be required for ordinary CI.

## Reuse policy

Existing repositories owned by `MohammedEmad333` may be inspected for reusable patterns and components.

Before copying code:

1. Inspect the source implementation and its history.
2. Verify ownership and the applicable license.
3. Review dependencies and security implications.
4. Adapt the component to Avenelle's boundaries and conventions.
5. Add tests and update documentation.
6. Preserve attribution and license notices where required.

NOVA-AI remains a separate product. Reuse must not introduce a runtime dependency on NOVA-AI's production services, database, credentials, or deployment.

Brahma Evo is source-available under a restrictive personal-use license. Its architecture may be studied, but its implementation must not be copied or redistributed without separate permission.

## Initial development sequence

1. Verify repository ownership, permissions, and default branch.
2. Establish the foundation documentation and repository conventions.
3. Scaffold the Flutter application and FastAPI service.
4. Establish configuration and secrets handling.
5. Add database migrations and authentication.
6. Define and validate API and event contracts.
7. Implement text assistant conversations.
8. Add push-to-talk and spoken responses.
9. Add real-time voice through a replaceable provider adapter.
10. Add user-controlled memory and synchronization.
11. Add limited Android actions with server-side authorization and user confirmation.
12. Add the 2D avatar and animation states.
13. Complete security, privacy, device, and release testing.

## Release restrictions

- No production deployment without explicit owner authorization.
- No public release without explicit owner authorization.
- No signing secrets in source files or build artifacts.
- No real user data in development fixtures.
- No destructive database migration without verified backups and approval.
- No paid inference or voice service without an approved billing model and explicit spending controls.

## Foundation CI implementation notes

- The API job installs the pinned service requirements plus test and lint tools, then runs Ruff and pytest.
- The Android job resolves Flutter packages before formatting, analysis, tests, and a debug APK build.
- The secrets job scans repository history with Gitleaks and requires read access to pull-request metadata.
- CI uses mock-only tests; it does not require live AI provider credentials or paid services.
- The initial workflow is a starting point. Add required status checks to branch protection only after observing stable check names from successful runs.
