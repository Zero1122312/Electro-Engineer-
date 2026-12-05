"""Full save/reopen round-trip (Phase 15C, WS4).

Builds a project exercising loads, circuits, panels, luminaires, a
floor plan with placed 3D objects (edited dimensions + rotation +
circuit/panel links + a cable-tray run) and BOQ links, then proves:

- Python plan JSON: validate -> serialize -> parse -> validate is
  field-equal and byte-stable on the second pass;
- derived results (plan validation, quantity takeoff / BOQ links)
  are identical before and after reopening;
- the backend SQLite store persists a project + calculation result
  (including the plan payload) and returns it field-equal.
"""

import copy
import json

from calculation_engine import (
    drawing_route_cables,
    drawing_validate_plan,
    quantity_takeoff,
)
from calculation_engine.drawing import _validate_plan

PLAN = {
    "name": "Round-trip office",
    "rooms": [
        {"id": "R1", "name": "Office", "x": 0, "y": 0, "length_m": 6,
         "width_m": 4, "ceiling_height_m": 3.0, "use_type": "office"},
        {"id": "R2", "name": "Meeting", "x": 6, "y": 0, "length_m": 4,
         "width_m": 4, "ceiling_height_m": 3.0, "use_type": "office"},
    ],
    "panels": [
        {"id": "P1", "name": "DB-1", "x": 0.5, "y": 0.5,
         "mounting_height_m": 1.6, "ik_ka": 6, "phases": 3,
         "rotation_deg": 90},
    ],
    "circuits": [
        {"id": "C1", "panel_id": "P1", "name": "Lighting R1",
         "breaker_in_a": 10, "breaker_curve": "B", "phases": 1,
         "pf": 0.95, "cable_size_mm2": 1.5},
        {"id": "C2", "panel_id": "P1", "name": "Sockets R1",
         "breaker_in_a": 16, "phases": 1, "pf": 0.9,
         "cable_size_mm2": 2.5},
        {"id": "C3", "panel_id": "P1", "name": "AC R2",
         "breaker_in_a": 20, "breaker_curve": "C", "phases": 1,
         "pf": 0.85, "cable_size_mm2": 4.0},
    ],
    "devices": [
        {"id": "L1", "kind": "luminaire", "room_id": "R1",
         "circuit_id": "C1", "x": 1.5, "y": 1.0,
         "luminaire_id": "led_panel_600x600_36w", "load_w": 36,
         "rotation_deg": 0},
        {"id": "L2", "kind": "luminaire", "room_id": "R1",
         "circuit_id": "C1", "x": 4.5, "y": 3.0,
         "luminaire_id": "led_panel_600x600_36w", "load_w": 36,
         "rotation_deg": 90},
        {"id": "S1", "kind": "socket", "room_id": "R1",
         "circuit_id": "C2", "x": 5.5, "y": 0.3, "load_w": 500},
        {"id": "D1", "kind": "detector", "room_id": "R1",
         "circuit_id": "C1", "x": 3.0, "y": 2.0,
         "detector_type": "smoke"},
    ],
    "placed_objects": [
        # Desk with edited dimensions and rotation.
        {"id": "O1", "model_id": "desk", "x": 2.0, "y": 1.5,
         "rotation_deg": 45, "label": "Manager desk",
         "params": {"width_m": 1.6, "depth_m": 0.8, "drawers": 2}},
        # Office chair tucked at the desk.
        {"id": "O2", "model_id": "office_chair", "x": 2.0, "y": 0.7,
         "rotation_deg": 180},
        # Surface panel linked to the plan panel P1.
        {"id": "O3", "model_id": "panel_surface", "x": 0.5, "y": 0.5,
         "rotation_deg": 0, "panel_id": "P1",
         "params": {"ways": 24}},
        # AC indoor unit linked to circuit C3, wall-mounted height.
        {"id": "O4", "model_id": "ac_indoor", "x": 8.0, "y": 3.8,
         "rotation_deg": 0, "circuit_id": "C3",
         "mount_height_m": 2.4, "params": {"width_m": 1.0}},
        # Double bed in the meeting room, rotated.
        {"id": "O5", "model_id": "bed_double", "x": 8.0, "y": 1.5,
         "rotation_deg": 90, "params": {"width_m": 1.8}},
    ],
}


def _roundtrip(plan):
    validated = _validate_plan(copy.deepcopy(plan))
    text = json.dumps(validated, ensure_ascii=False, sort_keys=True)
    reopened = _validate_plan(json.loads(text))
    return validated, reopened, text


def test_plan_json_roundtrip_field_equal():
    validated, reopened, _ = _roundtrip(PLAN)
    assert reopened == validated


def test_plan_json_roundtrip_byte_stable():
    _, reopened, text = _roundtrip(PLAN)
    text2 = json.dumps(reopened, ensure_ascii=False, sort_keys=True)
    assert text2 == text


def test_placed_objects_survive_with_edits_and_links():
    _, reopened, _ = _roundtrip(PLAN)
    by_id = {o["id"]: o for o in reopened["placed_objects"]}
    assert by_id["O1"]["params"] == {"width_m": 1.6, "depth_m": 0.8,
                                     "drawers": 2}
    assert by_id["O1"]["rotation_deg"] == 45
    assert by_id["O1"]["label"] == "Manager desk"
    assert by_id["O3"]["panel_id"] == "P1"
    assert by_id["O3"]["params"] == {"ways": 24}
    assert by_id["O4"]["circuit_id"] == "C3"
    assert by_id["O4"]["mount_height_m"] == 2.4
    assert by_id["O5"]["rotation_deg"] == 90
    assert by_id["O5"]["params"] == {"width_m": 1.8}


def test_derived_results_identical_after_reopen():
    validated, reopened, _ = _roundtrip(PLAN)
    before = drawing_validate_plan(plan=validated)
    after = drawing_validate_plan(plan=reopened)
    assert after.values == before.values
    assert after.ok == before.ok

    # BOQ link: plan -> cable routing -> quantity takeoff must give
    # identical quantities from the reopened plan.
    def takeoff(plan):
        route = drawing_route_cables(plan=plan, route_height_m=3.0)
        route_calc = {"calculator": "drawing_route", "ok": True,
                      "title": "Plan route", "inputs": {},
                      "values": route.values}
        panel_calc = {
            "calculator": "panel_design", "ok": True, "title": "DB-1",
            "inputs": {"panel": {"name": "DB-1"}},
            "values": {
                "enclosure_rows": 1, "incoming_device_type": "MCB",
                "incoming_in_a": 40, "incoming_icu_ka": 6,
                "circuits": [
                    {"name": "Lighting R1", "phases": 1,
                     "breaker_in_a": 10, "breaker_curve": "B",
                     "cable_size_mm2": 1.5, "pe_size_mm2": 1.5,
                     "length_m": 99.0},
                ],
            },
        }
        return quantity_takeoff(
            calculations=[panel_calc, route_calc], waste_pct=10)

    takeoff_before = takeoff(validated)
    takeoff_after = takeoff(reopened)
    assert takeoff_after.values == takeoff_before.values


def test_backend_store_project_roundtrip(tmp_path):
    from backend.app.store import ProjectStore

    store = ProjectStore(tmp_path / "roundtrip.db")
    project = store.create_project(
        {"name": "Round-trip office", "client": "Client A",
         "site": "Cairo", "jurisdiction": "EG"})
    validated, _, _ = _roundtrip(PLAN)
    result = drawing_validate_plan(plan=validated).to_dict()
    result["plan"] = validated
    entry = store.add_calculation(project["id"], "Plan validation", result)
    assert entry is not None

    fetched = store.get_project(project["id"])
    assert fetched["name"] == "Round-trip office"
    assert fetched["calculation_count"] == 1

    calcs = store.list_calculations(project["id"])
    assert len(calcs) == 1
    assert calcs[0]["result"] == result
    # The stored plan reopens field-equal through validation.
    assert _validate_plan(calcs[0]["result"]["plan"]) == validated
