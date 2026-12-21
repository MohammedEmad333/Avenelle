import asyncio
import json
from dataclasses import replace
from datetime import UTC, datetime, timedelta
from secrets import token_bytes
from uuid import uuid4

import httpx2
import pytest
from cryptography.exceptions import InvalidTag
from sqlalchemy import select

from avenelle.inference import Address, PromptMessage, Style, Tone
from avenelle.main import app
from avenelle.provider_adapters import (
    DiscoveredModel,
    Eligibility,
    ProviderFailure,
    TextAdapter,
    parse_catalog,
)
from avenelle.provider_credentials import CredentialVault
from avenelle.schema import provider_credentials

MODEL = DiscoveredModel("example/text:free", 16000, True)
MESSAGES = (PromptMessage("user", "synthetic prompt"),)
END = b"data: [DONE]\n\n"
DELTA = b'data: {"choices":[{"delta":{"content":"first"}}]}\n\n'


def evidence():
    now = datetime.now(UTC)
    return Eligibility(
        "owner",
        "revision",
        "openrouter",
        MODEL.id,
        "text",
        now - timedelta(seconds=1),
        now + timedelta(minutes=5),
        True,
        True,
        True,
        "test/provider",
    )


def json_stream(content):
    return httpx2.Response(
        200, headers={"content-type": "text/event-stream"}, content=content
    )


async def pieces(adapter, proof):
    return [
        part
        async for part in adapter.stream(
            "unusable-test-key",
            "owner",
            "revision",
            MODEL,
            proof,
            MESSAGES,
            Style(Tone.BALANCED),
        )
    ]


def test_catalog_distinguishes_capability_and_price():
    row = {
        "id": MODEL.id,
        "architecture": {"input_modalities": ["text"], "output_modalities": ["text"]},
        "pricing": {"prompt": "0", "completion": "0"},
        "context_length": 16000,
    }
    assert parse_catalog("openrouter", {"data": [row]}) == [MODEL]
    for price in (
        {"prompt": "0"},
        {"prompt": "0", "completion": "?"},
        {"prompt": "0", "completion": "0", "request": "0.01"},
    ):
        assert not parse_catalog("openrouter", {"data": [dict(row, pricing=price)]})[
            0
        ].zero_price_text
    assert not parse_catalog(
        "openrouter",
        {"data": [dict(row, architecture={"output_modalities": ["audio"]})]},
    )
    assert parse_catalog(
        "gemini",
        {
            "models": [
                {
                    "name": "models/gemini-test",
                    "supportedGenerationMethods": ["generateContent"],
                    "inputTokenLimit": 2000,
                },
            ]
        },
    ) == [DiscoveredModel("gemini-test", 2000, False)]


def test_discovery_uses_fixed_google_origin_and_separate_header():
    async def handler(request):
        assert request.url.host == "generativelanguage.googleapis.com"
        assert request.url.path == "/v1beta/models"
        assert request.headers["x-goog-api-key"] == "synthetic"
        assert not request.url.query
        return httpx2.Response(200, json={"models": []})

    assert (
        asyncio.run(
            TextAdapter("gemini", transport=httpx2.MockTransport(handler)).discover(
                "synthetic"
            )
        )
        == []
    )


@pytest.mark.parametrize(
    "condition",
    [
        "stale",
        "unknown",
        "audio",
        "other_account",
        "other_revision",
        "privacy",
        "paid",
        "route",
        "malformed",
    ],
)
def test_ineligible_request_never_contacts_network(condition):
    changes = {
        "stale": {"expires_at": datetime.now(UTC) - timedelta(seconds=1)},
        "unknown": {"billing_verified": False},
        "audio": {"capability": "audio"},
        "other_account": {"owner": "another"},
        "other_revision": {"credential_revision": "rotated"},
        "privacy": {"privacy_approved": False},
        "paid": {"zero_price": False},
        "malformed": {"billing_verified": "unknown"},
        "route": {"openrouter_endpoint": None},
    }

    async def unexpected(_):
        pytest.fail("Ineligible request reached the transport")

    adapter = TextAdapter("openrouter", transport=httpx2.MockTransport(unexpected))
    with pytest.raises(ProviderFailure, match="^provider_ineligible$"):
        asyncio.run(pieces(adapter, replace(evidence(), **changes[condition])))


def test_single_safe_connect_retry_and_zero_price_pinning():
    attempts = 0

    async def handler(request):
        nonlocal attempts
        attempts += 1
        assert request.url == "https://openrouter.ai/api/v1/chat/completions"
        payload = json.loads(request.content)
        assert payload["model"] == MODEL.id
        assert payload["provider"] == {
            "only": ["test/provider"],
            "allow_fallbacks": False,
            "zdr": True,
            "data_collection": "deny",
            "max_price": {"prompt": 0, "completion": 0, "request": 0},
        }
        if attempts == 1:
            raise httpx2.ConnectError("synthetic failure")
        return json_stream(DELTA + END)

    adapter = TextAdapter("openrouter", transport=httpx2.MockTransport(handler))
    assert asyncio.run(pieces(adapter, evidence())) == ["first"]
    assert attempts == 2


def test_gemini_uses_verified_model_without_router_options():
    model = DiscoveredModel("gemini-reviewed", 16000, False)
    proof = replace(
        evidence(), provider="gemini", model=model.id, openrouter_endpoint=None
    )

    async def handler(request):
        assert (
            str(request.url)
            == "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"
        )
        assert request.headers["Authorization"] == "Bearer synthetic"
        payload = json.loads(request.content)
        assert payload["model"] == model.id
        assert payload["max_tokens"] == 1024
        system = payload["messages"][0]
        assert system["role"] == "system" and "gender is unknown" in system["content"]
        assert "provider" not in payload and "tools" not in payload
        return json_stream(DELTA + END)

    async def run():
        adapter = TextAdapter("gemini", transport=httpx2.MockTransport(handler))
        return [
            part
            async for part in adapter.stream(
                "synthetic",
                "owner",
                "revision",
                model,
                proof,
                MESSAGES,
                Style(Tone.CONCISE),
            )
        ]

    assert asyncio.run(run()) == ["first"]


@pytest.mark.parametrize(
    ("status", "code"), [(302, "provider_unavailable"), (429, "provider_quota")]
)
def test_redirect_or_quota_does_not_retry_or_fallback(status, code):
    attempted = []

    async def handler(request):
        attempted.append(request.url.host)
        return httpx2.Response(status, headers={"Location": "https://example.invalid"})

    adapter = TextAdapter("openrouter", transport=httpx2.MockTransport(handler))
    with pytest.raises(ProviderFailure, match=f"^{code}$"):
        asyncio.run(pieces(adapter, evidence()))
    assert attempted == ["openrouter.ai"]


@pytest.mark.parametrize(
    ("extra", "code"),
    [
        (b"", "provider_stream_failed"),
        (b"data: invalid JSON\n\n", "invalid_provider_response"),
        (
            b'data: {"error":{"message":"private provider body"}}\n\n',
            "provider_stream_failed",
        ),
    ],
)
def test_stream_failure_after_delta_never_retries(extra, code):
    attempts = 0

    async def handler(_):
        nonlocal attempts
        attempts += 1
        return json_stream(DELTA + extra)

    async def run():
        adapter = TextAdapter("openrouter", transport=httpx2.MockTransport(handler))
        stream = adapter.stream(
            "synthetic", "owner", "revision", MODEL, evidence(), MESSAGES, Style()
        )
        assert await anext(stream) == "first"
        with pytest.raises(ProviderFailure, match=f"^{code}$"):
            await anext(stream)

    asyncio.run(run())
    assert attempts == 1


@pytest.mark.parametrize("mode", ["timeout", "cancel"])
def test_stream_closes_network_response_on_timeout_or_cancellation(mode):
    closed = False
    waiting = asyncio.Event()

    class Body(httpx2.AsyncByteStream):
        async def __aiter__(self):
            yield DELTA
            waiting.set()
            await asyncio.sleep(30)
            yield END

        async def aclose(self):
            nonlocal closed
            closed = True

    async def handler(_):
        return httpx2.Response(
            200, headers={"content-type": "text/event-stream"}, stream=Body()
        )

    async def run():
        adapter = TextAdapter(
            "openrouter", timeout_seconds=0.1, transport=httpx2.MockTransport(handler)
        )
        stream = adapter.stream(
            "synthetic", "owner", "revision", MODEL, evidence(), MESSAGES, Style()
        )
        assert await anext(stream) == "first"
        pending = asyncio.create_task(anext(stream))
        await waiting.wait()
        if mode == "cancel":
            pending.cancel()
            with pytest.raises(asyncio.CancelledError):
                await pending
        else:
            with pytest.raises(ProviderFailure, match="^provider_timeout$"):
                await pending

    asyncio.run(run())
    assert closed


def sign_in(client, name):
    data = {
        "email": f"{name}@example.com",
        "password": "A synthetic integration passphrase",
    }
    assert client.post("/v1/auth/register", json=data).status_code == 204
    auth = client.post("/v1/auth/login", json=data).json()["access_token"]
    return {"Authorization": f"Bearer {auth}"}


def test_owner_can_replace_and_revoke_but_api_never_returns_key(client, monkeypatch):
    alice = sign_in(client, "alice")
    bob = sign_in(client, "bob")
    path = "/v1/providers/openrouter/credential"
    secret = "synthetic-provider-value"
    assert client.put(path, headers=alice, json={"key": secret}).status_code == 503
    vault = CredentialVault(token_bytes(32))
    monkeypatch.setattr(app.state, "credential_vault", vault)
    assert client.put(path, headers=alice, json={"key": secret}).status_code == 204
    assert client.delete(path, headers=bob).status_code == 204
    with app.state.engine.connect() as connection:
        row = connection.execute(select(provider_credentials)).one()
    assert secret.encode() not in row.sealed
    assert (
        vault.unseal(row.account_id, "openrouter", row.revision, row.sealed) == secret
    )
    with pytest.raises(InvalidTag):
        vault.unseal(uuid4(), "openrouter", row.revision, row.sealed)
    with pytest.raises(InvalidTag):
        vault.unseal(row.account_id, "gemini", row.revision, row.sealed)
    assert client.put(path, headers=alice, json={"key": secret}).status_code == 204
    with app.state.engine.connect() as connection:
        replacement = connection.execute(select(provider_credentials)).one()
    assert replacement.sealed != row.sealed
    assert replacement.revision != row.revision
    for headers, configured in ((alice, True), (bob, False)):
        result = client.get("/v1/providers", headers=headers)
        assert result.headers["Cache-Control"] == "no-store"
        assert secret not in result.text
        assert result.json()[-1]["credential_configured"] is configured
        assert result.json()[-1]["eligibility"] == "disabled"
    chat = client.post(
        "/v1/chat/conversations", headers=alice, json={"title": "Test"}
    ).json()["id"]
    attempted = client.post(
        f"/v1/chat/conversations/{chat}/generations",
        headers=alice,
        json={
            "id": str(uuid4()),
            "target": "cloud",
            "allow_cloud": True,
            "model": MODEL.id,
            "message": "Synthetic",
        },
    )
    assert attempted.status_code == 403
    assert client.delete(path, headers=alice).status_code == 204
    assert not client.get("/v1/providers", headers=alice).json()[-1][
        "credential_configured"
    ]


def test_credential_writes_are_rate_limited(client, monkeypatch):
    auth = sign_in(client, "rate")
    monkeypatch.setattr(app.state, "credential_vault", CredentialVault(token_bytes(32)))
    path = "/v1/providers/gemini/credential"
    for _ in range(6):
        assert (
            client.put(
                path, json={"key": "synthetic-test-only"}, headers=auth
            ).status_code
            == 204
        )
    assert (
        client.put(path, json={"key": "synthetic-test-only"}, headers=auth).status_code
        == 429
    )


def test_system_prompt_sets_persona_dialect_and_address():
    from avenelle.provider_adapters import system_prompt

    male = system_prompt(Style(Tone.WARM, Address.MALE))
    female = system_prompt(Style(address=Address.FEMALE))
    unknown = system_prompt(Style())
    for prompt in (male, female, unknown):
        assert "Avenelle is female" in prompt
        assert "never in Modern Standard Arabic" in prompt
        assert "أنا مبسوطة" in prompt
    assert "The user is male" in male and "حابب" in male
    assert "Be warm and encouraging." in male
    assert "The user is female" in female and "حابة" in female
    assert "gender is unknown" in unknown
    assert "حابب" not in unknown and "حابة" not in unknown
