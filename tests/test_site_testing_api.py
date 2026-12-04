"""Phase 7 site & testing API tests (FastAPI TestClient)."""

import pytest

fastapi = pytest.importorskip("fastapi")
from fastapi.testclient import TestClient  # noqa: E402

from backend.app.main import app  # noqa: E402

client = TestClient(app)


def test_health_engine_version():
    body = client.get("/health").json()
    assert body["engine_version"] == "1.12.0"
    assert body["codes_dataset_version"] == "phase13-seed-1"


def test_insulation_endpoint_matches_vector_af():
    r = client.post("/testing/insulation", json={"inputs": {
        "measured_mohm": 2.0, "circuit_voltage_v": 400,
        "test_voltage_v": 500, "ambient_temp_c": 30}})
    assert r.status_code == 200
    body = r.json()
    assert body["calculator"] == "insulation_test"
    assert body["values"]["corrected_resistance_mohm"] == pytest.approx(4.0)
    assert body["ok"] is True
    assert any(c["clause_id"] == "iec-60364-6:6.4.3.3"
               for c in body["clause_refs"])


def test_loop_and_rcd_endpoints():
    r = client.post("/testing/loop-impedance", json={"inputs": {
        "measured_zs_ohm": 0.8, "breaker_in_a": 16, "breaker_curve": "C"}})
    assert r.status_code == 200
    assert r.json()["values"]["zs_max_ohm"] == pytest.approx(1.4375)

    r = client.post("/testing/rcd", json={"inputs": {
        "idn_ma": 30, "trip_time_1x_ms": 180, "trip_time_5x_ms": 25,
        "ramp_trip_ma": 22}})
    assert r.status_code == 200
    assert r.json()["ok"] is True


def test_earth_and_continuity_endpoints():
    r = client.post("/testing/earth-electrode", json={"inputs": {
        "measured_ra_ohm": 18, "idn_ma": 30, "electrode_length_m": 3}})
    assert r.status_code == 200
    assert r.json()["values"]["voltage_probe_distance_m"] == pytest.approx(9.3)

    r = client.post("/testing/continuity", json={"inputs": {
        "length_m": 30, "phase_size_mm2": 2.5, "cpc_size_mm2": 1.5,
        "measured_ohm": 0.58, "ze_ohm": 0.35, "breaker_in_a": 16}})
    assert r.status_code == 200
    assert r.json()["values"]["expected_r1r2_ohm"] == pytest.approx(0.56)


def test_session_and_checklist_endpoints():
    r = client.post("/testing/session", json={"inputs": {"records": [
        {"test_type": "insulation", "verdict": "pass"},
        {"test_type": "rcd", "verdict": "fail", "circuit_ref": "DB1"},
    ]}})
    assert r.status_code == 200
    assert r.json()["ok"] is False
    assert r.json()["values"]["pass_rate_pct"] == 50.0

    r = client.get("/testing/checklist-items", params={
        "panel_type": "final", "phases": 3})
    assert r.status_code == 200
    assert r.json()["count"] == 18
    assert r.json()["items"][0]["group"] == "visual"


def test_calculations_run_dispatch():
    r = client.post("/calculations/run", json={
        "calculator": "loop_impedance_test",
        "inputs": {"measured_zs_ohm": 0.8, "breaker_in_a": 16}})
    assert r.status_code == 200
    assert r.json()["calculator"] == "loop_impedance_test"


def test_validation_error_surfaces_422():
    r = client.post("/testing/rcd", json={"inputs": {"idn_ma": 30}})
    assert r.status_code == 422
