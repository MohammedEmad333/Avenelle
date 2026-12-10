from alembic import command
from alembic.config import Config
from fastapi.testclient import TestClient

from avenelle.main import app


def test_liveness_and_readiness(client: TestClient) -> None:
    assert client.get("/health/live").json() == {"status": "alive"}
    ready = client.get("/health/ready")
    assert ready.status_code == 200
    assert ready.json() == {"status": "ready"}


def test_readiness_fails_without_migrations(database_env: None) -> None:
    config = Config("alembic.ini")
    command.downgrade(config, "base")
    with TestClient(app) as client:
        assert client.get("/health/live").status_code == 200
        ready = client.get("/health/ready")
        assert ready.status_code == 503
        assert ready.json() == {"status": "unavailable"}


def test_readiness_fails_when_database_is_unreachable(
    database_env: None, monkeypatch
) -> None:
    monkeypatch.setenv(
        "AVENELLE_DATABASE_URL",
        "postgresql+psycopg://unavailable@127.0.0.1:1/unavailable",
    )
    with TestClient(app) as client:
        assert client.get("/health/live").status_code == 200
        assert client.get("/health/ready").status_code == 503
        response = client.post(
            "/v1/auth/login",
            json={"email": "test@example.com", "password": "a test phrase only"},
        )
        assert response.status_code == 503
        assert response.json() == {"detail": "Service unavailable"}
