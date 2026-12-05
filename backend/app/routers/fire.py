"""Fire-alarm API (Phase 6): detector layout, loop design, battery
sizing and sounder coverage.

All endpoints delegate to the shared Python engine
(``calculation_engine.fire_elv``) so API numbers match the mobile
mirror. Request bodies are permissive dicts; the engine is the
validation authority and its ``{field, message}`` errors surface as
HTTP 422.
"""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, HTTPException

from calculation_engine import (
    ValidationError,
    detector_layout,
    fire_alarm_battery,
    fire_loop_design,
    sounder_coverage,
)

from ..schemas import FireRequest

router = APIRouter(prefix="/fire", tags=["fire"])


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


@router.post("/detector-layout")
def fire_detector_layout(payload: FireRequest) -> dict[str, Any]:
    """Point-detector grid layout (EN 54-14 guidance spacing/areas)."""
    return _run(detector_layout, payload.inputs)


@router.post("/loop")
def fire_loop(payload: FireRequest) -> dict[str, Any]:
    """Addressable loop design: count, isolators, currents, voltage drop."""
    return _run(fire_loop_design, payload.inputs)


@router.post("/battery")
def fire_battery(payload: FireRequest) -> dict[str, Any]:
    """Standby battery + charger sizing (EN 54-4 style)."""
    return _run(fire_alarm_battery, payload.inputs)


@router.post("/sounder")
def fire_sounder(payload: FireRequest) -> dict[str, Any]:
    """Sounder coverage estimate (required dB(A), radius, count)."""
    return _run(sounder_coverage, payload.inputs)
