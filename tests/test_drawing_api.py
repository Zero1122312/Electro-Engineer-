"""Phase 9 Drawing Studio API tests (FastAPI TestClient)."""

import pytest

fastapi = pytest.importorskip("fastapi")
from fastapi.testclient import TestClient  # noqa: E402

from backend.app.main import app  # noqa: E402
from tests.test_drawing import FAIL_PLAN, OFFICE_ROOM, PASS_PLAN, SAMPLE_PLAN  # noqa: E402

client = TestClient(app)


def test_health_engine_version():
    body = client.get("/health").json()
    assert body["engine_version"] == "1.10.0"


def test_suggest_layout_endpoint():
    r = client.post("/drawing/suggest-layout", json={"inputs": {
        "room": OFFICE_ROOM, "luminaire_id": "led_panel_600x600_36w"}})
    assert r.status_code == 200
    values = r.json()["values"]
    assert values["luminaire_count"] == 8
    assert values["detector_count"] == 2
    assert len(values["devices"]) == 10


def test_route_and_validate_endpoints():
    r = client.post("/drawing/route", json={"inputs": {
        "plan": SAMPLE_PLAN, "route_height_m": 3.0}})
    assert r.status_code == 200
    assert r.json()["values"]["total_length_m"] == pytest.approx(16.2)

    r = client.post("/drawing/validate", json={"inputs": {"plan": PASS_PLAN}})
    assert r.status_code == 200
    assert r.json()["ok"] is True

    r = client.post("/drawing/validate", json={"inputs": {"plan": FAIL_PLAN}})
    assert r.status_code == 200
    assert r.json()["ok"] is False
    assert r.json()["values"]["error_count"] == 4


def test_export_endpoints():
    r = client.post("/drawing/export", json={"inputs": {"plan": SAMPLE_PLAN}})
    assert r.status_code == 200
    values = r.json()["values"]
    assert values["dxf_entity_count"] == 28
    assert values["svg"].startswith("<svg")

    r = client.post("/drawing/export/svg", json={"inputs": {"plan": SAMPLE_PLAN}})
    assert r.status_code == 200
    assert r.headers["content-type"].startswith("image/svg+xml")
    assert "<svg" in r.text

    r = client.post("/drawing/export/dxf", json={"inputs": {"plan": SAMPLE_PLAN}})
    assert r.status_code == 200
    assert "ENTITIES" in r.text and "E-LIGHT" in r.text


def test_calculations_dispatch_drawing_ids():
    r = client.post("/calculations/run", json={
        "calculator": "drawing_route",
        "inputs": {"plan": SAMPLE_PLAN, "route_height_m": 3.0}})
    assert r.status_code == 200
    assert r.json()["values"]["total_bends"] == 5


def test_validation_surfaces_422():
    r = client.post("/drawing/route", json={"inputs": {"plan": {"rooms": []}}})
    assert r.status_code == 422
    assert r.json()["detail"]["field"] == "plan.rooms"
