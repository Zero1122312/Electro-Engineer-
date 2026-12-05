"""Phase 15B1 parametric 3D library tests.

Reference vectors CA-CD live in reference_vectors.json (run by
test_reference_vectors.py); CE (out-of-range rejection) and CF
(plan schema round-trip) are asserted here because the vector
harness only compares successful numeric results.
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
        model3d_geometry(model_id="sofa")


# --- Geometry invariants ---

@pytest.mark.parametrize("model_id", sorted(CATALOG))
def test_volume_is_sum_of_primitives(model_id):
    params = resolve_params(model_id, {})
    built = build_model(model_id, params)
    geo = model_geometry(model_id, params, 0, 0, 0, 0)
    assert geo["volume_m3"] == pytest.approx(
        sum(primitive_volume(p) for p in built["primitives"]))
    assert geo["primitive_count"] <= 24


@pytest.mark.parametrize("model_id", sorted(CATALOG))
def test_mesh_normals_unit_and_faces_match(model_id):
    params = resolve_params(model_id, {})
    built = build_model(model_id, params)
    faces = []
    for prim in built["primitives"]:
        faces.extend(primitive_faces(prim))
    for face in faces:
        nx, ny, nz = face["normal"]
        assert math.sqrt(nx * nx + ny * ny + nz * nz) == pytest.approx(1.0)
        assert len(face["verts"]) == 4
        assert face["material"] in CATALOG[model_id]["materials"]
    geo = model_geometry(model_id, params, 1, 1, 30, 0.5, include_mesh=True)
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
    assert r.values["model_count"] == 5
    ids = {m["id"] for m in r.values["models"]}
    assert ids == {"desk", "office_chair", "bed_double",
                   "panel_surface", "ac_indoor"}
    for m in r.values["models"]:
        assert m["defaults"]["width_m"] > 0
        for slot, palette_id in m["materials"].items():
            assert palette_id in PALETTE
    furn = model3d_catalog(category="furniture")
    assert furn.values["model_count"] == 3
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
