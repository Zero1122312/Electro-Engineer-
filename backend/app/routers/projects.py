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
