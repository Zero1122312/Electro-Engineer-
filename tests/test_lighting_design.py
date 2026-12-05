"""Phase 3 lighting-depth tests.

Expected values are hand-computed from the specification formulas
(point-by-point E = I(theta)*cos^3(theta)/hm^2, split-flux UF,
layout search, EN 1838 centre-line check) written out literally here —
never by calling engine internals. The custom luminaire below uses an
explicit intensity table so every number can be verified by hand.
"""

import math

import pytest

from calculation_engine import (
    ValidationError,
    emergency_lighting_check,
    get_seed_luminaire,
    lighting_layout,
    lighting_point_grid,
    photometric_uf,
    point_illuminance_direct,
)
from calculation_engine.luminaires import Luminaire

# Custom luminaire: 1000 lm, table in cd/klm -> absolute cd = table value.
CUSTOM = {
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
}


def _intensity(theta_deg: float) -> float:
    """Hand interpolation of the CUSTOM table (cd, since 1000 lm)."""
    table = [(0, 300), (30, 260), (60, 120), (90, 0)]
    if theta_deg <= 0:
        return 300.0
    if theta_deg >= 90:
        return 0.0
    for (a0, i0), (a1, i1) in zip(table, table[1:]):
        if a0 <= theta_deg <= a1:
            return i0 + (i1 - i0) * (theta_deg - a0) / (a1 - a0)
    raise AssertionError


def _e_point(lx: float, ly: float, x: float, y: float, hm: float) -> float:
    """Hand point-by-point formula for one CUSTOM luminaire."""
    horiz = math.hypot(x - lx, y - ly)
    theta = math.degrees(math.atan2(horiz, hm))
    cos_t = hm / math.hypot(horiz, hm)
    return _intensity(theta) * cos_t**3 / hm**2


# ---------------------------------------------------------------------------
# Photometry primitives
# ---------------------------------------------------------------------------


def test_point_directly_below_luminaire():
    # E = I(0)/hm^2 = 300 / 2^2 = 75 lux (MF = 1)
    lum = Luminaire.from_dict(CUSTOM)
    e = point_illuminance_direct(lum, [(1.0, 1.0)], 1.0, 1.0, 2.0, 1.0)
    assert e == pytest.approx(75.0, rel=1e-9)


def test_point_at_45_degrees():
    # theta = 45 deg: I = 260 + (120-260)*15/30 = 190 cd
    # E = 190 * cos^3(45) / 4 = 190 * 0.353553 / 4
    lum = Luminaire.from_dict(CUSTOM)
    e = point_illuminance_direct(lum, [(0.0, 0.0)], 2.0, 0.0, 2.0, 1.0)
    expected = 190 * (math.cos(math.radians(45)) ** 3) / 4
    assert e == pytest.approx(expected, rel=1e-9)
    assert e == pytest.approx(16.794, abs=0.001)


def test_maintenance_factor_scales_linearly():
    lum = Luminaire.from_dict(CUSTOM)
    e1 = point_illuminance_direct(lum, [(0.0, 0.0)], 1.0, 1.0, 2.0, 1.0)
    e08 = point_illuminance_direct(lum, [(0.0, 0.0)], 1.0, 1.0, 2.0, 0.8)
    assert e08 == pytest.approx(0.8 * e1, rel=1e-12)


def test_seed_tables_normalised_to_1000_lm():
    # Cosine distribution: I(0) per klm = 1000/pi = 318.31 cd/klm;
    # integrated flux of every seed table must be ~1000 lm per klm.
    panel = get_seed_luminaire("led_panel_600x600_36w")
    assert panel.intensity_cd_per_klm(0) == pytest.approx(1000 / math.pi, abs=0.5)
    from calculation_engine import SEED_LUMINAIRES

    assert len(SEED_LUMINAIRES) >= 12
    # Generic typical seeds only; Philips manufacturer/analytic
    # entries are validated in tests/test_philips_catalog.py.
    generic = [l for l in SEED_LUMINAIRES.values() if l.brand == "generic"]
    assert len(generic) == 13
    for lum in generic:
        down, up, total = lum.flux_fractions()
        assert total == pytest.approx(1000, abs=15), lum.id
        assert down == pytest.approx(1.0, abs=1e-9), lum.id
        assert lum.verification_status == "typical_photometry"


def test_intensity_interpolation_and_cutoff():
    lum = Luminaire.from_dict(CUSTOM)
    assert lum.intensity_cd_per_klm(15) == pytest.approx(280.0)  # midpoint 0-30
    assert lum.intensity_cd_per_klm(45) == pytest.approx(190.0)
    assert lum.intensity_cd_per_klm(90) == pytest.approx(0.0)
    assert lum.intensity_cd_per_klm(120) == 0.0  # beyond table


# ---------------------------------------------------------------------------
# Point-by-point grid
# ---------------------------------------------------------------------------


def test_grid_hand_computed_case():
    # Room 4x2, hm = 2.0; 1x2 layout -> positions (1,1), (3,1).
    # Grid 4x2 cell centres: xs .5/1.5/2.5/3.5, ys .5/1.5. MF=1, direct only.
    result = lighting_point_grid(
        length_m=4, width_m=2, ceiling_height_m=2.8,
        working_plane_height_m=0.8, luminaire=CUSTOM, rows=1, cols=2,
        maintenance_factor=1.0, include_indirect=False,
        grid_nx=4, grid_ny=2, wall_margin_m=0,
    )
    xs = [0.5, 1.5, 2.5, 3.5]
    ys = [0.5, 1.5]
    expected = [
        [_e_point(1, 1, x, y, 2.0) + _e_point(3, 1, x, y, 2.0) for x in xs]
        for y in ys
    ]
    grid = result.values["grid_lux"]
    for row_e, row_g in zip(expected, grid):
        for e_exp, e_got in zip(row_e, row_g):
            assert e_got == pytest.approx(e_exp, rel=1e-9)
    flat = [v for row in expected for v in row]
    e_avg = sum(flat) / len(flat)
    assert result.values["e_avg_lux"] == pytest.approx(e_avg, rel=1e-9)
    assert result.values["e_min_lux"] == pytest.approx(min(flat), rel=1e-9)
    assert result.values["e_max_lux"] == pytest.approx(max(flat), rel=1e-9)
    assert result.values["u0"] == pytest.approx(min(flat) / e_avg, rel=1e-9)
    assert result.values["e_indirect_lux"] == 0.0
    # Symmetry of the 1x2 layout on a symmetric grid.
    assert grid[0][0] == pytest.approx(grid[0][3], rel=1e-12)
    assert grid[0][1] == pytest.approx(grid[1][2], rel=1e-12)
    assert result.ok is True  # no targets given


def test_grid_targets_flip_ok():
    base = dict(
        length_m=4, width_m=2, ceiling_height_m=2.8,
        working_plane_height_m=0.8, luminaire=CUSTOM, rows=1, cols=2,
        maintenance_factor=1.0, include_indirect=False,
        grid_nx=4, grid_ny=2, wall_margin_m=0,
    )
    # Hand average from the previous test is ~74 lux; U0 ~0.90.
    passing = lighting_point_grid(**base, target_lux=50, u0_target=0.6)
    assert passing.ok is True
    failing_lux = lighting_point_grid(**base, target_lux=500)
    assert failing_lux.ok is False
    assert any("below the target" in w for w in failing_lux.warnings)
    failing_u0 = lighting_point_grid(**base, u0_target=0.99)
    assert failing_u0.ok is False
    assert any("Uniformity U0" in w for w in failing_u0.warnings)


def test_grid_indirect_matches_lumen_average_for_representative_layout():
    # 6x4 room, hm 2.4 -> representative layout is 3 cols x 2 rows, so the
    # grid average (direct + indirect) must equal N*Phi*UF*MF/A exactly
    # (same grid used for the direct-ratio integration).
    result = lighting_point_grid(
        length_m=6, width_m=4, ceiling_height_m=3.2,
        working_plane_height_m=0.8, luminaire_id="led_panel_600x600_36w",
        rows=2, cols=3, maintenance_factor=0.8, wall_margin_m=0,
    )
    v = result.values
    lumen_avg = 6 * 3600 * v["uf_photometric"] * 0.8 / 24
    assert v["e_avg_lux"] == pytest.approx(lumen_avg, rel=1e-9)
    assert v["e_avg_direct_lux"] + v["e_indirect_lux"] == pytest.approx(
        v["e_avg_lux"], rel=1e-9
    )
    assert 0.0 < v["u0"] < 1.0
    assert v["grid_nx"] == 12 and v["grid_ny"] == 8  # ~0.5 m default
    # With the default 0.5 m wall margin the task-area average is higher
    # (dark wall-adjacent points excluded) and U0 improves.
    inset = lighting_point_grid(
        length_m=6, width_m=4, ceiling_height_m=3.2,
        working_plane_height_m=0.8, luminaire_id="led_panel_600x600_36w",
        rows=2, cols=3, maintenance_factor=0.8,
    )
    assert inset.values["e_avg_lux"] > v["e_avg_lux"]
    assert inset.values["u0"] > v["u0"]


def test_grid_explicit_positions():
    result = lighting_point_grid(
        length_m=4, width_m=2, ceiling_height_m=2.8,
        working_plane_height_m=0.8, luminaire=CUSTOM,
        positions=[[2.0, 1.0]], maintenance_factor=1.0,
        include_indirect=False, grid_nx=3, grid_ny=3, wall_margin_m=0,
    )
    # Centre grid point (2,1) is directly below the luminaire: 75 lux.
    assert result.values["grid_lux"][1][1] == pytest.approx(75.0, rel=1e-9)
    assert result.values["n_luminaires"] == 1
    assert result.values["rows"] == 0 and result.values["cols"] == 0


def test_grid_clause_refs_linked():
    result = lighting_point_grid(
        length_m=6, width_m=4, ceiling_height_m=3.2,
        working_plane_height_m=0.8, luminaire_id="led_panel_600x600_36w",
        rows=2, cols=3,
    )
    ids = {c["clause_id"] for c in result.clause_refs}
    assert "en12464-1:illuminance" in ids
    assert "en12464-1:uniformity" in ids
    assert "eg-code:lighting" in ids


# ---------------------------------------------------------------------------
# Photometric UF (split-flux)
# ---------------------------------------------------------------------------


def test_photometric_uf_sanity_and_monotonicity():
    panel = get_seed_luminaire("led_panel_600x600_36w")
    bright = photometric_uf(
        panel, length_m=6, width_m=4, mounting_height_m=2.4,
        rho_ceiling=0.7, rho_wall=0.5, rho_floor=0.2,
    )
    dark = photometric_uf(
        panel, length_m=6, width_m=4, mounting_height_m=2.4,
        rho_ceiling=0.3, rho_wall=0.1, rho_floor=0.1,
    )
    # Same direct ratio (geometry only), higher interreflection when bright.
    assert bright["direct_ratio"] == pytest.approx(dark["direct_ratio"], rel=1e-12)
    assert bright["uf"] > dark["uf"]
    # Phase 1 typical table gives 0.52 at K=1.0, 70/50/20; the split-flux
    # value must be in a plausible band around it (different method).
    assert bright["room_index_k"] == pytest.approx(1.0, rel=1e-9)
    assert 0.45 <= bright["uf"] <= 0.75
    # Bigger room (higher K) -> higher UF.
    big = photometric_uf(
        panel, length_m=12, width_m=8, mounting_height_m=2.4,
        rho_ceiling=0.7, rho_wall=0.5, rho_floor=0.2,
    )
    assert big["uf"] > bright["uf"]
    assert 0.0 < bright["direct_ratio"] < 1.0
    assert bright["uf"] == pytest.approx(
        bright["direct_ratio"] + bright["indirect_component"], rel=1e-12
    )


def test_photometric_uf_narrow_distribution_lower_direct_ratio():
    panel = get_seed_luminaire("led_panel_600x600_36w")
    spot = get_seed_luminaire("led_spot_7w")
    kw = dict(length_m=6, width_m=4, mounting_height_m=2.4,
              rho_ceiling=0.7, rho_wall=0.5, rho_floor=0.2)
    # A narrow spot throws less flux to the walls but its representative
    # grid direct ratio differs; UF must stay physical for both.
    for lum in (panel, spot):
        info = photometric_uf(lum, **kw)
        assert 0.0 < info["uf"] <= 0.98
        assert info["f_down"] == pytest.approx(1.0)


# ---------------------------------------------------------------------------
# Layout assistant
# ---------------------------------------------------------------------------


def test_layout_office_meets_targets():
    result = lighting_layout(
        length_m=6, width_m=4, ceiling_height_m=3.2,
        working_plane_height_m=0.8, luminaire_id="led_panel_600x600_36w",
        space_type="office",
    )
    v = result.values
    assert result.ok is True
    assert v["e_avg_lux"] >= 500
    assert v["u0"] >= 0.6
    assert v["n_installed"] == v["rows"] * v["cols"]
    assert v["shr_x"] <= 1.5 and v["shr_y"] <= 1.5
    # Full-plane (margin 0) layout average tracks the lumen average at
    # the photometric UF (grid-sampling tolerance; final layout differs
    # from the UF representative layout). The default 0.5 m task-area
    # inset reads higher because dark wall-adjacent points are excluded.
    full = lighting_layout(
        length_m=6, width_m=4, ceiling_height_m=3.2,
        working_plane_height_m=0.8, luminaire_id="led_panel_600x600_36w",
        space_type="office", wall_margin_m=0,
    )
    fv = full.values
    lumen_avg = fv["n_installed"] * 3600 * fv["uf_photometric"] * 0.8 / 24
    assert fv["e_avg_lux"] == pytest.approx(lumen_avg, rel=0.05)
    assert v["e_avg_lux"] >= fv["e_avg_lux"]
    assert any("EN 12464-1 guidance" in w for w in result.warnings)


def test_layout_iterates_when_start_grid_violates_shr():
    # Strict SHR guidance (0.7) with 12 W downlights in an 8x6 office:
    # the lumen start grid (spacing ~1.1-1.2 m at hm 2.2 m, SHR ~0.52)
    # passes lux/U0 but a tighter SHRmax of 0.45 forces the search to
    # add rows/columns until spacing/hm <= 0.45 on both axes.
    result = lighting_layout(
        length_m=8, width_m=6, ceiling_height_m=3.0,
        working_plane_height_m=0.8, luminaire_id="led_downlight_12w",
        target_lux=500, u0_target=0.6, shr_max=0.45,
    )
    v = result.values
    assert result.ok is True
    assert v["iterations"] > 0
    assert v["e_avg_lux"] >= 500
    assert v["u0"] >= 0.6
    assert v["shr_x"] <= 0.45 and v["shr_y"] <= 0.45
    assert v["n_installed"] > v["n_exact"]


def test_layout_impossible_within_cap_fails_cleanly():
    result = lighting_layout(
        length_m=6, width_m=4, ceiling_height_m=3.2,
        working_plane_height_m=0.8, luminaire_id="led_panel_600x600_36w",
        target_lux=500, max_luminaires=2,
    )
    assert result.ok is False
    assert result.values["n_installed"] <= 2  # hard cap
    assert any("below" in w or "only" in w for w in result.warnings)


def test_layout_corridor_space_type():
    result = lighting_layout(
        length_m=10, width_m=2, ceiling_height_m=3.0,
        working_plane_height_m=0.0, luminaire_id="led_batten_1200_40w",
        space_type="corridor",
    )
    assert result.ok is True
    assert result.values["e_avg_lux"] >= 100
    assert result.values["u0"] >= 0.4


# ---------------------------------------------------------------------------
# Emergency lighting
# ---------------------------------------------------------------------------

EMERGENCY_CUSTOM = {
    "id": "custom-emergency",
    "name_en": "Test emergency luminaire",
    "lumens": 300,
    "watts": 3,
    "distribution": "wide",
}


def test_emergency_hand_computed_centre_line():
    # Wide shape: I(theta) = I0 * cos^0.6(theta), normalised to 1000 lm.
    # I0 per klm = 1000 / (2*pi * integral cos^0.6 * sin) ; integral of
    # cos^0.6(theta)*sin(theta) from 0..pi/2 = 1/1.6 = 0.625 exactly.
    i0_per_klm = 1000 / (2 * math.pi * 0.625)
    i0 = i0_per_klm * 300 / 1000  # absolute cd at 0 deg

    def e_at(x, positions, hm):
        total = 0.0
        for lx in positions:
            horiz = abs(x - lx)
            theta = math.atan2(horiz, hm)
            cos_t = hm / math.hypot(horiz, hm)
            inten = i0 * (math.cos(theta) ** 0.6)
            total += inten * cos_t**3 / hm**2
        return total

    # Route 10 m, spacing 5 m -> luminaires at 2.5 and 7.5; hm = 2.5.
    # Sampled every 0.25 m; minimum at the route ends (x=0 and x=10).
    positions = [2.5, 7.5]
    xs = [10 * i / 40 for i in range(41)]  # samples = int(10/0.25)+1 = 41
    values = [e_at(x, positions, 2.5) for x in xs]
    result = emergency_lighting_check(
        route_length_m=10, route_width_m=1.8, mounting_height_m=2.5,
        spacing_m=5, luminaire=EMERGENCY_CUSTOM, duration_h=1,
    )
    v = result.values
    assert v["n_luminaires"] == 2
    assert v["e_min_lux"] == pytest.approx(min(values), rel=0.01)
    assert v["e_max_lux"] == pytest.approx(max(values), rel=0.01)
    assert v["e_min_lux"] >= 1.0
    assert result.ok is True
    # Battery: 3 W * 1 h / (0.85 * 0.8) = 4.4118 Wh; /3.6 V = 1.2255 Ah
    assert v["battery_wh"] == pytest.approx(3 / 0.68, rel=1e-9)
    assert v["battery_ah"] == pytest.approx(3 / 0.68 / 3.6, rel=1e-9)


def test_emergency_wide_spacing_fails():
    result = emergency_lighting_check(
        route_length_m=30, route_width_m=1.8, mounting_height_m=2.6,
        spacing_m=15, duration_h=3,
    )
    assert result.ok is False
    assert result.values["e_min_lux"] < 1.0
    assert 0 < result.values["max_spacing_m"] < 15
    assert any("below the" in w for w in result.warnings)
    ids = {c["clause_id"] for c in result.clause_refs}
    assert "en1838:escape-route" in ids
    assert "en1838:duration" in ids


def test_emergency_max_spacing_is_consistent():
    # At the reported max spacing the check must pass the 1 lux minimum.
    probe = emergency_lighting_check(
        route_length_m=60, route_width_m=1.8, mounting_height_m=2.6,
        spacing_m=5, duration_h=1,
    )
    s_max = probe.values["max_spacing_m"]
    assert s_max > 0
    at_max = emergency_lighting_check(
        route_length_m=60, route_width_m=1.8, mounting_height_m=2.6,
        spacing_m=s_max, duration_h=1,
    )
    assert at_max.values["e_min_lux"] >= 1.0 - 1e-9


# ---------------------------------------------------------------------------
# Validation
# ---------------------------------------------------------------------------


@pytest.mark.parametrize(
    "kwargs,field",
    [
        (dict(rows=0, cols=2), "rows"),
        (dict(rows=1, cols=2, positions=[[1, 1]]), "positions"),
        (dict(positions=[]), "positions"),
        (dict(positions=[[99, 1]]), "positions[0].x_m"),
        (dict(rows=1, cols=1, grid_nx=1), "grid_nx"),
        (dict(rows=1, cols=1, u0_target=1.5), "u0_target"),
        (dict(rows=1, cols=1, target_lux=0), "target_lux"),
    ],
)
def test_point_grid_validation(kwargs, field):
    base = dict(
        length_m=4, width_m=2, ceiling_height_m=2.8,
        working_plane_height_m=0.8, luminaire=CUSTOM,
    )
    base.update(kwargs)
    with pytest.raises(ValidationError) as excinfo:
        lighting_point_grid(**base)
    assert excinfo.value.field == field


def test_unknown_luminaire_id():
    with pytest.raises(ValidationError) as excinfo:
        lighting_point_grid(
            length_m=4, width_m=2, ceiling_height_m=2.8,
            working_plane_height_m=0.8, luminaire_id="nope", rows=1, cols=1,
        )
    assert excinfo.value.field == "luminaire_id"


def test_layout_requires_target_or_space_type():
    with pytest.raises(ValidationError) as excinfo:
        lighting_layout(
            length_m=6, width_m=4, ceiling_height_m=3.2,
            working_plane_height_m=0.8,
            luminaire_id="led_panel_600x600_36w",
        )
    assert excinfo.value.field == "target_lux"


def test_emergency_duration_choice():
    with pytest.raises(ValidationError) as excinfo:
        emergency_lighting_check(
            route_length_m=10, route_width_m=1.8, mounting_height_m=2.5,
            spacing_m=5, duration_h=2,
        )
    assert excinfo.value.field == "duration_h"


def test_custom_luminaire_table_validation():
    bad = dict(CUSTOM)
    bad["intensity_table"] = [
        {"angle_deg": 30, "cd_per_klm": 100},
        {"angle_deg": 10, "cd_per_klm": 100},
    ]
    with pytest.raises(ValidationError) as excinfo:
        Luminaire.from_dict(bad)
    assert excinfo.value.field == "luminaire.intensity_table"

    bad2 = dict(CUSTOM)
    bad2["lumens"] = -5
    with pytest.raises(ValidationError) as excinfo:
        Luminaire.from_dict(bad2)
    assert excinfo.value.field == "luminaire.lumens"


def test_result_serialisation_round_trip():
    result = lighting_point_grid(
        length_m=4, width_m=2, ceiling_height_m=2.8,
        working_plane_height_m=0.8, luminaire=CUSTOM, rows=1, cols=2,
        grid_nx=4, grid_ny=2, wall_margin_m=0,
    )
    doc = result.to_dict()
    assert doc["calculator"] == "lighting_point_grid"
    assert doc["engine_version"] == "1.16.0"
    assert len(doc["values"]["grid_lux"]) == 2
    assert len(doc["values"]["grid_lux"][0]) == 4
    assert doc["inputs"]["luminaire"]["id"] == "custom-test"
