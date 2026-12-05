"""Parametric 3D library (Phase 15B1): catalog, parameter schemas,
primitive builders and geometry for real-sized furniture / electrical
equipment placed in the Drawing Studio plan.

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
}

MODEL_IDS = tuple(CATALOG)


def get_model(model_id: str) -> dict[str, Any]:
    model = CATALOG.get(model_id)
    if model is None:
        raise ValidationError("model_id", f"unknown model {model_id!r}")
    return model


def category_layer(model_id: str) -> str:
    """Plan layer for a placed object (furniture / equipment)."""
    model = CATALOG.get(model_id)
    return model["layer"] if model else "furniture"


def _resolve_enum(prefix: str, value: Any, choices: list[Any]) -> Any:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ValidationError(prefix, f"must be one of {choices}, got {value!r}")
    for choice in choices:
        if abs(float(value) - float(choice)) <= _EPS:
            return choice
    raise ValidationError(prefix, f"must be one of {choices}, got {value!r}")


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
        raise ValidationError(prefix, "must be a dict of parameter overrides")
    schemas = {p["key"]: p for p in model["params"]}
    for key in overrides:
        if key not in schemas:
            raise ValidationError(f"{prefix}.{key}",
                                  f"unknown parameter for model {model_id!r}")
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
                raise ValidationError(field, f"must be an integer, got {value!r}")
            ivalue = int(round(float(value)))
            if ivalue < schema["min"] or ivalue > schema["max"]:
                raise ValidationError(
                    field,
                    f"must be between {schema['min']} and {schema['max']}, "
                    f"got {ivalue}")
            resolved[key] = ivalue
        else:
            fvalue = require_number(field, value)
            if fvalue < schema["min"] - _EPS or fvalue > schema["max"] + _EPS:
                raise ValidationError(
                    field,
                    f"must be between {schema['min']} and {schema['max']}, "
                    f"got {fvalue}")
            resolved[key] = fvalue
    # Derived presets: enum override drives dimension defaults unless
    # the dimension itself was overridden.
    if model_id == "panel_surface" and "ways" in overrides:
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
    return resolved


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
         material: str) -> dict[str, Any]:
    return {"kind": "box", "center": [cx, cy, cz], "size": [sx, sy, sz],
            "material": material}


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


_BUILDERS = {
    "desk": _build_desk,
    "office_chair": _build_office_chair,
    "bed_double": _build_bed_double,
    "panel_surface": _build_panel_surface,
    "ac_indoor": _build_ac_indoor,
}


def build_model(model_id: str, params: dict[str, Any]) -> dict[str, Any]:
    """Build primitives + footprint + detail lines for resolved params."""
    get_model(model_id)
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
    return [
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
                   include_mesh: bool = False) -> dict[str, Any]:
    """World geometry for one placement (pure math, no result wrapper)."""
    built = build_model(model_id, params)
    theta = math.radians(rotation_deg)
    cos_t, sin_t = math.cos(theta), math.sin(theta)

    def world(px: float, py: float) -> list[float]:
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
    }
    if include_mesh:
        mesh = []
        for face in faces_local:
            verts = []
            for vx, vy, vz in face["verts"]:
                rx, ry = _rotate(vx, vy, cos_t, sin_t)
                verts.append([rx + x, ry + y, vz + mount_height_m])
            nx, ny, nz = face["normal"]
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
) -> CalculationResult:
    """Geometry of one parametric model placement (Phase 15B1).

    Values: footprint area, world bbox (w/d/h), solid volume, mesh
    face count, z base/top. Payloads (world footprint polygon, bbox
    corners, detail lines, resolved params, mesh when requested)
    ride in values alongside the scalars, like drawing_layer_objects.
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
                         include_mesh=bool(include_mesh))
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
    }
    if "load_w" in resolved:
        values["load_w"] = resolved["load_w"]
    if include_mesh:
        values["mesh"] = geo["mesh"]
    return CalculationResult(
        calculator="model3d_geometry",
        inputs={
            "model_id": model["id"],
            "params": dict(params or {}),
            "x": px, "y": py,
            "rotation_deg": rotation,
            "mount_height_m": mount,
            "include_mesh": bool(include_mesh),
        },
        values=values,
        steps=[
            f"{model['name_en']} ({model['id']}): footprint "
            f"{geo['footprint_area_m2']:.4f} m², bbox "
            f"{geo['bbox_w_m']:.3f}×{geo['bbox_d_m']:.3f}×"
            f"{geo['bbox_h_m']:.3f} m at ({px:g}, {py:g}) rot {rotation:g}°.",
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
