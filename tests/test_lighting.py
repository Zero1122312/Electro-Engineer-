"""Lumen-method tests. Expected values are hand-computed in each test from
the specification formulas and UF tables (written out literally here) —
never by calling engine internals.
"""

import math

import pytest

from calculation_engine import ValidationError, lumen_method


def test_reference_case_c():
    # Hand calculation (spec reference case C):
    # hm = 3.2-0.8 = 2.4; K = 24/(2.4*10) = 1.0 -> UF = 0.52 (70/50/20)
    # N = 300*24/(3200*0.52*0.8) = 7200/1331.2 = 5.408 -> 6
    # cols = ceil(sqrt(6*1.5)) = 3, rows = 2 -> 6 installed
    # spacing 2.0/2.0 m, ratios 0.833 <= 1.5 OK
    # achieved = 6*1331.2/24 = 332.8 lux; power 192 W; LPD 8.0 W/m2
    result = lumen_method(
        length_m=6, width_m=4, ceiling_height_m=3.2, working_plane_height_m=0.8,
        target_lux=300, luminaire_lumens=3200, luminaire_watts=32,
        maintenance_factor=0.8, reflectance_set="70/50/20",
    )
    v = result.values
    assert result.ok is True
    assert v["room_index_k"] == pytest.approx(1.0, rel=1e-3)
    assert v["uf"] == pytest.approx(0.52, rel=1e-3)
    assert v["n_exact"] == pytest.approx(7200 / 1331.2, rel=1e-3)
    assert v["n_exact"] == pytest.approx(5.408, rel=1e-3)
    assert v["n_required"] == 6
    assert v["cols"] == 3
    assert v["rows"] == 2
    assert v["n_installed"] == 6
    assert v["spacing_x_m"] == pytest.approx(2.0, rel=1e-3)
    assert v["spacing_y_m"] == pytest.approx(2.0, rel=1e-3)
    assert v["wall_offset_x_m"] == pytest.approx(1.0, rel=1e-3)
    assert v["achieved_lux"] == pytest.approx(332.8, rel=1e-3)
    assert v["total_power_w"] == pytest.approx(192, rel=1e-3)
    assert v["lpd_w_per_m2"] == pytest.approx(8.0, rel=1e-3)
    assert result.warnings == []


def test_uf_linear_interpolation_between_table_points():
    # L=7, W=5, hm=2.4: K = 35/(2.4*12) = 1.21528
    # 70/50/20 table: K=1.0 -> 0.52, K=1.25 -> 0.58
    # UF = 0.52 + (0.21528/0.25)*0.06 = 0.571667
    k = 35 / (2.4 * 12)
    uf = 0.52 + (k - 1.0) / 0.25 * (0.58 - 0.52)
    n_exact = 400 * 35 / (4000 * uf * 0.8)
    n = math.ceil(n_exact)
    cols = math.ceil(math.sqrt(n * 7 / 5))
    rows = math.ceil(n / cols)

    result = lumen_method(
        length_m=7, width_m=5, ceiling_height_m=3.2, working_plane_height_m=0.8,
        target_lux=400, luminaire_lumens=4000, luminaire_watts=40,
        maintenance_factor=0.8, reflectance_set="70/50/20",
    )
    v = result.values
    assert v["room_index_k"] == pytest.approx(k, rel=1e-3)
    assert v["uf"] == pytest.approx(uf, rel=1e-3)
    assert v["n_exact"] == pytest.approx(n_exact, rel=1e-3)
    assert v["n_required"] == n
    assert v["cols"] == cols
    assert v["rows"] == rows
    assert v["n_installed"] == rows * cols
    assert v["achieved_lux"] == pytest.approx(
        rows * cols * 4000 * uf * 0.8 / 35, rel=1e-3
    )
    assert v["achieved_lux"] >= 400  # grid never undershoots the target


def test_reflectance_sets_select_their_tables():
    # Same room as case C (K=1.0): 50/30/20 -> UF 0.47; 30/10/10 -> UF 0.41
    for reflectance, uf_expected in [("50/30/20", 0.47), ("30/10/10", 0.41)]:
        result = lumen_method(
            length_m=6, width_m=4, ceiling_height_m=3.2,
            working_plane_height_m=0.8, target_lux=300, luminaire_lumens=3200,
            luminaire_watts=32, maintenance_factor=0.8,
            reflectance_set=reflectance,
        )
        assert result.values["uf"] == pytest.approx(uf_expected, rel=1e-3)
        assert result.values["n_exact"] == pytest.approx(
            300 * 24 / (3200 * uf_expected * 0.8), rel=1e-3
        )


def test_room_index_below_table_clamps_with_warning():
    # L=2, W=2, ceiling 5, wp 0.8 -> hm=4.2; K = 4/(4.2*4) = 0.238 < 0.6
    result = lumen_method(
        length_m=2, width_m=2, ceiling_height_m=5, working_plane_height_m=0.8,
        target_lux=200, luminaire_lumens=2000, luminaire_watts=20,
    )
    assert result.values["room_index_k"] == pytest.approx(4 / 16.8, rel=1e-3)
    assert result.values["uf"] == pytest.approx(0.37, rel=1e-3)  # K=0.6 value
    assert any("below the UF table range" in w for w in result.warnings)


def test_room_index_above_table_clamps_with_warning():
    # L=30, W=20, hm=2.2: K = 600/(2.2*50) = 5.4545 > 5.0
    result = lumen_method(
        length_m=30, width_m=20, ceiling_height_m=3, working_plane_height_m=0.8,
        target_lux=300, luminaire_lumens=5000, luminaire_watts=50,
    )
    assert result.values["room_index_k"] == pytest.approx(600 / 110, rel=1e-3)
    assert result.values["uf"] == pytest.approx(0.87, rel=1e-3)  # K=5.0 value
    assert any("above the UF table range" in w for w in result.warnings)


def test_spacing_to_height_warning():
    # L=10, W=8, hm=2.2, E=100, Phi=4000, MF=0.8
    # K = 80/(2.2*18) = 2.0202 -> UF = 0.70 + (0.0202/0.5)*0.05 = 0.70202
    # N = 8000/(4000*0.70202*0.8) = 3.561 -> 4; cols=ceil(sqrt(5))=3, rows=2
    # spacing_x=3.333 (ratio 1.515>1.5), spacing_y=4.0 (ratio 1.818>1.5)
    k = 80 / (2.2 * 18)
    uf = 0.70 + (k - 2.0) / 0.5 * (0.75 - 0.70)
    n_exact = 100 * 80 / (4000 * uf * 0.8)
    assert math.ceil(n_exact) == 4

    result = lumen_method(
        length_m=10, width_m=8, ceiling_height_m=3, working_plane_height_m=0.8,
        target_lux=100, luminaire_lumens=4000, luminaire_watts=40,
        maintenance_factor=0.8,
    )
    v = result.values
    assert v["uf"] == pytest.approx(uf, rel=1e-3)
    assert v["n_required"] == 4
    assert v["cols"] == 3 and v["rows"] == 2 and v["n_installed"] == 6
    assert v["spacing_x_m"] == pytest.approx(10 / 3, rel=1e-3)
    assert v["spacing_y_m"] == pytest.approx(4.0, rel=1e-3)
    assert any("Spacing-to-height" in w for w in result.warnings)


def test_maintenance_factor_guidance_warnings():
    base = dict(
        length_m=6, width_m=4, ceiling_height_m=3.2, working_plane_height_m=0.8,
        target_lux=300, luminaire_lumens=3200, luminaire_watts=32,
    )
    low = lumen_method(**base, maintenance_factor=0.5)
    assert any("Maintenance factor" in w for w in low.warnings)
    high = lumen_method(**base, maintenance_factor=0.95)
    assert any("Maintenance factor" in w for w in high.warnings)
    mid = lumen_method(**base, maintenance_factor=0.8)
    assert not any("Maintenance factor" in w for w in mid.warnings)


def test_exact_integer_requirement_is_not_rounded_up():
    # Choose E so N_exact is exactly 4: E = 4*3200*0.52*0.8/24 = 221.866...
    e = 4 * 3200 * 0.52 * 0.8 / 24
    result = lumen_method(
        length_m=6, width_m=4, ceiling_height_m=3.2, working_plane_height_m=0.8,
        target_lux=e, luminaire_lumens=3200, luminaire_watts=32,
        maintenance_factor=0.8,
    )
    assert result.values["n_exact"] == pytest.approx(4.0, rel=1e-3)
    assert result.values["n_required"] == 4


@pytest.mark.parametrize(
    "overrides,field",
    [
        ({"working_plane_height_m": 3.2}, "working_plane_height_m"),  # wp == ceiling
        ({"working_plane_height_m": 4.0}, "working_plane_height_m"),  # wp > ceiling
        ({"working_plane_height_m": -0.5}, "working_plane_height_m"),
        ({"length_m": -6}, "length_m"),
        ({"width_m": 0}, "width_m"),
        ({"ceiling_height_m": 0}, "ceiling_height_m"),
        ({"target_lux": 0}, "target_lux"),
        ({"luminaire_lumens": -3200}, "luminaire_lumens"),
        ({"luminaire_watts": 0}, "luminaire_watts"),
        ({"maintenance_factor": 0}, "maintenance_factor"),
        ({"maintenance_factor": 1.2}, "maintenance_factor"),
        ({"reflectance_set": "80/80/80"}, "reflectance_set"),
        ({"shr_max": 0}, "shr_max"),
        ({"length_m": None}, "length_m"),
    ],
)
def test_invalid_inputs_raise_validation_error(overrides, field):
    kwargs = dict(
        length_m=6, width_m=4, ceiling_height_m=3.2, working_plane_height_m=0.8,
        target_lux=300, luminaire_lumens=3200, luminaire_watts=32,
    )
    kwargs.update(overrides)
    with pytest.raises(ValidationError) as excinfo:
        lumen_method(**kwargs)
    assert excinfo.value.field == field
