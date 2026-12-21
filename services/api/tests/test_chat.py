import asyncio
import json
from concurrent.futures import ThreadPoolExecutor
from threading import Event
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient

from avenelle import chat_store
from avenelle.inference import (
    Address,
    Capability,
    MockProvider,
    Registry,
    RequestPolicy,
    RouteDenied,
    Style,
    Target,
    Tone,
)
from avenelle.main import app
from avenelle.provider_adapters import ProviderFailure


class StubProvider:
    capability = MockProvider.capability

    def __init__(self, mode: str) -> None:
        self.mode = mode
        self.started = Event()
        self.closed = Event()
        self.prompt = ()
        self.style = None

    async def stream(self, messages, style):
        self.prompt = messages
        self.style = style
        self.started.set()
        try:
            if self.mode == "error":
                raise RuntimeError("internal sensitive marker")
            if self.mode.startswith("failure:"):
                raise ProviderFailure(self.mode.removeprefix("failure:"))
            if self.mode == "late_busy":
                yield "partial"
                raise ProviderFailure("provider_unavailable")
            if self.mode == "slow":
                await asyncio.sleep(20)
            yield "<untrusted plain text>"
            yield "\nمرحبا"
        finally:
            self.closed.set()


def account(client: TestClient, name: str) -> dict[str, str]:
    credentials = {
        "email": f"{name}@example.com",
        "password": "Only a synthetic test phrase",
    }
    assert client.post("/v1/auth/register", json=credentials).status_code == 204
    response = client.post("/v1/auth/login", json=credentials)
    assert response.status_code == 200
    return {"Authorization": f"Bearer {response.json()['access_token']}"}


def create(client, headers):
    response = client.post(
        "/v1/chat/conversations", json={"title": "Test chat"}, headers=headers
    )
    assert response.status_code == 201
    return f"/v1/chat/conversations/{response.json()['id']}"


def events(body: str):
    return [
        (name.removeprefix("event: "), json.loads(data.removeprefix("data: ")))
        for name, data in (event.splitlines() for event in body.strip().split("\n\n"))
    ]


def test_stream_history_context_and_account_usage(client):
    adapter = StubProvider("normal")
    app.state.models = Registry([adapter])
    owner = account(client, "owner")
    conversation = create(client, owner)
    request = {"id": str(uuid4()), "message": "Hello"}
    first = client.post(f"{conversation}/generations", json=request, headers=owner)
    assert first.status_code == 200
    assert first.headers["Content-Type"].startswith("text/event-stream")
    assert [kind for kind, _ in events(first.text)] == [
        "started",
        "delta",
        "delta",
        "done",
    ]
    assert events(first.text)[-1] == ("done", {"status": "completed"})
    second = client.post(
        f"{conversation}/generations",
        headers=owner,
        json={"id": str(uuid4()), "message": "Continue"},
    )
    assert events(second.text)[-1] == ("done", {"status": "completed"})
    assert [(m.role, m.text) for m in adapter.prompt] == [
        ("user", "Hello"),
        ("assistant", "<untrusted plain text>\nمرحبا"),
        ("user", "Continue"),
    ]
    assert adapter.style == Style(Tone.BALANCED, Address.UNSPECIFIED)
    latest = client.get(f"{conversation}/messages?limit=2", headers=owner).json()
    earlier = client.get(
        f"{conversation}/messages?before={latest[0]['id']}", headers=owner
    ).json()
    assert [item["text"] for item in earlier + latest] == [
        "Hello",
        "<untrusted plain text>\nمرحبا",
        "Continue",
        "<untrusted plain text>\nمرحبا",
    ]
    assert (
        client.post(
            f"{conversation}/generations", json=request, headers=owner
        ).status_code
        == 409
    )
    usage = client.get("/v1/chat/usage", headers=owner).json()
    assert usage == {
        "requests": 2,
        "input_chars": 2 * len("Hello")
        + len("Continue")
        + len("<untrusted plain text>\nمرحبا"),
        "output_chars": 2 * len("<untrusted plain text>\nمرحبا"),
        "cost_micros": 0,
    }


def test_generation_uses_request_tone_and_account_address(client):
    adapter = StubProvider("normal")
    app.state.models = Registry([adapter])
    owner = account(client, "style")
    conversation = create(client, owner)
    assert (
        client.patch("/v1/auth/me", headers=owner, json={"address": "male"}).status_code
        == 200
    )
    turn = client.post(
        f"{conversation}/generations",
        headers=owner,
        json={"id": str(uuid4()), "message": "Hello", "tone": "warm"},
    )
    assert events(turn.text)[-1] == ("done", {"status": "completed"})
    assert adapter.style == Style(Tone.WARM, Address.MALE)


def test_chat_ignores_forged_owner_and_isolates_resources(client):
    owner = account(client, "owner")
    other = account(client, "other")
    conversation = create(client, owner)
    turn = {"id": str(uuid4()), "message": "Private history"}
    assert client.get("/v1/chat/conversations", headers=other).json() == []
    assert client.get(f"{conversation}/messages", headers=other).status_code == 404
    assert (
        client.post(f"{conversation}/generations", json=turn, headers=other).status_code
        == 404
    )
    assert (
        client.delete(
            f"{conversation}/generations/{turn['id']}", headers=other
        ).status_code
        == 404
    )
    assert client.get(f"{conversation}/messages").status_code == 401
    assert (
        client.post(
            "/v1/chat/conversations",
            json={"title": "Test", "account_id": str(uuid4())},
            headers=other,
        ).status_code
        == 422
    )


def test_stop_and_session_revocation_interrupt_waiting_provider(client):
    owner = account(client, "owner")
    conversation = create(client, owner)
    for action in ("stop", "logout"):
        adapter = StubProvider("slow")
        app.state.models = Registry([adapter])
        generation = str(uuid4())
        with ThreadPoolExecutor() as executor:
            response = executor.submit(
                client.post,
                f"{conversation}/generations",
                json={"id": generation, "message": action},
                headers=owner,
            )
            assert adapter.started.wait(3)
            if action == "stop":
                second = client.post(
                    f"{conversation}/generations",
                    json={"id": str(uuid4()), "message": "overlap"},
                    headers=owner,
                )
                assert second.status_code == 409
                assert (
                    client.delete(
                        f"{conversation}/generations/{generation}", headers=owner
                    ).status_code
                    == 204
                )
            else:
                assert client.post("/v1/auth/logout", headers=owner).status_code == 204
            assert events(response.result(timeout=3).text)[-1] == (
                "done",
                {"status": "cancelled"},
            )
            assert adapter.closed.is_set()
    assert client.get(f"{conversation}/messages", headers=owner).status_code == 401


@pytest.mark.parametrize(
    ("mode", "code"), [("error", "generation_failed"), ("slow", "timeout")]
)
def test_timeout_and_provider_failure_are_redacted(
    client, monkeypatch, caplog, mode, code
):
    adapter = StubProvider(mode)
    app.state.models = Registry([adapter])
    monkeypatch.setattr(chat_store, "GENERATION_SECONDS", 0.15)
    owner = account(client, "owner")
    conversation = create(client, owner)
    response = client.post(
        f"{conversation}/generations",
        json={"id": str(uuid4()), "message": "Hello"},
        headers=owner,
    )
    assert events(response.text)[-1] == ("error", {"code": code})
    assert "internal sensitive marker" not in response.text + caplog.text
    assert [
        row["role"]
        for row in client.get(f"{conversation}/messages", headers=owner).json()
    ] == ["user"]
    assert adapter.closed.is_set()


@pytest.mark.parametrize(
    ("mode", "code"),
    [
        ("failure:provider_unavailable", "provider_busy"),
        ("failure:provider_quota", "provider_busy"),
        ("failure:provider_timeout", "provider_busy"),
        ("failure:credential_rejected", "generation_failed"),
        ("failure:invalid_provider_response", "generation_failed"),
        ("late_busy", "generation_failed"),
    ],
)
def test_busy_provider_failures_are_reported_separately(client, mode, code):
    app.state.models = Registry([StubProvider(mode)])
    owner = account(client, "busy")
    conversation = create(client, owner)
    response = client.post(
        f"{conversation}/generations",
        json={"id": str(uuid4()), "message": "Hello"},
        headers=owner,
    )
    assert events(response.text)[-1] == ("error", {"code": code})


def test_retry_reuses_the_failed_message_once(client):
    adapter = StubProvider("failure:provider_unavailable")
    app.state.models = Registry([adapter])
    owner = account(client, "retry")
    conversation = create(client, owner)

    def turn(message, **extra):
        return client.post(
            f"{conversation}/generations",
            json={"id": str(uuid4()), "message": message, **extra},
            headers=owner,
        )

    def roles():
        return [
            (row["role"], row["text"])
            for row in client.get(f"{conversation}/messages", headers=owner).json()
        ]

    assert turn("Nothing failed yet", retry=True).status_code == 409
    assert events(turn("Hello").text)[-1] == ("error", {"code": "provider_busy"})
    assert roles() == [("user", "Hello")]
    assert turn("Different text", retry=True).status_code == 409
    assert turn("Hello", retry="yes").status_code == 422

    adapter.mode = "normal"
    response = turn("Hello", retry=True)
    assert events(response.text)[-1] == ("done", {"status": "completed"})
    assert [(m.role, m.text) for m in adapter.prompt] == [("user", "Hello")]
    assert roles() == [
        ("user", "Hello"),
        ("assistant", "<untrusted plain text>\nمرحبا"),
    ]
    assert turn("Hello", retry=True).status_code == 409

    other = account(client, "retry-other")
    response = client.post(
        f"{conversation}/generations",
        json={"id": str(uuid4()), "message": "Hello", "retry": True},
        headers=other,
    )
    assert response.status_code == 404


def test_daily_quota_and_route_policy(client, monkeypatch):
    adapter = StubProvider("normal")
    app.state.models = Registry([adapter])
    monkeypatch.setattr(chat_store, "DAILY_GENERATIONS", 1)
    owner = account(client, "owner")
    conversation = create(client, owner)
    path = f"{conversation}/generations"
    assert (
        client.post(
            path,
            json={
                "id": str(uuid4()),
                "message": "Hello",
                "target": "cloud",
                "allow_cloud": True,
            },
            headers=owner,
        ).status_code
        == 403
    )
    assert (
        client.post(
            path, json={"id": str(uuid4()), "message": "Allowed"}, headers=owner
        ).status_code
        == 200
    )
    assert (
        client.post(
            path, json={"id": str(uuid4()), "message": "Over quota"}, headers=owner
        ).status_code
        == 429
    )
    assert (
        client.get("/v1/chat/models", headers=owner).json()[0]["model"]
        == "avenelle-mock"
    )


def test_registry_denies_unapproved_cloud_and_paid_models():
    cloud = StubProvider("normal")
    cloud.capability = Capability("cloud", Target.CLOUD, 100, 100, 0)
    paid = StubProvider("normal")
    paid.capability = Capability("paid", Target.CLOUD, 100, 100, 1)
    device = StubProvider("normal")
    device.capability = Capability("device", Target.DEVICE, 100, 100, 0)
    registry = Registry([cloud, paid, device])
    with pytest.raises(RouteDenied):
        registry.route("cloud", Target.CLOUD, RequestPolicy())
    with pytest.raises(RouteDenied):
        registry.route("paid", Target.CLOUD, RequestPolicy(allow_cloud=True))
    assert (
        registry.route("cloud", Target.CLOUD, RequestPolicy(allow_cloud=True)) is cloud
    )
    assert registry.route("device", Target.DEVICE, RequestPolicy()) is device
