"""Phase 11 Project Manager API tests."""

import pytest

pytest.importorskip("fastapi")
pytest.importorskip("httpx")

from fastapi.testclient import TestClient  # noqa: E402

from backend.app.main import app  # noqa: E402

client = TestClient(app)
TODAY = "2026-12-10"


def _project(name="Tower B"):
    r = client.post("/projects", json={"name": name, "jurisdiction": "EG"})
    assert r.status_code == 201
    return r.json()["id"]


def test_pm_crud_and_status():
    pid = _project()
    t = client.post(f"/projects/{pid}/tasks", json={
        "title_en": "Panels", "status": "in_progress",
        "due_date": "2026-12-20", "weight": 2})
    assert t.status_code == 201, t.text
    tid = t.json()["id"]
    assert client.post(f"/projects/{pid}/tasks", json={
        "title_en": "Cables", "status": "todo",
        "due_date": "2026-12-05"}).status_code == 201
    assert client.post(f"/projects/{pid}/milestones", json={
        "name_en": "First fix", "date": "2026-11-30",
        "percent_complete": 80}).status_code == 201
    assert client.post(f"/projects/{pid}/site-progress", json={
        "date": "2026-12-08", "lighting_pct": 60, "power_pct": 40,
        "fire_pct": 20, "earthing_pct": 80}).status_code == 201
    assert client.put(f"/projects/{pid}/signoffs",
                      json={"rows": [53]}).json() == {"rows": [53]}

    tasks = client.get(f"/projects/{pid}/tasks").json()
    assert len(tasks) == 2
    upd = client.put(f"/projects/{pid}/tasks/{tid}", json={
        "title_en": "Panels", "status": "done",
        "due_date": "2026-12-20", "weight": 2})
    assert upd.json()["status"] == "done"

    status = client.get(f"/projects/{pid}/status",
                        params={"today": TODAY}).json()
    v = status["values"]
    # tasks: (100*2 + 0)/3 = 66.67; site 50; overall 58.33 (58.335->58.33/58.34 by rounding)
    assert v["task_progress_pct"] == 66.67
    assert v["site_progress_pct"] == 50.0
    assert v["health"] == "overdue"  # milestone past due at 80 %
    assert v["tasks_overdue"] == 1
    assert v["open_issues_total"] == 1 + 1  # overdue task + sign-off row

    assert client.delete(f"/projects/{pid}/tasks/{tid}").status_code == 204
    assert len(client.get(f"/projects/{pid}/tasks").json()) == 1


def test_pm_validation_and_404():
    pid = _project("Villa")
    bad = client.post(f"/projects/{pid}/tasks", json={"status": "doing"})
    assert bad.status_code == 422
    bad2 = client.post(f"/projects/{pid}/site-progress",
                       json={"date": "2026-12-01", "lighting_pct": 140})
    assert bad2.status_code == 422
    assert client.get("/projects/nope/status").status_code == 404
    assert client.get(f"/projects/{pid}/tasks/nope").status_code in (404, 405)


def test_pm_register_report_dashboard():
    pid = _project("Hospital")
    calc = {"calculator": "boq_pricing", "values": {"grand_total_egp": 5000},
            "ok": True, "inputs": {}, "steps": [], "assumptions": [],
            "warnings": [], "references": [], "clause_refs": [],
            "engine_version": "1.10.0", "created_at": "2026-12-03"}
    r = client.post(f"/projects/{pid}/calculations",
                    json={"title": "BOQ", "result": calc})
    assert r.status_code == 201, r.text

    reg = client.get(f"/projects/{pid}/register").json()
    assert reg["values"]["boq_count"] == 1

    rep = client.get(f"/projects/{pid}/progress-report",
                     params={"today": TODAY}).json()
    assert rep["calculator"] == "pm_progress_report"
    assert rep["values"]["document_count"] == 1
    text = client.get(f"/projects/{pid}/progress-report",
                      params={"today": TODAY, "format": "text"})
    assert "PROGRESS REPORT" in text.text

    dash = client.get("/projects/dashboard/summary",
                      params={"today": TODAY}).json()
    assert dash["calculator"] == "pm_dashboard"
    assert dash["values"]["project_count"] >= 1
    assert dash["values"]["total_boq_egp"] >= 5000

    run = client.post("/calculations/run", json={
        "calculator": "pm_project_status",
        "inputs": {"project": {"name": "X"}, "today": TODAY}})
    assert run.status_code == 200, run.text
    assert run.json()["values"]["health"] == "no_schedule"
