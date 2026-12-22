from fastapi import FastAPI
from fastapi.testclient import TestClient

from avenelle.main import hide_api_docs


def test_production_serves_no_api_docs() -> None:
    app = FastAPI()

    @app.get("/health/live")
    def live() -> dict[str, str]:
        return {"status": "live"}

    hide_api_docs(app)
    client = TestClient(app)
    for path in ("/docs", "/docs/oauth2-redirect", "/redoc", "/openapi.json"):
        assert client.get(path).status_code == 404, path
    assert client.get("/health/live").json() == {"status": "live"}


def test_development_keeps_api_docs(client: TestClient) -> None:
    assert client.get("/docs").status_code == 200
    assert client.get("/openapi.json").status_code == 200
