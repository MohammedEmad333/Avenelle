import json
from pathlib import Path

from avenelle.main import app

CONTRACT = Path(__file__).resolve().parents[3] / "packages/contracts/openapi.json"


def test_openapi_snapshot_matches_live_application() -> None:
    assert json.loads(CONTRACT.read_text()) == app.openapi()
