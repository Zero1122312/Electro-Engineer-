"""Phase 9 Drawing Studio API tests (FastAPI TestClient)."""

import pytest

fastapi = pytest.importorskip("fastapi")
from fastapi.testclient import TestClient  # noqa: E402

from backend.app.main import app  # noqa: E402
from tests.test_drawing import FAIL_PLAN, OFFICE_ROOM, PASS_PLAN, SAMPLE_PLAN  # noqa: E402

client = TestClient(app)


def test_health_engine_version():
    body = client.get("/health").json()
    assert body["engine_version"] == "1.16.0"


def test_suggest_layout_endpoint():
    r = client.post("/drawing/suggest-layout", json={"inputs": {
        "room": OFFICE_ROOM, "luminaire_id": "led_panel_600x600_36w"}})
    assert r.status_code == 200
    values = r.json()["values"]
    assert values["luminaire_count"] == 8
    assert values["detector_count"] == 2
    assert len(values["devices"]) == 10


def test_route_and_validate_endpoints():
    r = client.post("/drawing/route", json={"inputs": {
        "plan": SAMPLE_PLAN, "route_height_m": 3.0}})
    assert r.status_code == 200
    assert r.json()["values"]["total_length_m"] == pytest.approx(16.2)

    r = client.post("/drawing/validate", json={"inputs": {"plan": PASS_PLAN}})
    assert r.status_code == 200
    assert r.json()["ok"] is True

    r = client.post("/drawing/validate", json={"inputs": {"plan": FAIL_PLAN}})
    assert r.status_code == 200
    assert r.json()["ok"] is False
    assert r.json()["values"]["error_count"] == 4


def test_export_endpoints():
    r = client.post("/drawing/export", json={"inputs": {"plan": SAMPLE_PLAN}})
    assert r.status_code == 200
    values = r.json()["values"]
    assert values["dxf_entity_count"] == 36
    assert values["wall_count"] == 4
    assert values["svg"].startswith("<svg")

    r = client.post("/drawing/export/svg", json={"inputs": {"plan": SAMPLE_PLAN}})
    assert r.status_code == 200
    assert r.headers["content-type"].startswith("image/svg+xml")
    assert "<svg" in r.text

    r = client.post("/drawing/export/dxf", json={"inputs": {"plan": SAMPLE_PLAN}})
    assert r.status_code == 200
    assert "ENTITIES" in r.text and "E-LITE" in r.text and "A-WALL" in r.text


def test_calculations_dispatch_drawing_ids():
    r = client.post("/calculations/run", json={
        "calculator": "drawing_route",
        "inputs": {"plan": SAMPLE_PLAN, "route_height_m": 3.0}})
    assert r.status_code == 200
    assert r.json()["values"]["total_bends"] == 5


CAD_PLAN = {
    "name": "CAD",
    "rooms": [dict(OFFICE_ROOM, openings=[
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


def test_cad_snap_and_dimension_endpoints():
    r = client.post("/drawing/snap", json={"inputs": {
        "x": 6.1, "y": 4.05, "plan": {"rooms": [OFFICE_ROOM]},
        "grid_m": 0.25, "tolerance_m": 0.3}})
    assert r.status_code == 200
    values = r.json()["values"]
    assert values["snap_type"] == "endpoint" and values["target_id"] == "R1"
    assert values["distance_m"] == pytest.approx(0.1118033989, rel=1e-6)

    r = client.post("/drawing/dimension", json={"inputs": {
        "dimension": {"id": "DM1", "kind": "aligned",
                      "x1": 0, "y1": 0, "x2": 3, "y2": 4}}})
    assert r.status_code == 200
    assert r.json()["values"]["value_m"] == 5
    assert r.json()["values"]["text"] == "5.00"


def test_cad_wall_and_layer_endpoints():
    walls = [
        {"id": "W1", "x1": 0, "y1": 0, "x2": 6, "y2": 0},
        {"id": "W2", "x1": 6, "y1": 0, "x2": 6, "y2": 4},
        {"id": "W3", "x1": 6, "y1": 4, "x2": 0, "y2": 4},
        {"id": "W4", "x1": 0, "y1": 4, "x2": 0, "y2": 0},
    ]
    r = client.post("/drawing/close-walls", json={"inputs": {"walls": walls}})
    assert r.status_code == 200
    assert r.json()["values"]["closed"] is True
    assert r.json()["values"]["area_m2"] == 24

    r = client.post("/drawing/room-walls", json={"inputs": {
        "room": OFFICE_ROOM, "thickness_m": 0.2}})
    assert r.status_code == 200
    assert r.json()["values"]["wall_count"] == 4
    assert r.json()["values"]["total_length_m"] == 20

    r = client.post("/drawing/layer-objects", json={"inputs": {
        "plan": SAMPLE_PLAN, "layer_id": "lighting"}})
    assert r.status_code == 200
    assert r.json()["values"]["object_count"] == 2
    assert r.json()["values"]["object_ids"] == ["L1", "L2"]

    r = client.post("/drawing/layer-objects", json={"inputs": {
        "plan": SAMPLE_PLAN, "layer_id": "nope"}})
    assert r.status_code == 422
    assert r.json()["detail"]["field"] == "layer_id"


def test_cad_transform_endpoint_and_dispatch():
    r = client.post("/drawing/transform", json={"inputs": {
        "op": "array", "x": 1, "y": 1, "rows": 2, "cols": 3,
        "dx_m": 2, "dy_m": 1.5}})
    assert r.status_code == 200
    values = r.json()["values"]
    assert values["count"] == 6 and values["last_x"] == 5

    for calculator, inputs, key, expected in (
        ("drawing_snap_point",
         {"x": 2.13, "y": 1.87, "plan": {"rooms": [OFFICE_ROOM]}},
         "snap_type", "grid"),
        ("drawing_dimension_value",
         {"dimension": {"id": "DM1", "kind": "linear", "axis": "x",
                        "x1": 1, "y1": 1, "x2": 4, "y2": 3}},
         "value_m", 3),
        ("drawing_close_walls",
         {"walls": [{"id": "W1", "x1": 0, "y1": 0, "x2": 6, "y2": 0}]},
         "closed", False),
        ("drawing_room_walls", {"room": OFFICE_ROOM}, "wall_count", 4),
        ("drawing_layer_objects",
         {"plan": SAMPLE_PLAN, "layer_id": "power"}, "object_count", 2),
        ("drawing_transform",
         {"op": "mirror", "x": 3, "y": 1, "axis": "vertical", "at": 1},
         "x", -1),
    ):
        r = client.post("/calculations/run", json={
            "calculator": calculator, "inputs": inputs})
        assert r.status_code == 200, calculator
        assert r.json()["values"][key] == expected, calculator
        assert r.json()["engine_version"] == "1.16.0"


def test_cad_export_import_round_trip_endpoints():
    r = client.post("/drawing/export", json={"inputs": {"plan": CAD_PLAN}})
    assert r.status_code == 200
    values = r.json()["values"]
    assert values["dxf_entity_count"] == 36
    assert values["wall_count"] == 4 and values["opening_count"] == 2
    assert values["dimension_count"] == 1 and values["label_count"] == 1

    r = client.post("/drawing/import-dxf", json={"inputs": {
        "dxf_text": values["dxf"]}})
    assert r.status_code == 200
    imported = r.json()["values"]
    assert imported["wall_count"] == 4
    assert imported["dimension_count"] == 1
    assert imported["opening_count"] == 2
    assert imported["arc_count"] == 1


def test_validation_surfaces_422():
    r = client.post("/drawing/route", json={"inputs": {"plan": {"rooms": []}}})
    assert r.status_code == 422
    assert r.json()["detail"]["field"] == "plan.rooms"


def test_models3d_endpoints_and_dispatch():
    r = client.post("/drawing/models3d/geometry", json={"inputs": {
        "model_id": "desk", "params": {"width_m": 1.6, "drawers": 2}}})
    assert r.status_code == 200
    values = r.json()["values"]
    assert values["footprint_area_m2"] == 0.96
    assert values["face_count"] == 24

    r = client.post("/drawing/models3d/catalog", json={"inputs": {}})
    assert r.status_code == 200
    assert r.json()["values"]["model_count"] == 25

    r = client.post("/calculations/run", json={
        "calculator": "model3d_geometry",
        "inputs": {"model_id": "ac_indoor", "params": {"hp": 3.0}}})
    assert r.status_code == 200
    assert r.json()["values"]["load_w"] == 2400.0

    r = client.post("/drawing/models3d/geometry", json={"inputs": {
        "model_id": "desk", "params": {"width_m": 3.0}}})
    assert r.status_code == 422
    assert r.json()["detail"]["field"] == "params.width_m"
