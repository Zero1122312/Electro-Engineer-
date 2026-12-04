"""Backend API tests (Phase 2). Skipped cleanly when FastAPI is absent."""

import pytest

pytest.importorskip("fastapi")
pytest.importorskip("httpx")

from fastapi.testclient import TestClient  # noqa: E402

from backend.app.main import app  # noqa: E402

client = TestClient(app)


def test_health():
    resp = client.get("/health")
    assert resp.status_code == 200
    body = resp.json()
    assert body["status"] == "ok"
    assert body["engine_version"] == "1.11.0"
    assert body["codes_dataset_version"] == "phase10-seed-1"


def test_list_standards_and_filter():
    resp = client.get("/standards")
    assert resp.status_code == 200
    assert len(resp.json()) >= 9
    eg = client.get("/standards", params={"country": "EG"})
    assert [s["id"] for s in eg.json()] == ["eg-code", "eg-fire-code"]


def test_search_arabic_and_english():
    hits = client.get("/standards/search", params={"q": "هبوط الجهد"}).json()
    assert hits[0]["clause"]["id"] == "iec60364-5-52:525"
    hits = client.get("/standards/search", params={"q": "ampacity"}).json()
    assert any(h["clause"] and h["clause"]["id"] == "iec60364-5-52:523" for h in hits)


def test_clause_detail_and_404():
    resp = client.get("/standards/clauses/iec60364-4-43:433")
    assert resp.status_code == 200
    assert resp.json()["topic"] == "protection"
    assert client.get("/standards/clauses/nope:1").status_code == 404
    assert client.get("/standards/nope").status_code == 404


def test_project_crud_and_calculations():
    created = client.post(
        "/projects",
        json={"name": "Hospital Block A", "client": "Client", "site": "Cairo",
              "jurisdiction": "EG", "standard_edition_id": "eg-code"},
    )
    assert created.status_code == 201
    project = created.json()
    pid = project["id"]
    assert project["calculation_count"] == 0

    calc = client.post(
        "/calculations/run",
        json={"calculator": "size_cable",
              "inputs": {"load_power_kw": 15, "voltage_v": 400, "phases": 3,
                         "pf": 0.85, "length_m": 50}},
    )
    assert calc.status_code == 200
    result = calc.json()
    assert any(c["clause_id"] == "iec60364-5-52:523" for c in result["clause_refs"])

    saved = client.post(
        f"/projects/{pid}/calculations",
        json={"title": "Main feeder", "result": result},
    )
    assert saved.status_code == 201

    listed = client.get(f"/projects/{pid}/calculations")
    assert len(listed.json()) == 1
    assert client.get(f"/projects/{pid}").json()["calculation_count"] == 1

    updated = client.put(
        f"/projects/{pid}",
        json={"name": "Hospital Block A (rev 2)", "jurisdiction": "EG"},
    )
    assert updated.json()["name"].endswith("(rev 2)")

    assert client.delete(f"/projects/{pid}").status_code == 204
    assert client.get(f"/projects/{pid}").status_code == 404


def test_calculation_validation_error_is_422():
    resp = client.post(
        "/calculations/run",
        json={"calculator": "voltage_drop",
              "inputs": {"current_a": -5, "length_m": 50, "size_mm2": 10}},
    )
    assert resp.status_code == 422
    assert resp.json()["detail"]["field"] == "current_a"


def test_openapi_available():
    resp = client.get("/openapi.json")
    assert resp.status_code == 200
    assert "/standards/search" in resp.json()["paths"]
