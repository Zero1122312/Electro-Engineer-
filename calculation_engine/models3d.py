"""Parametric 3D library (Phase 15B): catalog, parameter schemas,
primitive builders, geometry and layout-collision checks for
real-sized furniture / electrical equipment placed in the Drawing
Studio plan. Phase 15B1 shipped the core engine + 5 models; 15B2
completes the catalog (25 models incl. kitchen/bathroom and cable
tray runs) and adds ``model3d_collisions`` (plan §5.4).

Every model is a composition of axis-aligned primitives in
model-local coordinates: origin at the footprint centre, x = width
axis, y = depth axis (front face at +y), z up from the model's base
(z = 0 at the floor for floor models, at the mounting base for wall
models). Rotation is applied once, at placement level. The 2D
footprint + detail lines and the 3D mesh are generated from the same
primitives, so plan, 3D view and (from 15B2) PDF/DXF always agree.

Photometrics: placed objects are layout/presentation only in Phase
15B — they do not obstruct light in any lux/UGR/LENI calculation
(see MODEL3D_CAVEAT). No calculation formula changes in this module.
"""

from __future__ import annotations

import math
from typing import Any

from .clause_links import clause_refs_for
from .result import CalculationResult
from .validation import ValidationError, require_number

MODEL3D_CAVEAT = (
    "Furniture and equipment are for layout only — they do not "
    "obstruct light in the calculation (Phase 15B)."
)
MODEL3D_CAVEAT_AR = (
    "الأثاث والمعدات للعرض والتخطيط فقط — لا تحجب الضوء في الحساب"
)

# Fixed material palette (id -> #rrggbb), Phase 15B plan §2.4.
PALETTE: dict[str, str] = {
    "wood_light": "#C8A165",
    "wood_dark": "#7A4E2D",
    "white": "#F5F5F2",
    "grey_metal": "#8A939B",
    "dark_grey": "#3C4348",
    "black": "#1E2226",
    "fabric_blue": "#4A6FA5",
    "fabric_grey": "#9AA3AB",
    "fabric_beige": "#D8C7A8",
    "red_accent": "#C0392B",
    "copper": "#B87333",
    "panel_blue": "#2E5E8C",
}

MATERIAL_SLOTS = ("body", "top", "accent", "dark")

_EPS = 1e-9


def _param(key: str, label_ar: str, label_en: str, kind: str,
           default: Any, lo: float | None = None, hi: float | None = None,
           step: float = 0.05, choices: list[Any] | None = None) -> dict[str, Any]:
    p: dict[str, Any] = {
        "key": key, "label_ar": label_ar, "label_en": label_en,
        "kind": kind, "default": default, "step": step,
    }
    if lo is not None:
        p["min"] = lo
    if hi is not None:
        p["max"] = hi
    if choices is not None:
        p["choices"] = choices
    return p


def _core_params(w: tuple[float, float, float], d: tuple[float, float, float],
                 h: tuple[float, float, float],
                 depth_step: float = 0.05) -> list[dict[str, Any]]:
    return [
        _param("width_m", "العرض", "Width", "float", w[2], w[0], w[1]),
        _param("depth_m", "العمق", "Depth", "float", d[2], d[0], d[1],
               step=depth_step),
        _param("height_m", "الارتفاع", "Height", "float", h[2], h[0], h[1]),
    ]


# Panel ways -> (width, height) presets (plan §3.2).
PANEL_WAYS_PRESETS: dict[int, tuple[float, float]] = {
    12: (0.40, 0.60), 18: (0.50, 0.80), 24: (0.60, 1.00), 36: (0.80, 1.20),
}
# AC hp -> (width, load_w) presets (plan §3.2).
AC_HP_PRESETS: dict[float, tuple[float, float]] = {
    1.5: (0.90, 1200.0), 2.25: (1.05, 1800.0), 3.0: (1.20, 2400.0),
}
# Generator kVA bands -> (W, D, H) presets (plan §3.2): first band
# whose ceiling covers the rating applies.
GENERATOR_BANDS: tuple[tuple[float, tuple[float, float, float]], ...] = (
    (50.0, (1.80, 0.90, 1.20)), (150.0, (2.20, 1.00, 1.40)),
    (300.0, (2.80, 1.20, 1.60)), (500.0, (3.40, 1.40, 1.80)),
)
# Transformer kVA bands -> (W, D, H) presets (plan §3.2).
TRANSFORMER_BANDS: tuple[tuple[float, tuple[float, float, float]], ...] = (
    (250.0, (1.40, 1.00, 1.50)), (630.0, (1.80, 1.20, 1.80)),
    (1250.0, (2.20, 1.40, 2.00)), (2000.0, (2.60, 1.60, 2.20)),
)

# Cable-tray run geometry (plan §3.3): fixed tray depth; ladder side
# rails add the same height again (run z range = mount..mount+0.10).
TRAY_DEPTH_M = 0.05
TRAY_RAIL_M = 0.05

CATEGORIES = ("furniture", "equipment", "kitchen", "bathroom")

CATALOG: dict[str, dict[str, Any]] = {
    "desk": {
        "id": "desk", "name_ar": "مكتب", "name_en": "Desk",
        "category": "furniture", "mount": "floor", "layer": "furniture",
        "boq_code": None, "default_mount_height_m": 0.0,
        "params": _core_params((0.80, 2.40, 1.20), (0.40, 1.00, 0.60),
                               (0.65, 0.85, 0.75)) + [
            _param("drawers", "أدراج", "Drawers", "int", 0, 0, 3, step=1),
        ],
        "materials": {"body": "wood_light", "top": "wood_dark",
                      "accent": "dark_grey", "dark": "black"},
    },
    "office_chair": {
        "id": "office_chair", "name_ar": "كرسي مكتب", "name_en": "Office chair",
        "category": "furniture", "mount": "floor", "layer": "furniture",
        "boq_code": None, "default_mount_height_m": 0.0,
        "params": _core_params((0.50, 0.80, 0.65), (0.50, 0.80, 0.65),
                               (0.85, 1.25, 1.05)) + [
            _param("seat_h", "ارتفاع القعدة", "Seat height", "float",
                   0.45, 0.40, 0.55),
        ],
        "materials": {"body": "fabric_blue", "top": "fabric_blue",
                      "accent": "dark_grey", "dark": "black"},
    },
    "bed_double": {
        "id": "bed_double", "name_ar": "سرير زوجي", "name_en": "Double bed",
        "category": "furniture", "mount": "floor", "layer": "furniture",
        "boq_code": None, "default_mount_height_m": 0.0,
        "params": _core_params((1.40, 1.80, 1.60), (1.90, 2.10, 2.00),
                               (0.40, 0.70, 0.55)) + [
            _param("headboard_h", "ارتفاع الضهر", "Headboard height",
                   "float", 1.00, 0.80, 1.20),
        ],
        "materials": {"body": "wood_dark", "top": "white",
                      "accent": "fabric_beige", "dark": "dark_grey"},
    },
    "panel_surface": {
        "id": "panel_surface", "name_ar": "لوحة سطحية",
        "name_en": "Surface panel",
        "category": "equipment", "mount": "wall", "layer": "equipment",
        "boq_code": "ELEC-PANEL-SURF", "default_mount_height_m": 0.80,
        "params": _core_params((0.30, 1.20, 0.60), (0.10, 0.35, 0.20),
                               (0.40, 1.60, 1.00), depth_step=0.01) + [
            _param("ways", "عدد الخطوط", "Ways", "enum", 24,
                   choices=[12, 18, 24, 36]),
        ],
        "materials": {"body": "panel_blue", "top": "panel_blue",
                      "accent": "grey_metal", "dark": "black"},
    },
    "ac_indoor": {
        "id": "ac_indoor", "name_ar": "وحدة تكييف داخلية",
        "name_en": "AC indoor unit",
        "category": "equipment", "mount": "wall", "layer": "equipment",
        "boq_code": "HVAC-AC-IN", "default_mount_height_m": 2.40,
        "params": _core_params((0.70, 1.40, 0.90), (0.18, 0.30, 0.22),
                               (0.22, 0.40, 0.30), depth_step=0.01) + [
            _param("hp", "القدرة (حصان)", "Capacity (hp)", "enum", 1.5,
                   choices=[1.5, 2.25, 3.0]),
            _param("load_w", "الحمل (واط)", "Load (W)", "float",
                   1200.0, 800.0, 3000.0, step=50.0),
        ],
        "materials": {"body": "white", "top": "white",
                      "accent": "grey_metal", "dark": "dark_grey"},
    },
    # --- Phase 15B2: remaining furniture (plan §3.1) -------------------
    "dining_chair": {
        "id": "dining_chair", "name_ar": "كرسي سفرة",
        "name_en": "Dining chair",
        "category": "furniture", "mount": "floor", "layer": "furniture",
        "boq_code": None, "default_mount_height_m": 0.0,
        "params": _core_params((0.40, 0.55, 0.45), (0.40, 0.60, 0.50),
                               (0.80, 1.05, 0.90)),
        "materials": {"body": "wood_light", "top": "wood_light",
                      "accent": "fabric_beige", "dark": "dark_grey"},
    },
    "cabinet": {
        "id": "cabinet", "name_ar": "دولاب", "name_en": "Wardrobe",
        "category": "furniture", "mount": "floor", "layer": "furniture",
        "boq_code": None, "default_mount_height_m": 0.0,
        "params": _core_params((0.60, 3.00, 1.20), (0.40, 0.70, 0.60),
                               (1.80, 2.60, 2.10)) + [
            _param("doors", "عدد الضلف", "Doors", "int", 2, 2, 4, step=1),
        ],
        "materials": {"body": "wood_light", "top": "wood_dark",
                      "accent": "grey_metal", "dark": "dark_grey"},
    },
    "bed_single": {
        "id": "bed_single", "name_ar": "سرير فردي", "name_en": "Single bed",
        "category": "furniture", "mount": "floor", "layer": "furniture",
        "boq_code": None, "default_mount_height_m": 0.0,
        "params": _core_params((0.90, 1.20, 1.00), (1.90, 2.10, 2.00),
                               (0.40, 0.70, 0.55)) + [
            _param("headboard_h", "ارتفاع الضهر", "Headboard height",
                   "float", 1.00, 0.80, 1.20),
        ],
        "materials": {"body": "wood_dark", "top": "white",
                      "accent": "fabric_beige", "dark": "dark_grey"},
    },
    "sofa": {
        "id": "sofa", "name_ar": "كنبة", "name_en": "Sofa",
        "category": "furniture", "mount": "floor", "layer": "furniture",
        "boq_code": None, "default_mount_height_m": 0.0,
        "params": _core_params((1.40, 3.20, 2.00), (0.80, 1.05, 0.90),
                               (0.75, 1.00, 0.85)) + [
            _param("seats", "عدد المقاعد", "Seats", "int", 3, 2, 4, step=1),
            _param("seat_h", "ارتفاع القعدة", "Seat height", "float",
                   0.45, 0.40, 0.50),
        ],
        "materials": {"body": "fabric_grey", "top": "fabric_grey",
                      "accent": "fabric_beige", "dark": "dark_grey"},
    },
    "dining_table": {
        "id": "dining_table", "name_ar": "ترابيزة سفرة",
        "name_en": "Dining table",
        "category": "furniture", "mount": "floor", "layer": "furniture",
        "boq_code": None, "default_mount_height_m": 0.0,
        "params": _core_params((1.00, 2.40, 1.60), (0.80, 1.10, 0.90),
                               (0.70, 0.80, 0.75)),
        "materials": {"body": "wood_dark", "top": "wood_light",
                      "accent": "dark_grey", "dark": "black"},
    },
    # --- Phase 15B2: remaining electrical equipment (plan §3.2) -------
    "panel_recessed": {
        "id": "panel_recessed", "name_ar": "لوحة مدفونة",
        "name_en": "Recessed panel",
        "category": "equipment", "mount": "wall", "layer": "equipment",
        "boq_code": "ELEC-PANEL-REC", "default_mount_height_m": 0.80,
        "params": _core_params((0.30, 1.20, 0.60), (0.08, 0.20, 0.12),
                               (0.40, 1.60, 1.00), depth_step=0.01) + [
            _param("ways", "عدد الخطوط", "Ways", "enum", 24,
                   choices=[12, 18, 24, 36]),
        ],
        "materials": {"body": "panel_blue", "top": "panel_blue",
                      "accent": "grey_metal", "dark": "black"},
    },
    "generator": {
        "id": "generator", "name_ar": "مولد", "name_en": "Generator",
        "category": "equipment", "mount": "floor", "layer": "equipment",
        "boq_code": "GEN-{kva}", "default_mount_height_m": 0.0,
        "params": _core_params((1.50, 3.60, 2.20), (0.80, 1.60, 1.00),
                               (1.00, 2.00, 1.40)) + [
            _param("kva", "القدرة (kVA)", "Rating (kVA)", "float",
                   100.0, 20.0, 500.0, step=10.0),
            _param("canopy", "كابينة", "Canopy", "int", 1, 0, 1, step=1),
        ],
        "materials": {"body": "grey_metal", "top": "dark_grey",
                      "accent": "red_accent", "dark": "black"},
    },
    "transformer": {
        "id": "transformer", "name_ar": "محول", "name_en": "Transformer",
        "category": "equipment", "mount": "floor", "layer": "equipment",
        "boq_code": "TR-{kva}", "default_mount_height_m": 0.0,
        "params": _core_params((1.20, 2.80, 1.80), (0.90, 1.80, 1.20),
                               (1.30, 2.40, 1.80)) + [
            _param("kva", "القدرة (kVA)", "Rating (kVA)", "float",
                   500.0, 100.0, 2000.0, step=50.0),
            _param("fins", "زعانف تبريد", "Cooling fins", "int",
                   1, 0, 1, step=1),
        ],
        "materials": {"body": "grey_metal", "top": "dark_grey",
                      "accent": "copper", "dark": "black"},
    },
    "cable_tray": {
        "id": "cable_tray", "name_ar": "مجرى كابلات",
        "name_en": "Cable tray run",
        "category": "equipment", "mount": "run", "layer": "equipment",
        "boq_code": "TRAY-{width_mm}", "default_mount_height_m": 2.60,
        "params": [
            _param("width_mm", "العرض (مم)", "Width (mm)", "enum", 300,
                   choices=[100, 200, 300, 450, 600]),
            _param("tray_type", "النوع (0 مثقب، 1 سلم)",
                   "Tray type (0 perforated, 1 ladder)", "enum", 0,
                   choices=[0, 1]),
        ],
        "materials": {"body": "grey_metal", "top": "grey_metal",
                      "accent": "dark_grey", "dark": "black"},
    },
    # --- Phase 15B2: kitchen & bathroom (plan §3.5) --------------------
    # Layer choice: pure fixtures (counter, cabinets, stove, basin, WC,
    # bathtub, shower, mirror) are visual/layout on the furniture
    # layer; the electric appliances with BOQ codes and load_w (fridge,
    # washing machine, water heater) sit on the equipment layer so
    # layer counts and the 15B3 BOQ takeoff group them with the other
    # electrical equipment.
    "kitchen_counter": {
        "id": "kitchen_counter", "name_ar": "وحدة مطبخ سفلية",
        "name_en": "Base counter",
        "category": "kitchen", "mount": "floor", "layer": "furniture",
        "boq_code": None, "default_mount_height_m": 0.0,
        "params": _core_params((0.60, 3.60, 1.80), (0.55, 0.65, 0.60),
                               (0.85, 0.95, 0.90)) + [
            _param("sink", "حوض", "Sink", "int", 1, 0, 1, step=1),
            _param("hob", "بوتاجاز مسطح", "Hob", "int", 1, 0, 1, step=1),
        ],
        "materials": {"body": "white", "top": "dark_grey",
                      "accent": "grey_metal", "dark": "black"},
    },
    "kitchen_wall_cabinet": {
        "id": "kitchen_wall_cabinet", "name_ar": "وحدة مطبخ علوية",
        "name_en": "Wall cabinet",
        "category": "kitchen", "mount": "wall", "layer": "furniture",
        "boq_code": None, "default_mount_height_m": 1.50,
        "params": _core_params((0.60, 2.40, 1.20), (0.30, 0.40, 0.35),
                               (0.60, 1.00, 0.80)) + [
            _param("doors", "عدد الضلف", "Doors", "int", 2, 2, 4, step=1),
        ],
        "materials": {"body": "white", "top": "white",
                      "accent": "grey_metal", "dark": "dark_grey"},
    },
    "fridge": {
        "id": "fridge", "name_ar": "تلاجة", "name_en": "Refrigerator",
        "category": "kitchen", "mount": "floor", "layer": "equipment",
        "boq_code": "ELEC-APP-FRIDGE", "default_mount_height_m": 0.0,
        "params": _core_params((0.60, 0.90, 0.70), (0.60, 0.75, 0.65),
                               (1.60, 2.00, 1.80)) + [
            _param("load_w", "الحمل (واط)", "Load (W)", "float",
                   150.0, 100.0, 250.0, step=10.0),
        ],
        "materials": {"body": "white", "top": "white",
                      "accent": "grey_metal", "dark": "dark_grey"},
    },
    "stove": {
        "id": "stove", "name_ar": "بوتاجاز", "name_en": "Stove",
        "category": "kitchen", "mount": "floor", "layer": "furniture",
        "boq_code": None, "default_mount_height_m": 0.0,
        "params": _core_params((0.50, 0.90, 0.60), (0.55, 0.65, 0.60),
                               (0.80, 0.90, 0.85)) + [
            _param("burners", "عدد الشعلات", "Burners", "enum", 4,
                   choices=[4, 5]),
        ],
        "materials": {"body": "white", "top": "black",
                      "accent": "grey_metal", "dark": "black"},
    },
    "washing_machine": {
        "id": "washing_machine", "name_ar": "غسالة",
        "name_en": "Washing machine",
        "category": "kitchen", "mount": "floor", "layer": "equipment",
        "boq_code": "ELEC-APP-WASHER", "default_mount_height_m": 0.0,
        "params": _core_params((0.55, 0.65, 0.60), (0.55, 0.65, 0.60),
                               (0.80, 0.90, 0.85)) + [
            _param("load_w", "الحمل (واط)", "Load (W)", "float",
                   500.0, 400.0, 700.0, step=50.0),
        ],
        "materials": {"body": "white", "top": "white",
                      "accent": "grey_metal", "dark": "dark_grey"},
    },
    "basin": {
        "id": "basin", "name_ar": "حوض", "name_en": "Basin vanity",
        "category": "bathroom", "mount": "floor", "layer": "furniture",
        "boq_code": None, "default_mount_height_m": 0.0,
        "params": _core_params((0.40, 1.20, 0.60), (0.40, 0.55, 0.45),
                               (0.80, 0.90, 0.85)) + [
            _param("vanity", "وحدة تخزين", "Vanity unit", "int",
                   1, 0, 1, step=1),
        ],
        "materials": {"body": "white", "top": "white",
                      "accent": "grey_metal", "dark": "dark_grey"},
    },
    "wc": {
        "id": "wc", "name_ar": "قاعدة", "name_en": "WC",
        "category": "bathroom", "mount": "floor", "layer": "furniture",
        "boq_code": None, "default_mount_height_m": 0.0,
        "params": _core_params((0.35, 0.45, 0.40), (0.55, 0.75, 0.65),
                               (0.70, 0.85, 0.80)),
        "materials": {"body": "white", "top": "white",
                      "accent": "grey_metal", "dark": "dark_grey"},
    },
    "bathtub": {
        "id": "bathtub", "name_ar": "بانيو", "name_en": "Bathtub",
        "category": "bathroom", "mount": "floor", "layer": "furniture",
        "boq_code": None, "default_mount_height_m": 0.0,
        "params": _core_params((1.20, 1.90, 1.70), (0.70, 0.85, 0.75),
                               (0.55, 0.65, 0.60)) + [
            _param("side", "جهة الخلاط (0 شمال، 1 يمين)",
                   "Tap side (0 left, 1 right)", "enum", 1,
                   choices=[0, 1]),
        ],
        "materials": {"body": "white", "top": "white",
                      "accent": "grey_metal", "dark": "dark_grey"},
    },
    "shower": {
        "id": "shower", "name_ar": "كابينة دش", "name_en": "Shower cabin",
        "category": "bathroom", "mount": "floor", "layer": "furniture",
        "boq_code": None, "default_mount_height_m": 0.0,
        "params": _core_params((0.80, 1.20, 0.90), (0.80, 1.20, 0.90),
                               (1.90, 2.20, 2.00)) + [
            _param("glass", "زجاج", "Glass panels", "int", 1, 0, 1, step=1),
        ],
        "materials": {"body": "white", "top": "white",
                      "accent": "grey_metal", "dark": "dark_grey"},
    },
    "water_heater": {
        "id": "water_heater", "name_ar": "سخان", "name_en": "Water heater",
        "category": "bathroom", "mount": "wall", "layer": "equipment",
        "boq_code": "ELEC-HEATER-{load_w}", "default_mount_height_m": 1.60,
        "params": [
            _param("radius_m", "نصف القطر", "Radius", "float",
                   0.22, 0.18, 0.28, step=0.01),
            _param("height_m", "الارتفاع", "Height", "float",
                   0.80, 0.60, 1.00),
            _param("load_w", "الحمل (واط)", "Load (W)", "enum", 1500,
                   choices=[1500, 2000]),
        ],
        "materials": {"body": "white", "top": "white",
                      "accent": "red_accent", "dark": "dark_grey"},
    },
    "mirror_cabinet": {
        "id": "mirror_cabinet", "name_ar": "مراية حمام",
        "name_en": "Mirror cabinet",
        "category": "bathroom", "mount": "wall", "layer": "furniture",
        "boq_code": None, "default_mount_height_m": 1.20,
        "params": _core_params((0.40, 1.00, 0.60), (0.10, 0.15, 0.12),
                               (0.60, 0.80, 0.70), depth_step=0.01),
        "materials": {"body": "white", "top": "white",
                      "accent": "grey_metal", "dark": "dark_grey"},
    },
}

MODEL_IDS = tuple(CATALOG)


def get_model(model_id: str) -> dict[str, Any]:
    model = CATALOG.get(model_id)
    if model is None:
        raise ValidationError("model_id", f"unknown model {model_id!r}", code="err_range")
    return model


def category_layer(model_id: str) -> str:
    """Plan layer for a placed object (furniture / equipment)."""
    model = CATALOG.get(model_id)
    return model["layer"] if model else "furniture"


def _resolve_enum(prefix: str, value: Any, choices: list[Any]) -> Any:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ValidationError(prefix, f"must be one of {choices}, got {value!r}", code="err_range")
    for choice in choices:
        if abs(float(value) - float(choice)) <= _EPS:
            return choice
    raise ValidationError(prefix, f"must be one of {choices}, got {value!r}", code="err_range")


def resolve_params(model_id: str, overrides: Any = None,
                   prefix: str = "params") -> dict[str, Any]:
    """Validate param overrides and return the full resolved param set.

    Unknown keys are rejected (typo safety); missing keys fall back to
    catalog defaults; enum presets (panel ways, AC hp) drive W/H/load
    defaults when the enum is overridden but the dimension is not.
    """
    model = get_model(model_id)
    if overrides is None:
        overrides = {}
    if not isinstance(overrides, dict):
        raise ValidationError(prefix, "must be a dict of parameter overrides", code="err_range")
    schemas = {p["key"]: p for p in model["params"]}
    for key in overrides:
        if key not in schemas:
            raise ValidationError(f"{prefix}.{key}",
                                  f"unknown parameter for model {model_id!r}",
                                  code="err_range")
    resolved: dict[str, Any] = {}
    for key, schema in schemas.items():
        field = f"{prefix}.{key}"
        if key not in overrides:
            resolved[key] = schema["default"]
            continue
        value = overrides[key]
        kind = schema["kind"]
        if kind == "enum":
            resolved[key] = _resolve_enum(field, value, schema["choices"])
        elif kind == "int":
            if isinstance(value, bool) or not isinstance(value, (int, float)) \
                    or abs(float(value) - round(float(value))) > _EPS:
                raise ValidationError(field, f"must be an integer, got {value!r}", code="err_range")
            ivalue = int(round(float(value)))
            if ivalue < schema["min"] or ivalue > schema["max"]:
                raise ValidationError(
                    field,
                    f"must be between {schema['min']} and {schema['max']}, "
                    f"got {ivalue}", code="err_range")
            resolved[key] = ivalue
        else:
            fvalue = require_number(field, value)
            if fvalue < schema["min"] - _EPS or fvalue > schema["max"] + _EPS:
                raise ValidationError(
                    field,
                    f"must be between {schema['min']} and {schema['max']}, "
                    f"got {fvalue}", code="err_range")
            resolved[key] = fvalue
    # Derived presets: enum override drives dimension defaults unless
    # the dimension itself was overridden.
    if model_id in ("panel_surface", "panel_recessed") and "ways" in overrides:
        preset_w, preset_h = PANEL_WAYS_PRESETS[int(resolved["ways"])]
        if "width_m" not in overrides:
            resolved["width_m"] = preset_w
        if "height_m" not in overrides:
            resolved["height_m"] = preset_h
    if model_id == "ac_indoor" and "hp" in overrides:
        preset_w, preset_load = AC_HP_PRESETS[float(resolved["hp"])]
        if "width_m" not in overrides:
            resolved["width_m"] = preset_w
        if "load_w" not in overrides:
            resolved["load_w"] = preset_load
    if model_id in ("generator", "transformer") and "kva" in overrides:
        bands = GENERATOR_BANDS if model_id == "generator" else TRANSFORMER_BANDS
        band_dims = bands[-1][1]
        for ceiling, dims in bands:
            if float(resolved["kva"]) <= ceiling + _EPS:
                band_dims = dims
                break
        for key, value in zip(("width_m", "depth_m", "height_m"), band_dims):
            if key not in overrides:
                resolved[key] = value
    return resolved


def _fmt_rating(value: float) -> str:
    """BOQ rating suffix: 100.0 -> '100', 12.5 -> '12.5'."""
    return str(int(value)) if float(value).is_integer() else f"{value:g}"


def resolved_boq_code(model_id: str, params: dict[str, Any]) -> str | None:
    """Concrete BOQ code for resolved params (dynamic codes filled in).

    Catalog entries with a ``{...}`` template (generator, transformer,
    cable tray, water heater) resolve against the rating params;
    static codes pass through and visual-only models return None.
    """
    model = get_model(model_id)
    code = model["boq_code"]
    if code is None or "{" not in code:
        return code
    if model_id in ("generator", "transformer"):
        prefix = "GEN" if model_id == "generator" else "TR"
        return f"{prefix}-{_fmt_rating(float(params['kva']))}"
    if model_id == "cable_tray":
        return f"TRAY-{int(params['width_mm'])}"
    if model_id == "water_heater":
        return f"ELEC-HEATER-{int(params['load_w'])}"
    return code


def validate_material_overrides(model_id: str, overrides: Any,
                                prefix: str = "material_overrides"
                                ) -> dict[str, str]:
    """Validate per-slot palette overrides for one model."""
    model = get_model(model_id)
    if overrides is None:
        return {}
    if not isinstance(overrides, dict):
        raise ValidationError(prefix, "must be a dict of slot -> palette id")
    out: dict[str, str] = {}
    for slot, palette_id in overrides.items():
        if slot not in model["materials"]:
            raise ValidationError(f"{prefix}.{slot}",
                                  f"unknown material slot for model {model_id!r}")
        if palette_id not in PALETTE:
            raise ValidationError(f"{prefix}.{slot}",
                                  f"unknown palette colour {palette_id!r}")
        out[str(slot)] = str(palette_id)
    return out


# ---------------------------------------------------------------------------
# Primitive builders (model-local coordinates, metres)
# ---------------------------------------------------------------------------

def _box(cx: float, cy: float, cz: float, sx: float, sy: float, sz: float,
         material: str, angle_deg: float = 0.0) -> dict[str, Any]:
    # angle_deg rotates the box about its own centre in plan (used by
    # cable-tray segment boxes, which are built in world coordinates);
    # ordinary model-local boxes stay axis-aligned at 0.
    return {"kind": "box", "center": [cx, cy, cz], "size": [sx, sy, sz],
            "angle_deg": angle_deg, "material": material}


def _cylinder(cx: float, cy: float, cz: float, r: float, h: float,
              material: str, segments: int = 12) -> dict[str, Any]:
    return {"kind": "cylinder", "center": [cx, cy, cz], "r": r, "h": h,
            "segments": segments, "material": material}


def _prism(triangle: list[tuple[float, float]], z0: float, z1: float,
           material: str) -> dict[str, Any]:
    return {"kind": "prism", "triangle": [[x, y] for x, y in triangle],
            "z0": z0, "z1": z1, "material": material}


def _rect_footprint(w: float, d: float) -> list[list[float]]:
    return [[-w / 2, -d / 2], [w / 2, -d / 2], [w / 2, d / 2], [-w / 2, d / 2]]


def _rect_lines(x0: float, y0: float, x1: float, y1: float
                ) -> list[list[list[float]]]:
    return [
        [[x0, y0], [x1, y0]], [[x1, y0], [x1, y1]],
        [[x1, y1], [x0, y1]], [[x0, y1], [x0, y0]],
    ]


def _build_desk(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    drawers = int(p["drawers"])
    top_t = 0.05
    side_h = h - top_t
    prims = [
        _box(0.0, 0.0, h - top_t / 2, w, d, top_t, "top"),
        _box(-(w / 2 - 0.015), 0.0, side_h / 2, 0.03, d, side_h, "body"),
        _box(w / 2 - 0.015, 0.0, side_h / 2, 0.03, d, side_h, "body"),
    ]
    lines: list[list[list[float]]] = [
        [[-w / 2 + 0.03, -d / 2 + 0.03], [w / 2 - 0.03, -d / 2 + 0.03]],
    ]
    if drawers > 0:
        box_h = drawers * 0.15
        box_w = 0.40
        box_d = d - 0.06
        cx = w / 2 - 0.03 - box_w / 2
        prims.append(_box(cx, 0.0, h - top_t - box_h / 2,
                          box_w, box_d, box_h, "accent"))
        lines += _rect_lines(cx - box_w / 2, -box_d / 2,
                             cx + box_w / 2, box_d / 2)
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_office_chair(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    seat_h = p["seat_h"]
    r = min(w, d) / 2
    seat_w = w - 0.15
    seat_d = d - 0.17
    seat_cy = 0.02
    post_top = seat_h - 0.07
    prims = [
        _cylinder(0.0, 0.0, 0.025, r, 0.05, "dark"),
        _cylinder(0.0, 0.0, (0.05 + post_top) / 2, 0.03, post_top - 0.05,
                  "accent"),
        _box(0.0, seat_cy, seat_h - 0.035, seat_w, seat_d, 0.07, "body"),
        _box(0.0, seat_cy - seat_d / 2 - 0.03, seat_h + (h - seat_h) / 2,
             w - 0.17, 0.06, h - seat_h, "body"),
    ]
    footprint = [
        [r * math.cos(math.radians(45 * k)), r * math.sin(math.radians(45 * k))]
        for k in range(8)
    ]
    lines = _rect_lines(-seat_w / 2, seat_cy - seat_d / 2,
                        seat_w / 2, seat_cy + seat_d / 2)
    return {"primitives": prims, "footprint": footprint, "detail_lines": lines}


def _build_bed_double(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    hb = p["headboard_h"]
    prims = [
        _box(0.0, 0.0, (h - 0.25) / 2, w, d, h - 0.25, "body"),
        _box(0.0, 0.02, h - 0.125, w - 0.06, d - 0.10, 0.25, "top"),
        _box(0.0, -d / 2 + 0.04, hb / 2, w, 0.08, hb, "body"),
        _box(-w / 4, -d / 2 + 0.32, h + 0.06, 0.65, 0.40, 0.12, "accent"),
        _box(w / 4, -d / 2 + 0.32, h + 0.06, 0.65, 0.40, 0.12, "accent"),
    ]
    lines: list[list[list[float]]] = []
    for cx in (-w / 4, w / 4):
        lines += _rect_lines(cx - 0.325, -d / 2 + 0.12, cx + 0.325,
                             -d / 2 + 0.52)
    lines.append([[-w / 2 + 0.03, 0.20], [w / 2 - 0.03, 0.20]])
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_panel_surface(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    prims = [
        _box(0.0, 0.0, h / 2, w, d, h, "body"),
        _box(0.0, d / 2 - 0.01, h / 2, w - 0.04, 0.02, h - 0.04, "accent"),
        _box(w / 2 - 0.07, d / 2 - 0.01, h / 2, 0.03, 0.02, 0.12, "dark"),
    ]
    lines = _rect_lines(-w / 2 + 0.02, -d / 2 + 0.02, w / 2 - 0.02, d / 2 - 0.02)
    lines.append([[w / 2 - 0.07, d / 2 - 0.06], [w / 2 - 0.07, d / 2]])
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_ac_indoor(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    prims = [
        _box(0.0, 0.0, h / 2, w, d, h, "body"),
        _box(0.0, d / 2 - 0.02, 0.05, w - 0.10, 0.04, 0.10, "accent"),
        _box(0.0, d / 2 - 0.01, 0.11, w - 0.10, 0.02, 0.02, "dark"),
    ]
    lines = [
        [[-w / 2 + 0.05, d / 2 - 0.03], [w / 2 - 0.05, d / 2 - 0.03]],
        [[-w / 2 + 0.05, d / 2 - 0.06], [w / 2 - 0.05, d / 2 - 0.06]],
    ]
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_dining_chair(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    seat_top = 0.47
    leg_h = seat_top - 0.04
    prims = [
        _box(sx * (w / 2 - 0.04), sy * (d / 2 - 0.05), leg_h / 2,
             0.04, 0.04, leg_h, "body")
        for sx in (-1, 1) for sy in (-1, 1)
    ]
    prims.append(_box(0.0, 0.0, seat_top - 0.02, w, d - 0.06, 0.04,
                      "accent"))
    post_h = h - leg_h
    for sx in (-1, 1):
        prims.append(_box(sx * (w / 2 - 0.04), -d / 2 + 0.03,
                          leg_h + post_h / 2, 0.04, 0.03, post_h, "body"))
    prims.append(_box(0.0, -d / 2 + 0.03, h - 0.12, w - 0.04, 0.03, 0.24,
                      "body"))
    lines = _rect_lines(-w / 2 + 0.03, -d / 2 + 0.06, w / 2 - 0.03, d / 2 - 0.03)
    lines.append([[-w / 2 + 0.03, -d / 2 + 0.03], [w / 2 - 0.03, -d / 2 + 0.03]])
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_cabinet(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    doors = int(p["doors"])
    prims = [
        _box(0.0, 0.0, (0.10 + h) / 2, w, d, h - 0.10, "body"),
        _box(0.0, -0.02, 0.05, w - 0.06, d - 0.06, 0.10, "dark"),
    ]
    door_w = w / doors
    lines: list[list[list[float]]] = []
    for i in range(doors):
        cx = -w / 2 + door_w * (i + 0.5)
        prims.append(_box(cx, d / 2 - 0.01, (0.12 + h - 0.02) / 2,
                          door_w - 0.02, 0.02, h - 0.14, "top"))
        handle_x = cx + (door_w / 2 - 0.04) if i % 2 == 0 else cx - (door_w / 2 - 0.04)
        prims.append(_box(handle_x, d / 2 - 0.005, 1.05, 0.02, 0.03, 0.18,
                          "accent"))
        if i > 0:
            split_x = -w / 2 + door_w * i
            lines.append([[split_x, -d / 2 + 0.02], [split_x, d / 2 - 0.02]])
    lines += _rect_lines(-w / 2 + 0.02, -d / 2 + 0.02, w / 2 - 0.02, d / 2 - 0.02)
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_bed_single(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    hb = p["headboard_h"]
    prims = [
        _box(0.0, 0.0, (h - 0.25) / 2, w, d, h - 0.25, "body"),
        _box(0.0, 0.02, h - 0.125, w - 0.06, d - 0.10, 0.25, "top"),
        _box(0.0, -d / 2 + 0.04, hb / 2, w, 0.08, hb, "body"),
        _box(0.0, -d / 2 + 0.32, h + 0.06, 0.65, 0.40, 0.12, "accent"),
    ]
    lines = _rect_lines(-0.325, -d / 2 + 0.12, 0.325, -d / 2 + 0.52)
    lines.append([[-w / 2 + 0.03, 0.20], [w / 2 - 0.03, 0.20]])
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_sofa(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    seats = int(p["seats"])
    seat_h = p["seat_h"]
    inner_w = w - 0.30
    cushion_w = inner_w / seats - 0.02
    prims = [
        _box(0.0, 0.0, seat_h / 2, w, d, seat_h, "body"),
        _box(-(w / 2 - 0.075), 0.0, (seat_h + 0.20) / 2, 0.15, d,
             seat_h + 0.20, "body"),
        _box(w / 2 - 0.075, 0.0, (seat_h + 0.20) / 2, 0.15, d,
             seat_h + 0.20, "body"),
        _box(0.0, -d / 2 + 0.09, (seat_h + h) / 2, inner_w, 0.18,
             h - seat_h, "body"),
    ]
    back_cushion_h = h - seat_h - 0.06
    lines: list[list[list[float]]] = []
    for i in range(seats):
        cx = -inner_w / 2 + inner_w * (i + 0.5) / seats
        prims.append(_box(cx, 0.06, seat_h + 0.05, cushion_w, d - 0.30,
                          0.10, "top"))
        prims.append(_box(cx, -d / 2 + 0.24, seat_h + 0.03 + back_cushion_h / 2,
                          cushion_w, 0.12, back_cushion_h, "accent"))
        if i > 0:
            split_x = -inner_w / 2 + inner_w * i / seats
            lines.append([[split_x, -d / 2 + 0.20], [split_x, d / 2 - 0.03]])
    lines.append([[-inner_w / 2, -d / 2 + 0.18], [inner_w / 2, -d / 2 + 0.18]])
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_dining_table(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    prims = [_box(0.0, 0.0, h - 0.02, w, d, 0.04, "top")]
    for sx in (-1, 1):
        for sy in (-1, 1):
            prims.append(_box(sx * (w / 2 - 0.06), sy * (d / 2 - 0.06),
                              (h - 0.04) / 2, 0.06, 0.06, h - 0.04, "body"))
    for sy in (-1, 1):
        prims.append(_box(0.0, sy * (d / 2 - 0.06), h - 0.10, w - 0.12,
                          0.03, 0.12, "body"))
    lines = _rect_lines(-w / 2 + 0.05, -d / 2 + 0.05, w / 2 - 0.05, d / 2 - 0.05)
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_panel_recessed(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    prims = [
        _box(0.0, 0.0, h / 2, w, d, h, "body"),
        _box(0.0, d / 2 - 0.005, h / 2, w - 0.06, 0.01, h - 0.06, "accent"),
        _box(w / 2 - 0.07, d / 2 - 0.005, h / 2, 0.03, 0.02, 0.12, "dark"),
        _box(-(w / 2 - 0.015), d / 2 - 0.005, h / 2, 0.03, 0.01, h - 0.04,
             "top"),
        _box(w / 2 - 0.015, d / 2 - 0.005, h / 2, 0.03, 0.01, h - 0.04,
             "top"),
    ]
    lines = _rect_lines(-w / 2 + 0.03, -d / 2 + 0.02, w / 2 - 0.03, d / 2 - 0.02)
    lines.append([[w / 2 - 0.07, d / 2 - 0.06], [w / 2 - 0.07, d / 2]])
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_generator(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    prims = [_box(0.0, 0.0, 0.05, w, d, 0.10, "dark")]
    if int(p["canopy"]):
        prims += [
            _box(0.0, 0.0, 0.10 + (h - 0.14) / 2, w - 0.06, d - 0.06,
                 h - 0.14, "body"),
            _box(0.0, 0.0, h - 0.02, w, d, 0.04, "top"),
            _cylinder(w / 2 - 0.25, 0.0, h + 0.09, 0.05, 0.18, "accent"),
            _box(w / 4, (d - 0.06) / 2 - 0.01, 0.10 + (h - 0.14) / 2,
                 0.40, 0.04, 0.50, "dark"),
            _box(-w / 2 + 0.04, 0.0, 0.10 + (h - 0.14) / 2, 0.02,
                 d - 0.20, h - 0.40, "dark"),
        ]
        lines = [
            [[-w / 2 + 0.03, -d / 2 + 0.10], [-w / 2 + 0.03, d / 2 - 0.10]],
            [[-w / 6, -d / 2 + 0.03], [-w / 6, d / 2 - 0.03]],
            [[w / 4 - 0.20, d / 2 - 0.05], [w / 4 + 0.20, d / 2 - 0.05]],
        ]
    else:
        prims += [
            _box(-w / 6, 0.0, 0.10 + (h - 0.30) / 2, w * 0.45, d - 0.30,
                 h - 0.30, "body"),
            _box(w / 4, 0.0, 0.10 + (h - 0.45) / 2, w * 0.30, d - 0.36,
                 h - 0.45, "accent"),
            _box(-w / 2 + 0.06, 0.0, 0.10 + (h - 0.20) / 2, 0.10,
                 d - 0.16, h - 0.20, "dark"),
            _cylinder(-w / 6, 0.0, h - 0.05, 0.05, 0.30, "accent"),
            _box(w / 2 - 0.15, d / 2 - 0.10, 0.70, 0.30, 0.06, 0.40,
                 "dark"),
        ]
        lines = _rect_lines(-w / 6 - w * 0.225, -(d - 0.30) / 2,
                            -w / 6 + w * 0.225, (d - 0.30) / 2)
        lines += _rect_lines(w / 4 - w * 0.15, -(d - 0.36) / 2,
                             w / 4 + w * 0.15, (d - 0.36) / 2)
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_transformer(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    tank_w, tank_d = w - 0.30, d - 0.20
    tank_z0, tank_z1 = 0.05, h - 0.10
    prims = [
        _box(0.0, 0.0, 0.025, w, d, 0.05, "dark"),
        _box(0.0, 0.0, (tank_z0 + tank_z1) / 2, tank_w, tank_d,
             tank_z1 - tank_z0, "body"),
        _box(0.0, 0.0, h - 0.05, w - 0.24, d - 0.14, 0.10, "top"),
        _box(0.0, -d / 4, h + 0.27, w * 0.55, 0.30, 0.30, "accent"),
    ]
    for sx in (-1, 1):
        prims.append(_box(sx * w / 6, -d / 4, h + 0.06, 0.06, 0.06, 0.12,
                          "dark"))
    for bx in (-w / 4, 0.0, w / 4):
        prims.append(_cylinder(bx, d / 6, h + 0.175, 0.05, 0.35, "dark"))
    lines = _rect_lines(-w * 0.275, -d / 4 - 0.15, w * 0.275, -d / 4 + 0.15)
    for bx in (-w / 4, 0.0, w / 4):
        lines += _rect_lines(bx - 0.04, d / 6 - 0.04, bx + 0.04, d / 6 + 0.04)
    if int(p["fins"]):
        for sy in (-1, 1):
            fin_y = sy * (tank_d / 2 + 0.05)
            for i in range(5):
                fx = -tank_w / 2 + tank_w * (i + 0.5) / 5
                prims.append(_box(fx, fin_y, (tank_z0 + tank_z1) / 2,
                                  0.04, 0.10, tank_z1 - tank_z0 - 0.10,
                                  "body"))
                lines.append([[fx, sy * tank_d / 2], [fx, sy * d / 2]])
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_kitchen_counter(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    modules = max(1, round(w / 0.60))
    mod_w = w / modules
    sink_cx = -w / 2 + mod_w / 2
    hob_cx = w / 2 - mod_w / 2
    if modules == 1 and int(p["sink"]) and int(p["hob"]):
        sink_cx, hob_cx = -w / 4, w / 4
    prims = [
        _box(0.0, 0.0, (h - 0.04) / 2, w, d - 0.02, h - 0.04, "body"),
        _box(0.0, 0.0, h - 0.02, w, d, 0.04, "top"),
    ]
    lines: list[list[list[float]]] = []
    for i in range(1, modules):
        split_x = -w / 2 + mod_w * i
        lines.append([[split_x, -d / 2 + 0.02], [split_x, d / 2 - 0.02]])
    if int(p["sink"]):
        sink_w = min(0.50, mod_w - 0.06)
        sink_d = min(0.40, d - 0.12)
        prims.append(_box(sink_cx, 0.0, h - 0.089, sink_w, sink_d, 0.18,
                          "dark"))
        prims.append(_cylinder(sink_cx, -d / 2 + 0.08, h + 0.11, 0.02,
                               0.22, "accent"))
        prims.append(_box(sink_cx, -d / 2 + 0.14, h + 0.20, 0.03, 0.14,
                          0.03, "accent"))
        lines += _rect_lines(sink_cx - sink_w / 2, -sink_d / 2,
                             sink_cx + sink_w / 2, sink_d / 2)
    if int(p["hob"]):
        plate_w = min(0.56, mod_w - 0.04)
        plate_d = min(0.50, d - 0.08)
        prims.append(_box(hob_cx, 0.0, h + 0.005, plate_w, plate_d, 0.01,
                          "dark"))
        for sx in (-1, 1):
            for sy in (-1, 1):
                prims.append(_cylinder(hob_cx + sx * plate_w * 0.24,
                                       sy * plate_d * 0.22, h + 0.015,
                                       0.07, 0.01, "accent"))
                lines += _rect_lines(
                    hob_cx + sx * plate_w * 0.24 - 0.05,
                    sy * plate_d * 0.22 - 0.05,
                    hob_cx + sx * plate_w * 0.24 + 0.05,
                    sy * plate_d * 0.22 + 0.05)
        lines += _rect_lines(hob_cx - plate_w / 2, -plate_d / 2,
                             hob_cx + plate_w / 2, plate_d / 2)
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_kitchen_wall_cabinet(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    doors = int(p["doors"])
    prims = [
        _box(0.0, 0.0, h / 2, w, d, h, "body"),
        _box(0.0, d / 2 - 0.03, 0.015, w - 0.06, 0.04, 0.03, "accent"),
    ]
    door_w = w / doors
    lines: list[list[list[float]]] = []
    for i in range(doors):
        cx = -w / 2 + door_w * (i + 0.5)
        prims.append(_box(cx, d / 2 - 0.01, h / 2, door_w - 0.02, 0.02,
                          h - 0.04, "top"))
        if i > 0:
            split_x = -w / 2 + door_w * i
            lines.append([[split_x, -d / 2 + 0.02], [split_x, d / 2 - 0.02]])
    lines += _rect_lines(-w / 2 + 0.02, -d / 2 + 0.02, w / 2 - 0.02, d / 2 - 0.02)
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_fridge(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    prims = [
        _box(0.0, 0.0, h / 2, w, d, h, "body"),
        _box(0.0, d / 2 - 0.01, h - 0.30, w - 0.04, 0.02, 0.56, "top"),
        _box(0.0, d / 2 - 0.01, (h - 0.62) / 2, w - 0.04, 0.02, h - 0.62,
             "top"),
        _box(-w / 2 + 0.06, d / 2 - 0.005, h - 0.46, 0.02, 0.03, 0.20,
             "accent"),
        _box(-w / 2 + 0.06, d / 2 - 0.005, h - 0.74, 0.02, 0.03, 0.20,
             "accent"),
    ]
    lines = [
        [[-w / 2 + 0.02, d / 2 - 0.02], [w / 2 - 0.02, d / 2 - 0.02]],
        [[-w / 2 + 0.06, d / 2 - 0.06], [-w / 2 + 0.06, d / 2]],
    ]
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_stove(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    prims = [
        _box(0.0, 0.0, (h - 0.02) / 2, w, d, h - 0.02, "body"),
        _box(0.0, 0.0, h - 0.01, w - 0.04, d - 0.04, 0.02, "top"),
        _box(0.0, d / 2 - 0.01, 0.35, w - 0.08, 0.02, 0.50, "accent"),
        _box(0.0, d / 2 - 0.01, h - 0.09, w - 0.08, 0.02, 0.10, "dark"),
    ]
    lines = _rect_lines(-w / 2 + 0.02, -d / 2 + 0.02, w / 2 - 0.02, d / 2 - 0.02)
    for sx in (-1, 1):
        for sy in (-1, 1):
            prims.append(_cylinder(sx * 0.13, sy * 0.11, h + 0.005, 0.07,
                                   0.01, "dark"))
            lines += _rect_lines(sx * 0.13 - 0.05, sy * 0.11 - 0.05,
                                 sx * 0.13 + 0.05, sy * 0.11 + 0.05)
    if int(p["burners"]) == 5:
        prims.append(_cylinder(0.0, 0.0, h + 0.005, 0.09, 0.01, "dark"))
        lines += _rect_lines(-0.06, -0.06, 0.06, 0.06)
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_washing_machine(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    prims = [
        _box(0.0, 0.0, h / 2, w, d, h, "body"),
        _box(0.0, d / 2 - 0.01, 0.42, 0.44, 0.02, 0.44, "accent"),
        _box(0.0, d / 2 - 0.005, 0.42, 0.34, 0.01, 0.34, "dark"),
        _box(0.0, d / 2 - 0.01, h - 0.06, w - 0.06, 0.02, 0.08, "top"),
        _box(w / 2 - 0.09, d / 2 - 0.01, h - 0.06, 0.05, 0.02, 0.05,
             "dark"),
    ]
    lines = _rect_lines(-0.22, d / 2 - 0.04, 0.22, d / 2)
    lines.append([[-w / 2 + 0.03, d / 2 - 0.06], [w / 2 - 0.03, d / 2 - 0.06]])
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_basin(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    prims: list[dict[str, Any]] = []
    lines: list[list[list[float]]] = []
    if int(p["vanity"]):
        prims.append(_box(0.0, 0.0, (h - 0.04) / 2, w, d - 0.02, h - 0.04,
                          "body"))
        lines.append([[0.0, -d / 2 + 0.02], [0.0, d / 2 - 0.02]])
    else:
        prims.append(_box(0.0, -0.03, (h - 0.04) / 2, 0.22, 0.22, h - 0.04,
                          "body"))
        prims.append(_box(0.0, -0.03, 0.02, 0.30, 0.30, 0.04, "body"))
    prims += [
        _box(0.0, 0.0, h - 0.02, w, d, 0.04, "top"),
        _box(0.0, 0.01, h - 0.044, w - 0.16, d - 0.14, 0.09, "dark"),
        _cylinder(0.0, -d / 2 + 0.07, h + 0.09, 0.018, 0.18, "accent"),
        _box(0.0, -d / 2 + 0.12, h + 0.16, 0.025, 0.10, 0.025, "accent"),
    ]
    lines += _rect_lines(-(w - 0.16) / 2, 0.01 - (d - 0.14) / 2,
                         (w - 0.16) / 2, 0.01 + (d - 0.14) / 2)
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_wc(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    bowl_front = -d / 2 + 0.16
    prims = [
        _box(0.0, -d / 2 + 0.08, 0.40 + (h - 0.40) / 2, w, 0.16, h - 0.40,
             "body"),
        _box(0.0, -d / 2 + 0.09, h - 0.015, w, 0.18, 0.03, "top"),
        _box(0.0, -0.02, 0.19, 0.22, 0.30, 0.38, "body"),
        _prism([(-w / 2 + 0.03, bowl_front), (w / 2 - 0.03, bowl_front),
                (0.0, d / 2 - 0.02)], 0.30, 0.42, "body"),
        _box(0.0, 0.02, 0.435, w - 0.06, d - 0.24, 0.03, "top"),
    ]
    lines = _rect_lines(-w / 2 + 0.02, -d / 2 + 0.02, w / 2 - 0.02,
                        -d / 2 + 0.16)
    lines += _rect_lines(-(w - 0.06) / 2, 0.02 - (d - 0.24) / 2,
                         (w - 0.06) / 2, 0.02 + (d - 0.24) / 2)
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_bathtub(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    sign = 1.0 if int(p["side"]) == 1 else -1.0
    fx = sign * (w / 2 - 0.12)
    prims = [
        _box(0.0, 0.0, h / 2, w, d, h, "body"),
        _box(0.0, 0.0, h - 0.049, w - 0.16, d - 0.16, 0.10, "dark"),
        _cylinder(fx, 0.0, h + 0.09, 0.02, 0.18, "accent"),
        _box(fx - sign * 0.05, 0.0, h + 0.16, 0.10, 0.025, 0.025, "accent"),
    ]
    lines = _rect_lines(-(w - 0.16) / 2, -(d - 0.16) / 2,
                        (w - 0.16) / 2, (d - 0.16) / 2)
    lines += _rect_lines(fx - 0.04, -0.04, fx + 0.04, 0.04)
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_shower(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    riser_x, riser_y = -w / 2 + 0.08, -d / 2 + 0.08
    prims = [_box(0.0, 0.0, 0.04, w, d, 0.08, "body")]
    lines: list[list[list[float]]] = []
    if int(p["glass"]):
        panel_h = h - 0.08
        prims += [
            _box(0.0, d / 2 - 0.01, 0.08 + panel_h / 2, w - 0.04, 0.02,
                 panel_h, "accent"),
            _box(w / 2 - 0.01, 0.0, 0.08 + panel_h / 2, 0.02, d - 0.04,
                 panel_h, "accent"),
            _box(w / 2 - 0.02, d / 2 - 0.02, h / 2, 0.04, 0.04, h, "dark"),
        ]
        lines.append([[-w / 2 + 0.10, d / 2 - 0.01], [w / 2 - 0.05, d / 2 - 0.01]])
    prims += [
        _cylinder(riser_x, riser_y, (0.08 + h - 0.12) / 2, 0.015, h - 0.20,
                  "accent"),
        _cylinder(riser_x, riser_y, h - 0.10, 0.09, 0.02, "dark"),
        _box(riser_x, -d / 2 + 0.05, 1.05, 0.10, 0.06, 0.12, "accent"),
    ]
    lines += _rect_lines(-w / 2 + 0.03, -d / 2 + 0.03, w / 2 - 0.03, d / 2 - 0.03)
    lines += _rect_lines(-0.05, -0.05, 0.05, 0.05)
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


def _build_water_heater(p: dict[str, Any]) -> dict[str, Any]:
    r, h = p["radius_m"], p["height_m"]
    prims = [
        _cylinder(0.0, 0.0, h / 2, r, h, "body"),
        _cylinder(0.0, 0.0, 0.03, r * 0.96, 0.06, "accent"),
        _cylinder(-0.08, 0.0, -0.03, 0.02, 0.10, "accent"),
        _cylinder(0.08, 0.0, -0.03, 0.02, 0.10, "accent"),
        _box(0.0, r - 0.01, 0.18, 0.10, 0.03, 0.14, "dark"),
    ]
    footprint = [
        [r * math.cos(math.radians(45 * k)), r * math.sin(math.radians(45 * k))]
        for k in range(8)
    ]
    lines = _rect_lines(-0.05, r - 0.06, 0.05, r)
    lines.append([[-0.08, -0.04], [-0.08, 0.04]])
    lines.append([[0.08, -0.04], [0.08, 0.04]])
    return {"primitives": prims, "footprint": footprint,
            "detail_lines": lines}


def _build_mirror_cabinet(p: dict[str, Any]) -> dict[str, Any]:
    w, d, h = p["width_m"], p["depth_m"], p["height_m"]
    prims = [
        _box(0.0, 0.0, h / 2, w, d, h, "body"),
        _box(0.0, d / 2 - 0.005, h / 2, w - 0.04, 0.01, h - 0.04, "top"),
        _box(0.0, d / 2 - 0.02, 0.02, w - 0.06, 0.03, 0.02, "accent"),
    ]
    lines = _rect_lines(-w / 2 + 0.02, d / 2 - 0.04, w / 2 - 0.02, d / 2)
    return {"primitives": prims, "footprint": _rect_footprint(w, d),
            "detail_lines": lines}


# ---------------------------------------------------------------------------
# Cable-tray runs (plan §3.3): polyline placements in world coordinates
# ---------------------------------------------------------------------------

def _validate_points(points: Any, field: str = "points"
                     ) -> list[list[float]]:
    """Validate a run placement's polyline (>= 2 points, no zero legs)."""
    if points is None:
        raise ValidationError(field, "run models require points")
    if not isinstance(points, (list, tuple)) or len(points) < 2:
        raise ValidationError(field, "must list at least 2 [x, y] points")
    clean: list[list[float]] = []
    for j, pt in enumerate(points):
        if not isinstance(pt, (list, tuple)) or len(pt) != 2:
            raise ValidationError(f"{field}[{j}]", "must be an [x, y] pair")
        clean.append([require_number(f"{field}[{j}][0]", pt[0]),
                      require_number(f"{field}[{j}][1]", pt[1])])
    for j in range(len(clean) - 1):
        if math.hypot(clean[j + 1][0] - clean[j][0],
                      clean[j + 1][1] - clean[j][1]) <= _EPS:
            raise ValidationError(
                f"{field}[{j + 1}]", "duplicate point (zero-length segment)")
    return clean


def _signed_area(points: list[list[float]]) -> float:
    total = 0.0
    for i in range(len(points)):
        x1, y1 = points[i]
        x2, y2 = points[(i + 1) % len(points)]
        total += x1 * y2 - x2 * y1
    return total / 2.0


def _ensure_ccw(points: list[list[float]]) -> list[list[float]]:
    return points if _signed_area(points) >= 0 else list(reversed(points))


def _buffer_polyline(points: list[list[float]], half_w: float
                     ) -> list[list[float]]:
    """Polyline buffered by half_w: miter joins, square caps (plan §3.3).

    With miter joins + square caps the buffered area equals
    length x width exactly (each corner's outer miter gain cancels
    the inner overlap), which reference vector CL locks in.
    """
    normals: list[tuple[float, float]] = []
    for i in range(len(points) - 1):
        dx = points[i + 1][0] - points[i][0]
        dy = points[i + 1][1] - points[i][1]
        length = math.hypot(dx, dy)
        normals.append((-dy / length, dx / length))

    def offset_vertex(vertex: list[float], n_prev: tuple[float, float],
                      n_next: tuple[float, float], side: float
                      ) -> list[list[float]]:
        ax = side * (n_prev[0] + n_next[0])
        ay = side * (n_prev[1] + n_next[1])
        norm = math.hypot(ax, ay)
        if norm <= _EPS:  # 180-degree reversal: bevel
            return [[vertex[0] + side * n_prev[0] * half_w,
                     vertex[1] + side * n_prev[1] * half_w],
                    [vertex[0] + side * n_next[0] * half_w,
                     vertex[1] + side * n_next[1] * half_w]]
        mx, my = ax / norm, ay / norm
        denom = mx * side * n_next[0] + my * side * n_next[1]
        if denom < 0.25:  # very acute bend: bevel instead of a spike
            return [[vertex[0] + side * n_prev[0] * half_w,
                     vertex[1] + side * n_prev[1] * half_w],
                    [vertex[0] + side * n_next[0] * half_w,
                     vertex[1] + side * n_next[1] * half_w]]
        scale = half_w / denom
        return [[vertex[0] + mx * scale, vertex[1] + my * scale]]

    def side_points(side: float) -> list[list[float]]:
        out = [[points[0][0] + side * normals[0][0] * half_w,
                points[0][1] + side * normals[0][1] * half_w]]
        for i in range(1, len(points) - 1):
            out.extend(offset_vertex(points[i], normals[i - 1],
                                     normals[i], side))
        out.append([points[-1][0] + side * normals[-1][0] * half_w,
                    points[-1][1] + side * normals[-1][1] * half_w])
        return out

    polygon = side_points(1.0) + list(reversed(side_points(-1.0)))
    return _ensure_ccw(polygon)


def _tray_segment_polygons(points: list[list[float]], width_m: float
                           ) -> list[list[list[float]]]:
    """One buffered rectangle per run segment (convex; collision use)."""
    half_w = width_m / 2.0
    rects: list[list[list[float]]] = []
    for i in range(len(points) - 1):
        x0, y0 = points[i]
        x1, y1 = points[i + 1]
        dx, dy = x1 - x0, y1 - y0
        length = math.hypot(dx, dy)
        nx, ny = -dy / length, dx / length
        rects.append(_ensure_ccw([
            [x0 + nx * half_w, y0 + ny * half_w],
            [x1 + nx * half_w, y1 + ny * half_w],
            [x1 - nx * half_w, y1 - ny * half_w],
            [x0 - nx * half_w, y0 - ny * half_w],
        ]))
    return rects


def _build_cable_tray(p: dict[str, Any], points: list[list[float]]
                      ) -> dict[str, Any]:
    width = float(p["width_mm"]) / 1000.0
    ladder = int(p["tray_type"]) == 1
    prims: list[dict[str, Any]] = []
    lines: list[list[list[float]]] = []
    total_length = 0.0
    for i in range(len(points) - 1):
        x0, y0 = points[i]
        x1, y1 = points[i + 1]
        dx, dy = x1 - x0, y1 - y0
        length = math.hypot(dx, dy)
        total_length += length
        angle = math.degrees(math.atan2(dy, dx))
        mx, my = (x0 + x1) / 2.0, (y0 + y1) / 2.0
        prims.append(_box(mx, my, TRAY_DEPTH_M / 2, length, width,
                          TRAY_DEPTH_M, "body", angle_deg=angle))
        lines.append([[x0, y0], [x1, y1]])
        if ladder:
            nx, ny = -dy / length, dx / length
            for side in (-1.0, 1.0):
                off = side * (width / 2 - 0.01)
                prims.append(_box(mx + nx * off, my + ny * off,
                                  TRAY_DEPTH_M + TRAY_RAIL_M / 2, length,
                                  0.02, TRAY_RAIL_M, "accent",
                                  angle_deg=angle))
            rung = 0.30
            while rung < length - _EPS:
                rx, ry = x0 + dx * rung / length, y0 + dy * rung / length
                lines.append([[rx - nx * width / 2, ry - ny * width / 2],
                              [rx + nx * width / 2, ry + ny * width / 2]])
                rung += 0.30
    return {
        "primitives": prims,
        "footprint": _buffer_polyline(points, width / 2.0),
        "detail_lines": lines,
        "length_m": total_length,
    }


_BUILDERS = {
    "desk": _build_desk,
    "office_chair": _build_office_chair,
    "bed_double": _build_bed_double,
    "panel_surface": _build_panel_surface,
    "ac_indoor": _build_ac_indoor,
    "dining_chair": _build_dining_chair,
    "cabinet": _build_cabinet,
    "bed_single": _build_bed_single,
    "sofa": _build_sofa,
    "dining_table": _build_dining_table,
    "panel_recessed": _build_panel_recessed,
    "generator": _build_generator,
    "transformer": _build_transformer,
    "kitchen_counter": _build_kitchen_counter,
    "kitchen_wall_cabinet": _build_kitchen_wall_cabinet,
    "fridge": _build_fridge,
    "stove": _build_stove,
    "washing_machine": _build_washing_machine,
    "basin": _build_basin,
    "wc": _build_wc,
    "bathtub": _build_bathtub,
    "shower": _build_shower,
    "water_heater": _build_water_heater,
    "mirror_cabinet": _build_mirror_cabinet,
}


def build_model(model_id: str, params: dict[str, Any],
                points: Any = None) -> dict[str, Any]:
    """Build primitives + footprint + detail lines for resolved params.

    Run models (cable tray) build in world coordinates from their
    ``points`` polyline; every other model rejects ``points``.
    """
    model = get_model(model_id)
    if model["mount"] == "run":
        return _build_cable_tray(params, _validate_points(points))
    if points is not None:
        raise ValidationError(
            "points", f"model {model_id!r} is not a run model; "
            "place it with x/y/rotation_deg")
    return _BUILDERS[model_id](params)


# ---------------------------------------------------------------------------
# Geometry: volumes, mesh, world transform
# ---------------------------------------------------------------------------

def primitive_volume(prim: dict[str, Any]) -> float:
    kind = prim["kind"]
    if kind == "box":
        sx, sy, sz = prim["size"]
        return sx * sy * sz
    if kind == "cylinder":
        return math.pi * prim["r"] ** 2 * prim["h"]
    if kind == "prism":
        (x1, y1), (x2, y2), (x3, y3) = prim["triangle"]
        area = abs(x1 * (y2 - y3) + x2 * (y3 - y1) + x3 * (y1 - y2)) / 2.0
        return area * (prim["z1"] - prim["z0"])
    raise ValidationError("primitive", f"unknown primitive kind {kind!r}")


def _primitive_z_range(prim: dict[str, Any]) -> tuple[float, float]:
    kind = prim["kind"]
    if kind == "box":
        cz, sz = prim["center"][2], prim["size"][2]
        return cz - sz / 2, cz + sz / 2
    if kind == "cylinder":
        cz, h = prim["center"][2], prim["h"]
        return cz - h / 2, cz + h / 2
    return prim["z0"], prim["z1"]


def _box_faces(prim: dict[str, Any]) -> list[dict[str, Any]]:
    cx, cy, cz = prim["center"]
    sx, sy, sz = prim["size"]
    x0, x1 = cx - sx / 2, cx + sx / 2
    y0, y1 = cy - sy / 2, cy + sy / 2
    z0, z1 = cz - sz / 2, cz + sz / 2
    mat = prim["material"]
    faces = [
        {"verts": [[x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1]],
         "normal": [0.0, 0.0, 1.0], "material": mat},
        {"verts": [[x1, y0, z0], [x0, y0, z0], [x0, y1, z0], [x1, y1, z0]],
         "normal": [0.0, 0.0, -1.0], "material": mat},
        {"verts": [[x0, y1, z0], [x1, y1, z0], [x1, y1, z1], [x0, y1, z1]],
         "normal": [0.0, 1.0, 0.0], "material": mat},
        {"verts": [[x1, y0, z0], [x0, y0, z0], [x0, y0, z1], [x1, y0, z1]],
         "normal": [0.0, -1.0, 0.0], "material": mat},
        {"verts": [[x1, y1, z0], [x1, y0, z0], [x1, y0, z1], [x1, y1, z1]],
         "normal": [1.0, 0.0, 0.0], "material": mat},
        {"verts": [[x0, y0, z0], [x0, y1, z0], [x0, y1, z1], [x0, y0, z1]],
         "normal": [-1.0, 0.0, 0.0], "material": mat},
    ]
    angle = float(prim.get("angle_deg") or 0.0)
    if angle:
        theta = math.radians(angle)
        cos_t, sin_t = math.cos(theta), math.sin(theta)
        for face in faces:
            rotated = []
            for vx, vy, vz in face["verts"]:
                rx, ry = _rotate(vx - cx, vy - cy, cos_t, sin_t)
                rotated.append([rx + cx, ry + cy, vz])
            face["verts"] = rotated
            nx, ny, nz = face["normal"]
            rnx, rny = _rotate(nx, ny, cos_t, sin_t)
            face["normal"] = [rnx, rny, nz]
    return faces


def _cylinder_faces(prim: dict[str, Any]) -> list[dict[str, Any]]:
    cx, cy, cz = prim["center"]
    r, h = prim["r"], prim["h"]
    n = int(prim.get("segments", 12))
    mat = prim["material"]
    z0, z1 = cz - h / 2, cz + h / 2
    pts = [
        (cx + r * math.cos(2 * math.pi * k / n),
         cy + r * math.sin(2 * math.pi * k / n))
        for k in range(n)
    ]
    faces: list[dict[str, Any]] = []
    for k in range(n):
        a = pts[k]
        b = pts[(k + 1) % n]
        mid = 2 * math.pi * (k + 0.5) / n
        faces.append({
            "verts": [[a[0], a[1], z0], [b[0], b[1], z0],
                      [b[0], b[1], z1], [a[0], a[1], z1]],
            "normal": [math.cos(mid), math.sin(mid), 0.0],
            "material": mat,
        })
        # Caps as degenerate quads meeting at the centre vertex.
        faces.append({
            "verts": [[cx, cy, z1], [a[0], a[1], z1], [b[0], b[1], z1],
                      [cx, cy, z1]],
            "normal": [0.0, 0.0, 1.0], "material": mat,
        })
        faces.append({
            "verts": [[cx, cy, z0], [b[0], b[1], z0], [a[0], a[1], z0],
                      [cx, cy, z0]],
            "normal": [0.0, 0.0, -1.0], "material": mat,
        })
    return faces


def _prism_faces(prim: dict[str, Any]) -> list[dict[str, Any]]:
    tri = prim["triangle"]
    z0, z1 = prim["z0"], prim["z1"]
    mat = prim["material"]
    faces: list[dict[str, Any]] = []
    for k in range(3):
        a = tri[k]
        b = tri[(k + 1) % 3]
        dx, dy = b[0] - a[0], b[1] - a[1]
        length = math.hypot(dx, dy) or 1.0
        # Outward normal for a CCW triangle: (dy, -dx) / length.
        faces.append({
            "verts": [[a[0], a[1], z0], [b[0], b[1], z0],
                      [b[0], b[1], z1], [a[0], a[1], z1]],
            "normal": [dy / length, -dx / length, 0.0],
            "material": mat,
        })
    faces.append({
        "verts": [[tri[0][0], tri[0][1], z1], [tri[1][0], tri[1][1], z1],
                  [tri[2][0], tri[2][1], z1], [tri[0][0], tri[0][1], z1]],
        "normal": [0.0, 0.0, 1.0], "material": mat,
    })
    faces.append({
        "verts": [[tri[1][0], tri[1][1], z0], [tri[0][0], tri[0][1], z0],
                  [tri[2][0], tri[2][1], z0], [tri[1][0], tri[1][1], z0]],
        "normal": [0.0, 0.0, -1.0], "material": mat,
    })
    return faces


def primitive_faces(prim: dict[str, Any]) -> list[dict[str, Any]]:
    kind = prim["kind"]
    if kind == "box":
        return _box_faces(prim)
    if kind == "cylinder":
        return _cylinder_faces(prim)
    if kind == "prism":
        return _prism_faces(prim)
    raise ValidationError("primitive", f"unknown primitive kind {kind!r}")


def _rotate(x: float, y: float, cos_t: float, sin_t: float
            ) -> tuple[float, float]:
    return x * cos_t - y * sin_t, x * sin_t + y * cos_t


def _polygon_area(points: list[list[float]]) -> float:
    total = 0.0
    for i in range(len(points)):
        x1, y1 = points[i]
        x2, y2 = points[(i + 1) % len(points)]
        total += x1 * y2 - x2 * y1
    return abs(total) / 2.0


def model_geometry(model_id: str, params: dict[str, Any], x: float, y: float,
                   rotation_deg: float, mount_height_m: float,
                   include_mesh: bool = False,
                   points: Any = None) -> dict[str, Any]:
    """World geometry for one placement (pure math, no result wrapper).

    Run models take ``points`` (world polyline) and ignore x/y/
    rotation; their primitives are already in world XY, so only the
    mount height shifts z. ``length_m`` is set for runs, else None.
    """
    model = get_model(model_id)
    is_run = model["mount"] == "run"
    built = build_model(model_id, params, points=points)
    theta = math.radians(rotation_deg)
    cos_t, sin_t = math.cos(theta), math.sin(theta)

    def world(px: float, py: float) -> list[float]:
        if is_run:
            return [px, py]
        rx, ry = _rotate(px, py, cos_t, sin_t)
        return [rx + x, ry + y]

    footprint = [world(px, py) for px, py in built["footprint"]]
    xs = [p[0] for p in footprint]
    ys = [p[1] for p in footprint]
    bbox = [[min(xs), min(ys)], [max(xs), min(ys)],
            [max(xs), max(ys)], [min(xs), max(ys)]]
    detail_lines = [
        [world(a[0], a[1]), world(b[0], b[1])]
        for a, b in built["detail_lines"]
    ]
    z_ranges = [_primitive_z_range(p) for p in built["primitives"]]
    z_local_min = min(z0 for z0, _ in z_ranges)
    z_local_max = max(z1 for _, z1 in z_ranges)
    volume = sum(primitive_volume(p) for p in built["primitives"])
    faces_local: list[dict[str, Any]] = []
    for prim in built["primitives"]:
        faces_local.extend(primitive_faces(prim))
    out: dict[str, Any] = {
        "footprint": footprint,
        "footprint_area_m2": _polygon_area(footprint),
        "bbox": bbox,
        "bbox_w_m": max(xs) - min(xs),
        "bbox_d_m": max(ys) - min(ys),
        "bbox_h_m": z_local_max - z_local_min,
        "volume_m3": volume,
        "primitive_count": len(built["primitives"]),
        "face_count": len(faces_local),
        "detail_lines": detail_lines,
        "z_base_m": mount_height_m + z_local_min,
        "z_top_m": mount_height_m + z_local_max,
        "length_m": built.get("length_m"),
    }
    if include_mesh:
        mesh = []
        for face in faces_local:
            verts = []
            for vx, vy, vz in face["verts"]:
                if is_run:
                    verts.append([vx, vy, vz + mount_height_m])
                else:
                    rx, ry = _rotate(vx, vy, cos_t, sin_t)
                    verts.append([rx + x, ry + y, vz + mount_height_m])
            nx, ny, nz = face["normal"]
            if is_run:
                rnx, rny = nx, ny
            else:
                rnx, rny = _rotate(nx, ny, cos_t, sin_t)
            mesh.append({"verts": verts, "normal": [rnx, rny, nz],
                         "material": face["material"]})
        out["mesh"] = mesh
    return out


# ---------------------------------------------------------------------------
# Calculators
# ---------------------------------------------------------------------------

def model3d_geometry(
    *,
    model_id: str | None = None,
    params: dict[str, Any] | None = None,
    x: float = 0.0,
    y: float = 0.0,
    rotation_deg: float = 0.0,
    mount_height_m: float | None = None,
    include_mesh: bool = False,
    points: Any = None,
) -> CalculationResult:
    """Geometry of one parametric model placement (Phase 15B).

    Values: footprint area, world bbox (w/d/h), solid volume, mesh
    face count, z base/top, resolved BOQ code (runs also report
    ``length_m``). Payloads (world footprint polygon, bbox corners,
    detail lines, resolved params, mesh when requested) ride in
    values alongside the scalars, like drawing_layer_objects. Run
    models (cable tray) are placed by ``points`` instead of x/y.
    """
    model = get_model(str(model_id or ""))
    resolved = resolve_params(model["id"], params)
    px = require_number("x", x)
    py = require_number("y", y)
    rotation = require_number("rotation_deg", rotation_deg) % 360.0
    mount = (model["default_mount_height_m"] if mount_height_m is None
             else require_number("mount_height_m", mount_height_m))
    if mount < 0:
        raise ValidationError("mount_height_m", "must be >= 0")
    geo = model_geometry(model["id"], resolved, px, py, rotation, mount,
                         include_mesh=bool(include_mesh), points=points)
    values: dict[str, Any] = {
        "footprint_area_m2": geo["footprint_area_m2"],
        "bbox_w_m": geo["bbox_w_m"],
        "bbox_d_m": geo["bbox_d_m"],
        "bbox_h_m": geo["bbox_h_m"],
        "volume_m3": geo["volume_m3"],
        "face_count": geo["face_count"],
        "primitive_count": geo["primitive_count"],
        "z_base_m": geo["z_base_m"],
        "z_top_m": geo["z_top_m"],
        "footprint": geo["footprint"],
        "bbox": geo["bbox"],
        "detail_lines": geo["detail_lines"],
        "params": resolved,
        "model_id": model["id"],
        "category": model["category"],
        "mount": model["mount"],
        "layer": model["layer"],
        "boq_code": resolved_boq_code(model["id"], resolved),
    }
    if "load_w" in resolved:
        values["load_w"] = resolved["load_w"]
    if geo["length_m"] is not None:
        values["length_m"] = geo["length_m"]
    if include_mesh:
        values["mesh"] = geo["mesh"]
    clean_points = (_validate_points(points)
                    if geo["length_m"] is not None else None)
    if geo["length_m"] is not None:
        placement = (f"run of {geo['length_m']:.3f} m over "
                     f"{len(clean_points)} points")
    else:
        placement = f"at ({px:g}, {py:g}) rot {rotation:g}°"
    return CalculationResult(
        calculator="model3d_geometry",
        inputs={
            "model_id": model["id"],
            "params": dict(params or {}),
            "x": px, "y": py,
            "rotation_deg": rotation,
            "mount_height_m": mount,
            "include_mesh": bool(include_mesh),
            "points": clean_points,
        },
        values=values,
        steps=[
            f"{model['name_en']} ({model['id']}): footprint "
            f"{geo['footprint_area_m2']:.4f} m², bbox "
            f"{geo['bbox_w_m']:.3f}×{geo['bbox_d_m']:.3f}×"
            f"{geo['bbox_h_m']:.3f} m {placement}.",
            f"Solid volume {geo['volume_m3']:.4f} m³ from "
            f"{geo['primitive_count']} primitives / {geo['face_count']} "
            f"mesh faces; z {geo['z_base_m']:.2f}..{geo['z_top_m']:.2f} m.",
        ],
        assumptions=[
            MODEL3D_CAVEAT,
            "Model-local coordinates: origin at footprint centre, front "
            "face +y, z from the model base; placement rotation is CCW "
            "in plan metres. Dimensions are editable catalog defaults "
            "pending Mohamed's sign-off (Phase 15B3 row 62).",
        ],
        warnings=[],
        references=["Parametric 3D library conventions, Phase 15B plan §2"],
        clause_refs=clause_refs_for("model3d_geometry"),
        ok=True,
    )


def model3d_catalog(*, category: str | None = None) -> CalculationResult:
    """The parametric model catalog (ids, schemas, defaults, mounts)."""
    models = []
    for model in CATALOG.values():
        if category is not None and model["category"] != category:
            continue
        models.append({
            "id": model["id"],
            "name_ar": model["name_ar"],
            "name_en": model["name_en"],
            "category": model["category"],
            "mount": model["mount"],
            "layer": model["layer"],
            "boq_code": model["boq_code"],
            "default_mount_height_m": model["default_mount_height_m"],
            "params": model["params"],
            "materials": model["materials"],
            "defaults": resolve_params(model["id"], {}),
        })
    if category is not None and not models:
        raise ValidationError("category", f"unknown category {category!r}")
    return CalculationResult(
        calculator="model3d_catalog",
        inputs={"category": category},
        values={
            "model_count": len(models),
            "models": models,
            "palette": dict(PALETTE),
        },
        steps=[f"Catalog: {len(models)} parametric model(s)"
               f"{'' if category is None else f' in {category}'}; "
               "all dimensions in metres, editable per placement."],
        assumptions=[
            MODEL3D_CAVEAT,
            "Catalog defaults reflect common Egyptian market/practice "
            "sizes and are pending Mohamed's sign-off (Phase 15B3).",
        ],
        warnings=[],
        references=["Parametric 3D library conventions, Phase 15B plan §3"],
        clause_refs=clause_refs_for("model3d_catalog"),
        ok=True,
    )


# ---------------------------------------------------------------------------
# Layout collisions (Phase 15B2, plan §5.4)
#
# Advisory checks over placed objects: footprint overlap (with z-range
# gating, so a wall cabinet above a counter never flags), wall
# clearance, room containment, door-swing intrusion, wall-mount
# flushness, ceiling exceedance and tray/wall penetration. Footprints
# are convex in v1 except tray runs (tested via their buffered
# footprint / per-segment rectangles), so intersection areas come
# from Sutherland-Hodgman clipping. Touching edges (area ~ 0) are
# not collisions. Findings never block saving or export.
# ---------------------------------------------------------------------------

COLLISION_KINDS = (
    "overlap", "wall_clearance", "outside_room", "door_swing",
    "wall_mount_off", "ceiling_exceed", "tray_wall_cross",
)
_HARD_KINDS = ("overlap", "ceiling_exceed")
OVERLAP_MIN_AREA_M2 = 0.01
WALL_CLEARANCE_MAX_M = 0.05
WALL_MOUNT_TOLERANCE_M = 0.05
# Door leaves are ~2.10 m tall: objects whose base sits above that
# (AC units, trays at 2.60 m) cannot block a swing.
DOOR_LEAF_HEIGHT_M = 2.10


def _clip_polygon(subject: list[list[float]],
                  clip_ccw: list[list[float]]) -> list[list[float]]:
    """Sutherland-Hodgman clip of a polygon by a convex CCW polygon."""
    output = [list(p) for p in subject]
    for i in range(len(clip_ccw)):
        if not output:
            break
        ax, ay = clip_ccw[i]
        bx, by = clip_ccw[(i + 1) % len(clip_ccw)]
        ex, ey = bx - ax, by - ay

        def inside(pt: list[float]) -> bool:
            return ex * (pt[1] - ay) - ey * (pt[0] - ax) >= -_EPS

        def crossing(p1: list[float], p2: list[float]) -> list[float]:
            d1 = ex * (p1[1] - ay) - ey * (p1[0] - ax)
            d2 = ex * (p2[1] - ay) - ey * (p2[0] - ax)
            t = d1 / (d1 - d2) if abs(d1 - d2) > _EPS else 0.0
            return [p1[0] + (p2[0] - p1[0]) * t,
                    p1[1] + (p2[1] - p1[1]) * t]

        source = output
        output = []
        for j in range(len(source)):
            current = source[j]
            previous = source[j - 1]
            if inside(current):
                if not inside(previous):
                    output.append(crossing(previous, current))
                output.append(current)
            elif inside(previous):
                output.append(crossing(previous, current))
    return output


def _intersection_area(a: list[list[float]], b: list[list[float]]) -> float:
    """Area of a ∩ b (b convex); 0 when disjoint or merely touching."""
    clipped = _clip_polygon(a, _ensure_ccw(b))
    if len(clipped) < 3:
        return 0.0
    return abs(_signed_area(clipped))


def _point_in_polygon(x: float, y: float,
                      points: list[list[float]]) -> bool:
    """Ray-cast containment; boundary counts as inside."""
    inside = False
    n = len(points)
    for i in range(n):
        x1, y1 = points[i]
        x2, y2 = points[(i + 1) % n]
        if (y1 > y) != (y2 > y):
            x_cross = x1 + (y - y1) * (x2 - x1) / (y2 - y1)
            if x < x_cross:
                inside = not inside
    if not inside:
        for i in range(n):
            x1, y1 = points[i]
            x2, y2 = points[(i + 1) % n]
            if (min(x1, x2) - _EPS <= x <= max(x1, x2) + _EPS
                    and min(y1, y2) - _EPS <= y <= max(y1, y2) + _EPS):
                cross = (x - x1) * (y2 - y1) - (y - y1) * (x2 - x1)
                if abs(cross) <= 1e-7:
                    return True
    return inside


def _point_seg_distance(px: float, py: float, ax: float, ay: float,
                        bx: float, by: float) -> float:
    dx, dy = bx - ax, by - ay
    length_sq = dx * dx + dy * dy
    if length_sq <= _EPS:
        return math.hypot(px - ax, py - ay)
    t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / length_sq))
    return math.hypot(px - (ax + t * dx), py - (ay + t * dy))


def _seg_intersection(a: list[float], b: list[float], c: list[float],
                      d: list[float]) -> tuple[bool, float]:
    """(intersects, t along a->b of the intersection).

    Collinear overlap counts as intersecting with t at the first
    overlapped point of a->b.
    """
    r = (b[0] - a[0], b[1] - a[1])
    s = (d[0] - c[0], d[1] - c[1])
    denom = r[0] * s[1] - r[1] * s[0]
    qp = (c[0] - a[0], c[1] - a[1])
    if abs(denom) <= _EPS:
        if abs(qp[0] * r[1] - qp[1] * r[0]) > 1e-7:
            return False, 0.0  # parallel, distinct lines
        length_sq = r[0] * r[0] + r[1] * r[1]
        if length_sq <= _EPS:
            return False, 0.0
        t0 = (qp[0] * r[0] + qp[1] * r[1]) / length_sq
        t1 = t0 + (s[0] * r[0] + s[1] * r[1]) / length_sq
        lo, hi = min(t0, t1), max(t0, t1)
        if hi < -_EPS or lo > 1.0 + _EPS:
            return False, 0.0
        return True, max(0.0, lo)
    t = (qp[0] * s[1] - qp[1] * s[0]) / denom
    u = (qp[0] * r[1] - qp[1] * r[0]) / denom
    if -_EPS <= t <= 1.0 + _EPS and -_EPS <= u <= 1.0 + _EPS:
        return True, max(0.0, min(1.0, t))
    return False, 0.0


def _seg_seg_distance(a: list[float], b: list[float], c: list[float],
                      d: list[float]) -> float:
    hit, _t = _seg_intersection(a, b, c, d)
    if hit:
        return 0.0
    return min(
        _point_seg_distance(a[0], a[1], c[0], c[1], d[0], d[1]),
        _point_seg_distance(b[0], b[1], c[0], c[1], d[0], d[1]),
        _point_seg_distance(c[0], c[1], a[0], a[1], b[0], b[1]),
        _point_seg_distance(d[0], d[1], a[0], a[1], b[0], b[1]),
    )


def _polygon_edges(points: list[list[float]]
                   ) -> list[tuple[list[float], list[float]]]:
    return [(points[i], points[(i + 1) % len(points)])
            for i in range(len(points))]


def _polygon_seg_distance(points: list[list[float]], a: list[float],
                          b: list[float]) -> float:
    return min(_seg_seg_distance(e0, e1, a, b)
               for e0, e1 in _polygon_edges(points))


def _point_polygon_distance(x: float, y: float,
                            points: list[list[float]]) -> float:
    """0 inside (boundary included), else distance to the boundary."""
    if _point_in_polygon(x, y, points):
        return 0.0
    return min(_point_seg_distance(x, y, e0[0], e0[1], e1[0], e1[1])
               for e0, e1 in _polygon_edges(points))


def _footprint_inside_room(footprint: list[list[float]],
                           room_poly: list[list[float]]) -> bool:
    """All vertices + edge midpoints inside, and no proper crossing.

    Boundary contact (flush against a room edge) counts as inside;
    an edge properly crossing a room edge (interior intersection on
    both segments) means part of the footprint leaves the room.
    """
    for vx, vy in footprint:
        if not _point_in_polygon(vx, vy, room_poly):
            return False
    for e0, e1 in _polygon_edges(footprint):
        mx, my = (e0[0] + e1[0]) / 2.0, (e0[1] + e1[1]) / 2.0
        if not _point_in_polygon(mx, my, room_poly):
            return False
        for r0, r1 in _polygon_edges(room_poly):
            hit, t = _seg_intersection(e0, e1, r0, r1)
            if not hit:
                continue
            _hit_back, u = _seg_intersection(r0, r1, e0, e1)
            if _EPS < t < 1.0 - _EPS and _EPS < u < 1.0 - _EPS:
                return False
    return True


def _footprint_excursion(footprint: list[list[float]],
                         room_poly: list[list[float]]) -> float:
    """Farthest distance any footprint vertex/midpoint sits outside."""
    worst = 0.0
    probes = list(footprint)
    for e0, e1 in _polygon_edges(footprint):
        probes.append([(e0[0] + e1[0]) / 2.0, (e0[1] + e1[1]) / 2.0])
    for vx, vy in probes:
        worst = max(worst, _point_polygon_distance(vx, vy, room_poly))
    return worst


def _sector_polygon(hinge: list[float], radius: float, start_deg: float,
                    sweep_deg: float) -> list[list[float]]:
    """Door-swing sector as a convex polygon (arc sampled every 2°)."""
    steps = max(1, int(math.ceil(abs(sweep_deg) / 2.0)))
    points = [list(hinge)]
    for k in range(steps + 1):
        angle = math.radians(start_deg + sweep_deg * k / steps)
        points.append([hinge[0] + radius * math.cos(angle),
                       hinge[1] + radius * math.sin(angle)])
    return _ensure_ccw(points)


def _finding(a_id: str, b_id: str | None, kind: str,
             overlap_m2: float | None = None,
             clearance_m: float | None = None) -> dict[str, Any]:
    return {
        "a_id": a_id,
        "b_id": b_id,
        "kind": kind,
        "severity": "hard" if kind in _HARD_KINDS else "warning",
        "overlap_m2": overlap_m2,
        "clearance_m": clearance_m,
        "message_key": f"model3d.{kind}",
    }


def finding_message(finding: dict[str, Any]) -> str:
    """Human-readable (English) text for one collision finding."""
    kind = finding["kind"]
    a_id = finding["a_id"]
    b_id = finding.get("b_id")
    if kind == "overlap":
        return (f"{a_id} overlaps {b_id} by "
                f"{finding['overlap_m2']:.3f} m² in plan with overlapping "
                "height ranges")
    if kind == "wall_clearance":
        return (f"{a_id} sits {finding['clearance_m']:.3f} m from a wall "
                "without being flush (gap too small to clean or paint)")
    if kind == "outside_room":
        return (f"{a_id} is not fully inside any room "
                f"(extends {finding['clearance_m']:.3f} m beyond the "
                "nearest room boundary)")
    if kind == "door_swing":
        return (f"{a_id} intrudes into the swing of door {b_id} by "
                f"{finding['overlap_m2']:.3f} m²")
    if kind == "wall_mount_off":
        return (f"{a_id} is wall-mounted but its back face is "
                f"{finding['clearance_m']:.3f} m from the nearest wall")
    if kind == "ceiling_exceed":
        return (f"{a_id} rises {finding['clearance_m']:.3f} m above the "
                "room ceiling")
    if kind == "tray_wall_cross":
        return (f"{a_id} crosses wall {b_id} "
                f"{finding['clearance_m']:.3f} m below its top "
                "(sleeve/penetration needed)")
    return f"{a_id}: {kind}"


def _collision_objects(plan: dict[str, Any]
                       ) -> tuple[list[dict[str, Any]], int]:
    """Geometry records for the plan's known parametric objects.

    Unknown-model / non-parametric objects (forward-compatibility
    placeholders) have no computable footprint and are skipped.
    """
    objects: list[dict[str, Any]] = []
    skipped = 0
    for raw in plan.get("placed_objects") or []:
        model_id = str(raw.get("model_id") or "")
        if raw.get("source") != "parametric" or model_id not in CATALOG:
            skipped += 1
            continue
        model = CATALOG[model_id]
        params = resolve_params(model_id, raw.get("params") or {})
        mount_height = float(raw.get("mount_height_m")
                             if raw.get("mount_height_m") is not None
                             else model["default_mount_height_m"])
        record: dict[str, Any] = {
            "id": raw["id"], "model_id": model_id, "mount": model["mount"],
            "params": params,
        }
        if model["mount"] == "run":
            points = _validate_points(raw.get("points"))
            geo = model_geometry(model_id, params, 0.0, 0.0, 0.0,
                                 mount_height, points=points)
            record["points"] = points
            record["segment_polys"] = _tray_segment_polygons(
                points, float(params["width_mm"]) / 1000.0)
            record["centres"] = [
                [(points[i][0] + points[i + 1][0]) / 2.0,
                 (points[i][1] + points[i + 1][1]) / 2.0]
                for i in range(len(points) - 1)
            ]
        else:
            x, y = float(raw["x"]), float(raw["y"])
            rotation = float(raw.get("rotation_deg") or 0.0)
            geo = model_geometry(model_id, params, x, y, rotation,
                                 mount_height)
            record["centres"] = [[x, y]]
            if model["mount"] == "wall":
                theta = math.radians(rotation)
                cos_t, sin_t = math.cos(theta), math.sin(theta)
                if "radius_m" in params:
                    half_w = back_y = float(params["radius_m"])
                    back_y = -back_y
                else:
                    half_w = float(params["width_m"]) / 2.0
                    back_y = -float(params["depth_m"]) / 2.0
                back = []
                for lx in (-half_w, half_w):
                    rx, ry = _rotate(lx, back_y, cos_t, sin_t)
                    back.append([rx + x, ry + y])
                record["back_segment"] = back
        record["footprint"] = geo["footprint"]
        record["z0"] = geo["z_base_m"]
        record["z1"] = geo["z_top_m"]
        objects.append(record)
    return objects, skipped


def _pair_overlap_area(a: dict[str, Any], b: dict[str, Any]) -> float:
    a_tray = a["mount"] == "run"
    b_tray = b["mount"] == "run"
    if a_tray and b_tray:
        return sum(_intersection_area(sa, sb)
                   for sa in a["segment_polys"] for sb in b["segment_polys"])
    if a_tray:
        return _intersection_area(a["footprint"], b["footprint"])
    if b_tray:
        return _intersection_area(b["footprint"], a["footprint"])
    return _intersection_area(a["footprint"], b["footprint"])


def _collision_findings(objects: list[dict[str, Any]],
                        rooms: list[dict[str, Any]],
                        walls: list[dict[str, Any]],
                        doors: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """All §5.4 findings for prepared objects/rooms/walls/doors."""
    findings: list[dict[str, Any]] = []

    # Pairwise overlap (footprint intersection + z-range overlap).
    for i in range(len(objects)):
        for j in range(i + 1, len(objects)):
            a, b = objects[i], objects[j]
            z_overlap = min(a["z1"], b["z1"]) - max(a["z0"], b["z0"])
            if z_overlap <= _EPS:
                continue
            area = _pair_overlap_area(a, b)
            if area > OVERLAP_MIN_AREA_M2 + _EPS:
                findings.append(_finding(a["id"], b["id"], "overlap",
                                         overlap_m2=area))

    for obj in objects:
        is_tray = obj["mount"] == "run"
        # Containment (tray runs legitimately span rooms: skipped).
        if not is_tray:
            if not any(_footprint_inside_room(obj["footprint"], room["polygon"])
                       for room in rooms):
                excursion = min(
                    (_footprint_excursion(obj["footprint"], room["polygon"])
                     for room in rooms), default=0.0)
                findings.append(_finding(obj["id"], None, "outside_room",
                                         clearance_m=excursion))
        # Ceiling exceedance against the room holding the object.
        excess = 0.0
        for cx, cy in obj["centres"]:
            for room in rooms:
                if _point_in_polygon(cx, cy, room["polygon"]):
                    excess = max(excess, obj["z1"] - room["ceiling_height_m"])
                    break
        if excess > _EPS:
            findings.append(_finding(obj["id"], None, "ceiling_exceed",
                                     clearance_m=excess))
        # Wall-mounted objects should sit flush on a wall.
        if obj["mount"] == "wall" and "back_segment" in obj and walls:
            back = obj["back_segment"]
            distance = min(
                _seg_seg_distance(back[0], back[1],
                                  [wall["x1"], wall["y1"]],
                                  [wall["x2"], wall["y2"]])
                for wall in walls)
            if distance > WALL_MOUNT_TOLERANCE_M + _EPS:
                findings.append(_finding(obj["id"], None, "wall_mount_off",
                                         clearance_m=distance))
        # Floor objects: a sliver gap to a wall is a layout defect.
        if obj["mount"] == "floor" and walls:
            gap = min(
                _polygon_seg_distance(obj["footprint"],
                                      [wall["x1"], wall["y1"]],
                                      [wall["x2"], wall["y2"]])
                for wall in walls)
            if _EPS < gap <= WALL_CLEARANCE_MAX_M + _EPS:
                findings.append(_finding(obj["id"], None, "wall_clearance",
                                         clearance_m=gap))
        # Door swings (gated by door-leaf height via the object base).
        if obj["z0"] < DOOR_LEAF_HEIGHT_M - _EPS:
            for door in doors:
                area = _intersection_area(obj["footprint"], door["sector"])
                if area > _EPS:
                    findings.append(_finding(obj["id"], door["ref"],
                                             "door_swing", overlap_m2=area))
        # Tray runs crossing walls below the wall top need a sleeve.
        if is_tray:
            points = obj["points"]
            for wall in walls:
                if obj["z0"] >= wall["height_m"] - _EPS:
                    continue
                crossed = False
                for i in range(len(points) - 1):
                    hit, t = _seg_intersection(
                        points[i], points[i + 1],
                        [wall["x1"], wall["y1"]], [wall["x2"], wall["y2"]])
                    if not hit:
                        continue
                    # Terminating exactly at the wall is not a crossing.
                    at_run_end = (
                        (i == 0 and t <= _EPS)
                        or (i == len(points) - 2 and t >= 1.0 - _EPS))
                    if not at_run_end:
                        crossed = True
                        break
                if crossed:
                    findings.append(_finding(
                        obj["id"], wall["id"], "tray_wall_cross",
                        clearance_m=wall["height_m"] - obj["z0"]))
    return findings


def model3d_collisions(*, plan: dict[str, Any] | None = None
                       ) -> CalculationResult:
    """Layout-collision findings for a plan's placed objects (§5.4).

    Values carry the findings list ({a_id, b_id, kind, severity,
    overlap_m2, clearance_m, message_key}) plus numeric summaries
    (counts per kind, max overlap, min clearance) so reference
    vectors can lock the behaviour. Findings are advisory: ``ok``
    stays True and nothing blocks saving or export.
    """
    # drawing.py imports this module at load time, so the plan
    # validator / wall + opening helpers are imported lazily here.
    from .drawing import (
        _opening_geometry,
        _plan_walls,
        _room_polygon,
        _validate_plan,
    )

    p = _validate_plan(plan)
    objects, skipped = _collision_objects(p)
    rooms = [{
        "id": room["id"],
        "polygon": [[float(x), float(y)] for x, y in _room_polygon(room)],
        "ceiling_height_m": room["ceiling_height_m"],
    } for room in p["rooms"]]
    walls = [{
        "id": wall["id"], "x1": wall["x1"], "y1": wall["y1"],
        "x2": wall["x2"], "y2": wall["y2"], "height_m": wall["height_m"],
    } for wall in _plan_walls(p)]
    doors = []
    for room in p["rooms"]:
        for j, opening in enumerate(room.get("openings") or []):
            if opening["kind"] == "window" or opening["swing_deg"] <= _EPS:
                continue
            geo = _opening_geometry(room, opening)
            doors.append({
                "ref": f"{room['id']}:opening{j}",
                "sector": _sector_polygon(
                    [geo["hinge"][0], geo["hinge"][1]],
                    opening["width_m"], geo["arc_start_deg"],
                    opening["swing_deg"]),
            })
    findings = _collision_findings(objects, rooms, walls, doors)
    counts = {kind: 0 for kind in COLLISION_KINDS}
    for finding in findings:
        counts[finding["kind"]] += 1
    overlaps = [f["overlap_m2"] for f in findings
                if f["overlap_m2"] is not None]
    clearances = [f["clearance_m"] for f in findings
                  if f["clearance_m"] is not None]
    hard_count = sum(1 for f in findings if f["severity"] == "hard")
    values: dict[str, Any] = {
        "finding_count": len(findings),
        "hard_count": hard_count,
        "warning_count": len(findings) - hard_count,
        "max_overlap_m2": max(overlaps) if overlaps else 0.0,
        "min_clearance_m": min(clearances) if clearances else None,
        "object_count": len(objects),
        "skipped_count": skipped,
        "findings": findings,
    }
    for kind in COLLISION_KINDS:
        values[f"{kind}_count"] = counts[kind]
    steps = [
        f"Checked {len(objects)} placed object(s) against "
        f"{len(rooms)} room(s), {len(walls)} wall(s) and "
        f"{len(doors)} door swing(s): {len(findings)} finding(s) "
        f"({hard_count} hard, {len(findings) - hard_count} warning)."
    ]
    if skipped:
        steps.append(
            f"{skipped} unknown/non-parametric object(s) skipped "
            "(no computable footprint).")
    return CalculationResult(
        calculator="model3d_collisions",
        inputs={"plan": p},
        values=values,
        steps=steps,
        assumptions=[
            MODEL3D_CAVEAT,
            "Collision findings are advisory layout warnings (plan "
            "§5.4): overlap needs footprint intersection > 0.01 m² "
            "with overlapping z-ranges; touching edges are clean. "
            "Door-swing checks apply below a 2.10 m door leaf; tray "
            "runs skip room containment (they span rooms) and report "
            "wall penetrations instead. Wall distances measure to "
            "the wall segment line (room edges are wall faces).",
        ],
        warnings=[finding_message(f) for f in findings],
        references=["Parametric 3D library layout warnings, Phase 15B plan §5.4"],
        clause_refs=clause_refs_for("model3d_collisions"),
        ok=True,
    )
