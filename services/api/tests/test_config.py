from secrets import token_hex

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import event

from avenelle.config import Settings
from avenelle.database import make_engine
from avenelle.main import app


def test_startup_validates_required_settings(monkeypatch) -> None:
    monkeypatch.setenv("AVENELLE_ENV", "development")
    monkeypatch.setenv("AVENELLE_DATABASE_URL", "invalid-marker")
    with (
        pytest.raises(RuntimeError, match="AVENELLE_DATABASE_URL") as failure,
        TestClient(app),
    ):
        pytest.fail("Startup accepted invalid configuration")
    assert "invalid-marker" not in str(failure.value)
    assert failure.value.__suppress_context__


def test_production_requires_ca_and_disallows_dsn_overrides(
    monkeypatch, tmp_path
) -> None:
    monkeypatch.setenv("AVENELLE_ENV", "production")
    url = "postgresql+psycopg://avenelle:synthetic@test.example/avenelle"
    monkeypatch.setenv("AVENELLE_DATABASE_URL", url)
    monkeypatch.setenv("AVENELLE_RATE_LIMIT_SECRET", token_hex(32))
    monkeypatch.delenv("AVENELLE_DB_SSL_ROOT_CERT", raising=False)
    with pytest.raises(RuntimeError, match="AVENELLE_DB_SSL_ROOT_CERT"):
        Settings.from_env()
    ca = tmp_path / "ca.pem"
    ca.write_text("Test fixture to check connection settings")
    monkeypatch.setenv("AVENELLE_DB_SSL_ROOT_CERT", str(ca))
    settings = Settings.from_env()
    assert not settings.registration_enabled
    engine = make_engine(settings.database)
    try:
        captured = {}

        @event.listens_for(engine, "do_connect")
        def capture_connection(_, __, ___, params):
            captured.update(params)
            raise RuntimeError("mock connection")

        with pytest.raises(RuntimeError, match="mock connection"):
            engine.connect()
        assert captured["sslmode"] == "verify-full"
        assert captured["sslrootcert"] == str(ca)
        assert "synthetic" not in repr(settings)
    finally:
        engine.dispose()
    monkeypatch.setenv("AVENELLE_DATABASE_URL", f"{url}?sslmode=disable")
    with pytest.raises(RuntimeError, match="without query options"):
        Settings.from_env()


@pytest.mark.parametrize(
    ("variable", "value"),
    [("RATE_LIMIT_SECRET", "bad"), ("SESSION_TTL_SECONDS", "901")],
)
def test_invalid_settings_rejected(monkeypatch, variable: str, value: str) -> None:
    monkeypatch.setenv("AVENELLE_ENV", "development")
    monkeypatch.setenv(
        "AVENELLE_DATABASE_URL", "postgresql+psycopg://user@test.example/test"
    )
    monkeypatch.setenv("AVENELLE_RATE_LIMIT_SECRET", token_hex(32))
    monkeypatch.setenv("AVENELLE_SESSION_TTL_SECONDS", "900")
    monkeypatch.setenv(f"AVENELLE_{variable}", value)
    with pytest.raises(RuntimeError, match=variable):
        Settings.from_env()
