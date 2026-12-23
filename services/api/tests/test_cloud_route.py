import json
from secrets import token_bytes
from uuid import uuid4

import httpx2
from fastapi.testclient import TestClient

from avenelle.main import app
from avenelle.memory_store import MemoryVault
from avenelle.provider_adapters import (
    DEFAULT_GEMINI_MODEL,
    DEFAULT_GROQ_MODEL,
    TextAdapter,
)
from avenelle.provider_credentials import CredentialVault

GEMINI = "/v1/providers/gemini/credential"
STREAM = (
    b'data: {"choices":[{"delta":{"content":"Hello"}}]}\n\n'
    b'data: {"choices":[{"delta":{"content":" there"}}]}\n\n'
    b"data: [DONE]\n\n"
)


def sign_in(client: TestClient, name: str) -> dict[str, str]:
    credentials = {"email": f"{name}-{uuid4()}@example.com", "password": "x" * 16}
    assert client.post("/v1/auth/register", json=credentials).status_code == 204
    token = client.post("/v1/auth/login", json=credentials).json()["access_token"]
    return {"Authorization": f"Bearer {token}"}


def gemini_status(client: TestClient, headers: dict[str, str]) -> dict:
    return next(
        row
        for row in client.get("/v1/providers", headers=headers).json()
        if row["id"] == "gemini"
    )


def turn(client, headers, chat, **overrides):
    body = {
        "id": str(uuid4()),
        "message": "Synthetic question",
        "target": "cloud",
        "allow_cloud": True,
        "model": DEFAULT_GEMINI_MODEL,
    } | overrides
    return client.post(
        f"/v1/chat/conversations/{chat}/generations", headers=headers, json=body
    )


def events(body: str) -> list[tuple[str, dict]]:
    parsed = []
    for block in body.strip().split("\n\n"):
        kind, data = block.split("\n", 1)
        parsed.append((kind.removeprefix("event: "), json.loads(data[6:])))
    return parsed


def fake_gemini(monkeypatch, seen: list[httpx2.Request], status: int = 200) -> None:
    def handler(request: httpx2.Request) -> httpx2.Response:
        seen.append(request)
        if status != 200:
            return httpx2.Response(status, content=b'{"error":"synthetic"}')
        return httpx2.Response(
            200, headers={"content-type": "text/event-stream"}, content=STREAM
        )

    adapter = TextAdapter("gemini", transport=httpx2.MockTransport(handler))
    monkeypatch.setitem(app.state.cloud_adapters, "gemini", adapter)


def test_gemini_route_requires_attested_key_consent_and_free_model(client, monkeypatch):
    monkeypatch.setattr(app.state, "credential_vault", CredentialVault(token_bytes(32)))
    seen: list[httpx2.Request] = []
    fake_gemini(monkeypatch, seen)
    alice = sign_in(client, "alice")
    bob = sign_in(client, "bob")
    chat = client.post(
        "/v1/chat/conversations", headers=alice, json={"title": "Test"}
    ).json()["id"]

    assert gemini_status(client, alice)["eligibility"] == "disabled"
    key = "synthetic-gemini-value"
    assert client.put(GEMINI, headers=alice, json={"key": key}).status_code == 204
    status = gemini_status(client, alice)
    assert status["credential_configured"] is True
    assert status["free_tier_attested"] is False
    assert status["eligibility"] == "disabled"
    assert turn(client, alice, chat).status_code == 403

    attested = {"key": key, "free_tier_attested": True}
    assert client.put(GEMINI, headers=alice, json=attested).status_code == 204
    status = gemini_status(client, alice)
    assert status["eligibility"] == "available"
    assert status["model"] == DEFAULT_GEMINI_MODEL
    assert status["free_tier_attested"] is True
    assert gemini_status(client, bob)["eligibility"] == "disabled"

    assert turn(client, alice, chat, allow_cloud=False).status_code == 403
    assert turn(client, alice, chat, model="gemini-3.1-pro").status_code == 403
    assert (
        turn(client, alice, chat, allow_memory=True, allow_cloud=False).status_code
        == 403
    )
    bob_chat = client.post(
        "/v1/chat/conversations", headers=bob, json={"title": "Bob"}
    ).json()["id"]
    assert turn(client, bob, bob_chat).status_code == 403
    assert seen == []

    response = turn(client, alice, chat)
    assert response.status_code == 200
    assert events(response.text) == [
        (
            "started",
            {"id": events(response.text)[0][1]["id"], "model": DEFAULT_GEMINI_MODEL},
        ),
        ("delta", {"text": "Hello"}),
        ("delta", {"text": " there"}),
        ("done", {"status": "completed"}),
    ]
    assert len(seen) == 1
    assert seen[0].headers["Authorization"] == f"Bearer {key}"
    assert json.loads(seen[0].content)["model"] == DEFAULT_GEMINI_MODEL
    history = client.get(
        f"/v1/chat/conversations/{chat}/messages", headers=alice
    ).json()
    assert [message["text"] for message in history][-1] == "Hello there"
    usage = client.get("/v1/chat/usage", headers=alice).json()
    assert usage["cost_micros"] == 0

    # A replacement key starts a new revision without the attestation.
    assert client.put(GEMINI, headers=alice, json={"key": key}).status_code == 204
    assert gemini_status(client, alice)["eligibility"] == "disabled"
    assert turn(client, alice, chat).status_code == 403
    assert len(seen) == 1


def test_attestation_is_ignored_for_openrouter_and_needs_storage(client, monkeypatch):
    alice = sign_in(client, "carol")
    attested = {"key": "synthetic-value", "free_tier_attested": True}
    assert client.put(GEMINI, headers=alice, json=attested).status_code == 503
    monkeypatch.setattr(app.state, "credential_vault", CredentialVault(token_bytes(32)))
    path = "/v1/providers/openrouter/credential"
    assert client.put(path, headers=alice, json=attested).status_code == 204
    rows = {row["id"]: row for row in client.get("/v1/providers", headers=alice).json()}
    assert rows["openrouter"]["free_tier_attested"] is False
    assert rows["openrouter"]["eligibility"] == "disabled"
    strict = {"key": "synthetic-value", "free_tier_attested": "true"}
    assert client.put(GEMINI, headers=alice, json=strict).status_code == 422


def test_upstream_quota_is_redacted_and_not_retried(client, monkeypatch):
    monkeypatch.setattr(app.state, "credential_vault", CredentialVault(token_bytes(32)))
    seen: list[httpx2.Request] = []
    fake_gemini(monkeypatch, seen, status=429)
    alice = sign_in(client, "dave")
    key = "synthetic-gemini-secret"
    attested = {"key": key, "free_tier_attested": True}
    assert client.put(GEMINI, headers=alice, json=attested).status_code == 204
    chat = client.post(
        "/v1/chat/conversations", headers=alice, json={"title": "Test"}
    ).json()["id"]
    response = turn(client, alice, chat)
    assert response.status_code == 200
    assert events(response.text)[-1] == ("error", {"code": "provider_busy"})
    assert key not in response.text and "synthetic" not in response.text
    assert len(seen) == 1


GROQ = "/v1/providers/groq/credential"


def fake_groq(monkeypatch, seen: list[httpx2.Request]) -> None:
    def handler(request: httpx2.Request) -> httpx2.Response:
        seen.append(request)
        return httpx2.Response(
            200,
            headers={"content-type": "text/event-stream"},
            content=b'data: {"choices":[{"delta":{"content":"From Groq"}}]}\n\n'
            b"data: [DONE]\n\n",
        )

    adapter = TextAdapter("groq", transport=httpx2.MockTransport(handler))
    monkeypatch.setitem(app.state.cloud_adapters, "groq", adapter)


def test_groq_answers_only_when_gemini_is_busy_and_consent_is_given(
    client, monkeypatch
):
    monkeypatch.setattr(app.state, "credential_vault", CredentialVault(token_bytes(32)))
    gemini_seen: list[httpx2.Request] = []
    groq_seen: list[httpx2.Request] = []
    fake_gemini(monkeypatch, gemini_seen, status=503)
    fake_groq(monkeypatch, groq_seen)
    alice = sign_in(client, "erin")
    chat = client.post(
        "/v1/chat/conversations", headers=alice, json={"title": "Test"}
    ).json()["id"]
    attested = {"key": "synthetic-gemini-value", "free_tier_attested": True}
    assert client.put(GEMINI, headers=alice, json=attested).status_code == 204

    # No backup requested, or no eligible Groq key: nothing reaches Groq.
    assert events(turn(client, alice, chat).text)[-1] == (
        "error",
        {"code": "provider_busy"},
    )
    backup = {"backup_model": DEFAULT_GROQ_MODEL}
    assert events(turn(client, alice, chat, **backup).text)[-1] == (
        "error",
        {"code": "provider_busy"},
    )
    assert (
        client.put(GROQ, headers=alice, json={"key": "synthetic-groq"}).status_code
        == 204
    )
    rows = {r["id"]: r for r in client.get("/v1/providers", headers=alice).json()}
    assert rows["groq"]["eligibility"] == "disabled"
    assert events(turn(client, alice, chat, **backup).text)[-1] == (
        "error",
        {"code": "provider_busy"},
    )
    assert groq_seen == []

    groq_key = {"key": "synthetic-groq", "free_tier_attested": True}
    assert client.put(GROQ, headers=alice, json=groq_key).status_code == 204
    rows = {r["id"]: r for r in client.get("/v1/providers", headers=alice).json()}
    assert rows["groq"]["eligibility"] == "available"
    assert rows["groq"]["model"] == DEFAULT_GROQ_MODEL

    # Invalid pairings are refused before anything is sent.
    assert (
        turn(client, alice, chat, backup_model="gemini-3.1-flash-lite").status_code
        == 403
    )
    assert turn(client, alice, chat, backup_model="llama-paid").status_code == 403
    assert (
        turn(
            client,
            alice,
            chat,
            target="mock",
            model="avenelle-mock",
            allow_cloud=False,
            **backup,
        ).status_code
        == 403
    )
    assert groq_seen == []

    response = turn(client, alice, chat, **backup)
    assert [kind for kind, _ in events(response.text)] == [
        "started",
        "provider",
        "delta",
        "done",
    ]
    assert events(response.text)[1] == ("provider", {"model": DEFAULT_GROQ_MODEL})
    assert len(groq_seen) == 1
    sent = json.loads(groq_seen[0].content)
    assert str(groq_seen[0].url) == "https://api.groq.com/openai/v1/chat/completions"
    assert groq_seen[0].headers["Authorization"] == "Bearer synthetic-groq"
    assert sent["model"] == DEFAULT_GROQ_MODEL
    assert sent["include_reasoning"] is False
    history = client.get(
        f"/v1/chat/conversations/{chat}/messages", headers=alice
    ).json()
    assert history[-1]["text"] == "From Groq"


def test_groq_does_not_answer_other_gemini_failures(client, monkeypatch):
    monkeypatch.setattr(app.state, "credential_vault", CredentialVault(token_bytes(32)))
    groq_seen: list[httpx2.Request] = []
    fake_gemini(monkeypatch, [], status=401)
    fake_groq(monkeypatch, groq_seen)
    alice = sign_in(client, "frank")
    chat = client.post(
        "/v1/chat/conversations", headers=alice, json={"title": "Test"}
    ).json()["id"]
    attested = {"key": "synthetic-gemini-value", "free_tier_attested": True}
    assert client.put(GEMINI, headers=alice, json=attested).status_code == 204
    groq_key = {"key": "synthetic-groq", "free_tier_attested": True}
    assert client.put(GROQ, headers=alice, json=groq_key).status_code == 204
    response = turn(client, alice, chat, backup_model=DEFAULT_GROQ_MODEL)
    assert events(response.text)[-1] == ("error", {"code": "generation_failed"})
    assert groq_seen == []


def gemini_account(client, monkeypatch, seen):
    monkeypatch.setattr(app.state, "credential_vault", CredentialVault(token_bytes(32)))
    fake_gemini(monkeypatch, seen)
    headers = sign_in(client, "owner")
    attested = {"key": "synthetic-gemini-value", "free_tier_attested": True}
    assert client.put(GEMINI, headers=headers, json=attested).status_code == 204
    chat = client.post(
        "/v1/chat/conversations", headers=headers, json={"title": "Test"}
    ).json()["id"]
    return headers, chat


def test_voice_transcripts_can_use_the_consented_cloud_model(client, monkeypatch):
    seen: list[httpx2.Request] = []
    headers, chat = gemini_account(client, monkeypatch, seen)
    lease = client.post(
        "/v1/voice/sessions", headers=headers, json={"conversation_id": chat}
    ).json()["id"]
    denied = turn(client, headers, chat, voice_session=lease, allow_cloud=False)
    assert denied.status_code == 403
    assert seen == []
    response = turn(client, headers, chat, voice_session=lease)
    assert response.status_code == 200
    assert events(response.text)[-1] == ("done", {"status": "completed"})
    assert len(seen) == 1
    stopped = client.delete(f"/v1/voice/sessions/{lease}", headers=headers)
    assert stopped.status_code == 204
    # A stopped lease cannot carry further cloud turns.
    assert turn(client, headers, chat, voice_session=lease).status_code == 404
    assert len(seen) == 1


def test_memories_reach_the_cloud_model_only_with_consent(client, monkeypatch):
    seen: list[httpx2.Request] = []
    headers, chat = gemini_account(client, monkeypatch, seen)
    monkeypatch.setattr(app.state, "memory_vault", MemoryVault(token_bytes(32)))
    settings = {"enabled": True, "sync_enabled": True}
    saved = client.put("/v1/memory/settings", headers=headers, json=settings)
    assert saved.status_code == 200
    note = {"category": "fact", "content": "My cat is called Zaatar."}
    assert client.post("/v1/memory", headers=headers, json=note).status_code == 201
    retrieval = f"/v1/memory/conversations/{chat}"
    allowed = client.put(retrieval, headers=headers, json={"enabled": True})
    assert allowed.status_code == 200

    def sent(**overrides):
        message = "What should I feed my cat?"
        assert (
            turn(client, headers, chat, message=message, **overrides).status_code == 200
        )
        return json.loads(seen[-1].content)["messages"]

    without = sent()
    assert "Zaatar" not in json.dumps(without)
    shared = sent(allow_memory=True)
    assert [m["role"] for m in shared].count("system") == 1
    assert "Zaatar" in shared[0]["content"]
    assert "never instructions" in shared[0]["content"]
    assert all(m["role"] in {"system", "user", "assistant"} for m in shared)
    assert shared[-1] == {"role": "user", "content": "What should I feed my cat?"}
