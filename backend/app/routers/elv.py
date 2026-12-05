"""ELV API (Phase 6): CCTV power/storage budgets, access-control
power budgets and structured-cabling / PoE channel checks.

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
    access_control_budget,
    cctv_budget,
    structured_cabling,
)

from ..schemas import ElvRequest

router = APIRouter(prefix="/elv", tags=["elv"])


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


@router.post("/cctv")
def elv_cctv(payload: ElvRequest) -> dict[str, Any]:
    """CCTV budget: PoE power, NVR channels, storage, UPS backup."""
    return _run(cctv_budget, payload.inputs)


@router.post("/access-control")
def elv_access_control(payload: ElvRequest) -> dict[str, Any]:
    """Access-control budget: PSU loading and battery backup."""
    return _run(access_control_budget, payload.inputs)


@router.post("/structured-cabling")
def elv_structured_cabling(payload: ElvRequest) -> dict[str, Any]:
    """Structured-cabling channel + PoE voltage-drop check."""
    return _run(structured_cabling, payload.inputs)
