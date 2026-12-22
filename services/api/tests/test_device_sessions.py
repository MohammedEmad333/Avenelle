from fastapi.testclient import TestClient
from sqlalchemy import func, select, update

from avenelle.main import app
from avenelle.schema import device_sessions, sessions
from tests.test_auth import PASSWORD, bearer, signup


def remember(client: TestClient, email: str) -> dict:
    assert signup(client, email).status_code == 204
    response = client.post(
        "/v1/auth/login",
        json={"email": email, "password": PASSWORD, "remember_device": True},
    )
    assert response.status_code == 200
    return response.json()


def refresh(client: TestClient, token: str):
    return client.post("/v1/auth/refresh", json={"refresh_token": token})


def test_plain_login_does_not_remember_the_device(client: TestClient) -> None:
    assert signup(client, "plain@example.com").status_code == 204
    session = client.post(
        "/v1/auth/login", json={"email": "plain@example.com", "password": PASSWORD}
    ).json()
    assert session["refresh_token"] is None
    with app.state.engine.connect() as connection:
        assert connection.scalar(select(func.count()).select_from(device_sessions)) == 0


def test_refresh_rotates_tokens_and_keeps_the_account(client: TestClient) -> None:
    first = remember(client, "device@example.com")
    assert first["refresh_token"]
    response = refresh(client, first["refresh_token"])
    assert response.status_code == 200
    assert response.headers["Cache-Control"] == "no-store"
    second = response.json()
    assert second["account_id"] == first["account_id"]
    assert second["refresh_token"] not in (None, first["refresh_token"])
    assert second["access_token"] != first["access_token"]
    # Only the newest access token of the device works.
    me = client.get("/v1/auth/me", headers=bearer(second["access_token"]))
    assert me.json()["email"] == "device@example.com"
    old = client.get("/v1/auth/me", headers=bearer(first["access_token"]))
    assert old.status_code == 401
    third = refresh(client, second["refresh_token"])
    assert third.status_code == 200


def test_reusing_a_replaced_token_signs_the_device_out(client: TestClient) -> None:
    first = remember(client, "stolen@example.com")
    second = refresh(client, first["refresh_token"]).json()
    assert refresh(client, first["refresh_token"]).status_code == 401
    # The legitimate holder is signed out too, and its access token is gone.
    assert refresh(client, second["refresh_token"]).status_code == 401
    me = client.get("/v1/auth/me", headers=bearer(second["access_token"]))
    assert me.status_code == 401


def test_logout_forgets_the_device(client: TestClient) -> None:
    session = remember(client, "leaving@example.com")
    logout = client.post("/v1/auth/logout", headers=bearer(session["access_token"]))
    assert logout.status_code == 204
    assert refresh(client, session["refresh_token"]).status_code == 401


def test_idle_and_absolute_expiry_end_the_device(client: TestClient) -> None:
    idle = remember(client, "idle@example.com")
    old = remember(client, "old@example.com")
    with app.state.engine.begin() as connection:
        for email_session, column in (
            (idle, device_sessions.c.expires_at),
            (old, device_sessions.c.absolute_expires_at),
        ):
            connection.execute(
                update(device_sessions)
                .where(device_sessions.c.account_id == email_session["account_id"])
                .values({column: func.now()})
            )
    assert refresh(client, idle["refresh_token"]).status_code == 401
    assert refresh(client, old["refresh_token"]).status_code == 401
    with app.state.engine.connect() as connection:
        assert connection.scalar(select(func.count()).select_from(device_sessions)) == 0


def test_refresh_never_extends_past_the_absolute_limit(client: TestClient) -> None:
    session = remember(client, "capped@example.com")
    with app.state.engine.begin() as connection:
        connection.execute(
            update(device_sessions).values(
                absolute_expires_at=func.now() + func.make_interval(0, 0, 0, 2)
            )
        )
    assert refresh(client, session["refresh_token"]).status_code == 200
    with app.state.engine.connect() as connection:
        row = connection.execute(
            select(device_sessions.c.expires_at, device_sessions.c.absolute_expires_at)
        ).one()
    assert row.expires_at == row.absolute_expires_at


def test_refresh_input_is_validated_and_not_echoed(client: TestClient) -> None:
    for body in (
        {"refresh_token": "short"},
        {"refresh_token": "x" * 43},
    ):
        assert client.post("/v1/auth/refresh", json=body).status_code == 401
    leaked = "A" * 43
    response = client.post(
        "/v1/auth/refresh", json={"refresh_token": leaked, "extra": True}
    )
    assert response.status_code == 422
    assert leaked not in response.text
    login = client.post(
        "/v1/auth/login",
        json={"email": "x@example.com", "password": PASSWORD, "remember_device": "yes"},
    )
    assert login.status_code == 422


def test_deleting_the_account_removes_its_devices(client: TestClient) -> None:
    session = remember(client, "gone@example.com")
    with app.state.engine.begin() as connection:
        connection.exec_driver_sql(
            "DELETE FROM accounts WHERE id = %(id)s", {"id": session["account_id"]}
        )
        assert connection.scalar(select(func.count()).select_from(sessions)) == 0
    assert refresh(client, session["refresh_token"]).status_code == 401
