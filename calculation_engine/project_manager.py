"""Project Manager depth (Phase 11, blueprint module 12).

Deterministic project-management rollups over a saved project: tasks,
milestones, site-progress entries and the stored calculation results.
Nothing here originates engineering numbers — BOQ totals, demand and
failed-check counts are copied from stored results; progress and
schedule health are plain arithmetic over the project-management data
the user entered.

Method summary
--------------
- Task progress: weighted mean of status completion (done 100 %,
  in-progress 50 %, todo/blocked 0 %) with per-task weights (default 1).
- Site progress: for each system (lighting, power, fire, earthing) the
  latest dated entry wins; the site % is the mean of the systems that
  have data.
- Overall progress: mean of the available components (task %, site %);
  0 with a warning when neither exists.
- Milestone status: complete (>= 100 %), overdue (date before today
  and < 100 %), at-risk (due within 14 days and < 80 %), else on-track.
- Project health: overdue when any milestone is overdue; at-risk when
  any milestone is at-risk, any task is overdue or blocked; on-track
  otherwise; no-schedule when there are no tasks and no milestones.
- Open issues = failed calculations + overdue tasks + blocked tasks +
  pending sign-off rows. Failed circuits / failed test records are
  reported as detail (they already sit inside failed calculations).
- The document register auto-collects stored results into report
  packs, BOQs, plans, certificates, design packages and calculations,
  versioning repeated (kind, title) pairs chronologically.

``today`` is an explicit input (ISO date) so results are reproducible
and parity-locked with the Dart mirror (vectors BB-BE).
"""

from __future__ import annotations

from datetime import date
from typing import Any

from .clause_links import clause_refs_for
from .result import CalculationResult
from .validation import (
    ValidationError,
    require_choice,
    require_non_empty_str,
    require_range,
)

PM_DISCLAIMER = (
    "Project Manager rollups are arithmetic over the tasks, milestones, "
    "site-progress entries and stored results you entered — progress "
    "percentages, the 50 % in-progress convention, the 14-day at-risk "
    "window and the 80 % milestone threshold are management guidance "
    "defaults pending Mohamed's sign-off (TABLE_VERIFICATION row 56). "
    "Verify site progress on site before reporting it externally."
)

TASK_STATUSES = ("todo", "in_progress", "done", "blocked")
_STATUS_PCT = {"done": 100.0, "in_progress": 50.0, "todo": 0.0, "blocked": 0.0}
SITE_SYSTEMS = ("lighting", "power", "fire", "earthing")
SYSTEM_LABELS = {
    "lighting": ("Lighting", "الإضاءة"),
    "power": ("Power distribution", "توزيع القدرة"),
    "fire": ("Fire alarm", "إنذار الحريق"),
    "earthing": ("Earthing", "التأريض"),
}
HEALTH_LABELS = {
    "on_track": ("On track", "على المسار"),
    "at_risk": ("At risk", "معرض للخطر"),
    "overdue": ("Overdue", "متأخر"),
    "no_schedule": ("No schedule data", "لا توجد بيانات جدول"),
}
HEALTH_CODES = {"on_track": 0, "at_risk": 1, "overdue": 2, "no_schedule": 3}
AT_RISK_WINDOW_DAYS = 14
AT_RISK_MIN_PCT = 80.0

_CERT_CALCULATORS = (
    "insulation_test", "loop_impedance_test", "rcd_test",
    "earth_electrode_test", "continuity_test", "test_session",
    "commissioning_checklist",
)
_PLAN_CALCULATORS = (
    "drawing_suggest_layout", "drawing_route", "drawing_validate",
    "drawing_export",
)


def _round2(x: float) -> float:
    return round(x + 1e-9, 2)


def _num(v: Any, default: float = 0.0) -> float:
    try:
        return float(v)
    except (TypeError, ValueError):
        return default


def _parse_date(field: str, value: Any) -> date:
    text = str(value or "").strip()
    try:
        return date.fromisoformat(text[:10])
    except ValueError:
        raise ValidationError(
            field, f"must be an ISO date (YYYY-MM-DD), got {value!r}") from None


def _norm_calculations(raw: Any) -> list[dict[str, Any]]:
    """Accept flat result dicts or {title, created_at, result} entries."""
    if raw is None:
        return []
    if not isinstance(raw, list):
        raise ValidationError("calculations", "must be a list")
    out: list[dict[str, Any]] = []
    for i, entry in enumerate(raw):
        if not isinstance(entry, dict):
            raise ValidationError(f"calculations[{i}]", "must be a dict")
        result = entry.get("result") if isinstance(entry.get("result"), dict) else entry
        if "calculator" not in result:
            raise ValidationError(
                f"calculations[{i}]", "must carry a calculator name")
        out.append({
            "id": str(entry.get("id") or result.get("id") or f"calc-{i + 1}"),
            "calculator": str(result["calculator"]),
            "title": str(entry.get("title") or result.get("title")
                         or result["calculator"]),
            "created_at": str(entry.get("created_at")
                              or result.get("created_at") or ""),
            "values": dict(result.get("values") or {}),
            "ok": bool(result.get("ok", True)),
            "_idx": i,
        })
    return out


def _chronological(calcs: list[dict[str, Any]]) -> list[dict[str, Any]]:
    return sorted(calcs, key=lambda c: (c["created_at"], c["_idx"]))


def _latest_value(calcs: list[dict[str, Any]], calculators: tuple[str, ...],
                  keys: tuple[str, ...]) -> float | None:
    found: float | None = None
    for c in _chronological(calcs):
        if c["calculator"] in calculators:
            for k in keys:
                if c["values"].get(k) is not None:
                    found = _num(c["values"][k])
                    break
    return found


def _validate_tasks(raw: Any) -> list[dict[str, Any]]:
    if raw is None:
        return []
    if not isinstance(raw, list):
        raise ValidationError("tasks", "must be a list")
    out = []
    for i, t in enumerate(raw):
        if not isinstance(t, dict):
            raise ValidationError(f"tasks[{i}]", "must be a dict")
        status = require_choice(
            f"tasks[{i}].status", t.get("status", "todo"), TASK_STATUSES)
        weight = _num(t.get("weight"), 1.0)
        if weight <= 0:
            raise ValidationError(f"tasks[{i}].weight", "must be positive")
        due = t.get("due_date")
        out.append({
            "id": str(t.get("id") or f"task-{i + 1}"),
            "title_en": str(t.get("title_en") or t.get("title") or ""),
            "title_ar": str(t.get("title_ar") or t.get("title") or ""),
            "status": status,
            "due_date": _parse_date(f"tasks[{i}].due_date", due).isoformat()
            if due else "",
            "weight": weight,
            "linked_result_ids": [str(x) for x in
                                  (t.get("linked_result_ids") or [])],
        })
    return out


def _validate_milestones(raw: Any) -> list[dict[str, Any]]:
    if raw is None:
        return []
    if not isinstance(raw, list):
        raise ValidationError("milestones", "must be a list")
    out = []
    for i, m in enumerate(raw):
        if not isinstance(m, dict):
            raise ValidationError(f"milestones[{i}]", "must be a dict")
        pct = require_range(
            f"milestones[{i}].percent_complete",
            m.get("percent_complete", 0), 0.0, 100.0)
        out.append({
            "id": str(m.get("id") or f"milestone-{i + 1}"),
            "name_en": str(m.get("name_en") or m.get("name") or ""),
            "name_ar": str(m.get("name_ar") or m.get("name") or ""),
            "date": _parse_date(f"milestones[{i}].date", m.get("date")).isoformat(),
            "percent_complete": pct,
        })
    return out


def _validate_site_progress(raw: Any) -> list[dict[str, Any]]:
    if raw is None:
        return []
    if not isinstance(raw, list):
        raise ValidationError("site_progress", "must be a list")
    out = []
    for i, e in enumerate(raw):
        if not isinstance(e, dict):
            raise ValidationError(f"site_progress[{i}]", "must be a dict")
        entry: dict[str, Any] = {
            "id": str(e.get("id") or f"site-{i + 1}"),
            "date": _parse_date(f"site_progress[{i}].date", e.get("date")).isoformat(),
            "notes": str(e.get("notes") or ""),
        }
        for system in SITE_SYSTEMS:
            key = f"{system}_pct"
            if e.get(key) is not None:
                entry[key] = require_range(
                    f"site_progress[{i}].{key}", e[key], 0.0, 100.0)
            else:
                entry[key] = None
        out.append(entry)
    return out


def _validate_project(project: Any) -> dict[str, Any]:
    if not isinstance(project, dict):
        raise ValidationError("project", "must be a dict")
    signoffs = project.get("pending_signoffs") or []
    if not isinstance(signoffs, list):
        raise ValidationError("pending_signoffs", "must be a list of row numbers")
    return {
        "id": str(project.get("id") or ""),
        "name": require_non_empty_str("project.name", project.get("name")),
        "client": str(project.get("client") or ""),
        "site": str(project.get("site") or ""),
        "jurisdiction": str(project.get("jurisdiction") or "EG"),
        "tasks": _validate_tasks(project.get("tasks")),
        "milestones": _validate_milestones(project.get("milestones")),
        "site_progress": _validate_site_progress(project.get("site_progress")),
        "calculations": _norm_calculations(project.get("calculations")),
        "pending_signoffs": [int(_num(s)) for s in signoffs],
    }


# Public validation helpers (backend store reuses the same rules).
validate_tasks = _validate_tasks
validate_milestones = _validate_milestones
validate_site_progress = _validate_site_progress
validate_project = _validate_project


def _milestone_status(m: dict[str, Any], today: date) -> tuple[str, int]:
    days = (date.fromisoformat(m["date"]) - today).days
    if m["percent_complete"] >= 100.0:
        return "complete", days
    if days < 0:
        return "overdue", days
    if days <= AT_RISK_WINDOW_DAYS and m["percent_complete"] < AT_RISK_MIN_PCT:
        return "at_risk", days
    return "on_track", days


def _status_core(p: dict[str, Any], today: date) -> dict[str, Any]:
    tasks, milestones = p["tasks"], p["milestones"]
    calcs = p["calculations"]

    # --- progress -------------------------------------------------------
    task_pct: float | None = None
    if tasks:
        total_w = sum(t["weight"] for t in tasks)
        task_pct = _round2(
            sum(_STATUS_PCT[t["status"]] * t["weight"] for t in tasks) / total_w)
    systems: dict[str, float] = {}
    for e in sorted(p["site_progress"], key=lambda x: x["date"]):
        for system in SITE_SYSTEMS:
            if e[f"{system}_pct"] is not None:
                systems[system] = e[f"{system}_pct"]
    site_pct = _round2(sum(systems.values()) / len(systems)) if systems else None
    components = [x for x in (task_pct, site_pct) if x is not None]
    overall = _round2(sum(components) / len(components)) if components else 0.0

    # --- tasks / milestones ---------------------------------------------
    tasks_done = sum(1 for t in tasks if t["status"] == "done")
    tasks_blocked = sum(1 for t in tasks if t["status"] == "blocked")
    overdue_tasks = [
        t for t in tasks
        if t["status"] != "done" and t["due_date"]
        and date.fromisoformat(t["due_date"]) < today
    ]
    ms_rows = []
    for m in milestones:
        status, days = _milestone_status(m, today)
        ms_rows.append({**m, "status": status, "days_left": days})
    ms_overdue = sum(1 for m in ms_rows if m["status"] == "overdue")
    ms_at_risk = sum(1 for m in ms_rows if m["status"] == "at_risk")
    upcoming = [m for m in ms_rows
                if m["status"] != "complete" and m["days_left"] >= 0]
    next_ms = min(upcoming, key=lambda m: m["days_left"], default=None)

    if not tasks and not milestones:
        health = "no_schedule"
    elif ms_overdue:
        health = "overdue"
    elif ms_at_risk or overdue_tasks or tasks_blocked:
        health = "at_risk"
    else:
        health = "on_track"

    # --- stored-result rollups ------------------------------------------
    failed_calcs = [c for c in calcs if not c["ok"]]
    failed_circuits = sum(
        int(_num(c["values"].get("circuits_failed")))
        for c in calcs if c["calculator"] == "panel_design")
    failed_records = sum(
        int(_num(c["values"].get("failed_records")))
        for c in calcs if c["calculator"] == "test_session")
    boq_total = _latest_value(
        calcs, ("boq_pricing", "report_pack", "ai_design_package"),
        ("grand_total_egp", "boq_grand_total_egp"))
    demand_kw = _latest_value(
        calcs, ("load_schedule", "ai_design_package"), ("demand_kw",))

    open_issues = (len(failed_calcs) + len(overdue_tasks) + tasks_blocked
                   + len(p["pending_signoffs"]))

    issues: list[dict[str, Any]] = []
    for c in failed_calcs:
        issues.append({"kind": "failed_calculation", "ref": c["title"],
                       "calculator": c["calculator"]})
    for t in overdue_tasks:
        issues.append({"kind": "overdue_task", "ref": t["title_en"] or t["id"],
                       "due_date": t["due_date"]})
    for t in tasks:
        if t["status"] == "blocked":
            issues.append({"kind": "blocked_task", "ref": t["title_en"] or t["id"]})
    for row in p["pending_signoffs"]:
        issues.append({"kind": "pending_signoff", "ref": f"row {row}", "row": row})

    return {
        "task_pct": task_pct, "site_pct": site_pct, "overall": overall,
        "systems": systems, "tasks_done": tasks_done,
        "tasks_blocked": tasks_blocked, "overdue_tasks": overdue_tasks,
        "ms_rows": ms_rows, "ms_overdue": ms_overdue, "ms_at_risk": ms_at_risk,
        "next_ms": next_ms, "health": health,
        "failed_calcs": failed_calcs, "failed_circuits": failed_circuits,
        "failed_records": failed_records, "boq_total": boq_total,
        "demand_kw": demand_kw, "open_issues": open_issues, "issues": issues,
    }


def project_status(*, project: dict[str, Any], today: str) -> CalculationResult:
    """Progress, schedule health and open-issues rollup for one project."""
    p = _validate_project(project)
    today_d = _parse_date("today", today)
    c = _status_core(p, today_d)

    warnings: list[str] = []
    if c["task_pct"] is None and c["site_pct"] is None:
        warnings.append("warn_pm_no_progress")
    if c["health"] == "overdue":
        warnings.append("warn_pm_overdue")
    elif c["health"] == "at_risk":
        warnings.append("warn_pm_at_risk")
    if c["failed_calcs"]:
        warnings.append("warn_pm_failed_checks")
    if p["pending_signoffs"]:
        warnings.append("warn_pm_signoffs")
    warnings.append("warn_pm_guidance")

    steps = [
        f"Task progress = weighted status mean = "
        f"{c['task_pct'] if c['task_pct'] is not None else 'n/a'} % "
        f"({c['tasks_done']}/{len(p['tasks'])} done).",
        f"Site progress = mean of latest per-system entries = "
        f"{c['site_pct'] if c['site_pct'] is not None else 'n/a'} %.",
        f"Overall progress = mean of available components = {c['overall']} %.",
        f"Schedule health = {c['health']} "
        f"({c['ms_overdue']} overdue milestone(s), {c['ms_at_risk']} at-risk, "
        f"{len(c['overdue_tasks'])} overdue task(s), {c['tasks_blocked']} blocked).",
        f"Open issues = {len(c['failed_calcs'])} failed calculation(s) + "
        f"{len(c['overdue_tasks'])} overdue + {c['tasks_blocked']} blocked + "
        f"{len(p['pending_signoffs'])} pending sign-off(s) = {c['open_issues']}.",
    ]
    if c["next_ms"]:
        steps.append(
            f"Next milestone: {c['next_ms']['name_en'] or c['next_ms']['id']} "
            f"on {c['next_ms']['date']} ({c['next_ms']['days_left']} day(s)).")

    return CalculationResult(
        calculator="pm_project_status",
        inputs={"project_name": p["name"], "today": today_d.isoformat(),
                "task_count": len(p["tasks"]),
                "milestone_count": len(p["milestones"]),
                "site_entry_count": len(p["site_progress"]),
                "calculation_count": len(p["calculations"])},
        values={
            "overall_progress_pct": c["overall"],
            "task_progress_pct": c["task_pct"] if c["task_pct"] is not None else -1.0,
            "site_progress_pct": c["site_pct"] if c["site_pct"] is not None else -1.0,
            "tasks_total": len(p["tasks"]),
            "tasks_done": c["tasks_done"],
            "tasks_overdue": len(c["overdue_tasks"]),
            "tasks_blocked": c["tasks_blocked"],
            "milestones_total": len(p["milestones"]),
            "milestones_overdue": c["ms_overdue"],
            "milestones_at_risk": c["ms_at_risk"],
            "failed_calculations": len(c["failed_calcs"]),
            "failed_circuits": c["failed_circuits"],
            "failed_test_records": c["failed_records"],
            "pending_signoffs": len(p["pending_signoffs"]),
            "open_issues_total": c["open_issues"],
            "health_code": HEALTH_CODES[c["health"]],
            "boq_total_egp": c["boq_total"] if c["boq_total"] is not None else -1.0,
            "demand_kw": c["demand_kw"] if c["demand_kw"] is not None else -1.0,
            "next_milestone_days": c["next_ms"]["days_left"] if c["next_ms"] else -1,
            "health": c["health"],
            "system_progress": c["systems"],
            "milestones": c["ms_rows"],
            "next_milestone": (
                {"name_en": c["next_ms"]["name_en"],
                 "name_ar": c["next_ms"]["name_ar"],
                 "date": c["next_ms"]["date"],
                 "days_left": c["next_ms"]["days_left"]}
                if c["next_ms"] else None),
            "issues": c["issues"],
        },
        steps=steps,
        assumptions=[
            PM_DISCLAIMER,
            "In-progress tasks count 50 %; blocked tasks count 0 % and "
            "raise the at-risk health flag.",
            "BOQ total and demand are copied from the latest stored "
            "boq_pricing / load_schedule results (-1 when absent).",
        ],
        warnings=warnings,
        warning_codes=list(warnings),
        references=["Electro Engineer blueprint module 12 (Project Manager)"],
        clause_refs=clause_refs_for("pm_project_status"),
        ok=c["health"] == "on_track" and not c["failed_calcs"],
    )


# ---------------------------------------------------------------------------
# Document register
# ---------------------------------------------------------------------------

def _doc_kind(calculator: str) -> str:
    if calculator == "report_pack":
        return "report_pack"
    if calculator == "boq_pricing":
        return "boq"
    if calculator in _PLAN_CALCULATORS:
        return "plan"
    if calculator in _CERT_CALCULATORS:
        return "certificate"
    if calculator == "ai_design_package":
        return "design_package"
    return "calculation"


def _register_core(calcs: list[dict[str, Any]],
                   extra: list[dict[str, Any]]) -> list[dict[str, Any]]:
    docs: list[dict[str, Any]] = []
    for c in calcs:
        docs.append({
            "doc_id": c["id"], "kind": _doc_kind(c["calculator"]),
            "title": c["title"], "calculator": c["calculator"],
            "created_at": c["created_at"], "_idx": c["_idx"],
        })
    for i, d in enumerate(extra):
        if not isinstance(d, dict):
            raise ValidationError(f"documents[{i}]", "must be a dict")
        kind = require_choice(
            f"documents[{i}].kind", d.get("kind", "calculation"),
            ("report_pack", "boq", "plan", "certificate",
             "design_package", "calculation"))
        docs.append({
            "doc_id": str(d.get("id") or f"doc-{i + 1}"), "kind": kind,
            "title": str(d.get("title") or kind),
            "calculator": str(d.get("calculator") or ""),
            "created_at": str(d.get("created_at") or ""),
            "_idx": 100000 + i,
        })
    docs.sort(key=lambda d: (d["created_at"], d["_idx"]))
    versions: dict[tuple[str, str], int] = {}
    for d in docs:
        key = (d["kind"], d["title"].strip().lower())
        versions[key] = versions.get(key, 0) + 1
        d["version"] = versions[key]
    totals = dict(versions)
    for d in docs:
        key = (d["kind"], d["title"].strip().lower())
        d["current"] = d["version"] == totals[key]
        del d["_idx"]
    return docs


def document_register(*, calculations: list[dict[str, Any]] | None = None,
                      documents: list[dict[str, Any]] | None = None) -> CalculationResult:
    """Auto-collected, versioned register of a project's documents."""
    calcs = _norm_calculations(calculations)
    docs = _register_core(calcs, documents or [])
    counts: dict[str, int] = {}
    for d in docs:
        counts[d["kind"]] = counts.get(d["kind"], 0) + 1
    return CalculationResult(
        calculator="pm_document_register",
        inputs={"calculation_count": len(calcs),
                "extra_document_count": len(documents or [])},
        values={
            "document_count": len(docs),
            "report_pack_count": counts.get("report_pack", 0),
            "boq_count": counts.get("boq", 0),
            "plan_count": counts.get("plan", 0),
            "certificate_count": counts.get("certificate", 0),
            "design_package_count": counts.get("design_package", 0),
            "calculation_count": counts.get("calculation", 0),
            "current_count": sum(1 for d in docs if d["current"]),
            "documents": list(reversed(docs)),
        },
        steps=[
            f"Register holds {len(docs)} document(s): "
            + ", ".join(f"{k} ×{v}" for k, v in sorted(counts.items()))
            + ".",
            "Repeated (kind, title) pairs are versioned chronologically; "
            "the newest is flagged current.",
        ],
        assumptions=[PM_DISCLAIMER],
        warnings=["warn_pm_guidance"],
        warning_codes=["warn_pm_guidance"],
        references=["Electro Engineer blueprint module 12 (Project Manager)"],
        clause_refs=clause_refs_for("pm_document_register"),
        ok=True,
    )


# ---------------------------------------------------------------------------
# Multi-project dashboard
# ---------------------------------------------------------------------------

def dashboard_summary(*, projects: list[dict[str, Any]],
                      today: str) -> CalculationResult:
    """Per-project status summaries plus portfolio totals."""
    if not isinstance(projects, list):
        raise ValidationError("projects", "must be a list")
    today_d = _parse_date("today", today)
    summaries: list[dict[str, Any]] = []
    for raw in projects:
        p = _validate_project(raw)
        c = _status_core(p, today_d)
        summaries.append({
            "id": p["id"], "name": p["name"],
            "overall_progress_pct": c["overall"],
            "health": c["health"],
            "health_code": HEALTH_CODES[c["health"]],
            "boq_total_egp": c["boq_total"],
            "demand_kw": c["demand_kw"],
            "open_issues_total": c["open_issues"],
            "failed_calculations": len(c["failed_calcs"]),
            "next_milestone": (
                {"name_en": c["next_ms"]["name_en"],
                 "name_ar": c["next_ms"]["name_ar"],
                 "date": c["next_ms"]["date"],
                 "days_left": c["next_ms"]["days_left"]}
                if c["next_ms"] else None),
        })
    total_boq = _round2(sum(s["boq_total_egp"] or 0.0 for s in summaries))
    total_demand = _round2(sum(s["demand_kw"] or 0.0 for s in summaries))
    avg_progress = (_round2(sum(s["overall_progress_pct"] for s in summaries)
                            / len(summaries)) if summaries else 0.0)
    warnings = ["warn_pm_guidance"]
    if any(s["health"] == "overdue" for s in summaries):
        warnings.insert(0, "warn_pm_overdue")
    return CalculationResult(
        calculator="pm_dashboard",
        inputs={"project_count": len(summaries), "today": today_d.isoformat()},
        values={
            "project_count": len(summaries),
            "total_boq_egp": total_boq,
            "total_demand_kw": total_demand,
            "total_open_issues": sum(s["open_issues_total"] for s in summaries),
            "projects_overdue": sum(1 for s in summaries if s["health"] == "overdue"),
            "projects_at_risk": sum(1 for s in summaries if s["health"] == "at_risk"),
            "avg_progress_pct": avg_progress,
            "summaries": summaries,
        },
        steps=[
            f"Portfolio: {len(summaries)} project(s), BOQ total "
            f"{total_boq:,.2f} EGP, demand {total_demand} kW, "
            f"average progress {avg_progress} %.",
        ],
        assumptions=[PM_DISCLAIMER],
        warnings=warnings,
        warning_codes=list(warnings),
        references=["Electro Engineer blueprint module 12 (Project Manager)"],
        clause_refs=clause_refs_for("pm_dashboard"),
        ok=not any(s["health"] == "overdue" for s in summaries),
    )


# ---------------------------------------------------------------------------
# Progress report
# ---------------------------------------------------------------------------

_REPORT_SECTIONS = (
    ("cover", "Cover & project data", "الغلاف وبيانات المشروع"),
    ("summary", "Progress summary", "ملخص التقدم"),
    ("milestones", "Milestone timeline", "الخط الزمني للمعالم"),
    ("tasks", "Task table", "جدول المهام"),
    ("site", "Site progress", "تقدم الموقع"),
    ("documents", "Document register", "سجل المستندات"),
    ("issues", "Open issues", "المشاكل المفتوحة"),
)


def progress_report(*, project: dict[str, Any], today: str,
                    documents: list[dict[str, Any]] | None = None) -> CalculationResult:
    """Progress-report manifest (the app renders it to PDF)."""
    p = _validate_project(project)
    today_d = _parse_date("today", today)
    c = _status_core(p, today_d)
    docs = _register_core(p["calculations"], documents or [])

    site_series = [
        {"date": e["date"],
         **{f"{s}_pct": e[f"{s}_pct"] for s in SITE_SYSTEMS}}
        for e in sorted(p["site_progress"], key=lambda x: x["date"])
    ]
    task_counts = {s: sum(1 for t in p["tasks"] if t["status"] == s)
                   for s in TASK_STATUSES}
    toc = []
    page = 1
    section_items = {
        "milestones": len(c["ms_rows"]), "tasks": len(p["tasks"]),
        "site": len(site_series), "documents": len(docs),
        "issues": len(c["issues"]),
    }
    for sid, en, ar in _REPORT_SECTIONS:
        est = 1 if sid in ("cover", "summary") else max(1, section_items.get(sid, 1))
        toc.append({"section": sid, "title_en": en, "title_ar": ar,
                    "start_page": page, "estimated_pages": est})
        page += est

    health_en, health_ar = HEALTH_LABELS[c["health"]]
    summary_en = [
        f"Project: {p['name']}",
        f"Overall progress: {c['overall']} % "
        f"(tasks {c['task_pct'] if c['task_pct'] is not None else 'n/a'} %, "
        f"site {c['site_pct'] if c['site_pct'] is not None else 'n/a'} %)",
        f"Schedule health: {health_en}",
        f"Open issues: {c['open_issues']} "
        f"({len(c['failed_calcs'])} failed calculation(s), "
        f"{len(c['overdue_tasks'])} overdue task(s), "
        f"{c['tasks_blocked']} blocked, "
        f"{len(p['pending_signoffs'])} pending sign-off(s))",
    ]
    if c["boq_total"] is not None:
        summary_en.append(f"BOQ total (latest): {c['boq_total']:,.2f} EGP")
    if c["demand_kw"] is not None:
        summary_en.append(f"Demand load (latest): {c['demand_kw']} kW")
    summary_ar = [
        f"المشروع: {p['name']}",
        f"التقدم الإجمالي: {c['overall']} %",
        f"حالة الجدول: {health_ar}",
        f"المشاكل المفتوحة: {c['open_issues']}",
    ]

    warnings = ["warn_pm_guidance"]
    if c["health"] == "overdue":
        warnings.insert(0, "warn_pm_overdue")
    elif c["health"] == "at_risk":
        warnings.insert(0, "warn_pm_at_risk")
    if c["failed_calcs"]:
        warnings.insert(0, "warn_pm_failed_checks")

    return CalculationResult(
        calculator="pm_progress_report",
        inputs={"project_name": p["name"], "today": today_d.isoformat(),
                "task_count": len(p["tasks"]),
                "milestone_count": len(p["milestones"])},
        values={
            "overall_progress_pct": c["overall"],
            "task_progress_pct": c["task_pct"] if c["task_pct"] is not None else -1.0,
            "site_progress_pct": c["site_pct"] if c["site_pct"] is not None else -1.0,
            "health_code": HEALTH_CODES[c["health"]],
            "open_issues_total": c["open_issues"],
            "task_count": len(p["tasks"]),
            "milestone_count": len(p["milestones"]),
            "document_count": len(docs),
            "total_estimated_pages": page - 1,
            "health": c["health"],
            "toc": toc,
            "summary_lines_en": summary_en,
            "summary_lines_ar": summary_ar,
            "milestones": c["ms_rows"],
            "tasks": p["tasks"],
            "task_status_counts": task_counts,
            "site_series": site_series,
            "system_progress": c["systems"],
            "documents": list(reversed(docs)),
            "issues": c["issues"],
        },
        steps=[
            f"Progress report for '{p['name']}': {len(toc)} section(s), "
            f"≈{page - 1} page(s), progress {c['overall']} %, "
            f"health {c['health']}.",
        ],
        assumptions=[
            PM_DISCLAIMER,
            "The report references stored results as-is; re-run "
            "calculations after any design change before issuing.",
        ],
        warnings=warnings,
        warning_codes=list(warnings),
        references=["Electro Engineer blueprint module 12 (Project Manager)"],
        clause_refs=clause_refs_for("pm_progress_report"),
        ok=c["health"] == "on_track" and not c["failed_calcs"],
    )


def progress_report_text(values: dict[str, Any]) -> str:
    """Plain-text rendering of the progress-report manifest."""
    lines = ["=" * 60, "ELECTRO ENGINEER — PROJECT PROGRESS REPORT", ""]
    lines += [f"  {s}" for s in values.get("summary_lines_en") or []]
    lines += ["", "CONTENTS"]
    for sec in values.get("toc") or []:
        lines.append(
            f"  p.{sec['start_page']:>3}  {sec['title_en']} / {sec['title_ar']}")
    lines += ["", "MILESTONES"]
    for m in values.get("milestones") or []:
        lines.append(
            f"  {m['date']}  {m['name_en'] or m['id']}  "
            f"{m['percent_complete']}%  [{m['status']}]")
    lines += ["", "OPEN ISSUES"]
    for issue in values.get("issues") or []:
        lines.append(f"  - {issue['kind']}: {issue['ref']}")
    return "\n".join(lines)
