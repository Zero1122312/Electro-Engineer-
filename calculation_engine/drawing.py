"""Drawing Studio (Phase 9): 2D floor-plan model, auto-layout assist,
Manhattan cable routing, plan validation and SVG/DXF plan export.

Plan model (JSON dict, identical in the Dart mirror)::

    {
      "name": "Ground floor",
      "rooms": [{"id": "R1", "name": "Office", "x": 0, "y": 0,
                 "length_m": 6, "width_m": 4, "ceiling_height_m": 3.0,
                 "use_type": "office",           # SPACE_TYPES key / "custom"
                 "working_plane_height_m": 0.75, # optional
                 "wall_margin_m": 0.5,           # optional
                 "target_lux": 500,              # optional override
                 "polygon": [[x, y], ...],       # optional, absolute coords
                 "openings": [{"wall": "south", "offset_m": 1.0,
                               "width_m": 0.9, "kind": "door"}]}],
      "panels": [{"id": "P1", "name": "DB-1", "x": 0.5, "y": 0.5,
                  "mounting_height_m": 1.6, "ik_ka": 6.0}],
      "circuits": [{"id": "C1", "panel_id": "P1", "name": "Lighting R1",
                    "breaker_in_a": 10, "phases": 1, "pf": 0.9,
                    "cable_size_mm2": 1.5}],     # cable size optional
      "devices": [{"id": "L1", "kind": "luminaire", "room_id": "R1",
                   "circuit_id": "C1", "x": 1.5, "y": 1.0,
                   "luminaire_id": "led_panel_600x600_36w"},
                  {"id": "S1", "kind": "socket", "room_id": "R1",
                   "circuit_id": "C2", "x": 5.5, "y": 0.3}]
    }

Coordinates are metres in plan space (x east, y north); a rectangular
room spans ``x..x+length_m`` by ``y..y+width_m``. A ``polygon`` room
uses its vertices for area / containment and its bounding box for the
lux grid.

Routing model (documented, deterministic): each circuit is routed as a
chain panel -> device -> device ... with devices ordered by Manhattan
distance from the panel (ties broken by device id). Horizontal legs are
Manhattan (|dx| + |dy|) at ``route_height_m`` (default: highest room
ceiling - 0.3 m trunking zone). Each device adds a vertical drop
|route_height - device_height| and each circuit one panel riser
|route_height - panel_height|. Bends count legs with both dx and dy
non-zero, plus one per drop and one panel exit per circuit. Routed
lengths feed the Phase 8 takeoff (they replace panel-design length
estimates for circuits with matching names) and the cable schedule.

Validation reuses earlier engines: lux grids from Phase 3
(``lighting_point_grid``), detector spacing/coverage from the Phase 6
EN 54-14 guidance bands (coverage radius = spacing limit / sqrt(2),
the square-pattern worst-point distance), and full per-circuit
protection checks from Phase 4 (``design_panel`` with routed lengths
and the panel fault level, default Ik = 6 kA when not stated).

Exports: SVG (rooms, device symbols, circuit labels, legend, title
block) and a minimal ASCII DXF (R12 subset: LINE / CIRCLE / TEXT on
per-system layers, metres) for AutoCAD handoff. The A3/A4 PDF plan is
rendered by the app from the same plan model.
"""

from __future__ import annotations

import math
from typing import Any
from xml.sax.saxutils import escape as _xml_escape

from .clause_links import clause_refs_for
from .fire_elv import DETECTOR_GUIDANCE, MIN_WALL_DISTANCE_M, _detector_band
from .lighting_design import SPACE_TYPES, lighting_layout, lighting_point_grid
from .luminaires import get_seed_luminaire
from .panels import design_panel
from .result import ENGINE_VERSION, CalculationResult
from .validation import (
    ValidationError,
    require_choice,
    require_non_empty_str,
    require_non_negative,
    require_number,
    require_phases,
    require_positive,
    require_range,
)

_EPS = 1e-9
SQRT2 = math.sqrt(2.0)
SQRT3 = math.sqrt(3.0)

DRAWING_DISCLAIMER = (
    "Drawing Studio plans are design-assist layouts, not "
    "issued-for-construction drawings: verify dimensions, device "
    "positions, routed lengths and all validation criteria against "
    "the architectural drawings, manufacturer data and the licensed "
    "governing codes before installation or ordering."
)

DEVICE_KINDS = ("luminaire", "detector", "sounder", "socket", "switch", "camera")

# Default mounting heights (m above finished floor). Ceiling devices use
# the room ceiling height.
_DEVICE_HEIGHTS = {"socket": 0.3, "switch": 1.2, "camera": 2.6}
_CEILING_KINDS = ("luminaire", "detector", "sounder")

# Default connected loads (W) when a device carries no explicit load_w.
_DEVICE_LOADS_W = {"detector": 0.5, "sounder": 2.0, "switch": 0.0, "camera": 15.0}
DEFAULT_SOCKET_LOAD_W = 200.0
DEFAULT_PANEL_IK_KA = 6.0
DEFAULT_PANEL_HEIGHT_M = 1.6
TRUNKING_DROP_M = 0.3        # route height = ceiling - 0.3 m by default
MIN_LUMINAIRE_SPACING_M = 0.5
COVERAGE_GRID_STEP_M = 0.5

# Luminaire type -> BOQ code (mirrors the Phase 8 lighting takeoff).
_LUMINAIRE_CODES = {
    "panel": "LUM-PANEL", "downlight": "LUM-DOWN", "batten": "LUM-BATTEN",
    "highbay": "LUM-HIGHBAY", "street": "LUM-STREET", "flood": "LUM-FLOOD",
    "bulkhead": "LUM-BULK", "emergency": "LUM-EMG", "spot": "LUM-SPOT",
}

DXF_LAYERS = ("A-ROOM", "E-LIGHT", "E-FIRE", "E-POWER", "E-ELV", "E-CIRCUIT", "E-TEXT")
_KIND_LAYER = {
    "luminaire": "E-LIGHT", "detector": "E-FIRE", "sounder": "E-FIRE",
    "socket": "E-POWER", "switch": "E-POWER", "camera": "E-ELV",
}
_KIND_SYMBOL = {
    "luminaire": "L", "detector": "D", "sounder": "S",
    "socket": "SK", "switch": "SW", "camera": "CAM",
}
_KIND_COLORS = {
    "luminaire": "#f2b705", "detector": "#d64541", "sounder": "#e67e22",
    "socket": "#2471a3", "switch": "#7d3c98", "camera": "#148f77",
}


def snap_to_grid(value: float, grid_m: float) -> float:
    """Snap a coordinate to the nearest grid multiple (round half up)."""
    if grid_m <= 0:
        return value
    return math.floor(value / grid_m + 0.5 + _EPS) * grid_m


# ---------------------------------------------------------------------------
# Plan validation / normalisation
# ---------------------------------------------------------------------------

def _room_polygon(room: dict[str, Any]) -> list[tuple[float, float]]:
    poly = room.get("polygon")
    if poly:
        return [(float(p[0]), float(p[1])) for p in poly]
    x, y = room["x"], room["y"]
    length, width = room["length_m"], room["width_m"]
    return [(x, y), (x + length, y), (x + length, y + width), (x, y + width)]


def _polygon_area(points: list[tuple[float, float]]) -> float:
    total = 0.0
    for i in range(len(points)):
        x1, y1 = points[i]
        x2, y2 = points[(i + 1) % len(points)]
        total += x1 * y2 - x2 * y1
    return abs(total) / 2.0


def _point_in_polygon(x: float, y: float, points: list[tuple[float, float]]) -> bool:
    inside = False
    n = len(points)
    for i in range(n):
        x1, y1 = points[i]
        x2, y2 = points[(i + 1) % n]
        if (y1 > y) != (y2 > y):
            x_cross = x1 + (y - y1) * (x2 - x1) / (y2 - y1)
            if x < x_cross:
                inside = not inside
    # Boundary counts as inside.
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


def _validate_room(index: int, raw: Any) -> dict[str, Any]:
    prefix = f"plan.rooms[{index}]"
    if not isinstance(raw, dict):
        raise ValidationError(prefix, "must be a room dict")
    room_id = require_non_empty_str(f"{prefix}.id", raw.get("id"))
    polygon = raw.get("polygon")
    points: list[tuple[float, float]] | None = None
    if polygon is not None:
        if not isinstance(polygon, list) or len(polygon) < 3:
            raise ValidationError(f"{prefix}.polygon", "must list at least 3 [x, y] points")
        points = []
        for j, p in enumerate(polygon):
            if not isinstance(p, (list, tuple)) or len(p) != 2:
                raise ValidationError(f"{prefix}.polygon[{j}]", "must be an [x, y] pair")
            points.append((require_number(f"{prefix}.polygon[{j}][0]", p[0]),
                           require_number(f"{prefix}.polygon[{j}][1]", p[1])))
        xs = [p[0] for p in points]
        ys = [p[1] for p in points]
        x, y = min(xs), min(ys)
        length, width = max(xs) - x, max(ys) - y
        if length <= 0 or width <= 0:
            raise ValidationError(f"{prefix}.polygon", "polygon has zero extent")
    else:
        x = require_number(f"{prefix}.x", raw.get("x", 0.0))
        y = require_number(f"{prefix}.y", raw.get("y", 0.0))
        length = require_positive(f"{prefix}.length_m", raw.get("length_m"))
        width = require_positive(f"{prefix}.width_m", raw.get("width_m"))
    ceiling = require_positive(f"{prefix}.ceiling_height_m", raw.get("ceiling_height_m", 3.0))
    workplane = require_non_negative(
        f"{prefix}.working_plane_height_m", raw.get("working_plane_height_m", 0.75))
    if workplane >= ceiling:
        raise ValidationError(f"{prefix}.working_plane_height_m",
                              "must be below the ceiling height")
    use_type = str(raw.get("use_type") or "custom").strip().lower()
    if use_type != "custom" and use_type not in SPACE_TYPES:
        raise ValidationError(
            f"{prefix}.use_type",
            f"must be 'custom' or one of {', '.join(sorted(SPACE_TYPES))}, got {use_type!r}")
    target_lux = raw.get("target_lux")
    if target_lux is not None:
        target_lux = require_positive(f"{prefix}.target_lux", target_lux)
    elif use_type in SPACE_TYPES:
        target_lux = float(SPACE_TYPES[use_type]["target_lux"])
    u0_target = raw.get("u0_target")
    if u0_target is not None:
        u0_target = require_range(f"{prefix}.u0_target", u0_target, 0, 1, min_inclusive=False)
    elif use_type in SPACE_TYPES:
        u0_target = float(SPACE_TYPES[use_type]["u0_target"])
    else:
        u0_target = 0.6
    margin = require_range(f"{prefix}.wall_margin_m", raw.get("wall_margin_m", 0.5),
                           0.0, min(length, width) / 2.0, max_inclusive=False)
    openings = []
    for j, op in enumerate(raw.get("openings") or []):
        if not isinstance(op, dict):
            raise ValidationError(f"{prefix}.openings[{j}]", "must be a dict")
        openings.append({
            "wall": require_choice(f"{prefix}.openings[{j}].wall",
                                   str(op.get("wall") or "south").strip().lower(),
                                   ("north", "south", "east", "west")),
            "offset_m": require_non_negative(f"{prefix}.openings[{j}].offset_m", op.get("offset_m", 0.0)),
            "width_m": require_positive(f"{prefix}.openings[{j}].width_m", op.get("width_m", 0.9)),
            "kind": str(op.get("kind") or "door"),
        })
    room = {
        "id": room_id,
        "name": str(raw.get("name") or room_id),
        "x": x, "y": y, "length_m": length, "width_m": width,
        "ceiling_height_m": ceiling,
        "working_plane_height_m": workplane,
        "use_type": use_type,
        "target_lux": target_lux,
        "u0_target": u0_target,
        "wall_margin_m": margin,
        "openings": openings,
    }
    if points is not None:
        room["polygon"] = [[px, py] for px, py in points]
    room["area_m2"] = _polygon_area(_room_polygon(room))
    return room


def _validate_plan(plan: Any) -> dict[str, Any]:
    if not isinstance(plan, dict):
        raise ValidationError("plan", "must be a plan dict")
    rooms_raw = plan.get("rooms")
    if not isinstance(rooms_raw, list) or not rooms_raw:
        raise ValidationError("plan.rooms", "must be a non-empty list of rooms")
    rooms = [_validate_room(i, r) for i, r in enumerate(rooms_raw)]
    room_ids = [r["id"] for r in rooms]
    if len(set(room_ids)) != len(room_ids):
        raise ValidationError("plan.rooms", "room ids must be unique")

    panels = []
    for i, raw in enumerate(plan.get("panels") or []):
        prefix = f"plan.panels[{i}]"
        if not isinstance(raw, dict):
            raise ValidationError(prefix, "must be a panel dict")
        panel = {
            "id": require_non_empty_str(f"{prefix}.id", raw.get("id")),
            "name": str(raw.get("name") or raw.get("id")),
            "x": require_number(f"{prefix}.x", raw.get("x")),
            "y": require_number(f"{prefix}.y", raw.get("y")),
            "mounting_height_m": require_non_negative(
                f"{prefix}.mounting_height_m", raw.get("mounting_height_m", DEFAULT_PANEL_HEIGHT_M)),
            "ik_ka": require_positive(f"{prefix}.ik_ka", raw.get("ik_ka", DEFAULT_PANEL_IK_KA)),
            "phases": require_phases(f"{prefix}.phases", raw.get("phases", 3)),
        }
        panels.append(panel)
    panel_ids = [p["id"] for p in panels]
    if len(set(panel_ids)) != len(panel_ids):
        raise ValidationError("plan.panels", "panel ids must be unique")

    circuits = []
    for i, raw in enumerate(plan.get("circuits") or []):
        prefix = f"plan.circuits[{i}]"
        if not isinstance(raw, dict):
            raise ValidationError(prefix, "must be a circuit dict")
        panel_id = require_non_empty_str(f"{prefix}.panel_id", raw.get("panel_id"))
        if panel_id not in panel_ids:
            raise ValidationError(f"{prefix}.panel_id", f"unknown panel {panel_id!r}")
        phases = require_phases(f"{prefix}.phases", raw.get("phases", 1))
        circuit = {
            "id": require_non_empty_str(f"{prefix}.id", raw.get("id")),
            "panel_id": panel_id,
            "name": str(raw.get("name") or raw.get("id")),
            "breaker_in_a": require_positive(f"{prefix}.breaker_in_a", raw.get("breaker_in_a", 16.0)),
            "breaker_curve": require_choice(
                f"{prefix}.breaker_curve",
                str(raw.get("breaker_curve") or "C").strip().upper(), ("B", "C", "D")),
            "phases": phases,
            "pf": require_range(f"{prefix}.pf", raw.get("pf", 0.9), 0, 1, min_inclusive=False),
            "voltage_v": require_positive(
                f"{prefix}.voltage_v", raw.get("voltage_v", 400.0 if phases == 3 else 230.0)),
            "cable_size_mm2": (
                require_positive(f"{prefix}.cable_size_mm2", raw.get("cable_size_mm2"))
                if raw.get("cable_size_mm2") is not None else None),
            "pe_size_mm2": (
                require_positive(f"{prefix}.pe_size_mm2", raw.get("pe_size_mm2"))
                if raw.get("pe_size_mm2") is not None else None),
        }
        circuits.append(circuit)
    circuit_ids = [c["id"] for c in circuits]
    if len(set(circuit_ids)) != len(circuit_ids):
        raise ValidationError("plan.circuits", "circuit ids must be unique")

    devices = []
    for i, raw in enumerate(plan.get("devices") or []):
        prefix = f"plan.devices[{i}]"
        if not isinstance(raw, dict):
            raise ValidationError(prefix, "must be a device dict")
        kind = require_choice(f"{prefix}.kind",
                              str(raw.get("kind") or "").strip().lower(), DEVICE_KINDS)
        room_id = require_non_empty_str(f"{prefix}.room_id", raw.get("room_id"))
        if room_id not in room_ids:
            raise ValidationError(f"{prefix}.room_id", f"unknown room {room_id!r}")
        circuit_id = raw.get("circuit_id")
        if circuit_id is not None:
            circuit_id = require_non_empty_str(f"{prefix}.circuit_id", circuit_id)
            if circuit_id not in circuit_ids:
                raise ValidationError(f"{prefix}.circuit_id", f"unknown circuit {circuit_id!r}")
        device = {
            "id": require_non_empty_str(f"{prefix}.id", raw.get("id")),
            "kind": kind,
            "room_id": room_id,
            "circuit_id": circuit_id,
            "x": require_number(f"{prefix}.x", raw.get("x")),
            "y": require_number(f"{prefix}.y", raw.get("y")),
            "load_w": (
                require_non_negative(f"{prefix}.load_w", raw.get("load_w"))
                if raw.get("load_w") is not None else None),
            "pf": (
                require_range(f"{prefix}.pf", raw.get("pf"), 0, 1, min_inclusive=False)
                if raw.get("pf") is not None else None),
            "mounting_height_m": (
                require_non_negative(f"{prefix}.mounting_height_m", raw.get("mounting_height_m"))
                if raw.get("mounting_height_m") is not None else None),
        }
        if kind == "luminaire":
            device["luminaire_id"] = require_non_empty_str(
                f"{prefix}.luminaire_id", raw.get("luminaire_id") or "led_panel_600x600_36w")
            if isinstance(raw.get("luminaire"), dict):
                # Inline (e.g. imported manufacturer) luminaire payload so
                # validation can use its photometry without a seed id.
                from .luminaires import Luminaire as _Lum
                device["luminaire"] = _Lum.from_dict(raw["luminaire"]).to_dict()
                device["luminaire_id"] = device["luminaire"]["id"]
        if kind == "detector":
            device["detector_type"] = require_choice(
                f"{prefix}.detector_type",
                str(raw.get("detector_type") or "smoke").strip().lower(),
                tuple(DETECTOR_GUIDANCE))
        devices.append(device)
    device_ids = [d["id"] for d in devices]
    if len(set(device_ids)) != len(device_ids):
        raise ValidationError("plan.devices", "device ids must be unique")

    background = _validate_background(plan.get("background"))
    out = {
        "name": str(plan.get("name") or "Floor plan"),
        "rooms": rooms, "panels": panels, "circuits": circuits, "devices": devices,
    }
    if background is not None:
        out["background"] = background
    return out


_MAX_BACKGROUND_SEGMENTS = 5000


def _validate_background(raw: Any) -> dict[str, Any] | None:
    """Validate an optional DXF tracing background layer (Phase 13)."""
    if raw is None:
        return None
    if not isinstance(raw, dict):
        raise ValidationError("plan.background", "must be a dict")
    segments_raw = raw.get("segments") or []
    if not isinstance(segments_raw, list):
        raise ValidationError("plan.background.segments", "must be a list")
    if len(segments_raw) > _MAX_BACKGROUND_SEGMENTS:
        raise ValidationError(
            "plan.background.segments",
            f"at most {_MAX_BACKGROUND_SEGMENTS} segments",
        )
    segments = []
    for i, seg in enumerate(segments_raw):
        if isinstance(seg, dict):
            x1, y1, x2, y2 = seg.get("x1"), seg.get("y1"), seg.get("x2"), seg.get("y2")
            layer = str(seg.get("layer") or "A-BACK")
        elif isinstance(seg, (list, tuple)) and len(seg) >= 4:
            x1, y1, x2, y2 = seg[0], seg[1], seg[2], seg[3]
            layer = str(seg[4]) if len(seg) > 4 else "A-BACK"
        else:
            raise ValidationError(
                f"plan.background.segments[{i}]", "must be [x1, y1, x2, y2, layer?]"
            )
        segments.append([
            require_number(f"plan.background.segments[{i}][0]", x1),
            require_number(f"plan.background.segments[{i}][1]", y1),
            require_number(f"plan.background.segments[{i}][2]", x2),
            require_number(f"plan.background.segments[{i}][3]", y2),
            layer,
        ])
    return {
        "segments": segments,
        "source": str(raw.get("source") or "dxf"),
        "scale": raw.get("scale"),
    }


def _device_height(device: dict[str, Any], room: dict[str, Any]) -> float:
    if device.get("mounting_height_m") is not None:
        return device["mounting_height_m"]
    if device["kind"] in _CEILING_KINDS:
        return room["ceiling_height_m"]
    return _DEVICE_HEIGHTS[device["kind"]]


def _device_load_w(device: dict[str, Any], socket_load_w: float) -> float:
    if device.get("load_w") is not None:
        return device["load_w"]
    if device["kind"] == "luminaire":
        if isinstance(device.get("luminaire"), dict):
            return float(device["luminaire"].get("watts") or 0.0)
        try:
            return float(get_seed_luminaire(device["luminaire_id"]).watts)
        except ValidationError:
            return 0.0
    if device["kind"] == "socket":
        return socket_load_w
    return _DEVICE_LOADS_W[device["kind"]]


def _route_height(plan: dict[str, Any], route_height_m: float | None) -> float:
    if route_height_m is not None:
        return require_positive("route_height_m", route_height_m)
    return max(r["ceiling_height_m"] for r in plan["rooms"]) - TRUNKING_DROP_M


# ---------------------------------------------------------------------------
# Auto-layout assist
# ---------------------------------------------------------------------------

def drawing_suggest_layout(
    *,
    room: dict[str, Any] | None = None,
    luminaire_id: Any = None,
    luminaire: Any = None,
    target_lux: float | None = None,
    space_type: str | None = None,
    include_detectors: bool = True,
    detector_type: str = "smoke",
    grid_snap_m: float = 0.25,
    maintenance_factor: float = 0.8,
    reflectance_set: str | None = "70/50/20",
) -> CalculationResult:
    """Suggest luminaire + detector placements for one room.

    Luminaires come from the Phase 3 layout assistant (regular grid
    meeting the lux/uniformity targets); detectors from the Phase 6
    EN 54-14 guidance grid. Positions are absolute plan coordinates
    (room origin added) snapped to ``grid_snap_m``.
    """
    if room is None:
        raise ValidationError("room", "is required")
    r = _validate_room(0, room)
    snap = require_non_negative("grid_snap_m", grid_snap_m)
    dtype = require_choice("detector_type", str(detector_type).strip().lower(),
                           tuple(DETECTOR_GUIDANCE))
    space = space_type or (r["use_type"] if r["use_type"] in SPACE_TYPES else None)
    target = target_lux if target_lux is not None else r["target_lux"]
    layout = lighting_layout(
        length_m=r["length_m"], width_m=r["width_m"],
        ceiling_height_m=r["ceiling_height_m"],
        working_plane_height_m=r["working_plane_height_m"],
        luminaire=luminaire, luminaire_id=luminaire_id,
        space_type=space, target_lux=target,
        maintenance_factor=maintenance_factor,
        reflectance_set=reflectance_set,
        wall_margin_m=r["wall_margin_m"],
    )
    lv = layout.values
    lum_id = layout.inputs["luminaire_id"]
    devices: list[dict[str, Any]] = []
    for i, pos in enumerate(lv["positions"], start=1):
        devices.append({
            "id": f"{r['id']}-L{i}", "kind": "luminaire", "room_id": r["id"],
            "circuit_id": None,
            "x": round(snap_to_grid(r["x"] + pos[0], snap), 3),
            "y": round(snap_to_grid(r["y"] + pos[1], snap), 3),
            "luminaire_id": lum_id,
        })

    detector_count = 0
    det_rows = det_cols = 0
    det_spacing = 0.0
    warnings = list(layout.warnings)
    steps = [
        f"Room {r['name']} {r['length_m']:g} x {r['width_m']:g} m "
        f"({r['area_m2']:.1f} m²), ceiling {r['ceiling_height_m']:g} m.",
        f"Lighting layout: {int(lv['cols'])} cols x {int(lv['rows'])} rows = "
        f"{int(lv['n_installed'])} x {lum_id} -> Eavg {lv['e_avg_lux']:.0f} lx, "
        f"U0 {lv['u0']:.2f}.",
    ]
    if include_detectors:
        from .fire_elv import detector_layout
        det = detector_layout(
            length_m=r["length_m"], width_m=r["width_m"],
            ceiling_height_m=r["ceiling_height_m"], detector_type=dtype)
        dv = det.values
        detector_count = int(dv["n_detectors"])
        det_rows, det_cols = int(dv["rows"]), int(dv["cols"])
        det_spacing = float(dv["spacing_x_m"])
        for i, pos in enumerate(dv["positions"], start=1):
            devices.append({
                "id": f"{r['id']}-D{i}", "kind": "detector", "room_id": r["id"],
                "circuit_id": None,
                "x": round(snap_to_grid(r["x"] + pos[0], snap), 3),
                "y": round(snap_to_grid(r["y"] + pos[1], snap), 3),
                "detector_type": dtype,
            })
        steps.append(
            f"Detector layout: {det_cols} cols x {det_rows} rows = {detector_count} "
            f"{dtype} detector(s), spacing {dv['spacing_x_m']:.2f} x "
            f"{dv['spacing_y_m']:.2f} m.")
        warnings.extend(det.warnings)
    if snap > 0:
        steps.append(f"Positions snapped to a {snap:g} m grid.")

    return CalculationResult(
        calculator="drawing_suggest_layout",
        inputs={"room": r, "luminaire_id": lum_id, "target_lux": target,
                "space_type": space, "include_detectors": include_detectors,
                "detector_type": dtype, "grid_snap_m": snap,
                "maintenance_factor": maintenance_factor},
        values={
            "luminaire_count": int(lv["n_installed"]),
            "detector_count": detector_count,
            "rows": int(lv["rows"]), "cols": int(lv["cols"]),
            "detector_rows": det_rows, "detector_cols": det_cols,
            "detector_spacing_m": det_spacing,
            "e_avg_lux": lv["e_avg_lux"], "e_min_lux": lv["e_min_lux"],
            "u0": lv["u0"], "target_lux": float(lv.get("target_lux") or target or 0.0),
            "total_power_w": lv["total_power_w"],
            "devices": devices,
            "device_count": len(devices),
        },
        steps=steps,
        assumptions=[
            DRAWING_DISCLAIMER,
            "Luminaire grid: Phase 3 layout assistant (regular grid, wall offset = half spacing) verified by the point-by-point lux grid.",
            "Detector grid: Phase 6 EN 54-14 guidance bands (area/spacing/wall-distance); coverage of the placed set is re-checked by drawing_validate_plan.",
            "Suggested devices carry no circuit assignment — assign circuits in the editor, then route and validate.",
        ],
        warnings=warnings,
        references=[
            "EN 12464-1 lighting guidance (metadata level, Phase 3)",
            "EN 54-14 detector spacing guidance (metadata level, Phase 6)",
        ],
        clause_refs=clause_refs_for("drawing_suggest_layout"),
        ok=layout.ok,
    )


# ---------------------------------------------------------------------------
# Cable routing
# ---------------------------------------------------------------------------

def _route_plan(plan: dict[str, Any], route_height: float) -> dict[str, Any]:
    rooms = {r["id"]: r for r in plan["rooms"]}
    panels = {p["id"]: p for p in plan["panels"]}
    circuits_out = []
    total_length = 0.0
    total_horizontal = 0.0
    total_vertical = 0.0
    total_bends = 0
    unrouted = [d["id"] for d in plan["devices"] if not d.get("circuit_id")]
    for circuit in plan["circuits"]:
        panel = panels[circuit["panel_id"]]
        devices = [d for d in plan["devices"] if d.get("circuit_id") == circuit["id"]]
        devices.sort(key=lambda d: (abs(d["x"] - panel["x"]) + abs(d["y"] - panel["y"]), d["id"]))
        horizontal = 0.0
        bends = 0
        segments = []
        cx, cy = panel["x"], panel["y"]
        for d in devices:
            dx, dy = abs(d["x"] - cx), abs(d["y"] - cy)
            leg = dx + dy
            horizontal += leg
            if dx > _EPS and dy > _EPS:
                bends += 1
            segments.append({"from_x": cx, "from_y": cy, "to_x": d["x"], "to_y": d["y"],
                             "length_m": round(leg, 3), "device_id": d["id"]})
            cx, cy = d["x"], d["y"]
        drops = 0.0
        for d in devices:
            drop = abs(route_height - _device_height(d, rooms[d["room_id"]]))
            drops += drop
            if drop > _EPS:
                bends += 1
        riser = abs(route_height - panel["mounting_height_m"]) if devices else 0.0
        if devices:
            bends += 1  # panel exit
        length = horizontal + drops + riser
        total_length += length
        total_horizontal += horizontal
        total_vertical += drops + riser
        total_bends += bends
        circuits_out.append({
            "circuit_id": circuit["id"], "circuit_name": circuit["name"],
            "panel_id": panel["id"], "panel_name": panel["name"],
            "device_count": len(devices),
            "device_ids": [d["id"] for d in devices],
            "horizontal_m": round(horizontal, 3),
            "drops_m": round(drops, 3),
            "riser_m": round(riser, 3),
            "length_m": round(length, 3),
            "bends": bends,
            "segments": segments,
            "phases": circuit["phases"],
            "cable_size_mm2": circuit["cable_size_mm2"],
            "pe_size_mm2": circuit["pe_size_mm2"],
        })
    return {
        "circuits": circuits_out,
        "total_length_m": round(total_length, 3),
        "horizontal_m": round(total_horizontal, 3),
        "vertical_m": round(total_vertical, 3),
        "total_bends": total_bends,
        "unrouted_device_ids": unrouted,
    }


def _conduit_code(device_count: int) -> str:
    if device_count <= 4:
        return "CONDUIT-20"
    if device_count <= 8:
        return "CONDUIT-25"
    return "CONDUIT-32"


def drawing_route_cables(
    *,
    plan: dict[str, Any] | None = None,
    route_height_m: float | None = None,
    waste_pct: float = 10.0,
) -> CalculationResult:
    """Route every circuit (Manhattan) and derive takeoff quantities.

    Returns per-circuit routed lengths plus Phase 8 takeoff items:
    trunking for horizontal runs, conduit for drops/risers (size class
    by circuit device count), junction boxes (= bends), socket/switch
    accessories, and cable items for circuits that state a cable size.
    """
    p = _validate_plan(plan)
    waste = require_range("waste_pct", waste_pct, 0.0, 50.0)
    route_h = _route_height(p, route_height_m)
    routed = _route_plan(p, route_h)
    warnings: list[str] = []
    if routed["unrouted_device_ids"]:
        warnings.append(
            f"{len(routed['unrouted_device_ids'])} device(s) have no circuit "
            "assignment and were not routed: " + ", ".join(routed["unrouted_device_ids"]))
    empty = [c["circuit_name"] for c in routed["circuits"] if c["device_count"] == 0]
    if empty:
        warnings.append("Circuit(s) with no devices: " + ", ".join(empty))

    items: list[dict[str, Any]] = []

    def add(code: str, qty: float, section: str, source: str, note: str = "") -> None:
        if qty > 0:
            items.append({"code": code, "qty": round(qty, 2), "section": section,
                          "source": source, "note": note})

    trunking = 0.0
    conduit_by_code: dict[str, float] = {}
    for c in routed["circuits"]:
        trunking += c["horizontal_m"]
        code = _conduit_code(c["device_count"])
        conduit_by_code[code] = conduit_by_code.get(code, 0.0) + c["drops_m"] + c["riser_m"]
        if c["cable_size_mm2"]:
            cores = 5 if c["phases"] == 3 else 3
            size = c["cable_size_mm2"]
            size_s = f"{size:g}"
            add(f"CAB-{size_s}-{cores}C", c["length_m"] * (1 + waste / 100.0), "cables",
                f"{c['panel_name']} / {c['circuit_name']}",
                f"routed {c['length_m']:g} m + {waste:g}% waste (drawing plan)")
    add("TRUNK-50", trunking * (1 + waste / 100.0), "cables", "drawing plan",
        f"horizontal trunking runs {trunking:.1f} m + {waste:g}% waste")
    for code in sorted(conduit_by_code):
        add(code, conduit_by_code[code] * (1 + waste / 100.0), "cables", "drawing plan",
            f"drops + risers + {waste:g}% waste")
    add("JBOX", float(routed["total_bends"]), "cables", "drawing plan",
        "one junction box per bend / drop top / panel exit")
    sockets = sum(1 for d in p["devices"] if d["kind"] == "socket")
    switches = sum(1 for d in p["devices"] if d["kind"] == "switch")
    add("SKT-13A", float(sockets), "panels", "drawing plan", "placed socket outlets")
    add("SW-1G", float(switches), "panels", "drawing plan", "placed switches")

    device_counts: dict[str, int] = {}
    for d in p["devices"]:
        device_counts[d["kind"]] = device_counts.get(d["kind"], 0) + 1

    steps = [
        f"Route height {route_h:.2f} m; {len(routed['circuits'])} circuit(s), "
        f"{sum(c['device_count'] for c in routed['circuits'])} routed device(s).",
    ]
    for c in routed["circuits"]:
        steps.append(
            f"{c['panel_name']} / {c['circuit_name']}: horizontal {c['horizontal_m']:.2f} m "
            f"+ drops {c['drops_m']:.2f} m + riser {c['riser_m']:.2f} m "
            f"= {c['length_m']:.2f} m ({c['bends']} bends).")
    steps.append(
        f"Total routed cable {routed['total_length_m']:.2f} m; trunking "
        f"{trunking:.2f} m; junction boxes {routed['total_bends']}.")

    return CalculationResult(
        calculator="drawing_route",
        inputs={"plan_name": p["name"], "room_count": len(p["rooms"]),
                "device_count": len(p["devices"]), "circuit_count": len(p["circuits"]),
                "route_height_m": route_h, "waste_pct": waste, "plan": p},
        values={
            "circuits": routed["circuits"],
            "circuit_count": len(routed["circuits"]),
            "total_length_m": routed["total_length_m"],
            "horizontal_m": routed["horizontal_m"],
            "vertical_m": routed["vertical_m"],
            "trunking_m": round(trunking, 3),
            "total_bends": routed["total_bends"],
            "junction_boxes": routed["total_bends"],
            "unrouted_device_count": len(routed["unrouted_device_ids"]),
            "device_counts": device_counts,
            "takeoff_items": items,
            "item_count": len(items),
            "route_height_m": route_h,
        },
        steps=steps,
        assumptions=[
            DRAWING_DISCLAIMER,
            "Routing: Manhattan chain panel -> devices ordered by Manhattan distance from the panel; horizontal runs at the route height in trunking, vertical drops/risers in conduit.",
            "Conduit size class by circuit device count (<=4: 20 mm, <=8: 25 mm, else 32 mm) — verify fill against the selected cable sizes.",
            "Routed lengths replace panel-design length estimates in the Phase 8 takeoff for circuits with matching names; cable items are emitted only for circuits stating a cable size.",
        ],
        warnings=warnings,
        references=[
            "Manhattan routing estimate from placed plan coordinates (Phase 9)",
            "Phase 8 BOQ takeoff consumes these routed lengths and accessories",
        ],
        clause_refs=clause_refs_for("drawing_route"),
        ok=routed["total_length_m"] > 0 and not routed["unrouted_device_ids"],
    )


# ---------------------------------------------------------------------------
# Plan validation
# ---------------------------------------------------------------------------

def _detector_coverage(room: dict[str, Any], detectors: list[dict[str, Any]]) -> dict[str, Any]:
    """Worst-point distance from any floor point to the nearest detector."""
    points = _room_polygon(room)
    margin = room["wall_margin_m"]
    x0, y0 = room["x"] + margin, room["y"] + margin
    x1, y1 = room["x"] + room["length_m"] - margin, room["y"] + room["width_m"] - margin
    worst = 0.0
    worst_xy = (x0, y0)
    checked = 0
    uncovered = 0
    radius = 0.0
    if detectors:
        band = _detector_band(detectors[0]["detector_type"], room["ceiling_height_m"])
        radius = band[1] / SQRT2
    nx = max(2, int(round((x1 - x0) / COVERAGE_GRID_STEP_M)) + 1)
    ny = max(2, int(round((y1 - y0) / COVERAGE_GRID_STEP_M)) + 1)
    for iy in range(ny):
        for ix in range(nx):
            gx = x0 + (x1 - x0) * ix / (nx - 1)
            gy = y0 + (y1 - y0) * iy / (ny - 1)
            if not _point_in_polygon(gx, gy, points):
                continue
            checked += 1
            if not detectors:
                uncovered += 1
                continue
            dist = min(math.hypot(gx - d["x"], gy - d["y"]) for d in detectors)
            if dist > worst:
                worst, worst_xy = dist, (gx, gy)
            if dist > radius + _EPS:
                uncovered += 1
    return {"worst_distance_m": round(worst, 3), "worst_x": round(worst_xy[0], 2),
            "worst_y": round(worst_xy[1], 2), "coverage_radius_m": round(radius, 3),
            "points_checked": checked, "uncovered_points": uncovered,
            "ok": bool(detectors) and uncovered == 0}


def drawing_validate_plan(
    *,
    plan: dict[str, Any] | None = None,
    route_height_m: float | None = None,
    socket_load_w: float = DEFAULT_SOCKET_LOAD_W,
    maintenance_factor: float = 0.8,
    reflectance_set: str | None = "70/50/20",
    run_panel_checks: bool = True,
) -> CalculationResult:
    """Validate a placed plan: containment, spacing, detector coverage,
    circuit loading (Ib vs In + Phase 4 panel checks) and lux grids."""
    p = _validate_plan(plan)
    socket_w = require_non_negative("socket_load_w", socket_load_w)
    route_h = _route_height(p, route_height_m)
    routed = _route_plan(p, route_h)
    routed_by_circuit = {c["circuit_id"]: c for c in routed["circuits"]}
    rooms = {r["id"]: r for r in p["rooms"]}
    issues: list[dict[str, Any]] = []

    def issue(severity: str, code: str, message: str, **refs: Any) -> None:
        entry = {"severity": severity, "code": code, "message": message}
        entry.update({k: v for k, v in refs.items() if v is not None})
        issues.append(entry)

    # --- containment + assignment -------------------------------------------
    for d in p["devices"]:
        room = rooms[d["room_id"]]
        if not _point_in_polygon(d["x"], d["y"], _room_polygon(room)):
            issue("error", "device_outside_room",
                  f"{d['id']} ({d['kind']}) at ({d['x']:g}, {d['y']:g}) is outside room {room['name']}",
                  device_id=d["id"], room_id=room["id"])
        if not d.get("circuit_id"):
            issue("warning", "device_no_circuit",
                  f"{d['id']} ({d['kind']}) has no circuit assignment",
                  device_id=d["id"], room_id=room["id"])

    # --- per-room checks ------------------------------------------------------
    room_reports = []
    lux_rooms_ok = 0
    lux_rooms_checked = 0
    coverage_rooms_ok = 0
    coverage_rooms_checked = 0
    for room in p["rooms"]:
        devices = [d for d in p["devices"] if d["room_id"] == room["id"]]
        luminaires = [d for d in devices if d["kind"] == "luminaire"]
        detectors = [d for d in devices if d["kind"] == "detector"]
        report: dict[str, Any] = {
            "room_id": room["id"], "room_name": room["name"],
            "area_m2": round(room["area_m2"], 2),
            "luminaire_count": len(luminaires), "detector_count": len(detectors),
            "device_count": len(devices),
        }
        # luminaire spacing
        for i in range(len(luminaires)):
            for j in range(i + 1, len(luminaires)):
                dist = math.hypot(luminaires[i]["x"] - luminaires[j]["x"],
                                  luminaires[i]["y"] - luminaires[j]["y"])
                if dist < MIN_LUMINAIRE_SPACING_M - _EPS:
                    issue("warning", "luminaire_spacing",
                          f"{luminaires[i]['id']} and {luminaires[j]['id']} are {dist:.2f} m apart "
                          f"(< {MIN_LUMINAIRE_SPACING_M:g} m minimum spacing guidance)",
                          room_id=room["id"], device_id=luminaires[j]["id"])
        # detector spacing / wall distance / coverage
        if detectors:
            coverage_rooms_checked += 1
            band_area, band_spacing, height_ok = _detector_band(
                detectors[0]["detector_type"], room["ceiling_height_m"])
            if not height_ok:
                issue("warning", "detector_ceiling_height",
                      f"{room['name']}: ceiling {room['ceiling_height_m']:g} m exceeds point-detector guidance",
                      room_id=room["id"])
            area_per = room["area_m2"] / len(detectors)
            if area_per > band_area + _EPS:
                issue("error", "detector_area",
                      f"{room['name']}: {area_per:.1f} m²/detector exceeds the {band_area:g} m² guidance",
                      room_id=room["id"])
            for d in detectors:
                wall_dist = min(d["x"] - room["x"], room["x"] + room["length_m"] - d["x"],
                                d["y"] - room["y"], room["y"] + room["width_m"] - d["y"])
                if wall_dist < MIN_WALL_DISTANCE_M - _EPS:
                    issue("warning", "detector_wall_distance",
                          f"{d['id']} is {wall_dist:.2f} m from a wall (< {MIN_WALL_DISTANCE_M:g} m)",
                          room_id=room["id"], device_id=d["id"])
                if wall_dist > band_spacing / 2.0 + _EPS:
                    issue("error", "detector_wall_distance_max",
                          f"{d['id']} is {wall_dist:.2f} m from the nearest wall "
                          f"(> {band_spacing / 2.0:g} m guidance)",
                          room_id=room["id"], device_id=d["id"])
            for i in range(len(detectors)):
                for j in range(i + 1, len(detectors)):
                    dist = math.hypot(detectors[i]["x"] - detectors[j]["x"],
                                      detectors[i]["y"] - detectors[j]["y"])
                    if dist > band_spacing + _EPS:
                        issue("error", "detector_spacing",
                              f"{detectors[i]['id']} to {detectors[j]['id']} spacing {dist:.2f} m "
                              f"exceeds the {band_spacing:g} m guidance",
                              room_id=room["id"], device_id=detectors[j]["id"])
            coverage = _detector_coverage(room, detectors)
            report.update({
                "detector_area_per_m2": round(area_per, 2),
                "detector_spacing_limit_m": band_spacing,
                "coverage_worst_distance_m": coverage["worst_distance_m"],
                "coverage_radius_m": coverage["coverage_radius_m"],
                "coverage_uncovered_points": coverage["uncovered_points"],
                "coverage_ok": 1 if coverage["ok"] else 0,
            })
            if coverage["ok"]:
                coverage_rooms_ok += 1
            else:
                issue("error", "detector_coverage",
                      f"{room['name']}: worst point ({coverage['worst_x']:g}, {coverage['worst_y']:g}) is "
                      f"{coverage['worst_distance_m']:.2f} m from the nearest detector "
                      f"(coverage radius {coverage['coverage_radius_m']:.2f} m); "
                      f"{coverage['uncovered_points']} grid point(s) uncovered",
                      room_id=room["id"])
        # lux recomputation from placed luminaires
        if luminaires and room["target_lux"]:
            lux_rooms_checked += 1
            by_luminaire: dict[str, list[dict[str, Any]]] = {}
            for d in luminaires:
                by_luminaire.setdefault(d["luminaire_id"], []).append(d)
            if len(by_luminaire) > 1:
                issue("warning", "mixed_luminaires",
                      f"{room['name']}: mixed luminaire types — lux grid uses the majority type only",
                      room_id=room["id"])
            main_id = max(by_luminaire, key=lambda k: len(by_luminaire[k]))
            positions = [[d["x"] - room["x"], d["y"] - room["y"]]
                         for d in by_luminaire[main_id]]
            try:
                inline_lum = next(
                    (d.get("luminaire") for d in by_luminaire[main_id]
                     if isinstance(d.get("luminaire"), dict)), None)
                grid = lighting_point_grid(
                    length_m=room["length_m"], width_m=room["width_m"],
                    ceiling_height_m=room["ceiling_height_m"],
                    working_plane_height_m=room["working_plane_height_m"],
                    luminaire=inline_lum,
                    luminaire_id=None if inline_lum else main_id,
                    positions=positions,
                    maintenance_factor=maintenance_factor,
                    reflectance_set=reflectance_set,
                    target_lux=room["target_lux"], u0_target=room["u0_target"],
                    wall_margin_m=room["wall_margin_m"])
                gv = grid.values
                report.update({
                    "e_avg_lux": round(gv["e_avg_lux"], 2),
                    "e_min_lux": round(gv["e_min_lux"], 2),
                    "u0": round(gv["u0"], 4),
                    "target_lux": room["target_lux"],
                    "lux_ok": 1 if grid.ok else 0,
                })
                if grid.ok:
                    lux_rooms_ok += 1
                else:
                    issue("error", "lux_below_target",
                          f"{room['name']}: Eavg {gv['e_avg_lux']:.0f} lx / U0 {gv['u0']:.2f} "
                          f"against target {room['target_lux']:g} lx / U0 {room['u0_target']:g}",
                          room_id=room["id"])
            except ValidationError as exc:
                issue("error", "lux_check_failed",
                      f"{room['name']}: lux recomputation failed ({exc.field}: {exc.message})",
                      room_id=room["id"])
        room_reports.append(report)

    # --- circuit loading + Phase 4 panel checks -------------------------------
    circuit_reports = []
    overloaded = 0
    for circuit in p["circuits"]:
        devices = [d for d in p["devices"] if d.get("circuit_id") == circuit["id"]]
        load_w = sum(_device_load_w(d, socket_w) for d in devices)
        pf = circuit["pf"]
        if circuit["phases"] == 3:
            ib = load_w / (SQRT3 * circuit["voltage_v"] * pf) if load_w > 0 else 0.0
        else:
            ib = load_w / (circuit["voltage_v"] * pf) if load_w > 0 else 0.0
        in_a = circuit["breaker_in_a"]
        load_ok = ib <= in_a + _EPS
        if not load_ok:
            overloaded += 1
            issue("error", "circuit_overload",
                  f"{circuit['name']}: Ib {ib:.2f} A exceeds breaker In {in_a:g} A "
                  f"({load_w:.0f} W placed load)",
                  circuit_id=circuit["id"])
        elif ib > 0.8 * in_a and devices:
            issue("warning", "circuit_loaded",
                  f"{circuit['name']}: Ib {ib:.2f} A is above 80% of In {in_a:g} A — "
                  "check continuous-load and spare-capacity practice",
                  circuit_id=circuit["id"])
        circuit_reports.append({
            "circuit_id": circuit["id"], "circuit_name": circuit["name"],
            "panel_id": circuit["panel_id"], "device_count": len(devices),
            "load_w": round(load_w, 2), "ib_a": round(ib, 3),
            "breaker_in_a": in_a, "load_ok": 1 if load_ok else 0,
            "routed_length_m": routed_by_circuit[circuit["id"]]["length_m"],
            "panel_check_ok": None,
        })

    panel_checks_run = 0
    panel_checks_failed = 0
    if run_panel_checks:
        for panel in p["panels"]:
            panel_circuits = []
            for circuit in p["circuits"]:
                if circuit["panel_id"] != panel["id"]:
                    continue
                devices = [d for d in p["devices"] if d.get("circuit_id") == circuit["id"]]
                load_w = sum(_device_load_w(d, socket_w) for d in devices)
                if load_w <= 0:
                    continue
                length = routed_by_circuit[circuit["id"]]["length_m"]
                if length <= 0:
                    continue
                entry = {
                    "name": circuit["name"], "load_kw": load_w / 1000.0,
                    "pf": circuit["pf"], "phases": circuit["phases"],
                    "length_m": length, "breaker_in_a": circuit["breaker_in_a"],
                    "breaker_curve": circuit["breaker_curve"],
                }
                if circuit["cable_size_mm2"]:
                    entry["cable_size_mm2"] = circuit["cable_size_mm2"]
                if circuit["pe_size_mm2"]:
                    entry["pe_size_mm2"] = circuit["pe_size_mm2"]
                panel_circuits.append((circuit, entry))
            if not panel_circuits:
                continue
            try:
                result = design_panel(
                    panel={"name": panel["name"], "phases": panel["phases"],
                           "voltage_v": 400.0 if panel["phases"] == 3 else 230.0},
                    circuits=[e for _, e in panel_circuits],
                    ik_ka=panel["ik_ka"])
                panel_checks_run += 1
                by_name = {c["name"]: c for c in result.values["circuits"]}
                for circuit, _entry in panel_circuits:
                    outcome = by_name.get(circuit["name"])
                    ok_c = bool(outcome and outcome.get("ok"))
                    for rep in circuit_reports:
                        if rep["circuit_id"] == circuit["id"]:
                            rep["panel_check_ok"] = 1 if ok_c else 0
                            if outcome:
                                rep["cable_size_mm2"] = outcome.get("cable_size_mm2")
                                rep["vd_pct"] = outcome.get("vd_pct")
                    if not ok_c:
                        panel_checks_failed += 1
                        issue("error", "panel_check_failed",
                              f"{circuit['name']}: Phase 4 protection checks failed "
                              f"(routed length {routed_by_circuit[circuit['id']]['length_m']:.2f} m, "
                              f"Ik {panel['ik_ka']:g} kA) — see panel design for detail",
                              circuit_id=circuit["id"])
            except ValidationError as exc:
                issue("warning", "panel_check_skipped",
                      f"{panel['name']}: Phase 4 checks skipped ({exc.field}: {exc.message})")

    errors = [i for i in issues if i["severity"] == "error"]
    warnings_list = [i for i in issues if i["severity"] == "warning"]
    steps = [
        f"Plan {p['name']}: {len(p['rooms'])} room(s), {len(p['devices'])} device(s), "
        f"{len(p['circuits'])} circuit(s), {len(p['panels'])} panel(s).",
        f"Detector coverage: {coverage_rooms_ok}/{coverage_rooms_checked} room(s) fully covered.",
        f"Lux recomputation: {lux_rooms_ok}/{lux_rooms_checked} room(s) meet target + uniformity.",
        f"Circuit loading: {len(p['circuits']) - overloaded}/{len(p['circuits'])} circuit(s) within breaker rating; "
        f"Phase 4 panel checks run on {panel_checks_run} panel(s), {panel_checks_failed} circuit failure(s).",
        f"Issues: {len(errors)} error(s), {len(warnings_list)} warning(s).",
    ]
    return CalculationResult(
        calculator="drawing_validate",
        inputs={"plan_name": p["name"], "route_height_m": route_h,
                "socket_load_w": socket_w, "maintenance_factor": maintenance_factor,
                "run_panel_checks": run_panel_checks, "plan": p},
        values={
            "issue_count": len(issues),
            "error_count": len(errors),
            "warning_count": len(warnings_list),
            "issues": issues,
            "room_reports": room_reports,
            "circuit_reports": circuit_reports,
            "rooms_checked": len(p["rooms"]),
            "circuits_checked": len(p["circuits"]),
            "devices_checked": len(p["devices"]),
            "overloaded_circuits": overloaded,
            "coverage_rooms_ok": coverage_rooms_ok,
            "coverage_rooms_checked": coverage_rooms_checked,
            "lux_rooms_ok": lux_rooms_ok,
            "lux_rooms_checked": lux_rooms_checked,
            "panel_checks_run": panel_checks_run,
            "panel_checks_failed": panel_checks_failed,
            "total_routed_length_m": routed["total_length_m"],
            "plan": p,
        },
        steps=steps,
        assumptions=[
            DRAWING_DISCLAIMER,
            f"Socket connected load assumed {socket_w:g} W each unless a device states load_w; luminaire load from the seed luminaire watts.",
            "Detector coverage: every 0.5 m grid point (wall-margin inset) must lie within spacing/sqrt(2) of a detector (square-pattern worst-point distance, Phase 6 bands).",
            "Lux grids recomputed with the Phase 3 point-by-point engine from placed luminaire positions (majority type when mixed).",
            f"Phase 4 panel checks use routed lengths and each panel's Ik (default {DEFAULT_PANEL_IK_KA:g} kA) — set the real fault level per panel for final checks.",
        ],
        warnings=[i["message"] for i in warnings_list],
        references=[
            "EN 12464-1 task-area illuminance/uniformity (Phase 3)",
            "EN 54-14 detector spacing/coverage guidance (Phase 6)",
            "IEC 60364-4-41/-4-43/-5-52 circuit protection checks (Phase 4)",
        ],
        clause_refs=clause_refs_for("drawing_validate"),
        ok=len(errors) == 0,
    )


# ---------------------------------------------------------------------------
# SVG / DXF export
# ---------------------------------------------------------------------------

def _plan_bounds(plan: dict[str, Any]) -> tuple[float, float, float, float]:
    xs: list[float] = []
    ys: list[float] = []
    for room in plan["rooms"]:
        for px, py in _room_polygon(room):
            xs.append(px)
            ys.append(py)
    for d in plan["devices"]:
        xs.append(d["x"])
        ys.append(d["y"])
    for panel in plan["panels"]:
        xs.append(panel["x"])
        ys.append(panel["y"])
    for seg in (plan.get("background") or {}).get("segments") or []:
        xs.extend([seg[0], seg[2]])
        ys.extend([seg[1], seg[3]])
    return min(xs), min(ys), max(xs), max(ys)


def plan_to_svg(plan: dict[str, Any], *, language: str = "en",
                title: str | None = None, scale_px_per_m: float = 40.0) -> str:
    """Render the plan as a standalone SVG string (metres -> px)."""
    p = _validate_plan(plan)
    ar = str(language).lower().startswith("ar")
    scale = require_positive("scale_px_per_m", scale_px_per_m)
    min_x, min_y, max_x, max_y = _plan_bounds(p)
    pad = 1.0
    width_m = (max_x - min_x) + 2 * pad
    height_m = (max_y - min_y) + 2 * pad + 3.2  # title block strip
    width_px = int(round(width_m * scale))
    height_px = int(round(height_m * scale))

    def sx(x: float) -> float:
        return (x - min_x + pad) * scale

    def sy(y: float) -> float:
        return (max_y - y + pad) * scale

    title_text = title or p["name"]
    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width_px}" height="{height_px}" '
        f'viewBox="0 0 {width_px} {height_px}">',
        '<rect width="100%" height="100%" fill="#ffffff"/>',
        f'<text x="{width_px / 2:.0f}" y="22" font-size="16" font-weight="bold" '
        f'text-anchor="middle" fill="#1a1a2e">{_xml_escape(title_text)}</text>',
    ]
    circuits = {c["id"]: c for c in p["circuits"]}
    background = p.get("background") or {}
    for seg in background.get("segments") or []:
        parts.append(
            f'<line x1="{sx(seg[0]):.1f}" y1="{sy(seg[1]):.1f}" x2="{sx(seg[2]):.1f}" '
            f'y2="{sy(seg[3]):.1f}" stroke="#b0b7bd" stroke-width="1"/>')
    for room in p["rooms"]:
        pts = " ".join(f"{sx(px):.1f},{sy(py):.1f}" for px, py in _room_polygon(room))
        parts.append(f'<polygon points="{pts}" fill="#f4f6f8" stroke="#1a1a2e" stroke-width="2"/>')
        cx = sx(room["x"] + room["length_m"] / 2.0)
        cy = sy(room["y"] + room["width_m"] / 2.0)
        parts.append(
            f'<text x="{cx:.0f}" y="{cy - 6:.0f}" font-size="12" font-weight="bold" '
            f'text-anchor="middle" fill="#1a1a2e">{_xml_escape(room["name"])}</text>')
        parts.append(
            f'<text x="{cx:.0f}" y="{cy + 10:.0f}" font-size="10" text-anchor="middle" '
            f'fill="#555">{room["length_m"]:g} x {room["width_m"]:g} m · '
            f'{room["area_m2"]:.1f} m²</text>')
        for op in room["openings"]:
            parts.append(
                f'<text x="{sx(room["x"] + op["offset_m"]):.0f}" '
                f'y="{sy(room["y"]) + 14:.0f}" font-size="9" fill="#888">'
                f'{_xml_escape(op["kind"])} {op["width_m"]:g} m</text>')
    for panel in p["panels"]:
        parts.append(
            f'<rect x="{sx(panel["x"]) - 9:.0f}" y="{sy(panel["y"]) - 9:.0f}" width="18" '
            f'height="18" fill="#1a1a2e"/>')
        parts.append(
            f'<text x="{sx(panel["x"]) + 12:.0f}" y="{sy(panel["y"]) + 4:.0f}" font-size="11" '
            f'font-weight="bold" fill="#1a1a2e">{_xml_escape(panel["name"])}</text>')
    for d in p["devices"]:
        color = _KIND_COLORS[d["kind"]]
        parts.append(
            f'<circle cx="{sx(d["x"]):.1f}" cy="{sy(d["y"]):.1f}" r="8" fill="{color}" '
            f'fill-opacity="0.25" stroke="{color}" stroke-width="1.6"/>')
        parts.append(
            f'<text x="{sx(d["x"]):.0f}" y="{sy(d["y"]) + 3:.0f}" font-size="8" '
            f'text-anchor="middle" fill="{color}">{_KIND_SYMBOL[d["kind"]]}</text>')
        label = d["id"]
        if d.get("circuit_id") and d["circuit_id"] in circuits:
            label += f" · {circuits[d['circuit_id']]['name']}"
        parts.append(
            f'<text x="{sx(d["x"]) + 10:.0f}" y="{sy(d["y"]) + 3:.0f}" font-size="8" '
            f'fill="#333">{_xml_escape(label)}</text>')
    # Legend + title block
    legend_y = (max_y - min_y + 2 * pad) * scale + 16
    legend_title = "الدليل" if ar else "Legend"
    parts.append(
        f'<text x="12" y="{legend_y:.0f}" font-size="11" font-weight="bold" '
        f'fill="#1a1a2e">{legend_title}</text>')
    lx = 12.0
    ly = legend_y + 8
    for kind in DEVICE_KINDS:
        color = _KIND_COLORS[kind]
        parts.append(
            f'<circle cx="{lx + 7:.0f}" cy="{ly:.0f}" r="6" fill="{color}" '
            f'fill-opacity="0.25" stroke="{color}"/>')
        parts.append(
            f'<text x="{lx + 17:.0f}" y="{ly + 3:.0f}" font-size="9" fill="#333">{kind}</text>')
        lx += 110
        if lx > width_px - 110:
            lx = 12.0
            ly += 18
    note = ("مخطط تصميم مساعد — ليست رسومات تنفيذية. الأبعاد بالمتر."
            if ar else
            "Design-assist plan — not issued for construction. Dimensions in metres.")
    parts.append(
        f'<text x="12" y="{height_px - 28}" font-size="9" fill="#555">{note}</text>')
    parts.append(
        f'<text x="12" y="{height_px - 12}" font-size="9" fill="#555">'
        f'Electro Engineer · Drawing Studio · engine {ENGINE_VERSION}</text>')
    parts.append("</svg>")
    return "\n".join(parts)


def _dxf_pair(code: int, value: Any) -> str:
    return f"{code}\n{value}\n"


def plan_to_dxf(plan: dict[str, Any]) -> str:
    """Render the plan as a minimal ASCII DXF (R12 subset, metres)."""
    p = _validate_plan(plan)
    out: list[str] = []
    out.append(_dxf_pair(0, "SECTION") + _dxf_pair(2, "HEADER"))
    out.append(_dxf_pair(9, "$ACADVER") + _dxf_pair(1, "AC1009"))
    out.append(_dxf_pair(9, "$INSUNITS") + _dxf_pair(70, 6))  # metres
    out.append(_dxf_pair(0, "ENDSEC"))
    out.append(_dxf_pair(0, "SECTION") + _dxf_pair(2, "TABLES"))
    out.append(_dxf_pair(0, "TABLE") + _dxf_pair(2, "LAYER") + _dxf_pair(70, len(DXF_LAYERS)))
    for i, layer in enumerate(DXF_LAYERS):
        out.append(_dxf_pair(0, "LAYER") + _dxf_pair(2, layer) + _dxf_pair(70, 0)
                   + _dxf_pair(62, i + 1) + _dxf_pair(6, "CONTINUOUS"))
    out.append(_dxf_pair(0, "ENDTAB") + _dxf_pair(0, "ENDSEC"))
    out.append(_dxf_pair(0, "SECTION") + _dxf_pair(2, "ENTITIES"))

    def line(layer: str, x1: float, y1: float, x2: float, y2: float) -> None:
        out.append(_dxf_pair(0, "LINE") + _dxf_pair(8, layer)
                   + _dxf_pair(10, f"{x1:.3f}") + _dxf_pair(20, f"{y1:.3f}") + _dxf_pair(30, "0.0")
                   + _dxf_pair(11, f"{x2:.3f}") + _dxf_pair(21, f"{y2:.3f}") + _dxf_pair(31, "0.0"))

    def circle(layer: str, x: float, y: float, r: float) -> None:
        out.append(_dxf_pair(0, "CIRCLE") + _dxf_pair(8, layer)
                   + _dxf_pair(10, f"{x:.3f}") + _dxf_pair(20, f"{y:.3f}") + _dxf_pair(30, "0.0")
                   + _dxf_pair(40, f"{r:.3f}"))

    def text(layer: str, x: float, y: float, height: float, value: str) -> None:
        clean = str(value).replace("\n", " ")
        out.append(_dxf_pair(0, "TEXT") + _dxf_pair(8, layer)
                   + _dxf_pair(10, f"{x:.3f}") + _dxf_pair(20, f"{y:.3f}") + _dxf_pair(30, "0.0")
                   + _dxf_pair(40, f"{height:.3f}") + _dxf_pair(1, clean))

    circuits = {c["id"]: c for c in p["circuits"]}
    for room in p["rooms"]:
        pts = _room_polygon(room)
        for i in range(len(pts)):
            x1, y1 = pts[i]
            x2, y2 = pts[(i + 1) % len(pts)]
            line("A-ROOM", x1, y1, x2, y2)
        cx = room["x"] + room["length_m"] / 2.0
        cy = room["y"] + room["width_m"] / 2.0
        text("E-TEXT", cx, cy, 0.25, room["name"])
        text("E-TEXT", cx, cy - 0.35, 0.18,
             f"{room['length_m']:g} x {room['width_m']:g} m")
    for panel in p["panels"]:
        half = 0.25
        line("E-POWER", panel["x"] - half, panel["y"] - half, panel["x"] + half, panel["y"] - half)
        line("E-POWER", panel["x"] + half, panel["y"] - half, panel["x"] + half, panel["y"] + half)
        line("E-POWER", panel["x"] + half, panel["y"] + half, panel["x"] - half, panel["y"] + half)
        line("E-POWER", panel["x"] - half, panel["y"] + half, panel["x"] - half, panel["y"] - half)
        text("E-TEXT", panel["x"] + 0.3, panel["y"], 0.2, panel["name"])
    for d in p["devices"]:
        layer = _KIND_LAYER[d["kind"]]
        circle(layer, d["x"], d["y"], 0.15)
        text(layer, d["x"] - 0.08, d["y"] - 0.06, 0.12, _KIND_SYMBOL[d["kind"]])
        label = d["id"]
        if d.get("circuit_id") and d["circuit_id"] in circuits:
            label += f" {circuits[d['circuit_id']]['name']}"
            text("E-CIRCUIT", d["x"] + 0.2, d["y"] + 0.15, 0.12, label)
        else:
            text("E-TEXT", d["x"] + 0.2, d["y"] + 0.15, 0.12, label)
    min_x, min_y, _max_x, _max_y = _plan_bounds(p)
    text("E-TEXT", min_x, min_y - 0.8, 0.3, p["name"])
    text("E-TEXT", min_x, min_y - 1.2, 0.18,
         f"Electro Engineer Drawing Studio engine {ENGINE_VERSION} - units metres - not for construction")
    out.append(_dxf_pair(0, "ENDSEC") + _dxf_pair(0, "EOF"))
    return "".join(out)


def drawing_export(
    *,
    plan: dict[str, Any] | None = None,
    language: str = "en",
    title: str | None = None,
) -> CalculationResult:
    """Export the plan as SVG + DXF (strings in values for the API/app)."""
    p = _validate_plan(plan)
    svg = plan_to_svg(p, language=language, title=title)
    dxf = plan_to_dxf(p)
    entity_count = dxf.count("\nLINE\n") + dxf.count("\nCIRCLE\n") + dxf.count("\nTEXT\n")
    return CalculationResult(
        calculator="drawing_export",
        inputs={"plan_name": p["name"], "language": language, "title": title or p["name"]},
        values={
            "room_count": len(p["rooms"]),
            "device_count": len(p["devices"]),
            "panel_count": len(p["panels"]),
            "circuit_count": len(p["circuits"]),
            "svg": svg,
            "dxf": dxf,
            "svg_bytes": len(svg.encode("utf-8")),
            "dxf_bytes": len(dxf.encode("utf-8")),
            "dxf_entity_count": entity_count,
            "dxf_layers": list(DXF_LAYERS),
            "layer_count": len(DXF_LAYERS),
        },
        steps=[
            f"SVG plan rendered ({len(svg.encode('utf-8'))} bytes): rooms, device symbols, "
            "circuit labels, legend and title block.",
            f"DXF rendered ({len(dxf.encode('utf-8'))} bytes, {entity_count} entities on "
            f"{len(DXF_LAYERS)} layers, units metres) for AutoCAD handoff.",
            "The A3/A4 PDF plan is rendered by the app from the same plan model.",
        ],
        assumptions=[
            DRAWING_DISCLAIMER,
            "DXF is a minimal R12 subset (LINE/CIRCLE/TEXT) — symbols are circles with text tags, not CAD blocks; refine in AutoCAD for issued drawings.",
        ],
        warnings=[],
        references=["DXF R12 ASCII subset; SVG 1.1"],
        clause_refs=clause_refs_for("drawing_export"),
        ok=True,
    )


# ---------------------------------------------------------------------------
# DXF import (Phase 13): architectural tracing background + room detection
# ---------------------------------------------------------------------------

_DXF_UNIT_SCALES = {1: 0.0254, 2: 0.3048, 4: 0.001, 5: 0.01, 6: 1.0}


def parse_dxf_entities(dxf_text: str) -> dict[str, Any]:
    """Parse the DXF subset we export/consume (LINE/LWPOLYLINE/CIRCLE/TEXT).

    Returns raw entities in file units plus the $INSUNITS scale to
    metres (1.0 when the header is absent). Group codes are read as
    code/value line pairs; unknown entities are skipped.
    """
    if not isinstance(dxf_text, str) or "SECTION" not in dxf_text:
        raise ValidationError("dxf_text", "not an ASCII DXF file")
    lines = [ln.strip() for ln in dxf_text.replace("\r\n", "\n").replace("\r", "\n").split("\n")]
    pairs: list[tuple[str, str]] = []
    i = 0
    while i + 1 < len(lines):
        pairs.append((lines[i], lines[i + 1]))
        i += 2

    insunits = 0
    entities: list[dict[str, Any]] = []
    current: dict[str, Any] | None = None
    pending_insunits = False
    for code, value in pairs:
        if code == "9" and value == "$INSUNITS":
            pending_insunits = True
            continue
        if pending_insunits and code == "70":
            try:
                insunits = int(float(value))
            except ValueError:
                insunits = 0
            pending_insunits = False
            continue
        if code == "0":
            if current is not None:
                entities.append(current)
            current = {"type": value, "layer": "0", "codes": []} if value in (
                "LINE", "LWPOLYLINE", "CIRCLE", "TEXT", "POLYLINE", "VERTEX",
                "SEQEND",
            ) else None
            continue
        if current is not None:
            if code == "8":
                current["layer"] = value
            current["codes"].append((code, value))
    if current is not None:
        entities.append(current)

    def code_map(ent: dict[str, Any]) -> dict[str, list[str]]:
        out: dict[str, list[str]] = {}
        for c, v in ent["codes"]:
            out.setdefault(c, []).append(v)
        return out

    def fval(m: dict[str, list[str]], code: str, default: float = 0.0) -> float:
        try:
            return float(m[code][0])
        except (KeyError, ValueError, IndexError):
            return default

    segments: list[dict[str, Any]] = []
    polylines: list[dict[str, Any]] = []
    circles: list[dict[str, Any]] = []
    texts: list[dict[str, Any]] = []
    polyline_vertices: list[tuple[float, float]] | None = None
    polyline_layer = "0"
    polyline_closed = False
    for ent in entities:
        m = code_map(ent)
        layer = ent["layer"]
        if ent["type"] == "LINE":
            segments.append({
                "x1": fval(m, "10"), "y1": fval(m, "20"),
                "x2": fval(m, "11"), "y2": fval(m, "21"), "layer": layer,
            })
        elif ent["type"] == "LWPOLYLINE":
            xs = [float(v) for v in m.get("10", [])]
            ys = [float(v) for v in m.get("20", [])]
            pts = list(zip(xs, ys))
            closed = bool(int(fval(m, "70", 0)) & 1)
            polylines.append({"points": pts, "closed": closed, "layer": layer})
            for a, b in zip(pts, pts[1:]):
                segments.append({"x1": a[0], "y1": a[1], "x2": b[0], "y2": b[1], "layer": layer})
            if closed and len(pts) > 2:
                segments.append({
                    "x1": pts[-1][0], "y1": pts[-1][1],
                    "x2": pts[0][0], "y2": pts[0][1], "layer": layer,
                })
        elif ent["type"] == "POLYLINE":
            polyline_vertices = []
            polyline_layer = layer
            polyline_closed = bool(int(fval(m, "70", 0)) & 1)
        elif ent["type"] == "VERTEX":
            if polyline_vertices is not None:
                polyline_vertices.append((fval(m, "10"), fval(m, "20")))
        elif ent["type"] == "CIRCLE":
            circles.append({
                "x": fval(m, "10"), "y": fval(m, "20"),
                "r": fval(m, "40"), "layer": layer,
            })
        elif ent["type"] == "TEXT":
            texts.append({
                "x": fval(m, "10"), "y": fval(m, "20"),
                "text": (m.get("1") or [""])[0], "layer": layer,
            })
        elif ent["type"] == "SEQEND":
            if polyline_vertices:
                pts = polyline_vertices
                polylines.append({"points": pts, "closed": polyline_closed, "layer": polyline_layer})
                for a, b in zip(pts, pts[1:]):
                    segments.append({"x1": a[0], "y1": a[1], "x2": b[0], "y2": b[1], "layer": polyline_layer})
                if polyline_closed and len(pts) > 2:
                    segments.append({
                        "x1": pts[-1][0], "y1": pts[-1][1],
                        "x2": pts[0][0], "y2": pts[0][1], "layer": polyline_layer,
                    })
            polyline_vertices = None

    return {
        "segments": segments,
        "polylines": polylines,
        "circles": circles,
        "texts": texts,
        "insunits": insunits,
        "unit_scale_to_m": _DXF_UNIT_SCALES.get(insunits, 1.0),
        "entity_count": len(entities),
    }


def _detect_rooms(
    segments: list[dict[str, Any]],
    polylines: list[dict[str, Any]],
) -> list[dict[str, Any]]:
    """Detect rooms from closed polylines and A-ROOM line rectangles."""
    rooms: list[dict[str, Any]] = []
    seen: set[tuple[float, float, float, float]] = set()

    def add_room(points: list[tuple[float, float]], source: str) -> None:
        if len(points) < 3:
            return
        xs = [p[0] for p in points]
        ys = [p[1] for p in points]
        key = (round(min(xs), 3), round(min(ys), 3), round(max(xs), 3), round(max(ys), 3))
        if key in seen or max(xs) - min(xs) <= 0 or max(ys) - min(ys) <= 0:
            return
        seen.add(key)
        room: dict[str, Any] = {
            "id": f"DXF-R{len(rooms) + 1}",
            "name": f"DXF room {len(rooms) + 1}",
            "x": round(min(xs), 3), "y": round(min(ys), 3),
            "length_m": round(max(xs) - min(xs), 3),
            "width_m": round(max(ys) - min(ys), 3),
            "ceiling_height_m": 3.0,
            "use_type": "custom",
            "source": source,
        }
        # Non-rectangular closed shapes keep their polygon.
        corners = {(round(min(xs), 3), round(min(ys), 3)), (round(max(xs), 3), round(min(ys), 3)),
                   (round(max(xs), 3), round(max(ys), 3)), (round(min(xs), 3), round(max(ys), 3))}
        rounded = {(round(px, 3), round(py, 3)) for px, py in points}
        if rounded != corners:
            room["polygon"] = [[round(px, 3), round(py, 3)] for px, py in points]
        rooms.append(room)

    for poly in polylines:
        if poly["closed"]:
            add_room([(float(x), float(y)) for x, y in poly["points"]], "closed_polyline")

    # A-ROOM axis-aligned rectangles from LINE segments (our own
    # export): a rectangle exists where two horizontal segments share
    # an x-range at different y and vertical segments cover both sides
    # (adjacent rooms sharing a wall still resolve individually).
    room_segs = [s for s in segments if str(s["layer"]).upper() == "A-ROOM"]
    tol = 0.01

    def r3(v: float) -> float:
        return round(v, 3)

    horizontals: dict[tuple[float, float], list[float]] = {}
    verticals: dict[float, list[tuple[float, float]]] = {}
    for s in room_segs:
        if abs(s["y1"] - s["y2"]) <= tol and abs(s["x2"] - s["x1"]) > tol:
            key = (r3(min(s["x1"], s["x2"])), r3(max(s["x1"], s["x2"])))
            horizontals.setdefault(key, []).append(r3(s["y1"]))
        elif abs(s["x1"] - s["x2"]) <= tol and abs(s["y2"] - s["y1"]) > tol:
            verticals.setdefault(r3(s["x1"]), []).append(
                (r3(min(s["y1"], s["y2"])), r3(max(s["y1"], s["y2"])))
            )

    def covered(x: float, y_lo: float, y_hi: float) -> bool:
        intervals = sorted(verticals.get(x, []))
        reach = y_lo
        for a, b in intervals:
            if a <= reach + tol:
                reach = max(reach, b)
        return reach >= y_hi - tol

    for (x_lo, x_hi), ys in sorted(horizontals.items()):
        ys_sorted = sorted(set(ys))
        for i in range(len(ys_sorted)):
            for j in range(i + 1, len(ys_sorted)):
                y_lo, y_hi = ys_sorted[i], ys_sorted[j]
                if covered(x_lo, y_lo, y_hi) and covered(x_hi, y_lo, y_hi):
                    add_room(
                        [(x_lo, y_lo), (x_hi, y_lo), (x_hi, y_hi), (x_lo, y_hi)],
                        "a_room_lines",
                    )
    return rooms


def drawing_dxf_import(
    *,
    dxf_text: str | None = None,
    scale_factor: float | None = None,
    calibration: Any = None,
    filename: str = "",
) -> CalculationResult:
    """Import a DXF floor plan as a tracing background + detected rooms.

    Scale resolution order: explicit ``scale_factor`` (file units ->
    metres multiplier), else two-point ``calibration``
    ``{p1: [x, y], p2: [x, y], distance_m: D}`` (points in file
    units), else the header $INSUNITS scale (1.0 when absent).
    Detected rooms come from closed polylines and A-ROOM rectangles
    (round-trips with :func:`plan_to_dxf`).
    """
    if not dxf_text:
        raise ValidationError("dxf_text", "DXF text is required")
    parsed = parse_dxf_entities(dxf_text)

    scale: float
    scale_source: str
    if scale_factor is not None:
        scale = require_positive("scale_factor", scale_factor)
        scale_source = "explicit scale_factor"
    elif calibration is not None:
        if not isinstance(calibration, dict):
            raise ValidationError("calibration", "must be {p1, p2, distance_m}")
        p1 = calibration.get("p1") or []
        p2 = calibration.get("p2") or []
        if len(p1) != 2 or len(p2) != 2:
            raise ValidationError("calibration.p1", "p1/p2 must be [x, y] in file units")
        distance = require_positive("calibration.distance_m", calibration.get("distance_m"))
        file_dist = math.hypot(float(p2[0]) - float(p1[0]), float(p2[1]) - float(p1[1]))
        if file_dist <= _EPS:
            raise ValidationError("calibration.p2", "calibration points coincide")
        scale = distance / file_dist
        scale_source = f"two-point calibration ({file_dist:.3f} file units = {distance:g} m)"
    else:
        scale = float(parsed["unit_scale_to_m"])
        scale_source = f"$INSUNITS={parsed['insunits']} header scale"

    def sx(v: float) -> float:
        return round(v * scale, 4)

    segments = [
        {"x1": sx(s["x1"]), "y1": sx(s["y1"]), "x2": sx(s["x2"]), "y2": sx(s["y2"]),
         "layer": s["layer"]}
        for s in parsed["segments"]
    ]
    polylines = [
        {"points": [(sx(x), sx(y)) for x, y in p["points"]],
         "closed": p["closed"], "layer": p["layer"]}
        for p in parsed["polylines"]
    ]
    rooms = _detect_rooms(segments, polylines)
    layers: dict[str, int] = {}
    for s in segments:
        layers[s["layer"]] = layers.get(s["layer"], 0) + 1
    if segments:
        bounds = {
            "min_x": min(min(s["x1"], s["x2"]) for s in segments),
            "min_y": min(min(s["y1"], s["y2"]) for s in segments),
            "max_x": max(max(s["x1"], s["x2"]) for s in segments),
            "max_y": max(max(s["y1"], s["y2"]) for s in segments),
        }
    else:
        bounds = {"min_x": 0.0, "min_y": 0.0, "max_x": 0.0, "max_y": 0.0}
    background = {
        "segments": [[s["x1"], s["y1"], s["x2"], s["y2"], s["layer"]] for s in segments],
        "source": filename or "dxf",
        "scale": scale,
    }
    warnings: list[str] = []
    if not segments:
        warnings.append("No LINE/LWPOLYLINE geometry found — nothing to trace.")
    if not rooms:
        warnings.append(
            "No closed rooms detected (closed polylines or A-ROOM rectangles); "
            "trace rooms manually over the background layer."
        )
    if scale_source.startswith("$INSUNITS=0"):
        warnings.append(
            "DXF header carries no $INSUNITS — file units assumed to be metres; "
            "calibrate with two known points if dimensions look wrong."
        )
    steps = [
        f"Parsed {parsed['entity_count']} entit(ies): {len(segments)} segment(s), "
        f"{len(parsed['circles'])} circle(s), {len(parsed['texts'])} text(s) "
        f"on {len(layers)} layer(s).",
        f"Scale to metres: x{scale:g} ({scale_source}).",
        f"Plan bounds: x {bounds['min_x']:g}..{bounds['max_x']:g} m, "
        f"y {bounds['min_y']:g}..{bounds['max_y']:g} m.",
        f"Detected {len(rooms)} room(s) from closed geometry; the full linework "
        "is returned as a background tracing layer for the plan editor.",
    ]
    return CalculationResult(
        calculator="drawing_dxf_import",
        inputs={"filename": filename, "scale": scale, "scale_source": scale_source},
        values={
            "background": background,
            "rooms": rooms,
            "room_count": len(rooms),
            "segment_count": len(segments),
            "circle_count": len(parsed["circles"]),
            "text_count": len(parsed["texts"]),
            "entity_count": parsed["entity_count"],
            "layers": layers,
            "bounds": bounds,
            "scale": scale,
            "insunits": parsed["insunits"],
        },
        steps=steps,
        assumptions=[
            DRAWING_DISCLAIMER,
            "DXF subset: LINE/LWPOLYLINE/POLYLINE/CIRCLE/TEXT entities; blocks, splines and hatches are not imported — explode blocks in CAD before import if walls are missing.",
            "Room detection: closed polylines and axis-aligned A-ROOM line rectangles (round-trips with the app's own DXF export); detected rooms default to 3.0 m ceilings and custom use — edit after import.",
            "Two-point calibration points are given in raw file units (before scaling).",
        ],
        warnings=warnings,
        references=["DXF ASCII (R12+) subset; $INSUNITS header units"],
        clause_refs=clause_refs_for("drawing_dxf_import"),
        ok=len(segments) > 0,
    )
