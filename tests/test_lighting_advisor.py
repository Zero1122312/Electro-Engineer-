"""Phase 16: room geometry + lighting advisor tests.

Hand-verified anchors:
- Rectangle 6x4 m, hm 2.2 m: A=24, P=20, K=24/(2.2*10)=1.0909...
- L-shape (6x2 + 3x2): A=18, P=20, centroid (2.5, 1.6667),
  K=18/(2.2*10)=0.81818...
- Office 6x4 with led_panel_600x600_36w at 2 rows x 3 cols:
  Eavg 508.86 lx, U0 0.8268, UGR 12.77 -> PASS at 500 lx.
"""

import math

import pytest

from calculation_engine import lighting_advisor, room_geometry
from calculation_engine.luminaires import table_for_distribution
from calculation_engine.validation import ValidationError

PANEL = "led_panel_600x600_36w"
OFFICE_6X4 = dict(length_m=6, width_m=4, ceiling_height_m=3.0, space_type="office")


def _custom(lum_id, lumens, watts, distribution, cri=80, length_mm=200, width_mm=200):
    return {
        "id": lum_id,
        "name_en": lum_id,
        "name_ar": lum_id,
        "luminaire_type": "panel",
        "lumens": lumens,
        "watts": watts,
        "cct_k": 4000,
        "cri": cri,
        "distribution": distribution,
        "intensity_table": [
            {"angle_deg": a, "cd_per_klm": i}
            for a, i in table_for_distribution(distribution)
        ],
        "length_mm": length_mm,
        "width_mm": width_mm,
        "height_mm": 80,
        "mounting": "recessed",
        "shr_max": 1.5,
        "verification_status": "user_defined",
        "custom": True,
        "note_en": "",
        "note_ar": "",
    }


# ---------------------------------------------------------------------------
# Room geometry
# ---------------------------------------------------------------------------


def test_room_geometry_rectangle_hand_values():
    r = room_geometry(points=[[0, 0], [6, 0], [6, 4], [0, 4]], ceiling_height_m=3.0)
    assert r.ok
    assert r.values["area_m2"] == pytest.approx(24.0)
    assert r.values["perimeter_m"] == pytest.approx(20.0)
    assert r.values["bbox_length_m"] == pytest.approx(6.0)
    assert r.values["bbox_width_m"] == pytest.approx(4.0)
    assert r.values["centroid_x_m"] == pytest.approx(3.0)
    assert r.values["centroid_y_m"] == pytest.approx(2.0)
    assert r.values["vertex_count"] == 4
    assert r.values["mounting_height_m"] == pytest.approx(2.2)
    assert r.values["room_index_k"] == pytest.approx(24.0 / 22.0)
    assert r.values["walls"] == [
        {"index": 1, "length_m": 6.0},
        {"index": 2, "length_m": 4.0},
        {"index": 3, "length_m": 6.0},
        {"index": 4, "length_m": 4.0},
    ]


def test_room_geometry_l_shape_hand_values():
    pts = [[0, 0], [6, 0], [6, 2], [3, 2], [3, 4], [0, 4]]
    r = room_geometry(points=pts, ceiling_height_m=3.0)
    assert r.values["area_m2"] == pytest.approx(18.0)
    assert r.values["perimeter_m"] == pytest.approx(20.0)
    assert r.values["centroid_x_m"] == pytest.approx(2.5)
    assert r.values["centroid_y_m"] == pytest.approx(5.0 / 3.0)
    assert r.values["room_index_k"] == pytest.approx(18.0 / 22.0)
    assert [w["length_m"] for w in r.values["walls"]] == [6.0, 2.0, 3.0, 2.0, 3.0, 4.0]


def test_room_geometry_closing_vertex_and_orientation():
    cw = room_geometry(points=[[0, 0], [0, 4], [6, 4], [6, 0], [0, 0]],
                       ceiling_height_m=3.0)
    assert cw.values["area_m2"] == pytest.approx(24.0)
    assert cw.values["vertex_count"] == 4
    assert cw.values["centroid_x_m"] == pytest.approx(3.0)


def test_room_geometry_triangle():
    r = room_geometry(points=[[0, 0], [4, 0], [0, 3]], ceiling_height_m=2.8,
                      working_plane_height_m=0.8)
    assert r.values["area_m2"] == pytest.approx(6.0)
    assert r.values["perimeter_m"] == pytest.approx(12.0)
    assert r.values["room_index_k"] == pytest.approx(6.0 / (2.0 * 7.0))


@pytest.mark.parametrize("pts", [
    [[0, 0], [1, 1]],                                  # too few
    [[0, 0], [2, 2], [2, 0], [0, 2]],                  # bowtie self-intersection
    [[0, 0], [1, 0], [2, 0]],                          # collinear, zero area
    [[0, 0], [0, 0], [1, 1], [0, 1]],                  # repeated point
])
def test_room_geometry_rejects_bad_polygons(pts):
    with pytest.raises(ValidationError) as exc:
        room_geometry(points=pts, ceiling_height_m=3.0)
    assert exc.value.field.startswith("points")


def test_room_geometry_rejects_workplane_above_ceiling():
    with pytest.raises(ValidationError) as exc:
        room_geometry(points=[[0, 0], [1, 0], [1, 1]], ceiling_height_m=2.0,
                      working_plane_height_m=2.5)
    assert exc.value.field == "working_plane_height_m"


# ---------------------------------------------------------------------------
# Advisor verdicts
# ---------------------------------------------------------------------------


def test_advisor_pass_hand_values():
    r = lighting_advisor(**OFFICE_6X4, luminaire_id=PANEL, rows=2, cols=3)
    assert r.ok
    assert r.values["verdict"] == "pass"
    assert r.values["findings"] == []
    assert r.values["e_avg_lux"] == pytest.approx(508.8622923308565)
    assert r.values["e_min_lux"] == pytest.approx(420.7398065022562)
    assert r.values["u0"] == pytest.approx(0.826824492290531)
    assert r.values["ugr"] == pytest.approx(12.768672862572991)
    assert r.values["n_installed"] == 6
    assert r.values["total_power_w"] == pytest.approx(216.0)
    assert r.values["leni_kwh_m2_year"] == pytest.approx(22.5)
    assert r.values["room_index_k"] == pytest.approx(24.0 / 22.0)
    assert r.values["overall_pass"] == 1
    assert r.warning_codes == ["warn_space_guidance", "warn_photometry_typical"]


def test_advisor_need_more_suggests_passing_layout():
    r = lighting_advisor(**OFFICE_6X4, luminaire_id=PANEL, rows=1, cols=1)
    assert not r.ok
    assert r.values["verdict"] == "need_more"
    assert r.values["e_avg_lux"] == pytest.approx(112.27773662418797)
    assert r.values["u0"] == pytest.approx(0.4732525645370598)
    sugg = {s["kind"]: s for s in r.values["suggestions"]}
    assert sugg["need_more"]["rows"] == 2
    assert sugg["need_more"]["cols"] == 3
    assert sugg["need_more"]["count"] == 6
    assert sugg["need_more"]["e_avg_lux"] == pytest.approx(508.8622923308565)
    assert sugg["need_more"]["u0"] == pytest.approx(0.826824492290531)
    # Applying the suggestion really passes (engine re-run, not a guess).
    applied = lighting_advisor(**OFFICE_6X4, luminaire_id=PANEL,
                               rows=sugg["need_more"]["rows"],
                               cols=sugg["need_more"]["cols"])
    assert applied.values["verdict"] == "pass"
    assert "warn_advisor_need_more" in r.warning_codes


def test_advisor_overlit_suggests_fewer_units_with_saving():
    r = lighting_advisor(**OFFICE_6X4, luminaire_id=PANEL)  # lumen start 2x4
    assert r.values["verdict"] == "overlit"
    assert r.values["e_avg_lux"] == pytest.approx(673.0651767546439)
    (sugg,) = r.values["suggestions"]
    assert sugg["kind"] == "overlit"
    assert sugg["count"] == 6
    assert sugg["saving_w"] == pytest.approx(72.0)
    assert sugg["e_avg_lux"] >= 500.0
    assert sugg["e_avg_lux"] <= 650.0


def test_advisor_uniformity_fail_suggests_wider_beam_alternative():
    spot = _custom("spot8000", 8000, 40, "spot")
    r = lighting_advisor(length_m=8, width_m=4, ceiling_height_m=3.2,
                         luminaire=spot, space_type="office", rows=1, cols=3,
                         alternatives=[PANEL])
    assert r.values["verdict"] == "uniformity_fail"
    assert r.values["e_avg_lux"] == pytest.approx(712.1687961406097)
    assert r.values["u0"] == pytest.approx(0.5621142023583271)
    (sugg,) = r.values["suggestions"]
    assert sugg["kind"] == "uniformity_fail"
    assert sugg["luminaire_id"] == PANEL
    assert sugg["rows"] == 2 and sugg["cols"] == 4
    assert sugg["e_avg_lux"] == pytest.approx(504.43221202842614)
    assert sugg["u0"] >= 0.6
    assert sugg["ugr"] <= 19.0


def test_advisor_glare_fail_suggests_panel_that_passes():
    small = _custom("small_medium", 4000, 40, "medium", length_mm=100, width_mm=100)
    r = lighting_advisor(**OFFICE_6X4, luminaire=small, alternatives=[PANEL])
    assert r.values["verdict"] == "glare_fail"
    assert r.values["ugr"] == pytest.approx(25.093378874119043)
    (sugg,) = r.values["suggestions"]
    assert sugg["kind"] == "glare_fail"
    assert sugg["luminaire_id"] == PANEL
    assert sugg["rows"] == 2 and sugg["cols"] == 3
    assert sugg["ugr"] == pytest.approx(12.768672862572991)
    assert sugg["e_avg_lux"] == pytest.approx(508.8622923308565)
    assert sugg["saving_w"] == pytest.approx(24.0)


def test_advisor_ra_fail_suggests_high_cri_model():
    r = lighting_advisor(**{**OFFICE_6X4, "space_type": "clinic_exam"},
                         luminaire_id="led_downlight_12w",
                         alternatives=["led_spot_7w"])
    assert r.values["verdict"] == "ra_fail"
    assert r.values["ra_required"] == pytest.approx(90.0)
    assert r.values["ra_luminaire"] == pytest.approx(80.0)
    (sugg,) = r.values["suggestions"]
    assert sugg["kind"] == "ra_fail"
    assert sugg["luminaire_id"] == "led_spot_7w"
    assert sugg["e_avg_lux"] >= 500.0
    assert sugg["ugr"] <= 19.0


def test_advisor_efficacy_tip_with_power_saving():
    low_eff = _custom("low_eff_panel", 3600, 72, "cosine",
                      length_mm=595, width_mm=595)
    r = lighting_advisor(**OFFICE_6X4, luminaire=low_eff, rows=2, cols=3,
                         alternatives=[PANEL])
    assert r.values["verdict"] == "pass"
    assert r.values["findings"] == ["efficacy_tip"]
    (sugg,) = r.values["suggestions"]
    assert sugg["kind"] == "efficacy_tip"
    assert sugg["luminaire_id"] == PANEL
    assert sugg["saving_w"] == pytest.approx(216.0)
    assert sugg["e_avg_lux"] == pytest.approx(r.values["e_avg_lux"])


def test_advisor_polygon_room_uses_polygon_area_and_k():
    pts = [[0, 0], [6, 0], [6, 2], [3, 2], [3, 4], [0, 4]]
    r = lighting_advisor(points=pts, ceiling_height_m=3.0,
                         luminaire_id=PANEL, space_type="office")
    assert r.values["area_m2"] == pytest.approx(18.0)
    assert r.values["room_index_k"] == pytest.approx(18.0 / 22.0)
    assert r.values["n_installed"] == 5  # one grid position falls in the notch
    assert r.values["verdict"] == "need_more"
    (sugg,) = r.values["suggestions"]
    assert sugg["rows"] == 2 and sugg["cols"] == 4 and sugg["count"] == 6
    assert sugg["e_avg_lux"] == pytest.approx(590.8019348558767)


def test_advisor_leni_and_lpd_arithmetic():
    r = lighting_advisor(**OFFICE_6X4, luminaire_id=PANEL, rows=2, cols=3,
                         operating_hours=2000, occupancy_factor=0.9,
                         daylight_factor=0.8)
    # 216 W * 2000 h * 0.9 * 0.8 / 1000 / 24 m2 = 12.96
    assert r.values["leni_kwh_m2_year"] == pytest.approx(12.96)
    assert r.values["lpd_w_per_m2"] == pytest.approx(9.0)


def test_advisor_explicit_targets_without_space_type():
    r = lighting_advisor(length_m=6, width_m=4, ceiling_height_m=3.0,
                         luminaire_id=PANEL, target_lux=300, rows=2, cols=3)
    assert r.values["target_lux"] == pytest.approx(300.0)
    assert r.values["u0_required"] == pytest.approx(0.6)
    assert r.values["ugr_limit"] is None
    assert "warn_space_guidance" not in r.warning_codes


def test_advisor_requires_target_or_space_type():
    with pytest.raises(ValidationError) as exc:
        lighting_advisor(length_m=6, width_m=4, ceiling_height_m=3.0,
                         luminaire_id=PANEL)
    assert exc.value.field == "target_lux"


def test_advisor_new_space_types_carry_ra():
    from calculation_engine.lighting_design import SPACE_TYPES

    assert SPACE_TYPES["kitchen"]["target_lux"] == 300.0
    assert SPACE_TYPES["kitchen"]["ra_min"] == 80.0
    assert SPACE_TYPES["bathroom"]["target_lux"] == 200.0
    assert SPACE_TYPES["clinic_exam"]["ra_min"] == 90.0
    for spec in SPACE_TYPES.values():
        assert 0 < spec["ra_min"] <= 100
        assert spec["u0_target"] > 0
        assert spec["ugr_limit"] > 0


def test_advisor_positions_inside_polygon():
    pts = [[0, 0], [6, 0], [6, 2], [3, 2], [3, 4], [0, 4]]
    r = lighting_advisor(points=pts, ceiling_height_m=3.0,
                         luminaire_id=PANEL, space_type="office")
    for x, y in r.values["positions"]:
        assert not (x > 3.0 and y > 2.0)  # notch excluded
    assert math.isfinite(r.values["e_avg_lux"])
