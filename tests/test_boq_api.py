"""Phase 8 BOQ & reports API tests (FastAPI TestClient)."""

import io
import zipfile

import pytest

fastapi = pytest.importorskip("fastapi")
from fastapi.testclient import TestClient  # noqa: E402

from backend.app.main import app  # noqa: E402
from tests.test_boq import CALCS  # noqa: E402

client = TestClient(app)


def test_rates_endpoint():
    body = client.get("/boq/rates").json()
    assert body["currency"] == "EGP"
    codes = {r["code"] for r in body["rates"]}
    assert "ENC-2R" in codes and "DET-SMOKE" in codes


def test_takeoff_and_price_endpoints_match_vectors():
    r = client.post("/boq/takeoff", json={"inputs": {
        "calculations": CALCS, "waste_pct": 10}})
    assert r.status_code == 200
    assert r.json()["values"]["item_count"] == 9

    r = client.post("/boq/price", json={"inputs": {
        "items": r.json()["values"]["items"],
        "contingency_pct": 5, "vat_pct": 14}})
    assert r.status_code == 200
    values = r.json()["values"]
    assert values["grand_total_egp"] == pytest.approx(77702.12, abs=0.01)


def test_cable_schedule_and_report_pack_endpoints():
    r = client.post("/boq/cable-schedule", json={"inputs": {
        "calculations": CALCS, "waste_pct": 10}})
    assert r.status_code == 200
    assert r.json()["values"]["total_length_with_waste_m"] == pytest.approx(71.5)

    r = client.post("/boq/report-pack", json={"inputs": {
        "project_name": "Sample", "calculations": CALCS}})
    assert r.status_code == 200
    assert "pack_text" in r.json()["values"]


def test_xlsx_and_csv_exports():
    payload = {"inputs": {
        "items": [{"code": "CAM", "qty": 4, "section": "elv"}],
        "contingency_pct": 0, "vat_pct": 0}}
    r = client.post("/boq/export/xlsx", json=payload)
    assert r.status_code == 200
    with zipfile.ZipFile(io.BytesIO(r.content)) as z:
        assert "xl/worksheets/sheet1.xml" in z.namelist()

    r = client.post("/boq/export/csv", json=payload)
    assert r.status_code == 200
    assert "CAM" in r.text


def test_calculations_dispatch_boq_ids():
    r = client.post("/calculations/run", json={
        "calculator": "boq_pricing",
        "inputs": {"items": [{"code": "ROD", "qty": 2, "section": "earthing"}],
                   "contingency_pct": 0, "vat_pct": 0}})
    assert r.status_code == 200
    assert r.json()["values"]["grand_total_egp"] == pytest.approx(2800.0)


def test_validation_surfaces_422():
    r = client.post("/boq/takeoff", json={"inputs": {"calculations": []}})
    assert r.status_code == 422
