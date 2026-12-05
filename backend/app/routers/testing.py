"""Site & testing API (Phase 7): insulation, loop impedance, RCD,
earth electrode and continuity evaluators, test-session summaries
and commissioning checklists.

All endpoints delegate to the shared Python engine
(``calculation_engine.site_testing``) so API numbers match the
mobile mirror. Request bodies are permissive dicts; the engine is
the validation authority and its ``{field, message}`` errors surface
as HTTP 422.
"""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, HTTPException

from calculation_engine import (
    ValidationError,
    commissioning_checklist,
    commissioning_checklist_items,
    continuity_r1r2,
    earth_electrode_test,
    earth_fault_loop_test,
    insulation_resistance_test,
    rcd_test,
    test_session_summary,
)

from ..schemas import TestingRequest

router = APIRouter(prefix="/testing", tags=["testing"])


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


@router.post("/insulation")
def testing_insulation(payload: TestingRequest) -> dict[str, Any]:
    """Insulation-resistance verdict vs the Table 6.1 minimum."""
    return _run(insulation_resistance_test, payload.inputs)


@router.post("/loop-impedance")
def testing_loop(payload: TestingRequest) -> dict[str, Any]:
    """Measured Zs vs Zs_max for automatic disconnection."""
    return _run(earth_fault_loop_test, payload.inputs)


@router.post("/rcd")
def testing_rcd(payload: TestingRequest) -> dict[str, Any]:
    """RCD trip-time and ramp-test evaluation."""
    return _run(rcd_test, payload.inputs)


@router.post("/earth-electrode")
def testing_earth_electrode(payload: TestingRequest) -> dict[str, Any]:
    """Fall-of-potential earth-electrode evaluation."""
    return _run(earth_electrode_test, payload.inputs)


@router.post("/continuity")
def testing_continuity(payload: TestingRequest) -> dict[str, Any]:
    """Expected R1+R2 and measured-value verdict."""
    return _run(continuity_r1r2, payload.inputs)


@router.post("/session")
def testing_session(payload: TestingRequest) -> dict[str, Any]:
    """Summarise structured test records into a session verdict."""
    return _run(test_session_summary, payload.inputs)


@router.post("/checklist")
def testing_checklist(payload: TestingRequest) -> dict[str, Any]:
    """Commissioning checklist result (counts + ordered items)."""
    return _run(commissioning_checklist, payload.inputs)


@router.get("/checklist-items")
def testing_checklist_items(
    panel_type: str = "distribution",
    earthing_system: str = "TN",
    has_rcd: bool = True,
    phases: int = 3,
) -> dict[str, Any]:
    """Structured commissioning checklist items for a panel type."""
    try:
        items = commissioning_checklist_items(
            panel_type, earthing_system=earthing_system,
            has_rcd=has_rcd, phases=phases)
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": exc.field, "message": exc.message, "code": exc.code},
        ) from exc
    return {"items": items, "count": len(items)}
