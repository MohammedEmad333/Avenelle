from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from uuid import uuid4

from sqlalchemy import func, update
from test_chat import StubProvider, events

from avenelle.chat_schema import voice_sessions
from avenelle.inference import Registry
from avenelle.main import app


def login(client, label, *, register=True):
    account = {
        "email": f"{label}@example.com",
        "password": "Synthetic voice test passphrase",
    }
    if register:
        assert client.post("/v1/auth/register", json=account).status_code == 204
    token = client.post("/v1/auth/login", json=account).json()["access_token"]
    return {"Authorization": f"Bearer {token}"}


def conversation(client, headers):
    return client.post(
        "/v1/chat/conversations", headers=headers, json={"title": "Voice"}
    ).json()["id"]


def open_voice(client, headers, chat):
    return client.post(
        "/v1/voice/sessions", headers=headers, json={"conversation_id": chat}
    )


def turn(client, headers, chat, voice, **overrides):
    return client.post(
        f"/v1/chat/conversations/{chat}/generations",
        headers=headers,
        json={
            "message": "Synthetic test",
            "id": str(uuid4()),
            "voice_session": voice,
            **overrides,
        },
    )


def test_voice_lease_binds_account_conversation_and_login(client):
    alice = login(client, "alice")
    another_login = login(client, "alice", register=False)
    bob = login(client, "bob")
    chat = conversation(client, alice)
    other = conversation(client, alice)
    bob_chat = conversation(client, bob)
    assert open_voice(client, {}, chat).status_code == 401
    assert open_voice(client, bob, chat).status_code == 404
    granted = open_voice(client, alice, chat)
    assert granted.status_code == 201
    assert granted.headers["Cache-Control"] == "no-store"
    lease = granted.json()
    assert 0 < lease["expires_in"] <= 300
    ident = lease["id"]
    assert open_voice(client, another_login, other).status_code == 409
    assert turn(client, another_login, chat, ident).status_code == 404
    assert turn(client, alice, other, ident).status_code == 404
    assert turn(client, bob, bob_chat, ident).status_code == 404
    assert client.delete(f"/v1/voice/sessions/{ident}", headers=bob).status_code == 204
    assert (
        turn(client, alice, chat, ident, target="cloud", allow_cloud=True).status_code
        == 403
    )
    assert turn(client, alice, chat, ident, target="device").status_code == 403
    assert "event: done" in turn(client, alice, chat, ident).text
    assert client.get("/v1/chat/usage", headers=alice).json()["cost_micros"] == 0
    assert (
        client.delete(f"/v1/voice/sessions/{ident}", headers=alice).status_code == 204
    )
    assert turn(client, alice, chat, ident).status_code == 404
    assert open_voice(client, alice, other).status_code == 201


def test_expiry_and_logout_revoke_voice(client):
    headers = login(client, "ttl")
    chat = conversation(client, headers)
    old = open_voice(client, headers, chat).json()["id"]
    with app.state.engine.begin() as connection:
        connection.execute(
            update(voice_sessions).values(expires_at=func.now() - timedelta(seconds=1))
        )
    assert turn(client, headers, chat, old).status_code == 404
    current = open_voice(client, headers, chat).json()["id"]
    assert current != old
    assert client.post("/v1/auth/logout", headers=headers).status_code == 204
    assert turn(client, headers, chat, current).status_code == 401
    new_login = login(client, "ttl", register=False)
    assert open_voice(client, new_login, chat).status_code == 201


def test_revoking_voice_lease_interrupts_waiting_provider(client, monkeypatch):
    adapter = StubProvider("slow")
    monkeypatch.setattr(app.state, "models", Registry([adapter]))
    headers = login(client, "interrupt")
    chat = conversation(client, headers)
    ident = open_voice(client, headers, chat).json()["id"]
    with ThreadPoolExecutor() as pool:
        running = pool.submit(turn, client, headers, chat, ident)
        assert adapter.started.wait(3)
        assert (
            client.delete(f"/v1/voice/sessions/{ident}", headers=headers).status_code
            == 204
        )
        assert events(running.result(timeout=3).text)[-1] == (
            "done",
            {"status": "cancelled"},
        )
        assert adapter.closed.is_set()
    rows = client.get(f"/v1/chat/conversations/{chat}/messages", headers=headers).json()
    assert [row["role"] for row in rows] == ["user"]
