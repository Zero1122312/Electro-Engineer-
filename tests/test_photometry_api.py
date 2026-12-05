"""Phase 13 — photometry/UGR/daylight/DXF API tests."""

import pytest

pytest.importorskip("fastapi")
pytest.importorskip("httpx")

from fastapi.testclient import TestClient  # noqa: E402

from backend.app.main import app  # noqa: E402
from calculation_engine.photometry import SAMPLE_IES, SAMPLE_LDT

client = TestClient(app)


def test_health_versions():
    body = client.get("/health").json()
    assert body["engine_version"] == "1.15.0"
    assert body["codes_dataset_version"] == "phase13-seed-1"


def test_photometry_import_ies():
    r = client.post("/photometry/import", json={
        "text": SAMPLE_IES, "filename": "synthetic_panel.ies"})
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["calculator"] == "photometry_import"
    assert body["values"]["total_flux_lm"] > 3300
    assert body["values"]["luminaire"]["verification_status"] == "manufacturer_file"


def test_photometry_import_save_and_resolve():
    r = client.post("/photometry/import", json={
        "text": SAMPLE_LDT, "filename": "synthetic_downlight.ldt", "save": True})
    assert r.status_code == 200, r.text
    lum_id = r.json()["saved_luminaire"]["id"]
    assert lum_id.startswith("custom-imported-")
    got = client.get(f"/lighting/luminaires/{lum_id}")
    assert got.status_code == 200
    assert got.json()["photometry"]["format"] == "ldt"
    grid = client.post("/lighting/point-grid", json={"inputs": {
        "length_m": 4, "width_m": 3, "ceiling_height_m": 3.0,
        "working_plane_height_m": 0.75, "luminaire_id": lum_id,
        "rows": 2, "cols": 2}})
    assert grid.status_code == 200, grid.text
    assert grid.json()["values"]["e_avg_lux"] > 0


def test_photometry_import_bad_file_422():
    r = client.post("/photometry/import", json={"text": "garbage", "filename": "x.ies"})
    assert r.status_code == 422


def test_ugr_endpoint():
    r = client.post("/lighting/ugr", json={"inputs": {
        "length_m": 6, "width_m": 4, "ceiling_height_m": 3.0,
        "luminaire_id": "led_panel_600x600_36w", "rows": 2, "cols": 3,
        "space_type": "office"}})
    assert r.status_code == 200, r.text
    assert r.json()["values"]["ugr_limit"] == 19.0


def test_daylight_endpoint():
    r = client.post("/lighting/daylight", json={"inputs": {
        "length_m": 6, "width_m": 4, "ceiling_height_m": 3.0,
        "window_area_m2": 4.5, "installed_power_w": 216}})
    assert r.status_code == 200, r.text
    assert abs(r.json()["values"]["leni_kwh_m2_yr"] - 16.2) < 1e-9


def test_dxf_import_endpoint_and_dispatch():
    dxf = "\n".join([
        "0", "SECTION", "2", "HEADER", "9", "$INSUNITS", "70", "6",
        "0", "ENDSEC", "0", "SECTION", "2", "ENTITIES",
        "0", "LWPOLYLINE", "8", "A-WALL", "90", "4", "70", "1",
        "10", "0", "20", "0", "10", "6", "20", "0",
        "10", "6", "20", "4", "10", "0", "20", "4",
        "0", "ENDSEC", "0", "EOF"]) + "\n"
    r = client.post("/drawing/import-dxf", json={"inputs": {"dxf_text": dxf}})
    assert r.status_code == 200, r.text
    assert r.json()["values"]["room_count"] == 1
    r2 = client.post("/calculations/run", json={
        "calculator": "lighting_isolux",
        "inputs": {"grid_lux": [[0, 10], [10, 20]], "grid_x_m": [0, 1],
                   "grid_y_m": [0, 1], "levels": [5, 15]}})
    assert r2.status_code == 200, r2.text
    assert r2.json()["values"]["total_segments"] == 2


def test_space_types_carry_ugr_limit():
    body = client.get("/lighting/space-types").json()
    office = [s for s in body if s["id"] == "office"][0]
    assert office["ugr_limit"] == 19.0
