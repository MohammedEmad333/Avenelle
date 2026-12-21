import json
from base64 import urlsafe_b64encode
from hashlib import sha256
from secrets import token_bytes
from urllib.parse import parse_qs, urlsplit
from uuid import uuid4

import httpx2
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select, update

from avenelle.google_billing import (
    CALLBACK_PATH,
    SCOPES,
    GoogleOAuthSettings,
    state_digest,
)
from avenelle.main import app
from avenelle.provider_adapters import DEFAULT_GEMINI_MODEL, TextAdapter
from avenelle.provider_credentials import CredentialVault
from avenelle.schema import google_billing_checks

KEY = "synthetic-gemini-billing-key"
SETTINGS = GoogleOAuthSettings(
    "synthetic.apps.googleusercontent.com",
    "synthetic-client-secret",
    "http://127.0.0.1:8000" + CALLBACK_PATH,
)


def sign_in(client: TestClient, name: str) -> dict[str, str]:
    credentials = {"email": f"{name}-{uuid4()}@example.com", "password": "x" * 16}
    assert client.post("/v1/auth/register", json=credentials).status_code == 204
    token = client.post("/v1/auth/login", json=credentials).json()["access_token"]
    return {"Authorization": f"Bearer {token}"}


def gemini(client, headers) -> dict:
    return next(
        row
        for row in client.get("/v1/providers", headers=headers).json()
        if row["id"] == "gemini"
    )


class FakeGoogle:
    def __init__(self, billing: dict | None = None, scope: str | None = None):
        self.billing = billing or {
            "name": "projects/avenelle-dev/billingInfo",
            "projectId": "avenelle-dev",
            "billingEnabled": False,
        }
        self.scope = " ".join(SCOPES) if scope is None else scope
        self.verifier = None
        self.calls: list[str] = []

    def __call__(self, request: httpx2.Request) -> httpx2.Response:
        url = str(request.url)
        self.calls.append(url.split("?")[0])
        if url == "https://oauth2.googleapis.com/token":
            form = parse_qs(request.content.decode())
            assert form["code"] == ["synthetic-code"]
            assert form["client_secret"] == [SETTINGS.client_secret]
            assert form["redirect_uri"] == [SETTINGS.redirect_uri]
            self.verifier = form["code_verifier"][0]
            return httpx2.Response(
                200, json={"access_token": "synthetic-access", "scope": self.scope}
            )
        assert request.headers["Authorization"] == "Bearer synthetic-access"
        if url.startswith("https://apikeys.googleapis.com/v2/keys:lookupKey?"):
            assert parse_qs(urlsplit(url).query) == {"keyString": [KEY]}
            return httpx2.Response(
                200,
                json={
                    "parent": "projects/123456/locations/global",
                    "name": "projects/123456/locations/global/keys/abc",
                },
            )
        if url == "https://cloudbilling.googleapis.com/v1/projects/123456/billingInfo":
            return httpx2.Response(200, json=self.billing)
        return httpx2.Response(500, content=b"unexpected vendor detail")


@pytest.fixture
def billing(client, monkeypatch):
    monkeypatch.setattr(app.state, "credential_vault", CredentialVault(token_bytes(32)))
    monkeypatch.setattr(app.state, "google_oauth", SETTINGS)
    google = FakeGoogle()
    monkeypatch.setattr(
        app.state, "google_transport", httpx2.MockTransport(lambda r: google(r))
    )
    owner = sign_in(client, "owner")
    stored = {"key": KEY, "free_tier_attested": True}
    assert (
        client.put(
            "/v1/providers/gemini/credential", headers=owner, json=stored
        ).status_code
        == 204
    )
    return owner, google


def start(client, headers) -> tuple[str, dict]:
    response = client.post("/v1/providers/gemini/billing/checks", headers=headers)
    assert response.status_code == 201
    body = response.json()
    query = parse_qs(urlsplit(body["authorization_url"]).query)
    return query["state"][0], query


def finish(client, state, **params):
    return client.get(CALLBACK_PATH, params={"state": state} | params)


def test_start_requires_configuration_and_a_stored_key(client, monkeypatch):
    owner = sign_in(client, "start")
    path = "/v1/providers/gemini/billing/checks"
    assert client.post(path, headers=owner).status_code == 503
    monkeypatch.setattr(app.state, "credential_vault", CredentialVault(token_bytes(32)))
    monkeypatch.setattr(app.state, "google_oauth", SETTINGS)
    assert client.post(path, headers=owner).status_code == 409
    assert gemini(client, owner)["billing_check_available"] is False
    stored = {"key": KEY}
    client.put("/v1/providers/gemini/credential", headers=owner, json=stored)
    assert gemini(client, owner)["billing_check_available"] is True
    assert client.post(path).status_code == 401

    state, query = start(client, owner)
    url = client.post(path, headers=owner).json()["authorization_url"]
    assert url.startswith("https://accounts.google.com/o/oauth2/v2/auth?")
    assert query["client_id"] == [SETTINGS.client_id]
    assert query["redirect_uri"] == [SETTINGS.redirect_uri]
    assert query["scope"] == [" ".join(SCOPES)]
    assert query["code_challenge_method"] == ["S256"]
    assert query["access_type"] == ["online"]
    with app.state.engine.connect() as connection:
        rows = connection.execute(select(google_billing_checks)).all()
    # Starting again replaces the earlier attempt, and only a digest is stored.
    assert len(rows) == 1
    assert rows[0].state_digest != state.encode()
    assert finish(client, state, code="synthetic-code").status_code == 400


def test_free_project_is_recorded_once(client, billing):
    owner, google = billing
    state, query = start(client, owner)
    response = finish(client, state, code="synthetic-code")
    assert response.status_code == 200
    assert "confirmed" in response.text
    assert KEY not in response.text and "synthetic" not in response.text
    assert response.headers["Content-Security-Policy"] == "default-src 'none'"
    challenge = (
        urlsafe_b64encode(sha256(google.verifier.encode()).digest())
        .decode()
        .rstrip("=")
    )
    assert query["code_challenge"] == [challenge]
    status = gemini(client, owner)
    assert status["billing_status"] == "free"
    assert status["billing_checked_at"] is not None
    assert status["eligibility"] == "available"
    assert finish(client, state, code="synthetic-code").status_code == 400
    assert len(google.calls) == 3

    # Replacing the key clears the verification.
    stored = {"key": KEY, "free_tier_attested": True}
    client.put("/v1/providers/gemini/credential", headers=owner, json=stored)
    assert gemini(client, owner)["billing_status"] is None


@pytest.mark.parametrize(
    "billing_info",
    [
        {
            "name": "projects/avenelle-dev/billingInfo",
            "projectId": "avenelle-dev",
            "billingEnabled": True,
            "billingAccountName": "billingAccounts/000000-000000-000000",
        },
        {
            "name": "projects/avenelle-dev/billingInfo",
            "projectId": "avenelle-dev",
            "billingEnabled": False,
            "billingAccountName": "billingAccounts/000000-000000-000000",
        },
    ],
)
def test_billed_project_turns_gemini_off(client, billing, billing_info):
    owner, google = billing
    google.billing = billing_info
    state, _ = start(client, owner)
    response = finish(client, state, code="synthetic-code")
    assert response.status_code == 200 and "Gemini is now off" in response.text
    status = gemini(client, owner)
    assert status["billing_status"] == "billed"
    assert status["free_tier_attested"] is False
    assert status["eligibility"] == "disabled"
    chat = client.post(
        "/v1/chat/conversations", headers=owner, json={"title": "T"}
    ).json()["id"]
    denied = client.post(
        f"/v1/chat/conversations/{chat}/generations",
        headers=owner,
        json={
            "id": str(uuid4()),
            "message": "Synthetic",
            "target": "cloud",
            "allow_cloud": True,
            "model": DEFAULT_GEMINI_MODEL,
        },
    )
    assert denied.status_code == 403


def test_google_verification_enables_an_unattested_key(client, billing, monkeypatch):
    from test_cloud_route import STREAM, events

    owner, _ = billing
    stored = {"key": KEY}
    client.put("/v1/providers/gemini/credential", headers=owner, json=stored)
    status = gemini(client, owner)
    assert status["free_tier_attested"] is False
    assert status["eligibility"] == "disabled"

    seen = []

    def handler(request):
        seen.append(request)
        return httpx2.Response(
            200, headers={"content-type": "text/event-stream"}, content=STREAM
        )

    monkeypatch.setitem(
        app.state.cloud_adapters,
        "gemini",
        TextAdapter("gemini", transport=httpx2.MockTransport(handler)),
    )
    chat = client.post(
        "/v1/chat/conversations", headers=owner, json={"title": "T"}
    ).json()["id"]
    body = {
        "message": "Synthetic",
        "target": "cloud",
        "allow_cloud": True,
        "model": DEFAULT_GEMINI_MODEL,
    }
    path = f"/v1/chat/conversations/{chat}/generations"
    denied = client.post(path, headers=owner, json={"id": str(uuid4())} | body)
    assert denied.status_code == 403 and not seen

    state, _ = start(client, owner)
    assert finish(client, state, code="synthetic-code").status_code == 200
    status = gemini(client, owner)
    assert status["billing_status"] == "free"
    assert status["free_tier_attested"] is False
    assert status["eligibility"] == "available"
    allowed = client.post(path, headers=owner, json={"id": str(uuid4())} | body)
    assert allowed.status_code == 200 and len(seen) == 1
    assert events(allowed.text)[-1][0] == "done"


def test_cancelled_expired_and_unscoped_checks_record_nothing(client, billing):
    owner, google = billing
    state, _ = start(client, owner)
    assert finish(client, state, error="access_denied").status_code == 400
    assert finish(client, state, code="synthetic-code").status_code == 400
    assert finish(client, "unknown-state", code="x").status_code == 400

    state, _ = start(client, owner)
    with app.state.engine.begin() as connection:
        connection.execute(update(google_billing_checks).values(expires_at=func.now()))
    assert finish(client, state, code="synthetic-code").status_code == 400

    google.scope = SCOPES[0]
    state, _ = start(client, owner)
    response = finish(client, state, code="synthetic-code")
    assert response.status_code == 502
    assert "unexpected" not in response.text
    assert gemini(client, owner)["billing_status"] is None
    assert google.calls == ["https://oauth2.googleapis.com/token"]


def test_key_replaced_during_check_is_not_marked(client, billing):
    owner, google = billing
    state, _ = start(client, owner)
    client.put(
        "/v1/providers/gemini/credential",
        headers=owner,
        json={"key": "another-synthetic-key", "free_tier_attested": True},
    )
    assert finish(client, state, code="synthetic-code").status_code == 502
    assert gemini(client, owner)["billing_status"] is None
    assert google.calls == []


def test_google_errors_are_redacted(client, billing):
    owner, google = billing
    google.billing = {"unexpected": "shape"}
    state, _ = start(client, owner)
    response = finish(client, state, code="synthetic-code")
    assert response.status_code == 502
    assert "shape" not in response.text
    assert gemini(client, owner)["billing_status"] is None


def test_settings_require_client_file_and_https_origin(tmp_path):
    assert GoogleOAuthSettings.from_env(None, "https://api.example.com") is None
    secret = tmp_path / "oauth"
    secret.write_text("client.apps.googleusercontent.com\nsecret\n")
    loaded = GoogleOAuthSettings.from_env(str(secret), "https://api.example.com/")
    assert loaded.redirect_uri == "https://api.example.com" + CALLBACK_PATH
    assert "secret" not in repr(loaded)
    local = GoogleOAuthSettings.from_env(str(secret), "http://127.0.0.1:8000")
    assert local.redirect_uri.startswith("http://127.0.0.1:8000/")
    for origin in ("http://api.example.com", "https://api.example.com/base"):
        with pytest.raises(RuntimeError):
            GoogleOAuthSettings.from_env(str(secret), origin)
    secret.write_text("not-a-client-id\nsecret\n")
    with pytest.raises(RuntimeError):
        GoogleOAuthSettings.from_env(str(secret), "https://api.example.com")


def test_state_digest_is_stable_and_domain_separated():
    assert state_digest("a") == state_digest("a") != state_digest("b")
    assert state_digest("a") != sha256(b"a").digest()
    assert json.dumps(SCOPES)


def test_access_log_redacts_the_callback_query():
    import logging

    from avenelle.google_billing import CALLBACK_PATH, RedactCallbackQuery

    def record(path):
        return logging.LogRecord(
            "uvicorn.access",
            logging.INFO,
            "",
            0,
            '%s - "%s %s HTTP/%s" %d',
            ("127.0.0.1:1", "GET", path, "1.1", 200),
            None,
        )

    secret = record(CALLBACK_PATH + "?state=s3cret&code=c0de")
    assert RedactCallbackQuery().filter(secret)
    assert "s3cret" not in secret.getMessage()
    assert "c0de" not in secret.getMessage()
    assert CALLBACK_PATH + "?[redacted]" in secret.getMessage()
    other = record("/v1/providers?x=1")
    RedactCallbackQuery().filter(other)
    assert "/v1/providers?x=1" in other.getMessage()
