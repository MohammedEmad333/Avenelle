# Avenelle Security Policy

## Scope

This policy covers the Avenelle source repository, Android application, backend, infrastructure, and supported integrations.

## Reporting a vulnerability

This repository is private. Report security findings directly to the repository owner through an authorized private channel. Do not publish exploit details, credentials, or sensitive user data in public issues.

Before any public release, enable GitHub private vulnerability reporting if available and publish a supported security contact.

## Security principles

- Security and privacy by design.
- Strict tenant isolation.
- Encrypted credentials and sensitive local data.
- Short-lived, revocable sessions.
- Least-privilege Android permissions.
- Explicit confirmation for sensitive actions.
- No unrestricted model-generated code execution.
- No raw voice retention by default.
- No secrets in source code, logs, CI artifacts, or APKs.

## Development requirements

- Review dependencies and licenses.
- Run dependency vulnerability scanning.
- Run secret scanning and Gitleaks in CI.
- Use synthetic test data.
- Review authentication, authorization, and tenant isolation.
- Validate database migrations.
- Test Android permission-denied and permission-revoked paths.
- Review all new external integrations.

## Response process

1. Assess scope and potential impact.
2. Contain affected functionality where necessary.
3. Preserve relevant evidence without collecting unnecessary private data.
4. Develop and test a corrective change.
5. Document remediation and remaining risk.
6. Notify affected users when appropriate.

## Release requirements

A release must not be considered ready without authentication and authorization verification, tenant-isolation tests, dependency and secret scanning, Android permission review, credential-protection tests, voice-privacy tests, and action-authorization tests.

No production deployment or public release is authorized by this policy alone.
