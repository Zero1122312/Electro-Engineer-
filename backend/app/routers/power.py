"""Power distribution API (Phase 5): transformer/generator/UPS sizing,
power-factor correction, earthing, incoming-device selection and SLD
generation.

All endpoints delegate to the shared Python engine
(``calculation_engine.power``) so API numbers match the mobile mirror.
Request bodies are permissive dicts; the engine is the validation
authority and its ``{field, message}`` errors surface as HTTP 422.
"""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, HTTPException

from calculation_engine import (
    ValidationError,
    earthing_resistance,
    generate_sld,
    pf_correction,
    select_incoming_device,
    size_generator,
    size_transformer,
    size_ups,
)

from ..schemas import PowerRequest

router = APIRouter(prefix="/power", tags=["power"])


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


@router.post("/transformer")
def power_transformer(payload: PowerRequest) -> dict[str, Any]:
    """Transformer sizing from demand kVA/kW (loading, losses, uk)."""
    return _run(size_transformer, payload.inputs)


@router.post("/generator")
def power_generator(payload: PowerRequest) -> dict[str, Any]:
    """Generator sizing: running load + largest-motor starting case."""
    return _run(size_generator, payload.inputs)


@router.post("/ups")
def power_ups(payload: PowerRequest) -> dict[str, Any]:
    """UPS + battery sizing for a stated autonomy."""
    return _run(size_ups, payload.inputs)


@router.post("/pf-correction")
def power_pf_correction(payload: PowerRequest) -> dict[str, Any]:
    """Capacitor-bank sizing with resonance check."""
    return _run(pf_correction, payload.inputs)


@router.post("/earthing")
def power_earthing(payload: PowerRequest) -> dict[str, Any]:
    """Earth-electrode resistance (rods, plate, grid) + TT/RCD checks."""
    return _run(earthing_resistance, payload.inputs)


@router.post("/sld")
def power_sld(payload: PowerRequest) -> dict[str, Any]:
    """Single-line diagram (structured data + SVG) from a panel schedule."""
    return _run(generate_sld, payload.inputs)


@router.post("/incoming-device")
def power_incoming_device(payload: PowerRequest) -> dict[str, Any]:
    """Incoming MCCB/ACB frame selection (extended data above 630 A)."""
    inputs = payload.inputs
    try:
        device = select_incoming_device(
            inputs.get("required_a"), inputs.get("ik_ka"))
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": exc.field, "message": exc.message, "code": exc.code},
        ) from exc
    except TypeError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    return {"device": device}
