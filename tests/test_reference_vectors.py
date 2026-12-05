"""Cross-check the engine against the shared reference vectors.

``calculation_engine/reference_vectors.json`` holds hand-computed cases that
the Dart mirror is tested against; this test guarantees the Python engine
reproduces exactly the same numbers.

Phase 15C parity hardening: cases may also carry ``expected_warnings``
(the set of stable ``warn_*`` codes both engines must emit) and
``expected_error`` (``{"field": ..., "code": ...}`` for inputs that must
raise a validation error). The Dart harness
(``mobile/test/parity_vectors_test.dart``) asserts the same contract, so
parity covers numeric results, warnings and validation outcomes.
"""

import json
import os

import pytest

from calculation_engine import (
    access_control_budget,
    cctv_budget,
    design_panel,
    detector_layout,
    earthing_resistance,
    fire_alarm_battery,
    fire_loop_design,
    generate_sld,
    pf_correction,
    size_generator,
    size_transformer,
    size_ups,
    sounder_coverage,
    structured_cabling,
    emergency_lighting_check,
    earth_fault_loop,
    fault_level,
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
    test_session_summary as session_summary,
    cable_schedule,
    price_boq,
    quantity_takeoff,
    drawing_close_walls,
    drawing_dimension_value,
    drawing_export,
    drawing_layer_objects,
    drawing_room_walls,
    drawing_route_cables,
    drawing_snap_point,
    drawing_suggest_layout,
    drawing_transform,
    drawing_validate_plan,
    model3d_catalog,
    model3d_collisions,
    model3d_geometry,
    design_package,
    guard_numbers,
    parse_brief_text,
    dashboard_summary,
    document_register,
    progress_report,
    project_status,
    verification_status,
    import_photometry,
    ugr_calculation,
    daylight_calculation,
    lighting_isolux,
    drawing_dxf_import,
    room_geometry,
)

CALCULATORS = {
    "voltage_drop": voltage_drop,
    "size_cable": size_cable,
    "load_schedule": load_schedule,
    "lumen_method": lumen_method,
    "lighting_point_grid": lighting_point_grid,
    "lighting_layout": lighting_layout,
    "lighting_advisor": lighting_advisor,
    "room_geometry": room_geometry,
    "emergency_lighting": emergency_lighting_check,
    "fault_level": fault_level,
    "panel_design": design_panel,
    "earth_fault_loop": earth_fault_loop,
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
    "test_session": session_summary,
    "commissioning_checklist": commissioning_checklist,
    "quantity_takeoff": quantity_takeoff,
    "boq_pricing": price_boq,
    "cable_schedule": cable_schedule,
    "drawing_suggest_layout": drawing_suggest_layout,
    "drawing_route": drawing_route_cables,
    "drawing_validate": drawing_validate_plan,
    "drawing_export": drawing_export,
    "ai_parse_brief": parse_brief_text,
    "ai_design_package": design_package,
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

VECTORS_PATH = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "calculation_engine",
    "reference_vectors.json",
)


def _load_cases():
    with open(VECTORS_PATH, encoding="utf-8") as handle:
        document = json.load(handle)
    return document["cases"], document["tolerance"]["relative"]


CASES, REL_TOL = _load_cases()


@pytest.mark.parametrize("case", CASES, ids=[c["id"] for c in CASES])
def test_engine_matches_reference_vector(case):
    from calculation_engine import ValidationError

    expected_error = case.get("expected_error")
    if expected_error is not None:
        with pytest.raises(ValidationError) as excinfo:
            CALCULATORS[case["calculator"]](**case["inputs"])
        assert excinfo.value.field == expected_error["field"], case["id"]
        assert excinfo.value.code == expected_error["code"], case["id"]
        return
    result = CALCULATORS[case["calculator"]](**case["inputs"])
    for key, expected in case["expected"].items():
        if key == "ok":
            assert result.ok is expected, f"{case['id']}: ok"
        elif isinstance(expected, bool) or expected is None:
            assert result.values[key] is expected, f"{case['id']}: {key}"
        elif isinstance(expected, int):
            assert result.values[key] == expected, f"{case['id']}: {key}"
        elif isinstance(expected, str):
            assert result.values[key] == expected, f"{case['id']}: {key}"
        else:
            assert result.values[key] == pytest.approx(
                expected, rel=REL_TOL, abs=1e-9
            ), f"{case['id']}: {key}"
    if "expected_warnings" in case:
        assert sorted(set(result.warning_codes)) == sorted(
            set(case["expected_warnings"])
        ), f"{case['id']}: warning codes {result.warning_codes}"


def test_parity_summary_doc_matches_vectors():
    """docs/PARITY_SUMMARY.md counts must match the vector file."""
    import re
    from collections import Counter

    summary_path = os.path.join(
        os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
        "docs",
        "PARITY_SUMMARY.md",
    )
    with open(summary_path, encoding="utf-8") as handle:
        text = handle.read()
    counts = Counter(c["calculator"] for c in CASES)
    for calculator, count in counts.items():
        pattern = rf"\| {re.escape(calculator)} \| {count} \|"
        assert re.search(pattern, text), f"PARITY_SUMMARY.md stale for {calculator}"
    total = re.search(r"\| \*\*Total\*\* \| \*\*(\d+)\*\* \|", text)
    assert total and int(total.group(1)) == len(CASES)
