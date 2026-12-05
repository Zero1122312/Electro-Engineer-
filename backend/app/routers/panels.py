"""Panel design API (Phase 4): fault level + panel calculation.

Both endpoints delegate to the shared Python engine
(``calculation_engine.panels``) so API numbers match the mobile mirror.
Request bodies are permissive dicts; the engine is the validation
authority and its ``{field, message}`` errors surface as HTTP 422.
"""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, HTTPException

from calculation_engine import (
    ValidationError,
    design_panel,
    earth_fault_loop,
    fault_level,
)

from ..schemas import PanelRequest

router = APIRouter(prefix="/panels", tags=["panels"])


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


@router.post("/fault-level")
def panel_fault_level(payload: PanelRequest) -> dict[str, Any]:
    """Prospective short-circuit current at a panel (Ik'', ip, kappa)."""
    return _run(fault_level, payload.inputs)


@router.post("/calculate")
def panel_calculate(payload: PanelRequest) -> dict[str, Any]:
    """Full panel design/check: schedule, protection, busbar, enclosure."""
    return _run(design_panel, payload.inputs)


@router.post("/earth-fault-loop")
def panel_earth_fault_loop(payload: PanelRequest) -> dict[str, Any]:
    """Earth-fault loop impedance (Zs) and disconnection check (Phase 15C)."""
    return _run(earth_fault_loop, payload.inputs)
