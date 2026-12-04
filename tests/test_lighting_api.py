"""Phase 3 lighting API tests. Skipped cleanly when FastAPI is absent."""

import uuid

import pytest

pytest.importorskip("fastapi")
pytest.importorskip("httpx")

from fastapi.testclient import TestClient  # noqa: E402

from backend.app.main import app  # noqa: E402

client = TestClient(app)

PANEL_ID = "led_panel_600x600_36w"

CUSTOM_PAYLOAD = {
    "name_en": "API test panel",
    "name_ar": "لوح اختبار",
    "luminaire_type": "panel",
    "lumens": 3600,
    "watts": 36,
    "distribution": "cosine",
}

# Reference vector case I (calculation_engine/reference_vectors.json):
# hand-computed expected average 75.39819884476859 lux.
CASE_I_INPUTS = {
    "length_m": 4,
    "width_m": 2,
    "ceiling_height_m": 2.8,
    "working_plane_height_m": 0.8,
    "luminaire": {
        "id": "custom-test",
        "name_en": "Test luminaire",
        "lumens": 1000,
        "watts": 10,
        "intensity_table": [
            {"angle_deg": 0, "cd_per_klm": 300},
            {"angle_deg": 30, "cd_per_klm": 260},
            {"angle_deg": 60, "cd_per_klm": 120},
            {"angle_deg": 90, "cd_per_klm": 0},
        ],
    },
    "rows": 1,
    "cols": 2,
    "maintenance_factor": 1.0,
    "include_indirect": False,
    "grid_nx": 4,
    "grid_ny": 2,
    "wall_margin_m": 0,
}


def _unique_custom_id() -> str:
    return f"custom-api-{uuid.uuid4().hex[:8]}"


def _create_custom(**overrides) -> dict:
    payload = {"id": _unique_custom_id(), **CUSTOM_PAYLOAD, **overrides}
    resp = client.post("/lighting/luminaires", json=payload)
    assert resp.status_code == 201, resp.text
    return resp.json()


def test_list_luminaires_includes_seeds_with_photometry():
    resp = client.get("/lighting/luminaires")
    assert resp.status_code == 200
    luminaires = resp.json()
    assert len(luminaires) >= 13
    panel = next(lum for lum in luminaires if lum["id"] == PANEL_ID)
    assert panel["custom"] is False
    assert panel["verification_status"] == "typical_photometry"
    assert panel["intensity_table"]
    assert panel["intensity_table"][0]["angle_deg"] == 0
    assert panel["efficacy_lm_per_w"] == pytest.approx(100.0)


def test_list_luminaires_filters():
    panels = client.get(
        "/lighting/luminaires", params={"luminaire_type": "panel"}
    ).json()
    assert panels and all(lum["luminaire_type"] == "panel" for lum in panels)
    seeds = client.get(
        "/lighting/luminaires", params={"custom": "false"}
    ).json()
    assert seeds and all(lum["custom"] is False for lum in seeds)


def test_get_luminaire_and_404():
    resp = client.get(f"/lighting/luminaires/{PANEL_ID}")
    assert resp.status_code == 200
    assert resp.json()["lumens"] == 3600
    assert client.get("/lighting/luminaires/nope").status_code == 404


def test_create_custom_then_get_and_use_in_point_grid():
    created = _create_custom()
    assert created["custom"] is True
    assert created["verification_status"] == "user_defined"
    assert created["intensity_table"]  # built from the cosine distribution

    fetched = client.get(f"/lighting/luminaires/{created['id']}")
    assert fetched.status_code == 200
    assert fetched.json()["name_en"] == "API test panel"

    resp = client.post(
        "/lighting/point-grid",
        json={
            "inputs": {
                "length_m": 6,
                "width_m": 4,
                "ceiling_height_m": 3.2,
                "working_plane_height_m": 0.8,
                "luminaire_id": created["id"],
                "rows": 2,
                "cols": 3,
            }
        },
    )
    assert resp.status_code == 200, resp.text
    result = resp.json()
    assert result["inputs"]["luminaire_id"] == created["id"]
    assert result["values"]["e_avg_lux"] > 0


def test_create_custom_generates_id_when_missing():
    resp = client.post("/lighting/luminaires", json=dict(CUSTOM_PAYLOAD))
    assert resp.status_code == 201, resp.text
    assert resp.json()["id"].startswith("custom-")


def test_create_custom_seed_id_collision_is_409():
    resp = client.post(
        "/lighting/luminaires", json={"id": PANEL_ID, **CUSTOM_PAYLOAD}
    )
    assert resp.status_code == 409


def test_create_custom_duplicate_id_is_409():
    created = _create_custom()
    resp = client.post(
        "/lighting/luminaires", json={"id": created["id"], **CUSTOM_PAYLOAD}
    )
    assert resp.status_code == 409


def test_create_custom_validation_error_is_422_with_field():
    resp = client.post(
        "/lighting/luminaires",
        json={"id": _unique_custom_id(), **CUSTOM_PAYLOAD, "lumens": -5},
    )
    assert resp.status_code == 422
    assert resp.json()["detail"]["field"] == "luminaire.lumens"


def test_update_and_delete_custom():
    created = _create_custom()
    updated = client.put(
        f"/lighting/luminaires/{created['id']}",
        json={**CUSTOM_PAYLOAD, "name_en": "API test panel rev 2", "lumens": 4000},
    )
    assert updated.status_code == 200, updated.text
    assert updated.json()["name_en"].endswith("rev 2")
    assert updated.json()["lumens"] == 4000
    assert updated.json()["id"] == created["id"]

    assert client.delete(f"/lighting/luminaires/{created['id']}").status_code == 204
    assert client.get(f"/lighting/luminaires/{created['id']}").status_code == 404
    assert client.delete(f"/lighting/luminaires/{created['id']}").status_code == 404
    assert (
        client.put(
            f"/lighting/luminaires/{created['id']}", json=dict(CUSTOM_PAYLOAD)
        ).status_code
        == 404
    )


def test_seed_luminaires_are_read_only():
    assert client.delete(f"/lighting/luminaires/{PANEL_ID}").status_code == 403
    assert (
        client.put(
            f"/lighting/luminaires/{PANEL_ID}", json=dict(CUSTOM_PAYLOAD)
        ).status_code
        == 403
    )


def test_space_types():
    resp = client.get("/lighting/space-types")
    assert resp.status_code == 200
    space_types = {space["id"]: space for space in resp.json()}
    office = space_types["office"]
    assert office["target_lux"] == 500
    assert office["u0_target"] == 0.6
    assert office["clause_id"] == "en12464-1:illuminance"
    assert office["verification_status"] == "needs_licensed_verification"


def test_point_grid_happy_path_reference_case_i():
    resp = client.post("/lighting/point-grid", json={"inputs": CASE_I_INPUTS})
    assert resp.status_code == 200, resp.text
    result = resp.json()
    values = result["values"]
    assert values["e_avg_lux"] == pytest.approx(75.39819884476859, rel=1e-9)
    assert values["e_avg_lux"] > 0
    grid = values["grid_lux"]
    assert len(grid) == values["grid_ny"] == 2
    assert all(len(row) == values["grid_nx"] == 4 for row in grid)
    assert len(values["grid_x_m"]) == 4
    assert len(values["grid_y_m"]) == 2
    assert len(values["positions"]) == 2
    clause_ids = {ref["clause_id"] for ref in result["clause_refs"]}
    assert "en12464-1:illuminance" in clause_ids


def test_layout_office_meets_target():
    resp = client.post(
        "/lighting/layout",
        json={
            "inputs": {
                "length_m": 6,
                "width_m": 4,
                "ceiling_height_m": 3.2,
                "working_plane_height_m": 0.8,
                "luminaire_id": PANEL_ID,
                "space_type": "office",
            }
        },
    )
    assert resp.status_code == 200, resp.text
    result = resp.json()
    assert result["ok"] is True
    assert result["values"]["e_avg_lux"] >= 500
    assert result["values"]["u0"] >= 0.6


def test_emergency_route_passes():
    resp = client.post(
        "/lighting/emergency",
        json={
            "inputs": {
                "route_length_m": 10,
                "route_width_m": 1.8,
                "mounting_height_m": 2.5,
                "spacing_m": 5,
                "duration_h": 1,
            }
        },
    )
    assert resp.status_code == 200, resp.text
    result = resp.json()
    assert result["ok"] is True
    assert result["values"]["battery_wh"] > 0
    assert result["values"]["e_min_lux"] >= 1.0
    clause_ids = {ref["clause_id"] for ref in result["clause_refs"]}
    assert "en1838:escape-route" in clause_ids


def test_point_grid_validation_error_is_422_with_field():
    resp = client.post(
        "/lighting/point-grid",
        json={
            "inputs": {
                "length_m": 4,
                "width_m": 2,
                "ceiling_height_m": 2.8,
                "working_plane_height_m": 0.8,
                "luminaire_id": PANEL_ID,
                "rows": 0,
                "cols": 2,
            }
        },
    )
    assert resp.status_code == 422
    assert resp.json()["detail"]["field"] == "rows"


def test_calculations_run_with_lighting_layout():
    resp = client.post(
        "/calculations/run",
        json={
            "calculator": "lighting_layout",
            "inputs": {
                "length_m": 6,
                "width_m": 4,
                "ceiling_height_m": 3.2,
                "working_plane_height_m": 0.8,
                "luminaire_id": PANEL_ID,
                "space_type": "office",
            },
        },
    )
    assert resp.status_code == 200, resp.text
    result = resp.json()
    assert result["calculator"] == "lighting_layout"
    assert result["ok"] is True
    assert result["values"]["e_avg_lux"] >= 500
