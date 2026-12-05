"""Phase 9 Drawing Studio tests.

Hand-computed anchors:
- Routing sample (vector AT): panel (0.5, 0.5) h=1.6, route height 3.0.
  C1 chain order by Manhattan distance: D1 (1.5,2)=2.5, L1 (2,2)=3.0,
  L2 (4,2)=5.0, D2 (4.5,2)=5.5 -> legs 2.5+0.5+2.0+0.5=5.5 m, drops 0
  (ceiling devices at route height), riser |3.0-1.6|=1.4 -> 6.9 m.
  C2: S1 (5.5,0.3): leg 5.0+0.2=5.2, drop 3.0-0.3=2.7, riser 1.4
  -> 9.3 m. Total 16.2 m; bends: C1 leg1 (dx&dy) + exit = 2,
  C2 leg + drop + exit = 3 -> 5.
- Validate pass (AU): chain horizontal 24.25 m (legs 0.75, 1.5, 1.75,
  1.75, 5.0, 3.5, 5.0, 1.75, 1.75, 1.5), drops 10 x 0.3 = 3.0,
  riser 1.1 -> 28.35 m. Load 8x36 + 2x0.5 = 289 W ->
  Ib = 289/(230 x 0.9) = 1.396 A <= 10 A. Detector worst point
  (3, 0.5): sqrt(1.5^2 + 1.5^2) = 2.121 m <= 7.5/sqrt(2) = 5.303 m.
- Validate fail (AV): 16 sockets x 200 W = 3200 W ->
  Ib = 3200/(230 x 0.9) = 15.46 A > 10 A (overload); one smoke
  detector in 96 m2 -> 96 > 60 m2/detector and far corner uncovered.
"""

import pytest

from calculation_engine import (
    ValidationError,
    cable_schedule,
    drawing_export,
    drawing_route_cables,
    drawing_suggest_layout,
    drawing_validate_plan,
    plan_to_dxf,
    plan_to_svg,
    quantity_takeoff,
    snap_to_grid,
)

OFFICE_ROOM = {
    "id": "R1", "name": "Office", "x": 0, "y": 0, "length_m": 6,
    "width_m": 4, "ceiling_height_m": 3.0, "use_type": "office",
}

SAMPLE_PLAN = {
    "name": "Sample",
    "rooms": [dict(OFFICE_ROOM, use_type="retail")],
    "panels": [{"id": "P1", "name": "DB-1", "x": 0.5, "y": 0.5,
                "mounting_height_m": 1.6, "ik_ka": 6}],
    "circuits": [
        {"id": "C1", "panel_id": "P1", "name": "Lighting R1",
         "breaker_in_a": 10, "phases": 1, "pf": 0.9, "cable_size_mm2": 1.5},
        {"id": "C2", "panel_id": "P1", "name": "Sockets R1",
         "breaker_in_a": 16, "phases": 1, "pf": 0.9, "cable_size_mm2": 2.5},
    ],
    "devices": [
        {"id": "L1", "kind": "luminaire", "room_id": "R1", "circuit_id": "C1",
         "x": 2, "y": 2, "luminaire_id": "led_panel_600x600_36w"},
        {"id": "L2", "kind": "luminaire", "room_id": "R1", "circuit_id": "C1",
         "x": 4, "y": 2, "luminaire_id": "led_panel_600x600_36w"},
        {"id": "S1", "kind": "socket", "room_id": "R1", "circuit_id": "C2",
         "x": 5.5, "y": 0.3},
        {"id": "D1", "kind": "detector", "room_id": "R1", "circuit_id": "C1",
         "x": 1.5, "y": 2, "detector_type": "smoke"},
        {"id": "D2", "kind": "detector", "room_id": "R1", "circuit_id": "C1",
         "x": 4.5, "y": 2, "detector_type": "smoke"},
    ],
}

PASS_PLAN = {
    "name": "Pass",
    "rooms": [OFFICE_ROOM],
    "panels": [{"id": "P1", "name": "DB-1", "x": 0.5, "y": 0.5}],
    "circuits": [{"id": "C1", "panel_id": "P1", "name": "Lighting R1",
                  "breaker_in_a": 10, "phases": 1, "pf": 0.9}],
    "devices": [
        {"id": f"L{i + 1}", "kind": "luminaire", "room_id": "R1",
         "circuit_id": "C1", "x": x, "y": y,
         "luminaire_id": "led_panel_600x600_36w"}
        for i, (x, y) in enumerate([
            (0.75, 1), (2.25, 1), (3.75, 1), (5.25, 1),
            (0.75, 3), (2.25, 3), (3.75, 3), (5.25, 3)])
    ] + [
        {"id": "D1", "kind": "detector", "room_id": "R1", "circuit_id": "C1",
         "x": 1.5, "y": 2, "detector_type": "smoke"},
        {"id": "D2", "kind": "detector", "room_id": "R1", "circuit_id": "C1",
         "x": 4.5, "y": 2, "detector_type": "smoke"},
    ],
}

FAIL_PLAN = {
    "name": "Fail",
    "rooms": [{"id": "R1", "name": "Hall", "x": 0, "y": 0, "length_m": 12,
               "width_m": 8, "ceiling_height_m": 3.0, "use_type": "custom"}],
    "panels": [{"id": "P1", "name": "DB-1", "x": 0.5, "y": 0.5}],
    "circuits": [{"id": "C1", "panel_id": "P1", "name": "Sockets",
                  "breaker_in_a": 10, "phases": 1, "pf": 0.9}],
    "devices": [
        {"id": f"S{i}", "kind": "socket", "room_id": "R1", "circuit_id": "C1",
         "x": 1 + i * 0.6, "y": 0.3} for i in range(16)
    ] + [{"id": "D1", "kind": "detector", "room_id": "R1", "circuit_id": "C1",
          "x": 0.6, "y": 0.6, "detector_type": "smoke"}],
}


def test_snap_to_grid():
    assert snap_to_grid(1.13, 0.25) == 1.25
    assert snap_to_grid(1.12, 0.25) == 1.0
    assert snap_to_grid(1.13, 0) == 1.13


def test_suggest_layout_office():
    r = drawing_suggest_layout(room=OFFICE_ROOM,
                               luminaire_id="led_panel_600x600_36w")
    assert r.engine_version == "1.14.0"
    assert r.values["luminaire_count"] == 8
    assert r.values["rows"] == 2 and r.values["cols"] == 4
    assert r.values["detector_count"] == 2
    assert r.values["e_avg_lux"] == pytest.approx(663.066, rel=1e-4)
    assert r.values["u0"] == pytest.approx(0.8193, abs=1e-3)
    assert r.ok
    lum = [d for d in r.values["devices"] if d["kind"] == "luminaire"]
    assert lum[0]["x"] == 0.75 and lum[0]["y"] == 1.0
    assert all(d["circuit_id"] is None for d in r.values["devices"])


def test_route_hand_computed():
    r = drawing_route_cables(plan=SAMPLE_PLAN, route_height_m=3.0)
    by_id = {c["circuit_id"]: c for c in r.values["circuits"]}
    assert by_id["C1"]["device_ids"] == ["D1", "L1", "L2", "D2"]
    assert by_id["C1"]["length_m"] == pytest.approx(6.9)
    assert by_id["C2"]["length_m"] == pytest.approx(9.3)
    assert r.values["total_length_m"] == pytest.approx(16.2)
    assert r.values["total_bends"] == 5
    codes = {i["code"]: i["qty"] for i in r.values["takeoff_items"]}
    assert codes["CAB-1.5-3C"] == pytest.approx(7.59)
    assert codes["TRUNK-50"] == pytest.approx(11.77)
    assert codes["JBOX"] == 5
    assert codes["SKT-13A"] == 1


def test_route_unrouted_device_flagged():
    plan = {**SAMPLE_PLAN, "devices": SAMPLE_PLAN["devices"] + [
        {"id": "X1", "kind": "camera", "room_id": "R1", "x": 3, "y": 3.5}]}
    r = drawing_route_cables(plan=plan, route_height_m=3.0)
    assert r.values["unrouted_device_count"] == 1
    assert not r.ok
    assert any("X1" in w for w in r.warnings)


def test_validate_pass_plan():
    v = drawing_validate_plan(plan=PASS_PLAN)
    assert v.ok and v.values["error_count"] == 0
    assert v.values["total_routed_length_m"] == pytest.approx(28.35)
    room = v.values["room_reports"][0]
    assert room["coverage_worst_distance_m"] == pytest.approx(2.121, abs=0.01)
    assert room["coverage_ok"] == 1 and room["lux_ok"] == 1
    circuit = v.values["circuit_reports"][0]
    assert circuit["load_w"] == pytest.approx(289.0)
    assert circuit["ib_a"] == pytest.approx(1.396, abs=0.01)
    assert circuit["panel_check_ok"] == 1


def test_validate_fail_plan():
    v = drawing_validate_plan(plan=FAIL_PLAN)
    assert not v.ok
    codes = {i["code"] for i in v.values["issues"]}
    assert {"detector_area", "detector_coverage", "circuit_overload",
            "panel_check_failed"} <= codes
    assert v.values["overloaded_circuits"] == 1
    assert v.values["circuit_reports"][0]["ib_a"] == pytest.approx(15.46, abs=0.05)


def test_validate_device_outside_room():
    plan = {**SAMPLE_PLAN, "devices": SAMPLE_PLAN["devices"] + [
        {"id": "OUT", "kind": "socket", "room_id": "R1", "circuit_id": "C2",
         "x": 9, "y": 9}]}
    v = drawing_validate_plan(plan=plan)
    assert any(i["code"] == "device_outside_room" for i in v.values["issues"])


def test_polygon_room_area_and_containment():
    plan = {
        "name": "L",
        "rooms": [{"id": "R1", "name": "L room", "ceiling_height_m": 3.0,
                   "use_type": "custom",
                   "polygon": [[0, 0], [6, 0], [6, 2], [3, 2], [3, 4], [0, 4]]}],
        "panels": [], "circuits": [],
        "devices": [
            {"id": "A", "kind": "socket", "room_id": "R1", "x": 1, "y": 3},
            {"id": "B", "kind": "socket", "room_id": "R1", "x": 5, "y": 3},
        ],
    }
    v = drawing_validate_plan(plan=plan)
    # L area = 6x2 + 3x2 = 18 m2; B sits in the notch (outside).
    assert v.values["room_reports"][0]["area_m2"] == pytest.approx(18.0)
    outside = [i for i in v.values["issues"] if i["code"] == "device_outside_room"]
    assert [i["device_id"] for i in outside] == ["B"]


def test_export_svg_and_dxf_structure():
    e = drawing_export(plan=SAMPLE_PLAN)
    svg = e.values["svg"]
    assert svg.startswith("<svg") and "Office" in svg and "Legend" in svg
    assert "DB-1" in svg and "Lighting R1" in svg
    dxf = e.values["dxf"]
    assert "SECTION" in dxf and "ENTITIES" in dxf and dxf.rstrip().endswith("EOF")
    for layer in ("A-ROOM", "A-WALL", "A-DOOR", "A-WINDOW", "A-DIMS",
                  "A-LABEL", "E-LITE", "E-FIRE", "E-POWER", "E-CIRCUIT"):
        assert layer in dxf
    assert "E-LIGHT" not in dxf
    # 1 room (4 lines + 2 texts) + derived walls (4 x 2 lines)
    # + panel (4 lines + 1 text)
    # + 5 devices (circle + symbol text + label text) + 2 title texts = 36
    assert e.values["dxf_entity_count"] == 36
    assert e.values["wall_count"] == 4
    assert e.values["dimension_count"] == 0
    assert e.values["label_count"] == 0
    assert e.values["opening_count"] == 0
    assert e.values["layer_count"] == 12
    assert plan_to_svg(SAMPLE_PLAN, language="ar").count("الدليل") == 1
    assert plan_to_dxf(SAMPLE_PLAN) == dxf


def test_takeoff_replaces_panel_lengths_with_routed():
    route = drawing_route_cables(plan=SAMPLE_PLAN, route_height_m=3.0)
    panel_calc = {
        "calculator": "panel_design", "ok": True, "title": "DB-1 panel",
        "inputs": {"panel": {"name": "DB-1"}},
        "values": {
            "enclosure_rows": 1, "incoming_device_type": "MCB",
            "incoming_in_a": 40, "incoming_icu_ka": 6,
            "circuits": [
                {"name": "Lighting R1", "phases": 1, "breaker_in_a": 10,
                 "breaker_curve": "C", "cable_size_mm2": 1.5,
                 "pe_size_mm2": 1.5, "length_m": 99.0},
                {"name": "Other", "phases": 1, "breaker_in_a": 16,
                 "breaker_curve": "C", "cable_size_mm2": 2.5,
                 "pe_size_mm2": 2.5, "length_m": 10.0},
            ],
        },
    }
    route_calc = {"calculator": "drawing_route", "ok": True,
                  "title": "Plan route", "inputs": {}, "values": route.values}
    t = quantity_takeoff(calculations=[panel_calc, route_calc], waste_pct=10)
    by_code = {i["code"]: i for i in t.values["items"]}
    # Routed 6.9 m + 10% replaces the 99 m panel estimate for Lighting R1.
    assert by_code["CAB-1.5-3C"]["qty"] == pytest.approx(7.59)
    # Unmatched circuit keeps its panel length (10 m + 10%).
    assert by_code["CAB-2.5-3C"]["qty"] == pytest.approx(10.23 + 11.0)
    assert by_code["TRUNK-50"]["qty"] == pytest.approx(11.77)
    assert by_code["JBOX"]["qty"] == 5

    sched = cable_schedule(calculations=[panel_calc, route_calc], waste_pct=10)
    by_to = {c["to"]: c for c in sched.values["cables"]}
    assert by_to["Lighting R1"]["length_m"] == pytest.approx(6.9)
    assert "routed on drawing plan" in by_to["Lighting R1"]["route_note"]
    assert by_to["Other"]["length_m"] == pytest.approx(10.0)


def test_validation_errors():
    with pytest.raises(ValidationError):
        drawing_route_cables(plan={"rooms": []})
    with pytest.raises(ValidationError):
        drawing_validate_plan(plan={**SAMPLE_PLAN, "devices": [
            {"id": "Z", "kind": "widget", "room_id": "R1", "x": 1, "y": 1}]})
    with pytest.raises(ValidationError):
        drawing_suggest_layout(room={**OFFICE_ROOM, "use_type": "dungeon"},
                               luminaire_id="led_panel_600x600_36w")
