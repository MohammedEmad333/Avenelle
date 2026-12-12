import pytest
from test_chat import account


@pytest.mark.parametrize(
    ("action", "target"),
    [
        ("apps.open", "com.example.browser/.MainActivity"),
        ("web.open", "https://example.org/path?q=value"),
    ],
)
def test_handoff_validation_binds_current_account(client, action, target):
    payload = {"action": action, "target": target}
    endpoint = "/v1/actions/validate"
    assert client.post(endpoint, json=payload).status_code == 401
    first = client.post(endpoint, headers=account(client, "action-first"), json=payload)
    second = client.post(
        endpoint, headers=account(client, "action-second"), json=payload
    )
    assert first.status_code == second.status_code == 200
    assert first.headers["cache-control"] == "no-store"
    assert first.json()["account"] != second.json()["account"]
    assert first.json()["proposal"] == second.json()["proposal"] == payload
    assert set(first.json()) == {"account", "proposal"}


@pytest.mark.parametrize(
    "payload",
    [
        {"action": "device.shell", "target": "anything"},
        {"action": "web.open", "target": "javascript:example"},
        {"action": "web.open", "target": "https://account@example.org/"},
        {"action": "web.open", "target": "https://example.org:8080"},
        {"action": "web.open", "target": "https://example.org/\n"},
        {"action": "web.open", "target": "https://example.org", "approved": True},
        {"action": "apps.open", "target": "intent://browser"},
    ],
)
def test_action_rejects_untrusted_fields_and_unsupported_targets(client, payload):
    response = client.post(
        "/v1/actions/validate", headers=account(client, "action-invalid"), json=payload
    )
    assert response.status_code == 422
    assert response.json() == {"detail": "Invalid request"}


def test_action_validation_body_is_bounded(client):
    response = client.post("/v1/actions/validate", content=b"x" * (17 * 1024))
    assert response.status_code == 413
    assert response.headers["cache-control"] == "no-store"
