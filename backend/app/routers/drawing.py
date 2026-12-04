"""Drawing Studio API (Phase 9): auto-layout suggestions, Manhattan
cable routing, plan validation and SVG/DXF plan exports.

All endpoints delegate to the shared Python engine
(``calculation_engine.drawing``) so API numbers match the mobile
mirror. Request bodies are permissive dicts; the engine is the
validation authority and its ``{field, message}`` errors surface as
HTTP 422.
"""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, HTTPException
from fastapi.responses import PlainTextResponse

from calculation_engine import (
    ValidationError,
    drawing_dxf_import,
    drawing_export,
    drawing_route_cables,
    drawing_suggest_layout,
    drawing_validate_plan,
    plan_to_dxf,
    plan_to_svg,
)

from ..schemas import DrawingRequest

router = APIRouter(prefix="/drawing", tags=["drawing"])


def _run(fn, inputs: dict[str, Any]) -> dict[str, Any]:
    try:
        result = fn(**inputs)
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": exc.field, "message": exc.message},
        ) from exc
    except TypeError as exc:  # unknown / missing input keys
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    return result.to_dict()


@router.post("/suggest-layout")
def drawing_suggest(payload: DrawingRequest) -> dict[str, Any]:
    """Luminaire + detector placements for one room (Phases 3 + 6)."""
    return _run(drawing_suggest_layout, payload.inputs)


@router.post("/route")
def drawing_route(payload: DrawingRequest) -> dict[str, Any]:
    """Manhattan routing: per-circuit lengths + BOQ takeoff items."""
    return _run(drawing_route_cables, payload.inputs)


@router.post("/validate")
def drawing_validate(payload: DrawingRequest) -> dict[str, Any]:
    """Plan validation: coverage, lux, circuit loading, panel checks."""
    return _run(drawing_validate_plan, payload.inputs)


@router.post("/import-dxf")
def drawing_import_dxf(payload: DrawingRequest) -> dict[str, Any]:
    """Import DXF linework as tracing background + detected rooms."""
    return _run(drawing_dxf_import, payload.inputs)


@router.post("/export")
def drawing_export_endpoint(payload: DrawingRequest) -> dict[str, Any]:
    """SVG + DXF export payload (strings in values)."""
    return _run(drawing_export, payload.inputs)


@router.post("/export/svg", response_class=PlainTextResponse)
def drawing_export_svg(payload: DrawingRequest) -> PlainTextResponse:
    """Download the plan as an SVG file."""
    try:
        svg = plan_to_svg(payload.inputs.get("plan") or {},
                          language=str(payload.inputs.get("language") or "en"),
                          title=payload.inputs.get("title"))
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": exc.field, "message": exc.message}) from exc
    return PlainTextResponse(
        svg, media_type="image/svg+xml",
        headers={"Content-Disposition": 'attachment; filename="plan.svg"'})


@router.post("/export/dxf", response_class=PlainTextResponse)
def drawing_export_dxf(payload: DrawingRequest) -> PlainTextResponse:
    """Download the plan as a DXF file (AutoCAD handoff, metres)."""
    try:
        dxf = plan_to_dxf(payload.inputs.get("plan") or {})
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": exc.field, "message": exc.message}) from exc
    return PlainTextResponse(
        dxf, media_type="application/dxf",
        headers={"Content-Disposition": 'attachment; filename="plan.dxf"'})
