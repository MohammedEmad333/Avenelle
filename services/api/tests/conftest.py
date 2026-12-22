import os
from collections.abc import Iterator
from secrets import token_hex

import pytest
from alembic import command
from alembic.config import Config
from fastapi.testclient import TestClient
from sqlalchemy import text

from avenelle.config import DatabaseSettings
from avenelle.database import make_engine
from avenelle.main import app


@pytest.fixture
def database_env(monkeypatch: pytest.MonkeyPatch) -> None:
    url = os.environ.get("AVENELLE_TEST_DATABASE_URL")
    if not url:
        pytest.fail(
            "AVENELLE_TEST_DATABASE_URL must point to a disposable integration database"
        )
    if url == os.environ.get("AVENELLE_DATABASE_URL"):
        pytest.fail(
            "AVENELLE_TEST_DATABASE_URL must be separate from AVENELLE_DATABASE_URL"
        )
    monkeypatch.setenv("AVENELLE_ENV", "development")
    monkeypatch.setenv("AVENELLE_DATABASE_URL", url)
    monkeypatch.setenv("AVENELLE_RATE_LIMIT_SECRET", token_hex(32))
    monkeypatch.delenv("AVENELLE_SESSION_TTL_SECONDS", raising=False)
    monkeypatch.delenv("AVENELLE_PROVIDER_KEY_FILE", raising=False)


@pytest.fixture
def client(database_env: None) -> Iterator[TestClient]:
    command.upgrade(Config("alembic.ini"), "head")
    engine = make_engine(DatabaseSettings.from_env())
    try:
        with engine.begin() as connection:
            connection.execute(
                text(
                    "TRUNCATE accounts, device_sessions, access_sessions, auth_rate_limits, conversations, messages, generations, provider_credentials, google_billing_checks, voice_sessions, memories, memory_operations, memory_settings"
                )
            )
    finally:
        engine.dispose()
    with TestClient(app) as client:
        yield client
