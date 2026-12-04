"""Calculation API reusing the Python engine (single formula source).

The Phase 3 lighting calculators (``lighting_point_grid``,
``lighting_layout``, ``emergency_lighting``) are exposed here too. On
this route ``luminaire_id`` resolves against the seed luminaires only —
custom luminaires stored via the API are resolved by the ``/lighting``
endpoints (an inline ``luminaire`` dict works on either route).
"""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, HTTPException

from calculation_engine import (
    ValidationError,
    design_panel,
    earthing_resistance,
    emergency_lighting_check,
    fault_level,
    generate_sld,
    pf_correction,
    size_generator,
    size_transformer,
    size_ups,
    lighting_layout,
    lighting_point_grid,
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
    "lighting_point_grid": lighting_point_grid,
    "lighting_layout": lighting_layout,
    "emergency_lighting": emergency_lighting_check,
    "fault_level": fault_level,
    "panel_design": design_panel,
    "transformer_sizing": size_transformer,
    "generator_sizing": size_generator,
    "ups_sizing": size_ups,
    "pf_correction": pf_correction,
    "earthing": earthing_resistance,
    "sld_generation": generate_sld,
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
