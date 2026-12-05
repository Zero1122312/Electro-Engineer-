"""Drawing Studio API (Phase 9): auto-layout suggestions, Manhattan
cable routing, plan validation and SVG/DXF plan exports.

All endpoints delegate to the shared Python engine
(``calculation_engine.drawing``) so API numbers match the mobile
mirror. Request bodies are permissive dicts; the engine is the
validation authority and its ``{field, message}`` errors surface as
HTTP 422.
"""

from __future__ import annotations

import base64
import binascii
from typing import Any

from fastapi import APIRouter, HTTPException
from fastapi.responses import PlainTextResponse

from calculation_engine import (
    ValidationError,
    convert_dwg_to_dxf,
    drawing_close_walls,
    drawing_dimension_value,
    drawing_dxf_import,
    drawing_export,
    drawing_layer_objects,
    drawing_room_walls,
    drawing_route_cables,
    drawing_snap_point,
    drawing_suggest_layout,
    drawing_transform,
    drawing_validate_plan,
    dwg_version,
    model3d_catalog,
    model3d_collisions,
    model3d_geometry,
    plan_to_dxf,
    plan_to_svg,
)

from ..schemas import DrawingRequest, DwgConvertRequest

router = APIRouter(prefix="/drawing", tags=["drawing"])


def _run(fn, inputs: dict[str, Any]) -> dict[str, Any]:
    try:
        result = fn(**inputs)
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": exc.field, "message": exc.message, "code": exc.code},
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


@router.post("/snap")
def drawing_snap(payload: DrawingRequest) -> dict[str, Any]:
    """Snap a point to CAD geometry (endpoint/midpoint/center/grid)."""
    return _run(drawing_snap_point, payload.inputs)


@router.post("/dimension")
def drawing_dimension(payload: DrawingRequest) -> dict[str, Any]:
    """Measured value + display text of one dimension."""
    return _run(drawing_dimension_value, payload.inputs)


@router.post("/close-walls")
def drawing_close(payload: DrawingRequest) -> dict[str, Any]:
    """Wall-loop closure test (closed outline, area, perimeter)."""
    return _run(drawing_close_walls, payload.inputs)


@router.post("/room-walls")
def drawing_walls(payload: DrawingRequest) -> dict[str, Any]:
    """Generate one wall per room polygon edge."""
    return _run(drawing_room_walls, payload.inputs)


@router.post("/layer-objects")
def drawing_layer(payload: DrawingRequest) -> dict[str, Any]:
    """Objects on one plan layer (effective-layer mapping)."""
    return _run(drawing_layer_objects, payload.inputs)


@router.post("/transform")
def drawing_transform_endpoint(payload: DrawingRequest) -> dict[str, Any]:
    """CAD point transform: rotate / mirror / rectangular array."""
    return _run(drawing_transform, payload.inputs)


@router.post("/models3d/geometry")
def models3d_geometry_endpoint(payload: DrawingRequest) -> dict[str, Any]:
    """Parametric 3D model geometry: footprint, bbox, volume, mesh (15B)."""
    return _run(model3d_geometry, payload.inputs)


@router.post("/models3d/catalog")
def models3d_catalog_endpoint(payload: DrawingRequest) -> dict[str, Any]:
    """Parametric 3D model catalog: schemas, defaults, mounts (15B)."""
    return _run(model3d_catalog, payload.inputs)


@router.post("/models3d/collisions")
def models3d_collisions_endpoint(payload: DrawingRequest) -> dict[str, Any]:
    """Placed-object layout collisions: overlap, clearance, swings (15B2)."""
    return _run(model3d_collisions, payload.inputs)


@router.post("/import-dxf")
def drawing_import_dxf(payload: DrawingRequest) -> dict[str, Any]:
    """Import DXF linework as tracing background + detected rooms."""
    return _run(drawing_dxf_import, payload.inputs)


@router.post("/dwg/convert")
def drawing_dwg_convert(payload: DwgConvertRequest) -> dict[str, Any]:
    """Convert an uploaded DWG file to DXF text (Phase 16).

    Conversion utility, not a calculator: the returned ``dxf_text``
    feeds ``/drawing/import-dxf``. Engine validation errors (not a
    DWG file, too large, converter unavailable, conversion failed)
    surface as HTTP 422 with the engine ``code``.
    """
    try:
        data = base64.b64decode(payload.data_base64, validate=True)
    except (binascii.Error, ValueError) as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": "data_base64",
                    "message": "must be valid base64-encoded DWG data",
                    "code": "dwg_invalid_base64"}) from exc
    try:
        dxf_text = convert_dwg_to_dxf(data)
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": exc.field, "message": exc.message,
                    "code": exc.code}) from exc
    return {
        "dxf_text": dxf_text,
        "dwg_version": dwg_version(data),
        "filename": payload.filename,
    }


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
            detail={"field": exc.field, "message": exc.message, "code": exc.code}) from exc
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
            detail={"field": exc.field, "message": exc.message, "code": exc.code}) from exc
    return PlainTextResponse(
        dxf, media_type="application/dxf",
        headers={"Content-Disposition": 'attachment; filename="plan.dxf"'})
