"""Phase 6 fire & ELV API tests (FastAPI TestClient, in-memory store)."""

import pytest

fastapi = pytest.importorskip("fastapi")
from fastapi.testclient import TestClient  # noqa: E402

from backend.app.main import app  # noqa: E402

client = TestClient(app)


def test_health_engine_version():
    body = client.get("/health").json()
    assert body["engine_version"] == "1.13.0"
    assert body["codes_dataset_version"] == "phase13-seed-1"


def test_detector_layout_endpoint_matches_vector_y():
    r = client.post("/fire/detector-layout", json={"inputs": {
        "length_m": 12, "width_m": 8, "ceiling_height_m": 3}})
    assert r.status_code == 200
    body = r.json()
    assert body["calculator"] == "detector_layout"
    assert body["values"]["n_detectors"] == 4
    assert len(body["values"]["positions"]) == 4
    assert any(c["clause_id"] == "en5414:detector-siting"
               for c in body["clause_refs"])


def test_loop_battery_sounder_endpoints():
    r = client.post("/fire/loop", json={"inputs": {
        "detectors": 100, "call_points": 20, "sounders": 10,
        "io_modules": 6, "loop_length_m": 800}})
    assert r.status_code == 200
    assert r.json()["values"]["loops_required"] == 2
    assert r.json()["values"]["end_voltage_break_v"] == pytest.approx(
        21.218666666666667)

    r = client.post("/fire/battery", json={"inputs": {
        "quiescent_current_ma": 500, "alarm_current_ma": 2000}})
    assert r.status_code == 200
    assert r.json()["values"]["selected_ah"] == 17.0

    r = client.post("/fire/sounder", json={"inputs": {
        "area_m2": 2000, "ambient_noise_dba": 70}})
    assert r.status_code == 200
    assert r.json()["values"]["sounder_count"] == 13


def test_elv_endpoints():
    r = client.post("/elv/cctv", json={"inputs": {
        "cameras": [
            {"count": 16, "watts_each": 7, "bitrate_mbps_each": 4,
             "record_hours_per_day": 24, "motion_pct": 50},
            {"count": 4, "poe_class": "at", "bitrate_mbps_each": 8,
             "record_hours_per_day": 24, "motion_pct": 100},
        ],
        "switch_poe_budget_w": 370, "disk_size_tb": 8}})
    assert r.status_code == 200
    body = r.json()
    assert body["calculator"] == "cctv_budget"
    assert body["values"]["disks_required"] == 3
    assert any(c["clause_id"] == "ieee8023:poe" for c in body["clause_refs"])

    r = client.post("/elv/access-control", json={"inputs": {
        "doors": 8, "lock_type": "strike", "psu_current_a": 5}})
    assert r.status_code == 200
    assert r.json()["values"]["battery_selected_ah"] == 17.0

    r = client.post("/elv/structured-cabling", json={"inputs": {
        "horizontal_length_m": 80, "patch_cord_m": 8, "pd_power_w": 20}})
    assert r.status_code == 200
    assert r.json()["values"]["pd_voltage_v"] == pytest.approx(
        44.262280227062305)


def test_calculations_run_accepts_fire_elv_calculators():
    r = client.post("/calculations/run", json={
        "calculator": "fire_battery",
        "inputs": {"quiescent_current_ma": 500,
                   "alarm_current_ma": 2000}})
    assert r.status_code == 200
    assert r.json()["calculator"] == "fire_battery"


def test_fire_elv_validation_error_shape():
    r = client.post("/fire/battery", json={"inputs": {
        "quiescent_current_ma": 500, "alarm_current_ma": 400}})
    assert r.status_code == 422
    assert r.json()["detail"]["field"] == "alarm_current_ma"

    r = client.post("/elv/cctv", json={"inputs": {
        "cameras": [{"count": 2}]}})
    assert r.status_code == 422
    assert r.json()["detail"]["field"] == "cameras[0].watts_each"
