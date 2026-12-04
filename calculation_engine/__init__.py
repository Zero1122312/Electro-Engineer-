"""Electro Engineer — engineering calculation engine.

Pure-Python calculators for cable sizing, voltage drop, load schedules,
lumen-method lighting design, and (Phase 3) point-by-point lighting
grids, layout assistance and emergency-lighting checks backed by a
luminaire photometry database. Every calculator returns a
:class:`CalculationResult` carrying its inputs, worked steps, assumptions,
warnings and references, and raises :class:`ValidationError` for invalid
inputs. The engine is independent of any UI or backend so the same numbers
can be reproduced by the Dart mirror (see ``reference_vectors.json``).
"""

from .ai_engineer import (
    AI_DISCLAIMER,
    ai_answer,
    codes_qa,
    design_package,
    detect_language,
    guard_llm_answer,
    guard_numbers,
    normalize_ai_text,
    parse_brief_text,
    project_qa,
)
from .boq import (
    SEED_RATES,
    boq_to_csv,
    boq_to_xlsx_bytes,
    cable_schedule,
    price_boq,
    quantity_takeoff,
    report_pack,
    report_pack_text,
    seed_rate_for,
)
from .cables import size_cable
from .drawing import (
    DEVICE_KINDS,
    DXF_LAYERS,
    drawing_export,
    drawing_route_cables,
    drawing_suggest_layout,
    drawing_validate_plan,
    plan_to_dxf,
    plan_to_svg,
    snap_to_grid,
)
from .fire_elv import (
    access_control_budget,
    cctv_budget,
    detector_layout,
    fire_alarm_battery,
    fire_loop_design,
    sounder_coverage,
    structured_cabling,
)
from .lighting import lumen_method
from .lighting_design import (
    SPACE_TYPES,
    emergency_lighting_check,
    lighting_layout,
    lighting_point_grid,
    photometric_uf,
    point_illuminance_direct,
)
from .loads import load_schedule
from .panels import design_panel, fault_level, required_disconnection_time_s
from .power import (
    earthing_resistance,
    generate_sld,
    pf_correction,
    select_incoming_device,
    size_generator,
    size_transformer,
    size_ups,
)
from .luminaires import (
    SEED_LUMINAIRES,
    Luminaire,
    get_seed_luminaire,
    resolve_luminaire,
)
from .project_manager import (
    HEALTH_CODES,
    PM_DISCLAIMER,
    SITE_SYSTEMS,
    TASK_STATUSES,
    dashboard_summary,
    document_register,
    progress_report,
    progress_report_text,
    project_status,
    validate_milestones,
    validate_project,
    validate_site_progress,
    validate_tasks,
)
from .result import ENGINE_VERSION, CalculationResult
from .site_testing import (
    commissioning_checklist,
    commissioning_checklist_items,
    continuity_r1r2,
    earth_electrode_test,
    earth_fault_loop_test,
    insulation_resistance_test,
    make_test_record,
    rcd_test,
    test_session_summary,
)
from .validation import ValidationError
from .verification import (
    MODULES as VERIFICATION_MODULES,
    VERIFICATION_DISCLAIMER,
    verification_rows,
    verification_status,
)
from .voltage_drop import voltage_drop

__all__ = [
    "ENGINE_VERSION",
    "CalculationResult",
    "ValidationError",
    "size_cable",
    "voltage_drop",
    "load_schedule",
    "fault_level",
    "design_panel",
    "required_disconnection_time_s",
    "size_transformer",
    "size_generator",
    "size_ups",
    "pf_correction",
    "earthing_resistance",
    "generate_sld",
    "select_incoming_device",
    "detector_layout",
    "fire_loop_design",
    "fire_alarm_battery",
    "sounder_coverage",
    "cctv_budget",
    "access_control_budget",
    "structured_cabling",
    "lumen_method",
    "lighting_point_grid",
    "lighting_layout",
    "emergency_lighting_check",
    "photometric_uf",
    "point_illuminance_direct",
    "SPACE_TYPES",
    "Luminaire",
    "SEED_LUMINAIRES",
    "get_seed_luminaire",
    "resolve_luminaire",
    "insulation_resistance_test",
    "earth_fault_loop_test",
    "rcd_test",
    "earth_electrode_test",
    "continuity_r1r2",
    "make_test_record",
    "test_session_summary",
    "commissioning_checklist",
    "commissioning_checklist_items",
    "quantity_takeoff",
    "price_boq",
    "cable_schedule",
    "report_pack",
    "report_pack_text",
    "boq_to_csv",
    "boq_to_xlsx_bytes",
    "SEED_RATES",
    "seed_rate_for",
    "drawing_suggest_layout",
    "drawing_route_cables",
    "drawing_validate_plan",
    "drawing_export",
    "plan_to_svg",
    "plan_to_dxf",
    "snap_to_grid",
    "DEVICE_KINDS",
    "DXF_LAYERS",
    "AI_DISCLAIMER",
    "ai_answer",
    "codes_qa",
    "design_package",
    "detect_language",
    "guard_llm_answer",
    "guard_numbers",
    "normalize_ai_text",
    "parse_brief_text",
    "project_qa",
]
