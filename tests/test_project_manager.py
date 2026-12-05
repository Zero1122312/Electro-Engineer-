"""Phase 11 Project Manager engine tests (hand-computed cases)."""

import pytest

from calculation_engine import (
    ENGINE_VERSION,
    ValidationError,
    dashboard_summary,
    document_register,
    progress_report,
    progress_report_text,
    project_status,
)

TODAY = "2026-12-10"

PROJECT = {
    "name": "Tower B",
    "client": "C",
    "site": "Cairo",
    "tasks": [
        {"id": "t1", "title_en": "Design", "status": "done",
         "due_date": "2026-12-01", "weight": 1},
        {"id": "t2", "title_en": "Panels", "status": "in_progress",
         "due_date": "2026-12-20", "weight": 2},
        {"id": "t3", "title_en": "Cables", "status": "todo",
         "due_date": "2026-12-05", "weight": 1},
        {"id": "t4", "title_en": "Testing", "status": "blocked",
         "due_date": "2026-12-15", "weight": 1},
    ],
    "milestones": [
        {"id": "m1", "name_en": "Design freeze", "date": "2026-12-05",
         "percent_complete": 100},
        {"id": "m2", "name_en": "Panels delivered", "date": "2026-12-20",
         "percent_complete": 50},
        {"id": "m3", "name_en": "First fix", "date": "2026-11-30",
         "percent_complete": 80},
    ],
    "site_progress": [
        {"date": "2026-12-01", "lighting_pct": 20, "power_pct": 10,
         "fire_pct": 0, "earthing_pct": 0},
        {"date": "2026-12-08", "lighting_pct": 60, "power_pct": 40,
         "fire_pct": 20, "earthing_pct": 80},
    ],
    "calculations": [
        {"id": "c1", "title": "Panel DB-1", "created_at": "2026-12-02",
         "result": {"calculator": "panel_design",
                    "values": {"circuits_failed": 2}, "ok": False}},
        {"id": "c2", "title": "Loads", "created_at": "2026-12-02",
         "result": {"calculator": "load_schedule",
                    "values": {"demand_kw": 12.5}, "ok": True}},
        {"id": "c3", "title": "BOQ", "created_at": "2026-12-03",
         "result": {"calculator": "boq_pricing",
                    "values": {"grand_total_egp": 100000}, "ok": True}},
        {"id": "c4", "title": "Tests", "created_at": "2026-12-04",
         "result": {"calculator": "test_session",
                    "values": {"failed_records": 3}, "ok": False}},
    ],
    "pending_signoffs": [53, 55],
}


def test_engine_version():
    assert ENGINE_VERSION == "1.14.0"
    assert project_status(project=PROJECT, today=TODAY).engine_version == "1.14.0"


def test_status_hand_computed():
    r = project_status(project=PROJECT, today=TODAY)
    v = r.values
    # tasks: (100*1 + 50*2 + 0 + 0) / 5 = 40; site latest mean = 50.
    assert v["task_progress_pct"] == 40.0
    assert v["site_progress_pct"] == 50.0
    assert v["overall_progress_pct"] == 45.0
    assert v["tasks_done"] == 1 and v["tasks_overdue"] == 1
    assert v["tasks_blocked"] == 1
    assert v["milestones_overdue"] == 1 and v["milestones_at_risk"] == 1
    assert v["health"] == "overdue" and v["health_code"] == 2
    assert v["next_milestone_days"] == 10
    assert v["next_milestone"]["name_en"] == "Panels delivered"
    # open issues: 2 failed calcs + 1 overdue + 1 blocked + 2 sign-offs.
    assert v["open_issues_total"] == 6
    assert v["failed_circuits"] == 2 and v["failed_test_records"] == 3
    assert v["boq_total_egp"] == 100000.0 and v["demand_kw"] == 12.5
    assert r.ok is False
    kinds = [i["kind"] for i in v["issues"]]
    assert kinds.count("failed_calculation") == 2
    assert "pending_signoff" in kinds


def test_status_on_track_and_empty():
    p = {"name": "Villa",
         "tasks": [{"title_en": "All", "status": "done",
                    "due_date": "2026-12-01"}],
         "milestones": [{"name_en": "Done", "date": "2027-01-01",
                         "percent_complete": 100}],
         "site_progress": [{"date": "2026-12-09", "lighting_pct": 100,
                            "power_pct": 100, "fire_pct": 100,
                            "earthing_pct": 100}]}
    r = project_status(project=p, today=TODAY)
    assert r.values["overall_progress_pct"] == 100.0
    assert r.values["health"] == "on_track" and r.ok is True
    assert r.values["boq_total_egp"] == -1.0  # absent sentinel

    empty = project_status(project={"name": "New"}, today=TODAY)
    assert empty.values["health"] == "no_schedule"
    assert empty.values["overall_progress_pct"] == 0.0
    assert "warn_pm_no_progress" in empty.warnings


def test_status_at_risk_via_blocked_only():
    p = {"name": "X",
         "tasks": [{"title_en": "A", "status": "blocked",
                    "due_date": "2027-01-01"}],
         "milestones": [{"name_en": "Far", "date": "2027-06-01",
                         "percent_complete": 10}]}
    r = project_status(project=p, today=TODAY)
    assert r.values["health"] == "at_risk"
    assert r.values["task_progress_pct"] == 0.0
    assert r.values["site_progress_pct"] == -1.0
    assert r.values["overall_progress_pct"] == 0.0


def test_status_validation():
    with pytest.raises(ValidationError):
        project_status(project={"name": "X", "tasks": [
            {"status": "doing"}]}, today=TODAY)
    with pytest.raises(ValidationError):
        project_status(project={"name": "X", "milestones": [
            {"date": "2026-13-01", "percent_complete": 10}]}, today=TODAY)
    with pytest.raises(ValidationError):
        project_status(project={"name": "X", "site_progress": [
            {"date": "2026-12-01", "lighting_pct": 140}]}, today=TODAY)
    with pytest.raises(ValidationError):
        project_status(project=PROJECT, today="not-a-date")


def test_register_versions():
    calcs = [
        {"id": "d1", "title": "BOQ", "created_at": "2026-12-01",
         "result": {"calculator": "boq_pricing", "values": {}, "ok": True}},
        {"id": "d2", "title": "BOQ", "created_at": "2026-12-03",
         "result": {"calculator": "boq_pricing", "values": {}, "ok": True}},
        {"id": "d3", "title": "Pack", "created_at": "2026-12-04",
         "result": {"calculator": "report_pack", "values": {}, "ok": True}},
        {"id": "d4", "title": "Plan A", "created_at": "2026-12-02",
         "result": {"calculator": "drawing_export", "values": {}, "ok": True}},
        {"id": "d5", "title": "Tests", "created_at": "2026-12-05",
         "result": {"calculator": "test_session", "values": {}, "ok": True}},
        {"id": "d6", "title": "Feeder", "created_at": "2026-12-02",
         "result": {"calculator": "size_cable", "values": {}, "ok": True}},
    ]
    r = document_register(calculations=calcs)
    v = r.values
    assert v["document_count"] == 6
    assert (v["boq_count"], v["plan_count"], v["certificate_count"]) == (2, 1, 1)
    assert v["current_count"] == 5
    boqs = [d for d in v["documents"] if d["kind"] == "boq"]
    assert [(d["version"], d["current"]) for d in boqs] == [(2, True), (1, False)]
    # newest first
    assert v["documents"][0]["title"] == "Tests"


def test_dashboard_totals():
    p2 = {"name": "Villa",
          "tasks": [{"title_en": "All", "status": "done",
                     "due_date": "2026-12-01"}],
          "milestones": [{"name_en": "Done", "date": "2027-01-01",
                          "percent_complete": 100}],
          "site_progress": [{"date": "2026-12-09", "lighting_pct": 100,
                             "power_pct": 100, "fire_pct": 100,
                             "earthing_pct": 100}],
          "calculations": [
              {"title": "L", "created_at": "2026-12-01",
               "result": {"calculator": "load_schedule",
                          "values": {"demand_kw": 5}, "ok": True}},
              {"title": "B", "created_at": "2026-12-01",
               "result": {"calculator": "boq_pricing",
                          "values": {"grand_total_egp": 50000}, "ok": True}}]}
    r = dashboard_summary(projects=[PROJECT, p2], today=TODAY)
    v = r.values
    assert v["project_count"] == 2
    assert v["total_boq_egp"] == 150000.0
    assert v["total_demand_kw"] == 17.5
    assert v["avg_progress_pct"] == 72.5
    assert v["projects_overdue"] == 1 and v["total_open_issues"] == 6
    assert r.ok is False
    assert dashboard_summary(projects=[], today=TODAY).values["project_count"] == 0


def test_progress_report_and_text():
    r = progress_report(project=PROJECT, today=TODAY)
    v = r.values
    assert v["overall_progress_pct"] == 45.0
    assert v["document_count"] == 4
    assert v["task_status_counts"] == {"todo": 1, "in_progress": 1,
                                       "done": 1, "blocked": 1}
    assert len(v["site_series"]) == 2
    assert v["toc"][0]["section"] == "cover"
    text = progress_report_text(v)
    assert "PROGRESS REPORT" in text and "Panels delivered" in text
    assert "failed_calculation" in text
