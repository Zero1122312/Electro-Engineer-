"""Pydantic schemas for the Electro Engineer backend API (Phases 2-3)."""

from __future__ import annotations

from typing import Any, Optional

from pydantic import BaseModel, Field


class StandardOut(BaseModel):
    id: str
    code: str
    name_en: str
    name_ar: str
    country: str
    publisher_en: str
    publisher_ar: str
    edition: str
    status: str
    verification_status: str
    topics: list[str]
    note_en: str = ""
    note_ar: str = ""


class ClauseOut(BaseModel):
    id: str
    standard_id: str
    ref_label: str
    section: str
    title_en: str
    title_ar: str
    topic: str
    summary_en: str
    summary_ar: str
    applicability_en: str = ""
    applicability_ar: str = ""
    requirement_kind: str
    verification_status: str
    calculator_ids: list[str]


class SearchHitOut(BaseModel):
    kind: str
    score: int
    standard: Optional[StandardOut] = None
    clause: Optional[ClauseOut] = None


class ProjectIn(BaseModel):
    name: str = Field(min_length=1, max_length=200)
    client: str = ""
    site: str = ""
    jurisdiction: str = Field(default="EG", pattern="^(EG|SA|INT)$")
    standard_edition_id: str = ""


class ProjectOut(ProjectIn):
    id: str
    created_at: str
    updated_at: str
    calculation_count: int = 0


class ProjectCalculationIn(BaseModel):
    title: str = Field(min_length=1, max_length=200)
    result: dict[str, Any]


class ProjectCalculationOut(BaseModel):
    id: str
    project_id: str
    title: str
    result: dict[str, Any]
    created_at: str


class CalculationRequest(BaseModel):
    calculator: str = Field(
        pattern=(
            "^(size_cable|voltage_drop|load_schedule|lumen_method"
            "|lighting_point_grid|lighting_layout|lighting_advisor|room_geometry|emergency_lighting"
            "|fault_level|panel_design"
            "|transformer_sizing|generator_sizing|ups_sizing"
            "|pf_correction|earthing|sld_generation"
            "|detector_layout|fire_loop|fire_battery|sounder_coverage"
            "|cctv_budget|access_control|structured_cabling"
            "|insulation_test|loop_impedance_test|rcd_test"
            "|earth_electrode_test|continuity_test|test_session"
            "|commissioning_checklist"
            "|quantity_takeoff|boq_pricing|cable_schedule|report_pack"
            "|drawing_suggest_layout|drawing_route|drawing_validate"
            "|drawing_export"
            "|ai_parse_brief|ai_design_package|ai_codes_qa"
            "|ai_project_qa|ai_answer|ai_number_guard"
            "|pm_project_status|pm_document_register|pm_dashboard"
            "|pm_progress_report|verification_status"
            "|photometry_import|lighting_ugr|lighting_daylight"
            "|lighting_isolux|drawing_dxf_import"
            "|drawing_snap_point|drawing_dimension_value"
            "|drawing_close_walls|drawing_room_walls"
            "|drawing_layer_objects|drawing_transform"
            "|model3d_geometry|model3d_catalog|model3d_collisions)$"
        )
    )
    inputs: dict[str, Any]


# -- Panels (Phase 4) -----------------------------------------------------
# Permissive like LightingRequest: the engine validates and produces the
# {field, message} errors. Inputs mirror fault_level(**inputs) and
# design_panel(panel=..., circuits=..., fault=... / ik_ka=...).


class PanelRequest(BaseModel):
    inputs: dict[str, Any]


# -- Power (Phase 5) ------------------------------------------------------
# Permissive like PanelRequest: the engine validates and produces the
# {field, message} errors. Inputs mirror the power calculator kwargs.


class PowerRequest(BaseModel):
    inputs: dict[str, Any]


# -- Fire & ELV (Phase 6) -------------------------------------------------
# Permissive like PowerRequest: the engine validates and produces the
# {field, message} errors. Inputs mirror the fire/ELV calculator kwargs.


class FireRequest(BaseModel):
    inputs: dict[str, Any]


class ElvRequest(BaseModel):
    inputs: dict[str, Any]


# -- Site & testing (Phase 7) ----------------------------------------------
# Permissive like FireRequest: the engine validates and produces the
# {field, message} errors. Inputs mirror the site-testing kwargs.


class TestingRequest(BaseModel):
    inputs: dict[str, Any]


# -- BOQ & reports (Phase 8) -----------------------------------------------
# Permissive like TestingRequest: the engine validates and produces the
# {field, message} errors. Inputs mirror the BOQ calculator kwargs.


class BoqRequest(BaseModel):
    inputs: dict[str, Any]


# -- Drawing Studio (Phase 9) ----------------------------------------------
# Permissive like BoqRequest: the engine validates the plan model and
# produces the {field, message} errors. Inputs mirror the drawing
# calculator kwargs (plan / room dicts + options).


class DrawingRequest(BaseModel):
    inputs: dict[str, Any]


# -- DWG conversion (Phase 16) ---------------------------------------------
# Conversion utility, not a calculator: the client uploads the DWG
# file base64-encoded and receives DXF text it can feed to
# /drawing/import-dxf. The engine validates the DWG header/size and
# the LibreDWG converter availability; its {field, message, code}
# errors surface as HTTP 422.


class DwgConvertRequest(BaseModel):
    filename: str = ""
    data_base64: str


# -- Lighting (Phase 3) ---------------------------------------------------
# LuminaireIn is deliberately permissive: every field is optional and no
# range constraints are applied, because Luminaire.from_dict in the engine
# is the validation authority (it produces the {field, message} errors).
# intensity_table accepts both engine forms ({angle_deg, cd_per_klm}
# objects and [angle_deg, cd_per_klm] pairs), hence list[Any]. Routers
# dump it with exclude_unset=True so engine defaults apply to omitted
# fields exactly as they would for a raw engine call.


class IntensityPointOut(BaseModel):
    angle_deg: float
    cd_per_klm: float


class LuminaireIn(BaseModel):
    id: Optional[str] = None
    name_en: Optional[str] = None
    name_ar: Optional[str] = None
    luminaire_type: Optional[str] = None
    lumens: Optional[float] = None
    watts: Optional[float] = None
    efficacy_lm_per_w: Optional[float] = None
    cct_k: Optional[float] = None
    cri: Optional[float] = None
    distribution: Optional[str] = None
    intensity_table: Optional[list[Any]] = None
    length_mm: Optional[float] = None
    width_mm: Optional[float] = None
    height_mm: Optional[float] = None
    mounting: Optional[str] = None
    shr_max: Optional[float] = None
    verification_status: Optional[str] = None
    custom: Optional[bool] = None
    note_en: Optional[str] = None
    note_ar: Optional[str] = None
    photometry: Optional[dict[str, Any]] = None


class LuminaireOut(BaseModel):
    id: str
    name_en: str
    name_ar: str
    luminaire_type: str
    lumens: float
    watts: float
    efficacy_lm_per_w: float
    cct_k: float
    cri: float
    distribution: str
    intensity_table: list[IntensityPointOut]
    length_mm: float
    width_mm: float
    height_mm: float
    mounting: str
    shr_max: float
    verification_status: str
    custom: bool
    note_en: str = ""
    note_ar: str = ""
    photometry: dict[str, Any] | None = None


class SpaceTypeOut(BaseModel):
    id: str
    name_en: str
    name_ar: str
    target_lux: float
    u0_target: float
    ugr_limit: float = 19.0
    clause_id: str
    verification_status: str


class LightingRequest(BaseModel):
    inputs: dict[str, Any]


# -- AI Engineer (Phase 10) ------------------------------------------------
# Permissive like the other module requests: inputs mirror the
# ai_engineer function kwargs (text / brief / question / project).


class AiRequest(BaseModel):
    inputs: dict[str, Any]


# -- Project Manager (Phase 11) --------------------------------------------
# Permissive like the other phase requests: the engine validators produce
# the {field, message} errors.


class PmTaskIn(BaseModel):
    id: str = ""
    title_en: str = ""
    title_ar: str = ""
    status: str = "todo"
    due_date: str = ""
    weight: float = 1.0
    linked_result_ids: list[str] = []


class PmMilestoneIn(BaseModel):
    id: str = ""
    name_en: str = ""
    name_ar: str = ""
    date: str
    percent_complete: float = 0.0


class PmSiteProgressIn(BaseModel):
    id: str = ""
    date: str
    lighting_pct: Optional[float] = None
    power_pct: Optional[float] = None
    fire_pct: Optional[float] = None
    earthing_pct: Optional[float] = None
    notes: str = ""


class PmSignoffsIn(BaseModel):
    rows: list[int] = []
