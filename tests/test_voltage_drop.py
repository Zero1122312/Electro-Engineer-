"""Voltage-drop tests. Expected values are hand-computed in each test from
the specification formulas (rhoT, R, sin-phi, 3ph/1ph drop) — never by
calling engine internals.
"""

import math

import pytest

from calculation_engine import ValidationError, voltage_drop

SQ3 = math.sqrt(3.0)


def test_reference_case_a_three_phase():
    # Hand calculation (spec reference case A):
    # rhoT = 0.0175*(1+0.00393*50) = 0.02093875; R = 2.093875 ohm/km
    # sinphi = sqrt(1-0.81) = 0.43589
    # dV = sqrt3*40*0.05*(2.093875*0.9 + 0.08*0.43589) = 6.649 V; 1.662 %
    rho_t = 0.0175 * (1 + 0.00393 * 50)
    r_expected = rho_t * 1000 / 10
    sin_phi = math.sqrt(1 - 0.9**2)
    dv_expected = SQ3 * 40 * 0.05 * (r_expected * 0.9 + 0.08 * sin_phi)
    pct_expected = dv_expected / 400 * 100

    result = voltage_drop(
        current_a=40, length_m=50, size_mm2=10, material="Cu", phases=3,
        voltage_v=400, pf=0.9, conductor_temp_c=70, reactance_ohm_per_km=0.08,
    )

    assert result.ok is True
    assert result.values["r_ohm_per_km"] == pytest.approx(r_expected, rel=1e-3)
    assert result.values["r_ohm_per_km"] == pytest.approx(2.093875, rel=1e-3)
    assert result.values["x_ohm_per_km"] == pytest.approx(0.08, rel=1e-3)
    assert result.values["drop_v"] == pytest.approx(dv_expected, rel=1e-3)
    assert result.values["drop_v"] == pytest.approx(6.649, rel=1e-3)
    assert result.values["drop_pct"] == pytest.approx(pct_expected, rel=1e-3)
    assert result.values["drop_pct"] == pytest.approx(1.662, rel=1e-3)
    assert "within_limit" not in result.values  # no limit supplied
    assert result.steps  # worked steps present


def test_single_phase_drop():
    # I=16 A, L=25 m, Cu 2.5 mm2, 230 V, pf 0.95, T=70 C, X=0.08
    # R = 0.02093875*1000/2.5 = 8.3755; sinphi = sqrt(1-0.9025)=0.31224
    # dV = 2*16*0.025*(8.3755*0.95 + 0.08*0.31224) = 6.385 V; 2.776 %
    rho_t = 0.0175 * (1 + 0.00393 * 50)
    r_expected = rho_t * 1000 / 2.5
    sin_phi = math.sqrt(1 - 0.95**2)
    dv_expected = 2 * 16 * 0.025 * (r_expected * 0.95 + 0.08 * sin_phi)

    result = voltage_drop(
        current_a=16, length_m=25, size_mm2=2.5, material="Cu", phases=1,
        voltage_v=230, pf=0.95, conductor_temp_c=70,
    )

    assert result.values["r_ohm_per_km"] == pytest.approx(8.3755, rel=1e-3)
    assert result.values["drop_v"] == pytest.approx(dv_expected, rel=1e-3)
    assert result.values["drop_v"] == pytest.approx(6.385, rel=1e-3)
    assert result.values["drop_pct"] == pytest.approx(dv_expected / 230 * 100, rel=1e-3)
    assert result.values["drop_pct"] == pytest.approx(2.776, rel=1e-3)


def test_aluminium_and_default_xlpe_temperature():
    # Al 25 mm2, XLPE default temp 90 C: rhoT = 0.0282*(1+0.00403*70)
    rho_t = 0.0282 * (1 + 0.00403 * 70)
    r_expected = rho_t * 1000 / 25
    sin_phi = math.sqrt(1 - 0.85**2)
    dv_expected = SQ3 * 50 * 0.08 * (r_expected * 0.85 + 0.08 * sin_phi)

    result = voltage_drop(
        current_a=50, length_m=80, size_mm2=25, material="Al", phases=3,
        voltage_v=400, pf=0.85, insulation="XLPE",
    )

    assert result.inputs["conductor_temp_c"] == pytest.approx(90.0)
    assert result.values["r_ohm_per_km"] == pytest.approx(r_expected, rel=1e-3)
    assert result.values["drop_v"] == pytest.approx(dv_expected, rel=1e-3)


def test_default_temperature_without_insulation_is_70():
    result = voltage_drop(
        current_a=10, length_m=10, size_mm2=2.5, phases=1, voltage_v=230, pf=1.0,
    )
    assert result.inputs["conductor_temp_c"] == pytest.approx(70.0)
    # pf = 1 -> sinphi = 0, drop is purely resistive
    rho_t = 0.0175 * (1 + 0.00393 * 50)
    r_expected = rho_t * 1000 / 2.5
    assert result.values["drop_v"] == pytest.approx(2 * 10 * 0.01 * r_expected, rel=1e-3)


def test_limit_within_and_exceeded():
    base = dict(
        current_a=40, length_m=50, size_mm2=10, material="Cu", phases=3,
        voltage_v=400, pf=0.9, conductor_temp_c=70,
    )
    within = voltage_drop(**base, limit_pct=5.0)
    assert within.values["within_limit"] is True
    assert within.ok is True

    exceeded = voltage_drop(**base, limit_pct=1.0)
    assert exceeded.values["within_limit"] is False
    assert exceeded.ok is False
    assert any("exceeds the limit" in w for w in exceeded.warnings)


def test_low_pf_warning():
    result = voltage_drop(
        current_a=20, length_m=30, size_mm2=6, phases=3, voltage_v=400, pf=0.7,
        conductor_temp_c=70,
    )
    assert any("power-factor" in w.lower() for w in result.warnings)

    ok_pf = voltage_drop(
        current_a=20, length_m=30, size_mm2=6, phases=3, voltage_v=400, pf=0.85,
        conductor_temp_c=70,
    )
    assert not any("power-factor" in w.lower() for w in ok_pf.warnings)


@pytest.mark.parametrize(
    "overrides,field",
    [
        ({"pf": 0}, "pf"),
        ({"pf": 1.2}, "pf"),
        ({"pf": -0.5}, "pf"),
        ({"length_m": -10}, "length_m"),
        ({"length_m": 0}, "length_m"),
        ({"current_a": 0}, "current_a"),
        ({"size_mm2": 0}, "size_mm2"),
        ({"voltage_v": -400}, "voltage_v"),
        ({"phases": 2}, "phases"),
        ({"material": "Fe"}, "material"),
        ({"reactance_ohm_per_km": -0.1}, "reactance_ohm_per_km"),
        ({"limit_pct": 0}, "limit_pct"),
        ({"current_a": None}, "current_a"),
        ({"pf": None}, "pf"),
    ],
)
def test_invalid_inputs_raise_validation_error(overrides, field):
    kwargs = dict(
        current_a=40, length_m=50, size_mm2=10, material="Cu", phases=3,
        voltage_v=400, pf=0.9, conductor_temp_c=70,
    )
    kwargs.update(overrides)
    with pytest.raises(ValidationError) as excinfo:
        voltage_drop(**kwargs)
    assert excinfo.value.field == field
    assert excinfo.value.message
