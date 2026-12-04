"""Calculation API reusing the Python engine (single formula source)."""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, HTTPException

from calculation_engine import (
    ValidationError,
    load_schedule,
    lumen_method,
    size_cable,
    voltage_drop,
)

from ..schemas import CalculationRequest

router = APIRouter(prefix="/calculations", tags=["calculations"])

_CALCULATORS = {
    "size_cable": size_cable,
    "voltage_drop": voltage_drop,
    "load_schedule": load_schedule,
    "lumen_method": lumen_method,
}


@router.post("/run")
def run_calculation(payload: CalculationRequest) -> dict[str, Any]:
    fn = _CALCULATORS[payload.calculator]
    try:
        result = fn(**payload.inputs)
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": exc.field, "message": exc.message},
        ) from exc
    except TypeError as exc:  # unknown / missing input keys
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    return result.to_dict()
