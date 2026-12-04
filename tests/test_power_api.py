"""Phase 5 power API tests (FastAPI TestClient, in-memory store)."""

import pytest

fastapi = pytest.importorskip("fastapi")
from fastapi.testclient import TestClient  # noqa: E402

from backend.app.main import app  # noqa: E402

client = TestClient(app)


def test_health_engine_version():
    body = client.get("/health").json()
    assert body["engine_version"] == "1.13.0"
    assert body["codes_dataset_version"] == "phase13-seed-1"


def test_transformer_endpoint_matches_vector_s():
    r = client.post("/power/transformer", json={"inputs": {
        "demand_kva": 400, "loading_target": 0.8, "pf": 0.9,
        "voltage_v": 400}})
    assert r.status_code == 200
    body = r.json()
    assert body["calculator"] == "transformer_sizing"
    assert body["values"]["selected_kva"] == 500
    assert body["values"]["loading_pct"] == pytest.approx(80.0)
    assert any(c["clause_id"] == "eg-code:power-supply"
               for c in body["clause_refs"])


def test_generator_ups_pf_earthing_endpoints():
    r = client.post("/power/generator", json={"inputs": {
        "running_kw": 100, "largest_motor_kw": 30, "start_method": "vsd"}})
    assert r.status_code == 200
    assert r.json()["values"]["selected_kva"] == 150

    r = client.post("/power/ups", json={"inputs": {
        "load_kw": 18, "autonomy_min": 15}})
    assert r.status_code == 200
    assert r.json()["values"]["block_ah"] == 38

    r = client.post("/power/pf-correction", json={"inputs": {
        "load_kw": 100, "pf_initial": 0.75, "pf_target": 0.95,
        "short_circuit_kva": 1500}})
    assert r.status_code == 200
    assert r.json()["values"]["detuned_recommended"] is True

    r = client.post("/power/earthing", json={"inputs": {
        "soil_resistivity_ohm_m": 100, "rod_count": 4, "target_ohm": 10}})
    assert r.status_code == 200
    assert r.json()["values"]["required_rods"] == 5
    assert r.json()["ok"] is False


def test_sld_and_incoming_device_endpoints():
    r = client.post("/power/sld", json={"inputs": {
        "panel": {"name": "MDB-1", "incoming_in_a": 250,
                  "busbar_suggested_a": 250, "ik_ka": 18},
        "circuits": [{"name": "Lighting", "phases": 1,
                      "assigned_phase": "L1", "breaker_in_a": 16,
                      "breaker_curve": "B", "cable_size_mm2": 2.5,
                      "length_m": 30, "demand_kw": 2.3, "ok": True}],
        "source": {"label": "Transformer 500 kVA"}}})
    assert r.status_code == 200
    body = r.json()
    assert body["values"]["feeder_count"] == 1
    assert body["values"]["sld_svg"].startswith("<svg")
    assert body["values"]["sld_data"]["panel_name"] == "MDB-1"

    r = client.post("/power/incoming-device", json={"inputs": {
        "required_a": 900, "ik_ka": 40}})
    assert r.status_code == 200
    assert r.json()["device"]["device_type"] == "MCCB"
    assert r.json()["device"]["rating_a"] == 1000


def test_calculations_run_accepts_power_calculators():
    r = client.post("/calculations/run", json={
        "calculator": "earthing",
        "inputs": {"soil_resistivity_ohm_m": 100, "rod_count": 2}})
    assert r.status_code == 200
    assert r.json()["calculator"] == "earthing"


def test_power_validation_error_shape():
    r = client.post("/power/transformer", json={"inputs": {
        "demand_kva": 100, "demand_kw": 90}})
    assert r.status_code == 422
    assert r.json()["detail"]["field"] == "demand_kva"
