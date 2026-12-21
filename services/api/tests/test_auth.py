import hashlib
from dataclasses import replace
from datetime import timedelta
from uuid import uuid4

from fastapi.testclient import TestClient
from sqlalchemy import func, select, update

from avenelle.auth import password_hasher
from avenelle.main import app
from avenelle.schema import accounts, sessions

PASSWORD = "A synthetic passphrase for tests"


def signup(client: TestClient, email: str, password: str = PASSWORD):
    return client.post("/v1/auth/register", json={"email": email, "password": password})


def login(client: TestClient, email: str, password: str = PASSWORD, **kwargs):
    return client.post(
        "/v1/auth/login", json={"email": email, "password": password}, **kwargs
    )


def bearer(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def test_registration_and_session_lifecycle(client: TestClient) -> None:
    assert signup(client, "Account@EXAMPLE.com").status_code == 204
    assert (
        signup(client, "account@example.com", "a different test passphrase").status_code
        == 204
    )
    success = login(client, "account@example.com")
    assert success.status_code == 200
    assert success.headers["Cache-Control"] == "no-store"
    token = success.json()["access_token"]
    assert success.json()["token_type"] == "bearer"
    assert success.json()["expires_in"] == 900
    me = client.get("/v1/auth/me", headers=bearer(token))
    assert me.status_code == 200
    assert me.json()["email"] == "account@example.com"
    with app.state.engine.connect() as connection:
        (stored_hash,) = connection.execute(select(accounts.c.password_hash)).one()
        digest, expires_in = connection.execute(
            select(sessions.c.token_digest, sessions.c.expires_at - func.now())
        ).one()
    assert stored_hash.startswith("$argon2id$")
    assert password_hasher.verify(stored_hash, PASSWORD)
    assert digest == hashlib.sha256(token.encode()).digest()
    assert timedelta(minutes=14) < expires_in <= timedelta(minutes=15)
    assert client.post("/v1/auth/logout", headers=bearer(token)).status_code == 204
    for response in (
        client.get("/v1/auth/me", headers=bearer(token)),
        client.post("/v1/auth/logout", headers=bearer(token)),
    ):
        assert response.status_code == 401
        assert response.headers["WWW-Authenticate"] == "Bearer"


def test_account_and_session_ownership(client: TestClient) -> None:
    first, second = "first@example.com", "second@example.com"
    for address in (first, second):
        assert signup(client, address).status_code == 204
    first_token = login(client, first).json()["access_token"]
    second_token = login(client, second).json()["access_token"]
    other_first_token = login(client, first).json()["access_token"]
    second_account = client.get("/v1/auth/me", headers=bearer(second_token)).json()
    spoof = {"account_id": second_account["id"], "email": second}
    first_account = client.get(
        "/v1/auth/me", headers=bearer(first_token), params=spoof
    ).json()
    assert first_account["email"] == first
    assert first_account["id"] != second_account["id"]
    assert (
        client.post(
            "/v1/auth/logout", headers=bearer(first_token), json=spoof
        ).status_code
        == 204
    )
    assert (
        client.get("/v1/auth/me", headers=bearer(second_token)).json() == second_account
    )
    assert (
        client.get("/v1/auth/me", headers=bearer(other_first_token)).json()
        == first_account
    )


def test_expired_missing_and_unknown_tokens_are_denied(client: TestClient) -> None:
    assert signup(client, "expiry@example.com").status_code == 204
    token = login(client, "expiry@example.com").json()["access_token"]
    with app.state.engine.begin() as connection:
        connection.execute(
            update(sessions).values(expires_at=func.now() - timedelta(seconds=1))
        )
    expected = {"detail": "Invalid or expired session"}
    for headers in ({}, bearer("invalid"), bearer("a" * 43), bearer(token)):
        response = client.get("/v1/auth/me", headers=headers)
        assert response.status_code == 401
        assert response.json() == expected


def test_invalid_login_does_not_reveal_account_existence(client: TestClient) -> None:
    assert signup(client, "known@example.com").status_code == 204
    known = login(client, "known@example.com", "a wrong synthetic password")
    unknown = login(client, "unknown@example.com", "a wrong synthetic password")
    assert known.status_code == unknown.status_code == 401
    assert known.json() == unknown.json() == {"detail": "Invalid credentials"}


def test_validation_and_internal_errors_redact_sensitive_data(
    client: TestClient, monkeypatch, caplog
) -> None:
    secret = f"synthetic-marker-{uuid4()}"
    response = signup(client, "not-an-email", secret)
    assert response.status_code == 422
    assert response.json() == {"detail": "Invalid request"}

    def fail():
        raise RuntimeError(secret)

    monkeypatch.setattr(app.state.engine, "begin", fail)
    response = signup(client, "error@example.com", secret)
    assert response.status_code == 500
    assert response.json() == {"detail": "Internal server error"}
    assert secret not in caplog.text


def test_ip_rate_limit_ignores_untrusted_forwarded_headers(client: TestClient) -> None:
    responses = [
        client.post(
            "/v1/auth/register",
            json={"email": f"test-{index}@example.com", "password": PASSWORD},
            headers={"X-Forwarded-For": f"203.0.113.{index + 1}"},
        )
        for index in range(21)
    ]
    assert responses[0].status_code == 204
    limited = [response for response in responses if response.status_code == 429]
    assert limited
    assert all(1 <= int(response.headers["Retry-After"]) <= 60 for response in limited)


def test_account_rate_limit_applies_across_requests(client: TestClient) -> None:
    email = "rate@example.com"
    responses = [login(client, email).status_code for _ in range(21)]
    assert responses[0] == 401
    assert set(responses) == {401, 429}
    assert login(client, "other@example.com").status_code == 401


def test_auth_cache_control_uses_request_path(client: TestClient) -> None:
    response = client.get("/v1/auth/me", headers={"Host": "["})
    assert response.status_code == 401
    assert response.headers["Cache-Control"] == "no-store"


def test_public_registration_stays_disabled(client: TestClient) -> None:
    original = app.state.settings
    app.state.settings = replace(original, registration_enabled=False)
    try:
        response = signup(client, "disabled@example.com")
        assert response.status_code == 403
        assert response.json() == {"detail": "Registration disabled"}
    finally:
        app.state.settings = original


def test_account_address_is_private_validated_and_persisted(
    client: TestClient,
) -> None:
    signup(client, "address-a@example.com")
    signup(client, "address-b@example.com")
    alice = bearer(login(client, "address-a@example.com").json()["access_token"])
    bob = bearer(login(client, "address-b@example.com").json()["access_token"])
    assert client.get("/v1/auth/me", headers=alice).json()["address"] == "unspecified"

    changed = client.patch("/v1/auth/me", headers=alice, json={"address": "male"})
    assert changed.status_code == 200 and changed.json()["address"] == "male"
    assert client.get("/v1/auth/me", headers=alice).json()["address"] == "male"
    assert client.get("/v1/auth/me", headers=bob).json()["address"] == "unspecified"

    for bad in ({"address": "other"}, {"address": "male", "email": "x@example.com"}):
        assert client.patch("/v1/auth/me", headers=alice, json=bad).status_code == 422
    assert client.patch("/v1/auth/me", json={"address": "female"}).status_code == 401
    with app.state.engine.connect() as connection:
        email = connection.scalar(
            select(accounts.c.email).where(accounts.c.address == "male")
        )
    assert email == "address-a@example.com"
