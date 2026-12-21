from datetime import timedelta
from uuid import uuid4

from fastapi.testclient import TestClient
from sqlalchemy import event, func, select, update

from avenelle.database import make_engine
from avenelle.main import app
from avenelle.schema import sessions


def test_api_operates_with_documented_runtime_role(
    client: TestClient, monkeypatch
) -> None:
    role = f"avenelle_runtime_{uuid4().hex}"
    owner_engine = app.state.engine
    runtime_engine = make_engine(app.state.settings.database)
    with owner_engine.begin() as connection:
        connection.exec_driver_sql(f"CREATE ROLE {role} NOLOGIN")
        connection.exec_driver_sql(f"GRANT USAGE ON SCHEMA public TO {role}")
        connection.exec_driver_sql(f"GRANT SELECT, INSERT ON accounts TO {role}")
        connection.exec_driver_sql(f"GRANT UPDATE (address) ON accounts TO {role}")
        connection.exec_driver_sql(
            f"GRANT SELECT, INSERT, DELETE ON access_sessions TO {role}"
        )
        connection.exec_driver_sql(
            f"GRANT SELECT, INSERT, UPDATE, DELETE ON auth_rate_limits TO {role}"
        )
        connection.exec_driver_sql(f"GRANT SELECT ON alembic_version TO {role}")
        connection.exec_driver_sql(
            f"GRANT SELECT, INSERT, UPDATE ON conversations, generations TO {role}"
        )
        connection.exec_driver_sql(f"GRANT SELECT, INSERT ON messages TO {role}")
        connection.exec_driver_sql(
            f"GRANT SELECT, INSERT, UPDATE, DELETE ON provider_credentials, google_billing_checks, voice_sessions, memories, memory_operations, memory_settings TO {role}"
        )

    @event.listens_for(runtime_engine, "connect")
    def adopt_runtime_role(dbapi_connection, _):
        dbapi_connection.execute(f"SET ROLE {role}")
        dbapi_connection.commit()

    try:
        with monkeypatch.context() as runtime:
            runtime.setattr(app.state, "engine", runtime_engine)
            assert client.get("/health/ready").status_code == 200
            credentials = {
                "email": "runtime@example.com",
                "password": "A synthetic runtime passphrase",
            }
            assert client.post("/v1/auth/register", json=credentials).status_code == 204
            assert client.post("/v1/auth/login", json=credentials).status_code == 200
            with owner_engine.begin() as connection:
                connection.execute(
                    update(sessions).values(
                        expires_at=func.now() - timedelta(minutes=1)
                    )
                )
            response = client.post("/v1/auth/login", json=credentials)
            assert response.status_code == 200
            headers = {"Authorization": f"Bearer {response.json()['access_token']}"}
            with owner_engine.connect() as connection:
                assert (
                    connection.scalar(select(func.count()).select_from(sessions)) == 1
                )
            assert client.get("/v1/auth/me", headers=headers).status_code == 200
            assert (
                client.patch(
                    "/v1/auth/me", headers=headers, json={"address": "female"}
                ).status_code
                == 200
            )
            chat = client.post(
                "/v1/chat/conversations",
                json={"title": "Runtime chat"},
                headers=headers,
            )
            assert chat.status_code == 201
            path = f"/v1/chat/conversations/{chat.json()['id']}"
            lease = client.post(
                "/v1/voice/sessions",
                json={"conversation_id": chat.json()["id"]},
                headers=headers,
            )
            assert lease.status_code == 201
            voice_id = lease.json()["id"]
            result = client.post(
                f"{path}/generations",
                headers=headers,
                json={
                    "message": "Hello",
                    "id": str(uuid4()),
                    "voice_session": voice_id,
                },
            )
            assert result.status_code == 200
            assert "event: done" in result.text
            assert len(client.get(f"{path}/messages", headers=headers).json()) == 2
            assert (
                client.delete(
                    f"/v1/voice/sessions/{voice_id}", headers=headers
                ).status_code
                == 204
            )
            assert client.post("/v1/auth/logout", headers=headers).status_code == 204
    finally:
        runtime_engine.dispose()
        with owner_engine.begin() as connection:
            connection.exec_driver_sql(f"DROP OWNED BY {role}")
            connection.exec_driver_sql(f"DROP ROLE {role}")
