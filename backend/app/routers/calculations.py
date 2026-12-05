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
    access_control_budget,
    cctv_budget,
    design_panel,
    detector_layout,
    earthing_resistance,
    emergency_lighting_check,
    fault_level,
    fire_alarm_battery,
    fire_loop_design,
    generate_sld,
    pf_correction,
    size_generator,
    size_transformer,
    size_ups,
    sounder_coverage,
    structured_cabling,
    lighting_advisor,
    lighting_layout,
    lighting_point_grid,
    load_schedule,
    lumen_method,
    size_cable,
    voltage_drop,
    commissioning_checklist,
    continuity_r1r2,
    earth_electrode_test,
    earth_fault_loop_test,
    insulation_resistance_test,
    rcd_test,
    test_session_summary,
    cable_schedule,
    price_boq,
    quantity_takeoff,
    report_pack,
    room_geometry,
    drawing_close_walls,
    drawing_dimension_value,
    drawing_export,
    drawing_layer_objects,
    drawing_room_walls,
    drawing_route_cables,
    drawing_snap_point,
    drawing_suggest_layout,
    drawing_transform,
    model3d_catalog,
    model3d_collisions,
    model3d_geometry,
    drawing_validate_plan,
    ai_answer,
    codes_qa,
    design_package,
    guard_numbers,
    parse_brief_text,
    project_qa,
    dashboard_summary,
    document_register,
    progress_report,
    project_status,
    verification_status,
    daylight_calculation,
    drawing_dxf_import,
    import_photometry,
    lighting_isolux,
    ugr_calculation,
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
    "lighting_advisor": lighting_advisor,
    "room_geometry": room_geometry,
    "emergency_lighting": emergency_lighting_check,
    "fault_level": fault_level,
    "panel_design": design_panel,
    "transformer_sizing": size_transformer,
    "generator_sizing": size_generator,
    "ups_sizing": size_ups,
    "pf_correction": pf_correction,
    "earthing": earthing_resistance,
    "sld_generation": generate_sld,
    "detector_layout": detector_layout,
    "fire_loop": fire_loop_design,
    "fire_battery": fire_alarm_battery,
    "sounder_coverage": sounder_coverage,
    "cctv_budget": cctv_budget,
    "access_control": access_control_budget,
    "structured_cabling": structured_cabling,
    "insulation_test": insulation_resistance_test,
    "loop_impedance_test": earth_fault_loop_test,
    "rcd_test": rcd_test,
    "earth_electrode_test": earth_electrode_test,
    "continuity_test": continuity_r1r2,
    "test_session": test_session_summary,
    "commissioning_checklist": commissioning_checklist,
    "quantity_takeoff": quantity_takeoff,
    "boq_pricing": price_boq,
    "cable_schedule": cable_schedule,
    "report_pack": report_pack,
    "drawing_suggest_layout": drawing_suggest_layout,
    "drawing_route": drawing_route_cables,
    "drawing_validate": drawing_validate_plan,
    "drawing_export": drawing_export,
    "ai_parse_brief": parse_brief_text,
    "ai_design_package": design_package,
    "ai_codes_qa": codes_qa,
    "ai_project_qa": project_qa,
    "ai_answer": ai_answer,
    "ai_number_guard": guard_numbers,
    "pm_project_status": project_status,
    "pm_document_register": document_register,
    "pm_dashboard": dashboard_summary,
    "pm_progress_report": progress_report,
    "verification_status": verification_status,
    "photometry_import": import_photometry,
    "lighting_ugr": ugr_calculation,
    "lighting_daylight": daylight_calculation,
    "lighting_isolux": lighting_isolux,
    "drawing_dxf_import": drawing_dxf_import,
    "drawing_snap_point": drawing_snap_point,
    "drawing_dimension_value": drawing_dimension_value,
    "drawing_close_walls": drawing_close_walls,
    "drawing_room_walls": drawing_room_walls,
    "drawing_layer_objects": drawing_layer_objects,
    "drawing_transform": drawing_transform,
    "model3d_geometry": model3d_geometry,
    "model3d_catalog": model3d_catalog,
    "model3d_collisions": model3d_collisions,
}


@router.post("/run")
def run_calculation(payload: CalculationRequest) -> dict[str, Any]:
    fn = _CALCULATORS[payload.calculator]
    try:
        result = fn(**payload.inputs)
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": exc.field, "message": exc.message, "code": exc.code},
        ) from exc
    except TypeError as exc:  # unknown / missing input keys
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    return result.to_dict()
