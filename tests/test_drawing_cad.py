"""Phase 14 Drawing Studio Pro CAD tests.

Hand-computed anchors:
- Snap BM: point (6.1, 4.05) to room corner (6, 4):
  hypot(0.1, 0.05) = 0.1118033989 m.
- Snap BN: (2.13, 1.87) grid 0.25 -> (2.25, 1.75),
  hypot(0.12, 0.12) = 0.1697056275 m.
- Close walls BQ: 6 x 4 rectangle -> area 24 m2, perimeter 20 m.
- BY export: room 6 + walls 8 + door 2 + window 3 + dimension 6
  + label 1 + panel 5 + device 3 + title 2 = 36 DXF entities.
"""

import math

import pytest

from calculation_engine import (
    ValidationError,
    drawing_close_walls,
    drawing_dimension_value,
    drawing_dxf_import,
    drawing_export,
    drawing_layer_objects,
    drawing_room_walls,
    drawing_snap_point,
    drawing_transform,
    drawing_validate_plan,
    parse_dxf_entities,
    plan_to_dxf,
    plan_to_svg,
)
from tests.test_drawing import SAMPLE_PLAN

OFFICE = {"id": "R1", "name": "Office", "x": 0, "y": 0, "length_m": 6,
          "width_m": 4, "ceiling_height_m": 3.0, "use_type": "office"}
OFFICE_PLAN = {"rooms": [OFFICE]}

BY_PLAN = {
    "name": "BY",
    "rooms": [dict(OFFICE, openings=[
        {"wall": "south", "offset_m": 1.0, "width_m": 0.9,
         "kind": "door", "hinge": "start"},
        {"wall": "north", "offset_m": 2.0, "width_m": 1.2, "kind": "window"},
    ])],
    "dimensions": [{"id": "DM1", "kind": "aligned", "axis": "x",
                    "x1": 0, "y1": 0, "x2": 6, "y2": 0, "offset_m": 0.6}],
    "labels": [{"id": "T1", "x": 3, "y": 2, "text": "Office"}],
    "panels": [{"id": "P1", "name": "DB-1", "x": 0.5, "y": 0.5}],
    "circuits": [{"id": "C1", "panel_id": "P1", "name": "Lighting R1",
                  "breaker_in_a": 10, "phases": 1, "pf": 0.9}],
    "devices": [{"id": "L1", "kind": "luminaire", "room_id": "R1",
                 "circuit_id": "C1", "x": 2, "y": 2,
                 "luminaire_id": "led_panel_600x600_36w"}],
}

RECT_WALLS = [
    {"id": "W1", "x1": 0, "y1": 0, "x2": 6, "y2": 0},
    {"id": "W2", "x1": 6, "y1": 0, "x2": 6, "y2": 4},
    {"id": "W3", "x1": 6, "y1": 4, "x2": 0, "y2": 4},
    {"id": "W4", "x1": 0, "y1": 4, "x2": 0, "y2": 0},
]


# ---------------------------------------------------------------------------
# Snap
# ---------------------------------------------------------------------------

def test_snap_endpoint_vector_bm():
    r = drawing_snap_point(x=6.1, y=4.05, plan=OFFICE_PLAN,
                           grid_m=0.25, tolerance_m=0.3)
    assert r.values["x"] == 6 and r.values["y"] == 4
    assert r.values["snapped"] is True
    assert r.values["snap_type"] == "endpoint"
    assert r.values["target_id"] == "R1"
    assert r.values["distance_m"] == pytest.approx(0.1118033989, rel=1e-6)


def test_snap_grid_vector_bn():
    r = drawing_snap_point(x=2.13, y=1.87, plan=OFFICE_PLAN,
                           grid_m=0.25, tolerance_m=0.3)
    assert r.values["x"] == 2.25 and r.values["y"] == 1.75
    assert r.values["snap_type"] == "grid"
    assert r.values["target_id"] is None
    assert r.values["distance_m"] == pytest.approx(0.1697056275, rel=1e-6)


def test_snap_endpoint_beats_midpoint_on_tie():
    # (6.2, 3) is equidistant from corner (6, 4) and edge midpoint (6, 2).
    r = drawing_snap_point(x=6.2, y=3, plan=OFFICE_PLAN, tolerance_m=1.1)
    assert r.values["snap_type"] == "endpoint"
    assert (r.values["x"], r.values["y"]) == (6, 4)


def test_snap_midpoint_beats_center_on_tie():
    # (3, 1) is 1.0 m from both the bottom midpoint (3, 0) and center (3, 2).
    r = drawing_snap_point(x=3, y=1, plan=OFFICE_PLAN, tolerance_m=1.1)
    assert r.values["snap_type"] == "midpoint"
    assert (r.values["x"], r.values["y"]) == (3, 0)


def test_snap_center_beats_grid():
    r = drawing_snap_point(x=3.1, y=2.05, plan=OFFICE_PLAN, tolerance_m=0.3)
    assert r.values["snap_type"] == "center"
    assert r.values["target_id"] == "R1"
    assert (r.values["x"], r.values["y"]) == (3, 2)


def test_snap_generation_order_breaks_equal_ties():
    plan = {"rooms": [OFFICE, {"id": "R2", "name": "Store", "x": 6, "y": 0,
                               "length_m": 4, "width_m": 4,
                               "ceiling_height_m": 3.0, "use_type": "custom"}]}
    # Shared corner (6, 0): R1 is generated before R2.
    r = drawing_snap_point(x=6.1, y=0.05, plan=plan, tolerance_m=0.3)
    assert r.values["target_id"] == "R1"


def test_snap_tolerance_edge_inclusive():
    r = drawing_snap_point(x=6.3, y=4, plan=OFFICE_PLAN, tolerance_m=0.3)
    assert r.values["snap_type"] == "endpoint"
    r = drawing_snap_point(x=6.31, y=4, plan=OFFICE_PLAN, tolerance_m=0.3)
    assert r.values["snap_type"] == "grid"
    assert r.values["x"] == 6.25


def test_snap_grid_no_move_is_none():
    r = drawing_snap_point(x=2.25, y=1.75, plan=OFFICE_PLAN, tolerance_m=0.3)
    assert r.values["snap_type"] == "none"
    assert r.values["snapped"] is False
    assert r.values["distance_m"] == 0.0


def test_snap_device_wall_and_dimension_candidates():
    plan = dict(BY_PLAN,
                walls=[{"id": "W9", "x1": 0, "y1": 6, "x2": 4, "y2": 6}],
                dimensions=[{"id": "DM9", "kind": "aligned",
                             "x1": 0, "y1": -1, "x2": 6, "y2": -1}])
    r = drawing_snap_point(x=2.1, y=2.1, plan=plan, tolerance_m=0.3)
    assert r.values["snap_type"] == "center" and r.values["target_id"] == "L1"
    r = drawing_snap_point(x=4.1, y=6.05, plan=plan, tolerance_m=0.3)
    assert r.values["snap_type"] == "endpoint" and r.values["target_id"] == "W9"
    r = drawing_snap_point(x=0.05, y=-1.05, plan=plan, tolerance_m=0.3)
    assert r.values["snap_type"] == "endpoint" and r.values["target_id"] == "DM9"


# ---------------------------------------------------------------------------
# Dimensions
# ---------------------------------------------------------------------------

def test_dimension_aligned_and_linear():
    r = drawing_dimension_value(dimension={
        "id": "DM1", "kind": "aligned", "x1": 0, "y1": 0, "x2": 3, "y2": 4})
    assert r.values["value_m"] == 5 and r.values["text"] == "5.00" and r.ok
    r = drawing_dimension_value(dimension={
        "id": "DM1", "kind": "linear", "axis": "x",
        "x1": 1, "y1": 1, "x2": 4, "y2": 3})
    assert r.values["value_m"] == 3 and r.values["dx_m"] == 3
    r = drawing_dimension_value(dimension={
        "id": "DM1", "kind": "linear", "axis": "y",
        "x1": 4, "y1": 3, "x2": 1, "y2": 1})
    assert r.values["value_m"] == 2 and r.values["dx_m"] == -3
    assert r.values["dy_m"] == -2
    with pytest.raises(ValidationError):
        drawing_dimension_value(dimension={"id": "D", "kind": "radius",
                                           "x1": 0, "y1": 0, "x2": 1, "y2": 1})


# ---------------------------------------------------------------------------
# Wall closure + room walls
# ---------------------------------------------------------------------------

def test_close_walls_closed_open_degree3():
    r = drawing_close_walls(walls=RECT_WALLS)
    assert r.ok and r.values["closed"] is True
    assert r.values["area_m2"] == 24 and r.values["perimeter_m"] == 20
    assert r.values["points"] == [[0.0, 0.0], [6.0, 0.0], [6.0, 4.0], [0.0, 4.0]]
    r = drawing_close_walls(walls=RECT_WALLS[:3])
    assert not r.ok and r.values["closed"] is False
    assert r.values["area_m2"] == 0 and r.values["points"] == []
    # Diagonal makes two degree-3 nodes -> not a simple loop.
    r = drawing_close_walls(walls=RECT_WALLS + [
        {"id": "W5", "x1": 0, "y1": 0, "x2": 6, "y2": 4}])
    assert r.values["closed"] is False


def test_close_walls_reversed_and_two_cycles():
    shuffled = [RECT_WALLS[2], {"id": "W2", "x1": 6, "y1": 4, "x2": 6, "y2": 0},
                RECT_WALLS[3], RECT_WALLS[0]]
    r = drawing_close_walls(walls=shuffled)
    assert r.values["closed"] is True and r.values["area_m2"] == 24
    tri = [{"id": "A1", "x1": 0, "y1": 0, "x2": 3, "y2": 0},
           {"id": "A2", "x1": 3, "y1": 0, "x2": 0, "y2": 3},
           {"id": "A3", "x1": 0, "y1": 3, "x2": 0, "y2": 0},
           {"id": "B1", "x1": 10, "y1": 0, "x2": 13, "y2": 0},
           {"id": "B2", "x1": 13, "y1": 0, "x2": 10, "y2": 3},
           {"id": "B3", "x1": 10, "y1": 3, "x2": 10, "y2": 0}]
    # Every node degree 2, but no single cycle covers all six walls.
    assert drawing_close_walls(walls=tri).values["closed"] is False
    # Single triangle: area = 3*3/2 = 4.5, perimeter 3 + 3*sqrt(2) + 3.
    r = drawing_close_walls(walls=tri[:3])
    assert r.values["area_m2"] == pytest.approx(4.5)
    assert r.values["perimeter_m"] == pytest.approx(6 + 3 * math.sqrt(2))


def test_room_walls_generation():
    r = drawing_room_walls(room=OFFICE, thickness_m=0.2)
    assert r.values["wall_count"] == 4
    assert r.values["total_length_m"] == 20
    walls = r.values["walls"]
    assert [w["id"] for w in walls] == ["R1-W1", "R1-W2", "R1-W3", "R1-W4"]
    assert all(w["height_m"] == 3.0 and w["room_id"] == "R1" for w in walls)
    # Thickness defaults to the room wall thickness.
    r = drawing_room_walls(room=dict(OFFICE, wall_thickness_m=0.3))
    assert r.values["thickness_m"] == 0.3
    # Polygon room: one wall per edge (L shape = 6 edges, perimeter 20).
    r = drawing_room_walls(room={"id": "R9", "name": "L", "use_type": "custom",
                                 "ceiling_height_m": 3.0,
                                 "polygon": [[0, 0], [6, 0], [6, 2], [3, 2],
                                             [3, 4], [0, 4]]})
    assert r.values["wall_count"] == 6
    assert r.values["total_length_m"] == pytest.approx(20.0)


# ---------------------------------------------------------------------------
# Layers
# ---------------------------------------------------------------------------

def test_layer_objects_counts_and_errors():
    counts = {}
    for layer in ("walls", "openings", "lighting", "fire", "power", "elv",
                  "dimensions", "labels", "circuits", "background"):
        counts[layer] = drawing_layer_objects(
            plan=SAMPLE_PLAN, layer_id=layer).values["object_count"]
    assert counts == {"walls": 1, "openings": 0, "lighting": 2, "fire": 2,
                      "power": 2, "elv": 0, "dimensions": 0, "labels": 0,
                      "circuits": 2, "background": 0}
    r = drawing_layer_objects(plan=SAMPLE_PLAN, layer_id="power")
    assert r.values["object_ids"] == ["P1", "S1"]  # panels before devices
    r = drawing_layer_objects(plan=BY_PLAN, layer_id="openings")
    assert r.values["object_ids"] == ["R1:op0", "R1:op1"]
    r = drawing_layer_objects(plan=BY_PLAN, layer_id="dimensions")
    assert r.values["object_ids"] == ["DM1"]
    with pytest.raises(ValidationError):
        drawing_layer_objects(plan=SAMPLE_PLAN, layer_id="nope")


def test_layer_objects_custom_layer_state():
    plan = dict(SAMPLE_PLAN, layers=[
        {"id": "walls", "name": "Walls", "color": "#212121",
         "visible": True, "locked": True},
        {"id": "lighting", "name": "Lighting", "color": "#f2b705",
         "visible": False, "locked": False},
    ])
    r = drawing_layer_objects(plan=plan, layer_id="walls")
    assert r.values["locked"] is True and r.values["object_count"] == 1
    r = drawing_layer_objects(plan=plan, layer_id="lighting")
    assert r.values["visible"] is False and r.values["object_count"] == 2
    # A provided layer list replaces the defaults entirely.
    with pytest.raises(ValidationError):
        drawing_layer_objects(plan=plan, layer_id="power")


def test_normalized_plan_carries_cad_defaults():
    v = drawing_validate_plan(plan=SAMPLE_PLAN)
    plan = v.values["plan"]
    assert [layer["id"] for layer in plan["layers"]] == [
        "walls", "openings", "lighting", "fire", "power", "elv",
        "dimensions", "labels", "circuits", "background", "furniture",
            "equipment"]
    assert plan["walls"] == [] and plan["dimensions"] == [] and plan["labels"] == []
    device = plan["devices"][0]
    assert device["rotation_deg"] == 0.0 and device["scale"] == 1.0
    assert plan["rooms"][0]["wall_thickness_m"] == 0.2


# ---------------------------------------------------------------------------
# Transforms
# ---------------------------------------------------------------------------

def test_transform_rotate_mirror_array():
    r = drawing_transform(op="rotate", x=2, y=0, cx=0, cy=0, angle_deg=90)
    assert r.values["x"] == pytest.approx(0, abs=1e-9)
    assert r.values["y"] == pytest.approx(2)
    r = drawing_transform(op="rotate", x=2, y=1, cx=1, cy=1, angle_deg=90)
    assert r.values["x"] == pytest.approx(1) and r.values["y"] == pytest.approx(2)
    r = drawing_transform(op="rotate", x=1, y=1, cx=0, cy=0, angle_deg=180)
    assert r.values["x"] == pytest.approx(-1) and r.values["y"] == pytest.approx(-1)
    r = drawing_transform(op="mirror", x=3, y=1, axis="vertical", at=1)
    assert (r.values["x"], r.values["y"]) == (-1, 1)
    r = drawing_transform(op="mirror", x=3, y=1, axis="horizontal", at=2)
    assert (r.values["x"], r.values["y"]) == (3, 3)
    r = drawing_transform(op="array", x=1, y=1, rows=2, cols=3, dx_m=2, dy_m=1.5)
    assert r.values["count"] == 6
    assert (r.values["first_x"], r.values["first_y"]) == (1, 1)
    assert (r.values["last_x"], r.values["last_y"]) == (5, 2.5)
    assert r.values["positions"][3] == [1, 2.5]  # row-major
    with pytest.raises(ValidationError):
        drawing_transform(op="array", x=0, y=0, rows=0, cols=2, dx_m=1, dy_m=1)
    with pytest.raises(ValidationError):
        drawing_transform(op="scale", x=0, y=0)


# ---------------------------------------------------------------------------
# DXF / SVG CAD export + import round-trip
# ---------------------------------------------------------------------------

def test_dxf_layer_names_and_arc():
    dxf = plan_to_dxf(BY_PLAN)
    for layer in ("A-WALL", "A-DOOR", "A-WINDOW", "A-ROOM", "A-DIMS",
                  "A-LABEL", "E-LITE", "E-FIRE", "E-POWER", "E-ELV",
                  "E-CIRCUIT", "E-TEXT"):
        assert f"2\n{layer}\n" in dxf
    assert "E-LIGHT" not in dxf
    assert "\nARC\n" in dxf
    parsed = parse_dxf_entities(dxf)
    assert len(parsed["arcs"]) == 1
    arc = parsed["arcs"][0]
    assert arc["layer"] == "A-DOOR" and arc["r"] == pytest.approx(0.9)
    assert (arc["x"], arc["y"]) == (1.0, 0.0)
    assert (arc["start_deg"], arc["end_deg"]) == (0.0, 90.0)


def test_dxf_round_trip_by_plan():
    exported = drawing_export(plan=BY_PLAN)
    assert exported.values["dxf_entity_count"] == 36
    imported = drawing_dxf_import(dxf_text=exported.values["dxf"])
    v = imported.values
    assert v["room_count"] == 1
    assert v["wall_count"] == 4
    assert v["dimension_count"] == 1
    dim_value = drawing_dimension_value(dimension=v["dimensions"][0])
    assert dim_value.values["value_m"] == pytest.approx(6.0)
    assert v["opening_count"] == 2
    kinds = sorted(o["kind"] for o in v["openings"])
    assert kinds == ["door", "window"]
    door = next(o for o in v["openings"] if o["kind"] == "door")
    assert (door["wall"], door["offset_m"], door["width_m"]) == ("south", 1.0, 0.9)
    window = next(o for o in v["openings"] if o["kind"] == "window")
    assert (window["wall"], window["offset_m"], window["width_m"]) == ("north", 2.0, 1.2)
    room = v["rooms"][0]
    assert (room["length_m"], room["width_m"]) == (6.0, 4.0)
    assert len(room["openings"]) == 2
    assert all(w["thickness_m"] == pytest.approx(0.2) for w in v["walls"])


def test_dxf_rotation_and_scale_export():
    plan = dict(BY_PLAN,
                labels=[{"id": "T1", "x": 3, "y": 2, "text": "Office",
                         "rotation_deg": 30}],
                devices=[{"id": "L1", "kind": "luminaire", "room_id": "R1",
                          "circuit_id": "C1", "x": 2, "y": 2, "scale": 2,
                          "rotation_deg": 45,
                          "luminaire_id": "led_panel_600x600_36w"}],
                panels=[{"id": "P1", "name": "DB-1", "x": 0.5, "y": 0.5,
                         "rotation_deg": 90, "scale": 2}])
    dxf = plan_to_dxf(plan)
    assert "50\n30.000\n" in dxf       # label rotation group
    assert "50\n45.000\n" in dxf       # device symbol rotation group
    assert "40\n0.300\n" in dxf        # device circle radius 0.15 * scale 2
    assert dxf != plan_to_dxf(BY_PLAN)  # rotated/scaled panel corners move
    parsed = parse_dxf_entities(dxf)
    label_text = next(t for t in parsed["texts"]
                      if t["text"] == "Office" and t["layer"] == "A-LABEL")
    assert label_text["rotation_deg"] == 30.0


def test_svg_cad_markers():
    svg = plan_to_svg(BY_PLAN)
    assert 'class="wall"' in svg and 'stroke="#212121"' in svg
    assert 'class="door"' in svg and 'class="window"' in svg
    assert 'class="dimension"' in svg
    assert 'class="dimension-value"' in svg and ">6.00<" in svg
    assert 'class="label"' in svg and "Office" in svg
    rotated = plan_to_svg(dict(BY_PLAN, labels=[
        {"id": "T1", "x": 3, "y": 2, "text": "Office", "rotation_deg": 30}]))
    assert "rotate(-30" in rotated


def test_dxf_import_unattached_and_unpaired():
    def pair(code, value):
        return f"{code}\n{value}\n"

    def line(layer, x1, y1, x2, y2):
        return (pair(0, "LINE") + pair(8, layer) + pair(10, x1) + pair(20, y1)
                + pair(30, "0.0") + pair(11, x2) + pair(21, y2) + pair(31, "0.0"))

    dxf = pair(0, "SECTION") + pair(2, "HEADER") + pair(9, "$INSUNITS") + pair(70, 6)
    dxf += pair(0, "ENDSEC") + pair(0, "SECTION") + pair(2, "ENTITIES")
    dxf += line("A-ROOM", 0, 0, 6, 0) + line("A-ROOM", 6, 0, 6, 4)
    dxf += line("A-ROOM", 6, 4, 0, 4) + line("A-ROOM", 0, 4, 0, 0)
    dxf += line("A-WALL", 0, 8, 5, 8)  # unpaired -> 0.2 m wall
    # Door arc 10 m from the room -> counted but unattached.
    dxf += (pair(0, "ARC") + pair(8, "A-DOOR") + pair(10, 20) + pair(20, 20)
            + pair(30, "0.0") + pair(40, 0.9) + pair(50, 0) + pair(51, 90))
    # Dimension text with no length-matching line -> ignored.
    dxf += line("A-DIMS", 0, -0.6, 6, -0.6)
    dxf += (pair(0, "TEXT") + pair(8, "A-DIMS") + pair(10, 3) + pair(20, -0.5)
            + pair(30, "0.0") + pair(40, 0.2) + pair(1, "9.99"))
    dxf += pair(0, "ENDSEC") + pair(0, "EOF")
    v = drawing_dxf_import(dxf_text=dxf).values
    assert v["wall_count"] == 1 and v["walls"][0]["thickness_m"] == 0.2
    assert v["opening_count"] == 1 and v["openings"] == []
    assert "openings" not in v["rooms"][0]
    assert v["dimension_count"] == 0


# ---------------------------------------------------------------------------
# Validation errors
# ---------------------------------------------------------------------------

def test_cad_validation_errors():
    with pytest.raises(ValidationError):  # bad layer colour
        drawing_export(plan=dict(OFFICE_PLAN, layers=[
            {"id": "walls", "name": "Walls", "color": "red"}]))
    with pytest.raises(ValidationError):  # duplicate layer ids
        drawing_export(plan=dict(OFFICE_PLAN, layers=[
            {"id": "walls", "color": "#212121"}, {"id": "walls", "color": "#000000"}]))
    with pytest.raises(ValidationError):  # zero-length wall
        drawing_export(plan=dict(OFFICE_PLAN, walls=[
            {"id": "W1", "x1": 1, "y1": 1, "x2": 1, "y2": 1}]))
    with pytest.raises(ValidationError):  # duplicate wall ids
        drawing_export(plan=dict(OFFICE_PLAN, walls=[
            {"id": "W1", "x1": 0, "y1": 0, "x2": 1, "y2": 0},
            {"id": "W1", "x1": 0, "y1": 1, "x2": 1, "y2": 1}]))
    with pytest.raises(ValidationError):  # duplicate dimension ids
        drawing_export(plan=dict(OFFICE_PLAN, dimensions=[
            {"id": "DM1", "x1": 0, "y1": 0, "x2": 1, "y2": 0},
            {"id": "DM1", "x1": 0, "y1": 1, "x2": 1, "y2": 1}]))
    with pytest.raises(ValidationError):  # duplicate label ids
        drawing_export(plan=dict(OFFICE_PLAN, labels=[
            {"id": "T1", "x": 1, "y": 1, "text": "A"},
            {"id": "T1", "x": 2, "y": 2, "text": "B"}]))
    with pytest.raises(ValidationError):  # wall room_id must exist
        drawing_export(plan=dict(OFFICE_PLAN, walls=[
            {"id": "W1", "x1": 0, "y1": 0, "x2": 1, "y2": 0, "room_id": "RX"}]))
    with pytest.raises(ValidationError):  # empty label text
        drawing_export(plan=dict(OFFICE_PLAN, labels=[
            {"id": "T1", "x": 1, "y": 1, "text": "  "}]))
    with pytest.raises(ValidationError):  # swing out of range
        drawing_export(plan={"rooms": [dict(OFFICE, openings=[
            {"wall": "south", "offset_m": 1, "width_m": 0.9,
             "kind": "door", "swing_deg": 200}])]})
    with pytest.raises(ValidationError):  # device scale must be positive
        drawing_export(plan=dict(SAMPLE_PLAN, devices=[
            {"id": "L1", "kind": "luminaire", "room_id": "R1", "x": 2, "y": 2,
             "scale": 0, "luminaire_id": "led_panel_600x600_36w"}]))
