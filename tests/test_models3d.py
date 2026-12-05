"""Phase 15B parametric 3D library tests (15B1 core + 15B2 catalog).

Reference vectors CA-CD (15B1) and CG-CT (15B2: collisions, tray
run, new-model geometry) live in reference_vectors.json (run by
test_reference_vectors.py); CE (out-of-range rejection) and CF
(plan schema round-trip) are asserted here because the vector
harness only compares successful numeric results. CG-CL are also
mirrored here with finding-level detail the numeric harness cannot
express.
"""

import json
import math

import pytest

from calculation_engine import (
    ValidationError,
    build_model,
    drawing_export,
    drawing_layer_objects,
    drawing_validate_plan,
    model3d_catalog,
    model3d_collisions,
    model3d_geometry,
    model_geometry,
    resolve_params,
)
from calculation_engine.drawing import _validate_plan
from calculation_engine.export_models3d_dart import TARGET, build_seed_text
from calculation_engine.models3d import (
    CATALOG,
    PALETTE,
    primitive_faces,
    primitive_volume,
)

ROOM = {
    "id": "R1", "name": "Office", "x": 0, "y": 0, "length_m": 6,
    "width_m": 4, "ceiling_height_m": 3.0, "use_type": "office",
}


def _plan(**extra):
    plan = {"name": "15B1", "rooms": [dict(ROOM)]}
    plan.update(extra)
    return plan


TRAY_POINTS = [[0.5, 3.8], [5.5, 3.8], [5.5, 1.0]]

NEW_MODEL_IDS = [
    "dining_chair", "cabinet", "bed_single", "sofa", "dining_table",
    "panel_recessed", "generator", "transformer", "cable_tray",
    "kitchen_counter", "kitchen_wall_cabinet", "fridge", "stove",
    "washing_machine", "basin", "wc", "bathtub", "shower",
    "water_heater", "mirror_cabinet",
]


def _points_for(model_id):
    return TRAY_POINTS if CATALOG[model_id]["mount"] == "run" else None


def _geometry(model_id, **kwargs):
    kwargs.setdefault("points", _points_for(model_id))
    return model3d_geometry(model_id=model_id, **kwargs)


# --- CA-CD parity spot checks (full vectors in reference_vectors.json) ---

def test_ca_desk_defaults():
    r = model3d_geometry(model_id="desk")
    assert r.values["footprint_area_m2"] == pytest.approx(0.72)
    assert r.values["volume_m3"] == pytest.approx(0.036 + 2 * 0.0126)
    assert r.values["face_count"] == 18


def test_cb_desk_rotated_90_corners():
    r = model3d_geometry(model_id="desk", x=2, y=2, rotation_deg=90)
    bbox = r.values["bbox"]
    assert bbox[0] == pytest.approx([1.7, 1.4])
    assert bbox[2] == pytest.approx([2.3, 2.6])
    assert r.values["bbox_w_m"] == pytest.approx(0.6)
    assert r.values["bbox_d_m"] == pytest.approx(1.2)


def test_cc_desk_rotated_45():
    r = model3d_geometry(model_id="desk", rotation_deg=45)
    expected = 1.8 * math.cos(math.radians(45))
    assert r.values["bbox_w_m"] == pytest.approx(expected)
    assert r.values["bbox_d_m"] == pytest.approx(expected)


def test_cd_desk_override_face_delta():
    base = model3d_geometry(model_id="desk")
    over = model3d_geometry(model_id="desk",
                            params={"width_m": 1.6, "drawers": 2})
    assert over.values["footprint_area_m2"] == pytest.approx(0.96)
    assert over.values["face_count"] - base.values["face_count"] == 6
    assert over.values["volume_m3"] == pytest.approx(0.048 + 0.0252 + 0.0648)


# --- CE: out-of-range / unknown params rejected with field names ---

def test_ce_out_of_range_width_names_field():
    with pytest.raises(ValidationError) as exc:
        model3d_geometry(model_id="desk", params={"width_m": 3.00})
    assert exc.value.field == "params.width_m"


@pytest.mark.parametrize("params,field", [
    ({"depth_m": 0.10}, "params.depth_m"),
    ({"height_m": 2.0}, "params.height_m"),
    ({"drawers": 4}, "params.drawers"),
    ({"drawers": 1.5}, "params.drawers"),
    ({"bogus": 1}, "params.bogus"),
])
def test_param_rejection_table(params, field):
    with pytest.raises(ValidationError) as exc:
        resolve_params("desk", params)
    assert exc.value.field == field


def test_enum_rejection_and_presets():
    with pytest.raises(ValidationError) as exc:
        resolve_params("panel_surface", {"ways": 20})
    assert exc.value.field == "params.ways"
    resolved = resolve_params("panel_surface", {"ways": 12})
    assert resolved["width_m"] == 0.40 and resolved["height_m"] == 0.60
    resolved = resolve_params("panel_surface",
                              {"ways": 36, "width_m": 0.70})
    assert resolved["width_m"] == 0.70 and resolved["height_m"] == 1.20
    ac = resolve_params("ac_indoor", {"hp": 3.0})
    assert ac["width_m"] == 1.20 and ac["load_w"] == 2400.0
    ac = resolve_params("ac_indoor", {"hp": 2.25, "load_w": 2000.0})
    assert ac["width_m"] == 1.05 and ac["load_w"] == 2000.0


def test_unknown_model_rejected():
    with pytest.raises(ValidationError):
        model3d_geometry(model_id="bookshelf")


# --- Geometry invariants ---

@pytest.mark.parametrize("model_id", sorted(CATALOG))
def test_volume_is_sum_of_primitives(model_id):
    params = resolve_params(model_id, {})
    built = build_model(model_id, params, points=_points_for(model_id))
    geo = model_geometry(model_id, params, 0, 0, 0, 0,
                         points=_points_for(model_id))
    assert geo["volume_m3"] == pytest.approx(
        sum(primitive_volume(p) for p in built["primitives"]))
    assert geo["primitive_count"] <= 24


@pytest.mark.parametrize("model_id", sorted(CATALOG))
def test_mesh_normals_unit_and_faces_match(model_id):
    params = resolve_params(model_id, {})
    built = build_model(model_id, params, points=_points_for(model_id))
    faces = []
    for prim in built["primitives"]:
        faces.extend(primitive_faces(prim))
    for face in faces:
        nx, ny, nz = face["normal"]
        assert math.sqrt(nx * nx + ny * ny + nz * nz) == pytest.approx(1.0)
        assert len(face["verts"]) == 4
        assert face["material"] in CATALOG[model_id]["materials"]
    geo = model_geometry(model_id, params, 1, 1, 30, 0.5, include_mesh=True,
                         points=_points_for(model_id))
    assert geo["face_count"] == len(faces) == len(geo["mesh"])
    for face in geo["mesh"]:
        nx, ny, nz = face["normal"]
        assert math.sqrt(nx * nx + ny * ny + nz * nz) == pytest.approx(1.0)


def test_footprint_winding_and_area():
    geo = model_geometry("desk", resolve_params("desk", {}), 0, 0, 0, 0)
    pts = geo["footprint"]
    signed = sum(
        pts[i][0] * pts[(i + 1) % len(pts)][1]
        - pts[(i + 1) % len(pts)][0] * pts[i][1]
        for i in range(len(pts)))
    assert signed > 0  # CCW winding
    assert abs(signed) / 2 == pytest.approx(0.72)


def test_chair_footprint_is_octagon_with_catalog_bbox():
    geo = model_geometry("office_chair", resolve_params("office_chair", {}),
                         0, 0, 0, 0)
    assert len(geo["footprint"]) == 8
    assert geo["bbox_w_m"] == pytest.approx(0.65)
    assert geo["bbox_d_m"] == pytest.approx(0.65)
    assert geo["bbox_h_m"] == pytest.approx(1.05)


def test_bed_bbox_height_is_headboard():
    r = model3d_geometry(model_id="bed_double")
    assert r.values["bbox_h_m"] == pytest.approx(1.00)
    assert r.values["z_top_m"] == pytest.approx(1.00)


def test_wall_models_default_mount_heights():
    panel = model3d_geometry(model_id="panel_surface")
    assert panel.values["z_base_m"] == pytest.approx(0.80)
    assert panel.values["z_top_m"] == pytest.approx(1.80)
    ac = model3d_geometry(model_id="ac_indoor")
    assert ac.values["z_base_m"] == pytest.approx(2.40)
    assert ac.values["z_top_m"] == pytest.approx(2.70)
    assert ac.values["load_w"] == pytest.approx(1200.0)


def test_catalog_shape():
    r = model3d_catalog()
    assert r.values["model_count"] == 25
    ids = {m["id"] for m in r.values["models"]}
    assert ids == {
        "desk", "office_chair", "bed_double", "panel_surface", "ac_indoor",
        "dining_chair", "cabinet", "bed_single", "sofa", "dining_table",
        "panel_recessed", "generator", "transformer", "cable_tray",
        "kitchen_counter", "kitchen_wall_cabinet", "fridge", "stove",
        "washing_machine", "basin", "wc", "bathtub", "shower",
        "water_heater", "mirror_cabinet",
    }
    for m in r.values["models"]:
        defaults = m["defaults"]
        if "width_m" in defaults:
            width = defaults["width_m"]
        elif "radius_m" in defaults:
            width = 2 * defaults["radius_m"]
        else:
            width = defaults["width_mm"] / 1000.0
        assert width > 0
        for slot, palette_id in m["materials"].items():
            assert palette_id in PALETTE
    assert model3d_catalog(category="furniture").values["model_count"] == 8
    assert model3d_catalog(category="equipment").values["model_count"] == 6
    assert model3d_catalog(category="kitchen").values["model_count"] == 5
    assert model3d_catalog(category="bathroom").values["model_count"] == 6
    with pytest.raises(ValidationError):
        model3d_catalog(category="plumbing")


# --- CF: plan schema backward/forward compatibility + round-trip ---

def test_cf_old_plan_validates_with_empty_placed():
    validated = _validate_plan(_plan())
    assert validated["placed_objects"] == []
    assert "schema_version" not in validated
    layer_ids = [layer["id"] for layer in validated["layers"]]
    assert "furniture" in layer_ids and "equipment" in layer_ids


def test_cf_new_plan_round_trips_byte_stable():
    plan = _plan(placed_objects=[
        {"id": "obj-1", "model_id": "desk", "x": 2.4, "y": 1.1,
         "rotation_deg": 90, "params": {"width_m": 1.6, "drawers": 2},
         "material_overrides": {"top": "wood_dark"}, "label": "مكتب 2"},
        {"id": "obj-2", "model_id": "ac_indoor", "x": 3.0, "y": 3.89,
         "rotation_deg": 180, "mount_height_m": 2.4, "params": {"hp": 2.25}},
    ])
    once = _validate_plan(plan)
    twice = _validate_plan(json.loads(json.dumps(once)))
    assert json.dumps(once, sort_keys=True) == json.dumps(twice, sort_keys=True)
    assert once["schema_version"] == 2
    # Overrides only are persisted (defaults not baked in).
    assert once["placed_objects"][0]["params"] == {"width_m": 1.6, "drawers": 2}
    exported = drawing_export(plan=once)
    assert exported.values["placed_object_count"] == 2
    assert exported.values["furniture_count"] == 1
    assert exported.values["equipment_count"] == 1


def test_cf_unknown_model_preserved_verbatim():
    plan = _plan(placed_objects=[
        {"id": "obj-9", "model_id": "future_sofa", "source": "gltf",
         "x": 1, "y": 1, "asset_ref": "sofa.glb", "bbox": {"w": 2, "d": 1, "h": 1}},
    ])
    validated = _validate_plan(plan)
    assert validated["placed_objects"][0]["asset_ref"] == "sofa.glb"
    assert validated["placed_objects"][0]["source"] == "gltf"


def test_placed_object_validation_errors():
    with pytest.raises(ValidationError) as exc:
        _validate_plan(_plan(placed_objects=[
            {"id": "o1", "model_id": "desk", "x": 1, "y": 1,
             "params": {"width_m": 9}}]))
    assert exc.value.field == "plan.placed_objects[0].params.width_m"
    with pytest.raises(ValidationError):
        _validate_plan(_plan(placed_objects=[
            {"id": "o1", "model_id": "desk", "x": 1, "y": 1},
            {"id": "o1", "model_id": "desk", "x": 2, "y": 2}]))
    with pytest.raises(ValidationError) as exc:
        _validate_plan(_plan(placed_objects=[
            {"id": "o1", "model_id": "ac_indoor", "x": 1, "y": 1,
             "circuit_id": "nope"}]))
    assert exc.value.field == "plan.placed_objects[0].circuit_id"
    with pytest.raises(ValidationError):
        _validate_plan(_plan(placed_objects=[
            {"id": "o1", "model_id": "desk", "x": 1, "y": 1,
             "material_overrides": {"body": "neon"}}]))


def test_layer_objects_counts_placed():
    plan = _plan(placed_objects=[
        {"id": "obj-1", "model_id": "desk", "x": 2, "y": 2},
        {"id": "obj-2", "model_id": "bed_double", "x": 3, "y": 2},
        {"id": "obj-3", "model_id": "panel_surface", "x": 1, "y": 3.9},
    ])
    furn = drawing_layer_objects(plan=plan, layer_id="furniture")
    assert furn.values["object_ids"] == ["obj-1", "obj-2"]
    equip = drawing_layer_objects(plan=plan, layer_id="equipment")
    assert equip.values["object_ids"] == ["obj-3"]


def test_validate_plan_carries_caveat_issue():
    plan = _plan(placed_objects=[
        {"id": "obj-1", "model_id": "desk", "x": 2, "y": 2}])
    result = drawing_validate_plan(plan=plan)
    codes = [i["code"] for i in result.values["issues"]]
    assert "model3d_layout_only" in codes
    clean = drawing_validate_plan(plan=_plan())
    assert "model3d_layout_only" not in [
        i["code"] for i in clean.values["issues"]]


def test_dart_seed_parity():
    assert TARGET.exists(), "run python -m calculation_engine.export_models3d_dart"
    assert TARGET.read_text(encoding="utf-8") == build_seed_text()


# --- Phase 15B2: new catalog models --------------------------------------

@pytest.mark.parametrize("model_id", NEW_MODEL_IDS)
def test_new_model_defaults_geometry(model_id):
    r = _geometry(model_id)
    v = r.values
    assert v["footprint_area_m2"] > 0
    assert v["volume_m3"] > 0
    assert v["face_count"] > 0
    assert v["primitive_count"] <= 24
    assert v["z_top_m"] > v["z_base_m"]
    params = resolve_params(model_id, {})
    if "width_m" in params:
        assert v["bbox_w_m"] == pytest.approx(params["width_m"])
        assert v["bbox_d_m"] == pytest.approx(params["depth_m"])
        assert v["footprint_area_m2"] == pytest.approx(
            params["width_m"] * params["depth_m"])
    elif model_id == "water_heater":
        assert v["bbox_w_m"] == pytest.approx(2 * params["radius_m"])
        assert v["bbox_d_m"] == pytest.approx(2 * params["radius_m"])
        assert v["footprint_area_m2"] == pytest.approx(
            2 * math.sqrt(2) * params["radius_m"] ** 2)
        assert v["z_base_m"] == pytest.approx(1.52)  # pipe stubs below body


@pytest.mark.parametrize("model_id,params,field", [
    ("dining_chair", {"width_m": 0.60}, "params.width_m"),
    ("cabinet", {"doors": 5}, "params.doors"),
    ("bed_single", {"headboard_h": 1.50}, "params.headboard_h"),
    ("sofa", {"seats": 5}, "params.seats"),
    ("sofa", {"seat_h": 0.60}, "params.seat_h"),
    ("dining_table", {"height_m": 0.90}, "params.height_m"),
    ("panel_recessed", {"ways": 20}, "params.ways"),
    ("panel_recessed", {"depth_m": 0.05}, "params.depth_m"),
    ("generator", {"kva": 600}, "params.kva"),
    ("generator", {"canopy": 2}, "params.canopy"),
    ("transformer", {"kva": 50}, "params.kva"),
    ("transformer", {"fins": -1}, "params.fins"),
    ("cable_tray", {"width_mm": 250}, "params.width_mm"),
    ("cable_tray", {"tray_type": 2}, "params.tray_type"),
    ("kitchen_counter", {"sink": 2}, "params.sink"),
    ("kitchen_counter", {"depth_m": 0.70}, "params.depth_m"),
    ("kitchen_wall_cabinet", {"doors": 1}, "params.doors"),
    ("fridge", {"load_w": 300}, "params.load_w"),
    ("stove", {"burners": 6}, "params.burners"),
    ("washing_machine", {"load_w": 100}, "params.load_w"),
    ("basin", {"vanity": 2}, "params.vanity"),
    ("wc", {"width_m": 0.50}, "params.width_m"),
    ("bathtub", {"side": 2}, "params.side"),
    ("shower", {"glass": 2}, "params.glass"),
    ("water_heater", {"radius_m": 0.30}, "params.radius_m"),
    ("water_heater", {"load_w": 1800}, "params.load_w"),
    ("mirror_cabinet", {"depth_m": 0.20}, "params.depth_m"),
])
def test_new_model_param_rejection(model_id, params, field):
    with pytest.raises(ValidationError) as exc:
        resolve_params(model_id, params)
    assert exc.value.field == field


def test_panel_recessed_ways_preset():
    resolved = resolve_params("panel_recessed", {"ways": 12})
    assert resolved["width_m"] == 0.40 and resolved["height_m"] == 0.60
    resolved = resolve_params("panel_recessed", {"ways": 36, "height_m": 1.40})
    assert resolved["width_m"] == 0.80 and resolved["height_m"] == 1.40


def test_generator_transformer_bands_and_boq():
    assert resolve_params("generator", {"kva": 50})["width_m"] == 1.80
    assert resolve_params("generator", {"kva": 51})["width_m"] == 2.20
    assert resolve_params("generator", {"kva": 300})["width_m"] == 2.80
    assert resolve_params("generator", {"kva": 400})["width_m"] == 3.40
    kept = resolve_params("generator", {"kva": 400, "width_m": 3.0})
    assert kept["width_m"] == 3.0 and kept["depth_m"] == 1.40
    assert resolve_params("transformer", {"kva": 250})["width_m"] == 1.40
    assert resolve_params("transformer", {"kva": 2000})["height_m"] == 2.20
    gen = model3d_geometry(model_id="generator", params={"kva": 400})
    assert gen.values["boq_code"] == "GEN-400"
    tr = model3d_geometry(model_id="transformer", params={"kva": 1000})
    assert tr.values["boq_code"] == "TR-1000"
    assert tr.values["bbox_w_m"] == pytest.approx(2.20)
    heater = model3d_geometry(model_id="water_heater",
                              params={"load_w": 2000})
    assert heater.values["boq_code"] == "ELEC-HEATER-2000"
    tray = model3d_geometry(model_id="cable_tray",
                            params={"width_mm": 450}, points=TRAY_POINTS)
    assert tray.values["boq_code"] == "TRAY-450"
    assert model3d_geometry(model_id="fridge").values["boq_code"] == \
        "ELEC-APP-FRIDGE"
    assert model3d_geometry(model_id="washing_machine").values["load_w"] == \
        pytest.approx(500.0)
    assert model3d_geometry(model_id="desk").values["boq_code"] is None


def test_new_wall_models_default_mount_heights():
    assert _geometry("kitchen_wall_cabinet").values["z_base_m"] == \
        pytest.approx(1.50)
    assert _geometry("mirror_cabinet").values["z_top_m"] == pytest.approx(1.90)
    assert _geometry("panel_recessed").values["z_base_m"] == pytest.approx(0.80)


def test_kitchen_bathroom_layer_assignment():
    plan = _plan(placed_objects=[
        {"id": "k1", "model_id": "kitchen_counter", "x": 3, "y": 3.7},
        {"id": "k2", "model_id": "fridge", "x": 1, "y": 3.6},
        {"id": "b1", "model_id": "wc", "x": 5.5, "y": 0.4},
        {"id": "b2", "model_id": "water_heater", "x": 5.7, "y": 3.7},
    ])
    furn = drawing_layer_objects(plan=plan, layer_id="furniture")
    assert furn.values["object_ids"] == ["k1", "b1"]
    equip = drawing_layer_objects(plan=plan, layer_id="equipment")
    assert equip.values["object_ids"] == ["k2", "b2"]


# --- Phase 15B2: cable-tray runs ------------------------------------------

def test_tray_run_geometry_cl():
    r = model3d_geometry(model_id="cable_tray", points=TRAY_POINTS)
    v = r.values
    assert v["length_m"] == pytest.approx(7.8)
    # Miter joins + square caps: buffered area == length x width
    # exactly (outer miter gain cancels the inner corner overlap).
    assert v["footprint_area_m2"] == pytest.approx(2.34)
    assert v["bbox_w_m"] == pytest.approx(5.15)
    assert v["bbox_d_m"] == pytest.approx(2.95)
    assert v["volume_m3"] == pytest.approx(0.117)
    assert v["face_count"] == 12 and v["primitive_count"] == 2
    assert v["z_base_m"] == pytest.approx(2.6)
    assert v["z_top_m"] == pytest.approx(2.65)


def test_tray_ladder_rails_and_mesh():
    r = model3d_geometry(model_id="cable_tray", params={"tray_type": 1},
                         points=TRAY_POINTS, include_mesh=True)
    assert r.values["volume_m3"] == pytest.approx(0.1326)
    assert r.values["primitive_count"] == 6  # 2 trays + 4 rails
    assert r.values["face_count"] == 36
    assert r.values["z_top_m"] == pytest.approx(2.7)
    assert len(r.values["mesh"]) == 36
    for face in r.values["mesh"]:
        nx, ny, nz = face["normal"]
        assert math.sqrt(nx * nx + ny * ny + nz * nz) == pytest.approx(1.0)


def test_tray_area_identity_45_degree_bend():
    pts = [[0, 0], [3, 0],
           [3 + 2 * math.cos(math.radians(45)),
            2 * math.sin(math.radians(45))]]
    r = model3d_geometry(model_id="cable_tray", points=pts)
    assert r.values["length_m"] == pytest.approx(5.0)
    assert r.values["footprint_area_m2"] == pytest.approx(1.5)


def test_tray_width_scales_area():
    r = model3d_geometry(model_id="cable_tray", params={"width_mm": 600},
                         points=[[0, 0], [4, 0]])
    assert r.values["length_m"] == pytest.approx(4.0)
    assert r.values["footprint_area_m2"] == pytest.approx(2.4)


def test_tray_points_validation():
    with pytest.raises(ValidationError) as exc:
        model3d_geometry(model_id="cable_tray")
    assert exc.value.field == "points"
    with pytest.raises(ValidationError):
        model3d_geometry(model_id="cable_tray", points=[[0, 0]])
    with pytest.raises(ValidationError) as exc:
        model3d_geometry(model_id="cable_tray",
                         points=[[0, 0], [0, 0], [1, 1]])
    assert exc.value.field == "points[1]"
    with pytest.raises(ValidationError) as exc:
        model3d_geometry(model_id="desk", points=[[0, 0], [1, 1]])
    assert exc.value.field == "points"


def test_placed_tray_validation_in_plan():
    ok = _validate_plan(_plan(placed_objects=[
        {"id": "t1", "model_id": "cable_tray", "points": TRAY_POINTS}]))
    assert ok["placed_objects"][0]["points"] == TRAY_POINTS
    assert ok["placed_objects"][0]["mount_height_m"] == pytest.approx(2.6)
    with pytest.raises(ValidationError) as exc:
        _validate_plan(_plan(placed_objects=[
            {"id": "t1", "model_id": "cable_tray", "x": 1, "y": 1}]))
    assert exc.value.field == "plan.placed_objects[0].points"
    with pytest.raises(ValidationError) as exc:
        _validate_plan(_plan(placed_objects=[
            {"id": "d1", "model_id": "desk", "x": 1, "y": 1,
             "points": [[0, 0], [1, 1]]}]))
    assert exc.value.field == "plan.placed_objects[0].points"
    with pytest.raises(ValidationError) as exc:
        _validate_plan(_plan(placed_objects=[
            {"id": "t1", "model_id": "cable_tray",
             "points": [[0, 0], [1, 0], [1, 0]]}]))
    assert exc.value.field == "plan.placed_objects[0].points[2]"


# --- Phase 15B2: collisions (vectors CG-CK mirrored with detail) ----------

def _collisions(objs, room=None, **extra):
    plan = _plan(placed_objects=objs)
    if room is not None:
        plan["rooms"] = [room]
    plan.update(extra)
    return model3d_collisions(plan=plan)


def _kinds(result):
    return [f["kind"] for f in result.values["findings"]]


def test_cg_two_desks_overlap():
    r = _collisions([
        {"id": "d1", "model_id": "desk", "x": 2, "y": 2},
        {"id": "d2", "model_id": "desk", "x": 2.9, "y": 2}])
    assert r.values["finding_count"] == 1
    finding = r.values["findings"][0]
    assert finding["kind"] == "overlap" and finding["severity"] == "hard"
    assert (finding["a_id"], finding["b_id"]) == ("d1", "d2")
    assert finding["overlap_m2"] == pytest.approx(0.18)
    assert finding["message_key"] == "model3d.overlap"


def test_ch_desks_touching_no_finding():
    r = _collisions([
        {"id": "d1", "model_id": "desk", "x": 2, "y": 2},
        {"id": "d2", "model_id": "desk", "x": 3.2, "y": 2}])
    assert r.values["finding_count"] == 0


def test_ci_rotated_desk_wall_clearance():
    y = 0.03 + 0.9 * math.cos(math.radians(45))
    r = _collisions([{"id": "d1", "model_id": "desk", "x": 3, "y": y,
                      "rotation_deg": 45}])
    assert _kinds(r) == ["wall_clearance"]
    assert r.values["findings"][0]["clearance_m"] == pytest.approx(0.03)


def test_cj_ac_ceiling_exceed():
    room = dict(ROOM)
    room["ceiling_height_m"] = 2.6
    r = _collisions([{"id": "ac1", "model_id": "ac_indoor", "x": 3, "y": 3.89,
                      "rotation_deg": 180, "mount_height_m": 2.4}], room=room)
    assert _kinds(r) == ["ceiling_exceed"]
    finding = r.values["findings"][0]
    assert finding["severity"] == "hard"
    assert finding["clearance_m"] == pytest.approx(0.10)


def test_ck_chair_under_desk_overlap():
    r = _collisions([
        {"id": "d1", "model_id": "desk", "x": 3, "y": 2},
        {"id": "c1", "model_id": "dining_chair", "x": 3, "y": 2}])
    assert _kinds(r) == ["overlap"]
    assert r.values["max_overlap_m2"] == pytest.approx(0.225)


def test_overlap_area_threshold():
    under = _collisions([
        {"id": "d1", "model_id": "desk", "x": 2, "y": 2},
        {"id": "d2", "model_id": "desk", "x": 3.195, "y": 2}])  # 0.003 m²
    assert "overlap" not in _kinds(under)
    over = _collisions([
        {"id": "d1", "model_id": "desk", "x": 2, "y": 2},
        {"id": "d2", "model_id": "desk", "x": 3.18, "y": 2}])  # 0.012 m²
    assert "overlap" in _kinds(over)


def test_rotated_overlap_clip_cases():
    hit = _collisions([
        {"id": "d1", "model_id": "desk", "x": 3, "y": 2},
        {"id": "d2", "model_id": "desk", "x": 3.9, "y": 2,
         "rotation_deg": 45}])
    assert "overlap" in _kinds(hit)
    assert 0.01 < hit.values["max_overlap_m2"] < 0.72
    miss = _collisions([
        {"id": "d1", "model_id": "desk", "x": 3, "y": 2},
        {"id": "d2", "model_id": "desk", "x": 4.6, "y": 2,
         "rotation_deg": 45}])
    assert miss.values["finding_count"] == 0


def test_z_separation_no_overlap():
    panel_desk = _collisions([
        {"id": "d1", "model_id": "desk", "x": 3, "y": 3.7},
        {"id": "p1", "model_id": "panel_surface", "x": 3, "y": 3.9,
         "rotation_deg": 180, "mount_height_m": 0.8}])
    assert panel_desk.values["finding_count"] == 0
    touching_z = _collisions([
        {"id": "d1", "model_id": "desk", "x": 3, "y": 3.7},
        {"id": "p1", "model_id": "panel_surface", "x": 3, "y": 3.9,
         "rotation_deg": 180, "mount_height_m": 0.75}])
    assert "overlap" not in _kinds(touching_z)
    kitchen = _collisions([
        {"id": "k1", "model_id": "kitchen_counter", "x": 3, "y": 3.7,
         "rotation_deg": 180},
        {"id": "k2", "model_id": "kitchen_wall_cabinet", "x": 3, "y": 3.825,
         "rotation_deg": 180, "mount_height_m": 1.5}])
    assert kitchen.values["finding_count"] == 0


def test_wall_clearance_flush_gap_and_wide():
    flush = _collisions([{"id": "d1", "model_id": "desk", "x": 3, "y": 0.3}])
    assert flush.values["finding_count"] == 0
    gap = _collisions([{"id": "d1", "model_id": "desk", "x": 3, "y": 0.33}])
    assert _kinds(gap) == ["wall_clearance"]
    assert gap.values["findings"][0]["clearance_m"] == pytest.approx(0.03)
    wide = _collisions([{"id": "d1", "model_id": "desk", "x": 3, "y": 0.36}])
    assert wide.values["finding_count"] == 0


def test_outside_room_excursion():
    r = _collisions([{"id": "d1", "model_id": "desk", "x": 5.8, "y": 2}])
    assert _kinds(r) == ["outside_room"]
    assert r.values["findings"][0]["clearance_m"] == pytest.approx(0.4)


def test_wall_mount_off_and_flush():
    off = _collisions([{"id": "ac1", "model_id": "ac_indoor", "x": 3, "y": 2}])
    assert _kinds(off) == ["wall_mount_off"]
    assert off.values["findings"][0]["clearance_m"] == pytest.approx(1.89)
    flush = _collisions([{"id": "ac1", "model_id": "ac_indoor", "x": 3,
                          "y": 3.89, "rotation_deg": 180}])
    assert flush.values["finding_count"] == 0


def test_door_swing_hit_miss_and_height_gate():
    room = dict(ROOM)
    room["openings"] = [{"wall": "south", "offset_m": 1.0, "width_m": 0.9,
                         "kind": "door", "hinge": "start", "swing_deg": 90}]
    hit = _collisions([{"id": "d1", "model_id": "desk", "x": 1.45, "y": 0.45}],
                      room=room)
    assert _kinds(hit) == ["door_swing"]
    assert hit.values["findings"][0]["b_id"] == "R1:opening0"
    assert hit.values["findings"][0]["overlap_m2"] > 0
    miss = _collisions([{"id": "d1", "model_id": "desk", "x": 4, "y": 2}],
                       room=room)
    assert miss.values["finding_count"] == 0
    above = _collisions([{"id": "ac1", "model_id": "ac_indoor", "x": 1.45,
                          "y": 0.11, "mount_height_m": 2.4}], room=room)
    assert "door_swing" not in _kinds(above)


def test_ceiling_exceed_floor_model():
    room = dict(ROOM)
    room["ceiling_height_m"] = 2.5
    r = _collisions([{"id": "c1", "model_id": "cabinet", "x": 3, "y": 2,
                      "params": {"height_m": 2.6}}], room=room)
    assert _kinds(r) == ["ceiling_exceed"]
    assert r.values["findings"][0]["clearance_m"] == pytest.approx(0.1)


def test_tray_wall_cross_and_termination():
    wall = [{"id": "W1", "x1": 3, "y1": 0, "x2": 3, "y2": 4,
             "height_m": 3.0}]
    cross = _collisions(
        [{"id": "t1", "model_id": "cable_tray", "points": [[1, 2], [5, 2]],
          "mount_height_m": 2.6}], walls=wall)
    assert _kinds(cross) == ["tray_wall_cross"]
    assert cross.values["findings"][0]["b_id"] == "W1"
    assert cross.values["findings"][0]["clearance_m"] == pytest.approx(0.4)
    ends = _collisions(
        [{"id": "t1", "model_id": "cable_tray", "points": [[1, 2], [3, 2]],
          "mount_height_m": 2.6}], walls=wall)
    assert ends.values["finding_count"] == 0
    room = dict(ROOM)
    room["ceiling_height_m"] = 3.5
    above = _collisions(
        [{"id": "t1", "model_id": "cable_tray", "points": [[1, 2], [5, 2]],
          "mount_height_m": 3.2}], room=room, walls=wall)
    assert above.values["finding_count"] == 0


def test_tray_z_gating_over_desk_and_into_ac():
    over_desk = _collisions([
        {"id": "d1", "model_id": "desk", "x": 3, "y": 2},
        {"id": "t1", "model_id": "cable_tray", "points": [[1, 2], [5, 2]],
         "mount_height_m": 2.6}])
    assert over_desk.values["finding_count"] == 0
    into_ac = _collisions([
        {"id": "ac1", "model_id": "ac_indoor", "x": 3, "y": 3.89,
         "rotation_deg": 180, "mount_height_m": 2.4},
        {"id": "t1", "model_id": "cable_tray",
         "points": [[1, 3.9], [5, 3.9]], "mount_height_m": 2.6}])
    assert _kinds(into_ac) == ["overlap"]
    assert into_ac.values["max_overlap_m2"] == pytest.approx(0.198)


def test_collisions_skip_unknown_objects():
    r = _collisions([
        {"id": "g1", "model_id": "future_sofa", "source": "gltf",
         "x": 1, "y": 1, "asset_ref": "sofa.glb"},
        {"id": "d1", "model_id": "desk", "x": 3, "y": 2}])
    assert r.values["object_count"] == 1
    assert r.values["skipped_count"] == 1
    assert r.values["finding_count"] == 0


def test_validate_plan_merges_collision_warnings():
    plan = _plan(placed_objects=[
        {"id": "d1", "model_id": "desk", "x": 2, "y": 2},
        {"id": "d2", "model_id": "desk", "x": 2.9, "y": 2}])
    result = drawing_validate_plan(plan=plan)
    codes = [i["code"] for i in result.values["issues"]]
    assert "model3d_overlap" in codes
    assert "model3d_layout_only" in codes
    assert result.ok  # collisions are warnings, never blocking
    overlap_issue = next(i for i in result.values["issues"]
                         if i["code"] == "model3d_overlap")
    assert overlap_issue["severity"] == "warning"
    assert overlap_issue["object_id"] == "d1"
    assert overlap_issue["other_id"] == "d2"
    clean = drawing_validate_plan(plan=_plan(placed_objects=[
        {"id": "d1", "model_id": "desk", "x": 3, "y": 2}]))
    clean_codes = [i["code"] for i in clean.values["issues"]]
    assert not [c for c in clean_codes
                if c.startswith("model3d_") and c != "model3d_layout_only"]


def test_collisions_api_endpoint_and_dispatch():
    pytest.importorskip("fastapi")
    from fastapi.testclient import TestClient

    from backend.app.main import app

    client = TestClient(app)
    inputs = {"plan": _plan(placed_objects=[
        {"id": "d1", "model_id": "desk", "x": 2, "y": 2},
        {"id": "d2", "model_id": "desk", "x": 2.9, "y": 2}])}
    r = client.post("/drawing/models3d/collisions", json={"inputs": inputs})
    assert r.status_code == 200
    assert r.json()["values"]["max_overlap_m2"] == pytest.approx(0.18)
    r = client.post("/calculations/run", json={
        "calculator": "model3d_collisions", "inputs": inputs})
    assert r.status_code == 200
    assert r.json()["values"]["finding_count"] == 1
    r = client.post("/drawing/models3d/geometry", json={"inputs": {
        "model_id": "cable_tray", "points": TRAY_POINTS}})
    assert r.status_code == 200
    assert r.json()["values"]["length_m"] == pytest.approx(7.8)
