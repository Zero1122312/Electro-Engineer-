"""Phase 4 backend panel API tests (skipped cleanly without FastAPI)."""

import pytest

pytest.importorskip("fastapi")

from fastapi.testclient import TestClient  # noqa: E402

from backend.app.main import app  # noqa: E402

client = TestClient(app)

PANEL_INPUTS = {
    "panel": {"name": "DB-1", "phases": 3, "voltage_v": 400,
              "earthing_system": "TN", "diversity": 0.9},
    "circuits": [
        {"name": "Lighting", "load_kw": 2.3, "pf": 0.95, "phases": 1,
         "phase": "L1", "length_m": 30, "breaker_curve": "B", "rcd_ma": 30},
        {"name": "AC", "load_kw": 7.5, "pf": 0.85, "phases": 3, "length_m": 20},
    ],
    "fault": {"source_type": "transformer", "transformer_kva": 500,
              "uk_pct": 5, "xr_ratio": 5,
              "cable_chain": [{"length_m": 20, "size_mm2": 240}]},
}


def test_fault_level_endpoint():
    resp = client.post(
        "/panels/fault-level",
        json={"inputs": {"transformer_kva": 500, "uk_pct": 5, "xr_ratio": 5,
                         "cable_chain": [{"length_m": 20, "size_mm2": 240}]}},
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["calculator"] == "fault_level"
    assert body["values"]["ik_ka"] == pytest.approx(13.554498160610985, rel=1e-9)
    assert body["engine_version"] == "1.13.0"
    assert body["clause_refs"]


def test_panel_calculate_endpoint():
    resp = client.post("/panels/calculate", json={"inputs": PANEL_INPUTS})
    assert resp.status_code == 200
    body = resp.json()
    assert body["calculator"] == "panel_design"
    assert body["values"]["circuits_passed"] == 2
    assert len(body["values"]["circuits"]) == 2
    assert body["values"]["busbar_suggested_a"] is not None


def test_panel_via_calculations_run():
    resp = client.post(
        "/calculations/run",
        json={"calculator": "panel_design", "inputs": PANEL_INPUTS},
    )
    assert resp.status_code == 200
    assert resp.json()["calculator"] == "panel_design"


def test_panel_validation_error_shape():
    resp = client.post(
        "/panels/calculate",
        json={"inputs": {"panel": {"name": "X"}, "circuits": [], "ik_ka": 10}},
    )
    assert resp.status_code == 422
    detail = resp.json()["detail"]
    assert detail["field"] == "circuits"


def test_fault_level_validation_error_shape():
    resp = client.post("/panels/fault-level", json={"inputs": {"source_type": "utility"}})
    assert resp.status_code == 422
    assert "field" in resp.json()["detail"]
