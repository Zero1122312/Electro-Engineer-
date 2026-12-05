"""Projects CRUD + project calculations (Phase 2)."""

from __future__ import annotations

from fastapi import APIRouter, HTTPException, Request

from ..schemas import (
    ProjectCalculationIn,
    ProjectCalculationOut,
    ProjectIn,
    ProjectOut,
)

router = APIRouter(prefix="/projects", tags=["projects"])


def _store(request: Request):
    return request.app.state.store


@router.post("", response_model=ProjectOut, status_code=201)
def create_project(payload: ProjectIn, request: Request) -> ProjectOut:
    return ProjectOut(**_store(request).create_project(payload.model_dump()))


@router.get("", response_model=list[ProjectOut])
def list_projects(request: Request) -> list[ProjectOut]:
    return [ProjectOut(**p) for p in _store(request).list_projects()]


@router.get("/{project_id}", response_model=ProjectOut)
def get_project(project_id: str, request: Request) -> ProjectOut:
    project = _store(request).get_project(project_id)
    if project is None:
        raise HTTPException(status_code=404, detail="project not found")
    return ProjectOut(**project)


@router.put("/{project_id}", response_model=ProjectOut)
def update_project(
    project_id: str, payload: ProjectIn, request: Request
) -> ProjectOut:
    project = _store(request).update_project(project_id, payload.model_dump())
    if project is None:
        raise HTTPException(status_code=404, detail="project not found")
    return ProjectOut(**project)


@router.delete("/{project_id}", status_code=204)
def delete_project(project_id: str, request: Request) -> None:
    if not _store(request).delete_project(project_id):
        raise HTTPException(status_code=404, detail="project not found")


@router.post(
    "/{project_id}/calculations",
    response_model=ProjectCalculationOut,
    status_code=201,
)
def add_calculation(
    project_id: str, payload: ProjectCalculationIn, request: Request
) -> ProjectCalculationOut:
    entry = _store(request).add_calculation(
        project_id, payload.title, payload.result
    )
    if entry is None:
        raise HTTPException(status_code=404, detail="project not found")
    return ProjectCalculationOut(**entry)


@router.get(
    "/{project_id}/calculations", response_model=list[ProjectCalculationOut]
)
def list_calculations(
    project_id: str, request: Request
) -> list[ProjectCalculationOut]:
    entries = _store(request).list_calculations(project_id)
    if entries is None:
        raise HTTPException(status_code=404, detail="project not found")
    return [ProjectCalculationOut(**e) for e in entries]


# -- Project Manager (Phase 11) -------------------------------------------
from datetime import date as _date

from fastapi.responses import PlainTextResponse

from calculation_engine import (
    ValidationError,
    dashboard_summary,
    document_register,
    progress_report,
    progress_report_text,
    project_status,
)

from ..schemas import PmMilestoneIn, PmSignoffsIn, PmSiteProgressIn, PmTaskIn

_PM_KINDS = {"tasks": "task", "milestones": "milestone",
             "site-progress": "site_progress"}


def _pm_project(request: Request, project_id: str) -> dict:
    store = _store(request)
    project = store.get_project(project_id)
    if project is None:
        raise HTTPException(status_code=404, detail="project not found")
    return {
        "id": project["id"], "name": project["name"],
        "client": project["client"], "site": project["site"],
        "jurisdiction": project["jurisdiction"],
        "tasks": store.pm.list_items(project_id, "task"),
        "milestones": store.pm.list_items(project_id, "milestone"),
        "site_progress": store.pm.list_items(project_id, "site_progress"),
        "calculations": store.list_calculations(project_id) or [],
        "pending_signoffs": store.pm.get_signoffs(project_id),
    }


def _today(today: str | None) -> str:
    return today or _date.today().isoformat()


def _run(fn, **kwargs):
    try:
        return fn(**kwargs).to_dict()
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": exc.field, "message": exc.message, "code": exc.code}) from exc


@router.get("/dashboard/summary")
def pm_dashboard(request: Request, today: str | None = None) -> dict:
    store = _store(request)
    projects = [_pm_project(request, p["id"]) for p in store.list_projects()]
    return _run(dashboard_summary, projects=projects, today=_today(today))


@router.get("/{project_id}/status")
def pm_status(project_id: str, request: Request,
              today: str | None = None) -> dict:
    return _run(project_status, project=_pm_project(request, project_id),
                today=_today(today))


@router.get("/{project_id}/register")
def pm_register(project_id: str, request: Request) -> dict:
    project = _pm_project(request, project_id)
    return _run(document_register, calculations=project["calculations"])


@router.get("/{project_id}/progress-report")
def pm_progress_report(project_id: str, request: Request,
                       today: str | None = None, format: str = "json"):
    result = _run(progress_report, project=_pm_project(request, project_id),
                  today=_today(today))
    if format == "text":
        return PlainTextResponse(progress_report_text(result["values"]))
    return result


def _pm_list(project_id: str, kind: str, request: Request) -> list[dict]:
    _pm_project(request, project_id)
    return _store(request).pm.list_items(project_id, kind)


def _pm_add(project_id: str, kind: str, data: dict, request: Request) -> dict:
    _pm_project(request, project_id)
    try:
        return _store(request).pm.add_item(project_id, kind, data)
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": exc.field, "message": exc.message, "code": exc.code}) from exc


def _pm_update(project_id: str, kind: str, item_id: str, data: dict,
               request: Request) -> dict:
    _pm_project(request, project_id)
    try:
        item = _store(request).pm.update_item(project_id, kind, item_id, data)
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": exc.field, "message": exc.message, "code": exc.code}) from exc
    if item is None:
        raise HTTPException(status_code=404, detail="item not found")
    return item


def _pm_delete(project_id: str, kind: str, item_id: str,
               request: Request) -> None:
    _pm_project(request, project_id)
    if not _store(request).pm.delete_item(project_id, kind, item_id):
        raise HTTPException(status_code=404, detail="item not found")


@router.get("/{project_id}/tasks")
def list_tasks(project_id: str, request: Request) -> list[dict]:
    return _pm_list(project_id, "task", request)


@router.post("/{project_id}/tasks", status_code=201)
def add_task(project_id: str, payload: PmTaskIn, request: Request) -> dict:
    return _pm_add(project_id, "task", payload.model_dump(), request)


@router.put("/{project_id}/tasks/{item_id}")
def update_task(project_id: str, item_id: str, payload: PmTaskIn,
                request: Request) -> dict:
    return _pm_update(project_id, "task", item_id, payload.model_dump(), request)


@router.delete("/{project_id}/tasks/{item_id}", status_code=204)
def delete_task(project_id: str, item_id: str, request: Request) -> None:
    _pm_delete(project_id, "task", item_id, request)


@router.get("/{project_id}/milestones")
def list_milestones(project_id: str, request: Request) -> list[dict]:
    return _pm_list(project_id, "milestone", request)


@router.post("/{project_id}/milestones", status_code=201)
def add_milestone(project_id: str, payload: PmMilestoneIn,
                  request: Request) -> dict:
    return _pm_add(project_id, "milestone", payload.model_dump(), request)


@router.put("/{project_id}/milestones/{item_id}")
def update_milestone(project_id: str, item_id: str, payload: PmMilestoneIn,
                     request: Request) -> dict:
    return _pm_update(project_id, "milestone", item_id,
                      payload.model_dump(), request)


@router.delete("/{project_id}/milestones/{item_id}", status_code=204)
def delete_milestone(project_id: str, item_id: str, request: Request) -> None:
    _pm_delete(project_id, "milestone", item_id, request)


@router.get("/{project_id}/site-progress")
def list_site_progress(project_id: str, request: Request) -> list[dict]:
    return _pm_list(project_id, "site_progress", request)


@router.post("/{project_id}/site-progress", status_code=201)
def add_site_progress(project_id: str, payload: PmSiteProgressIn,
                      request: Request) -> dict:
    return _pm_add(project_id, "site_progress", payload.model_dump(), request)


@router.put("/{project_id}/site-progress/{item_id}")
def update_site_progress(project_id: str, item_id: str,
                         payload: PmSiteProgressIn, request: Request) -> dict:
    return _pm_update(project_id, "site_progress", item_id,
                      payload.model_dump(), request)


@router.delete("/{project_id}/site-progress/{item_id}", status_code=204)
def delete_site_progress(project_id: str, item_id: str,
                         request: Request) -> None:
    _pm_delete(project_id, "site_progress", item_id, request)


@router.get("/{project_id}/signoffs")
def get_signoffs(project_id: str, request: Request) -> dict:
    _pm_project(request, project_id)
    return {"rows": _store(request).pm.get_signoffs(project_id)}


@router.put("/{project_id}/signoffs")
def put_signoffs(project_id: str, payload: PmSignoffsIn,
                 request: Request) -> dict:
    _pm_project(request, project_id)
    return {"rows": _store(request).pm.set_signoffs(project_id, payload.rows)}
