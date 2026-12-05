"""Earth-fault loop (Zs) tests — Phase 15C.

Expected values are hand-derived in the comments from the loop model:
source Z from uk% (X/R split), supply chain counted phase+PE (2x),
circuit conductors hot at Tmax, If = 0.95*U0/Zs, Ia = curve x In.
"""

import math

import pytest

from calculation_engine import ValidationError, earth_fault_loop

SQRT3 = math.sqrt(3.0)


def _hand_zs(*, kva=500, uk=5, xr=5, chain=(), length=30, size=2.5, pe=None,
             rho_hot=0.0175 * (1 + 0.00393 * 50), ra=0.0, x_km=0.08):
    """Independent loop-impedance arithmetic for the TN test cases."""
    z_src = (uk / 100.0) * 400.0**2 / (kva * 1000.0)
    r_src = z_src / math.sqrt(1 + xr * xr)
    x_src = xr * r_src
    r_chain = sum(0.0175 * l / s for l, s in chain)
    x_chain = sum(0.08 * l / 1000.0 for l, s in chain)
    r0 = r_src + 2 * r_chain
    x0 = x_src + 2 * x_chain
    pe = size if pe is None else pe
    r_loop = rho_hot * length * (1 / size + 1 / pe) + ra
    x_loop = 2 * x_km * length / 1000.0
    return math.hypot(r0 + r_loop, x0 + x_loop), r0, x0


def test_tn_pass_hand_computed():
    r = earth_fault_loop(transformer_kva=500, uk_pct=5, length_m=30,
                         size_mm2=2.5, breaker_in_a=16, breaker_curve="C")
    zs, r0, x0 = _hand_zs()
    u0 = 400 / SQRT3
    assert r.values["zs_ohm"] == pytest.approx(zs, rel=1e-9)
    assert r.values["if_a"] == pytest.approx(0.95 * u0 / zs, rel=1e-9)
    assert r.values["ia_a"] == 160
    assert r.values["zs_max_ohm"] == pytest.approx(0.95 * u0 / 160, rel=1e-9)
    assert r.values["zs_x_ia_v"] == pytest.approx(zs * 160, rel=1e-9)
    assert r.values["disc_mode"] == "instantaneous"
    assert r.values["t_req_s"] == 0.4
    assert r.ok
    assert r.warning_codes == ["warn_panel_guidance"]


def test_max_length_solves_zs_equals_zs_max():
    r = earth_fault_loop(transformer_kva=500, uk_pct=5, length_m=30,
                         size_mm2=2.5, breaker_in_a=16, breaker_curve="C")
    ml = r.values["max_length_m"]
    at_limit = earth_fault_loop(transformer_kva=500, uk_pct=5,
                                length_m=ml, size_mm2=2.5,
                                breaker_in_a=16, breaker_curve="C")
    assert at_limit.values["zs_ohm"] == pytest.approx(
        at_limit.values["zs_max_ohm"], rel=1e-6)


def test_tn_long_circuit_not_guaranteed():
    r = earth_fault_loop(transformer_kva=500, uk_pct=5, length_m=200,
                         size_mm2=1.5, breaker_in_a=16, breaker_curve="C")
    assert r.values["disc_mode"] == "not_guaranteed"
    assert not r.ok
    assert "warn_disconnection" in r.warning_codes
    assert r.values["zs_ohm"] > r.values["zs_max_ohm"]


def test_supply_chain_counts_phase_and_pe():
    r = earth_fault_loop(
        transformer_kva=500, uk_pct=5,
        cable_chain=[{"length_m": 50, "size_mm2": 95}],
        length_m=30, size_mm2=2.5, breaker_in_a=16, breaker_curve="C")
    zs, r0, x0 = _hand_zs(chain=[(50, 95)])
    assert r.values["r_source_loop_ohm"] == pytest.approx(r0, rel=1e-9)
    assert r.values["x_source_loop_ohm"] == pytest.approx(x0, rel=1e-9)
    assert r.values["zs_ohm"] == pytest.approx(zs, rel=1e-9)


def test_tt_rcd_clears_and_touch_ok():
    r = earth_fault_loop(transformer_kva=500, uk_pct=5, length_m=30,
                         size_mm2=2.5, breaker_in_a=16, breaker_curve="C",
                         earthing_system="TT", rcd_ma=30,
                         earth_electrode_ohm=100)
    # If = 0.95*230.94/100.506 = 2.183 A < Ia=160 but >= 5*30mA=0.15 A.
    assert r.values["disc_mode"] == "rcd"
    assert r.values["touch_voltage_v"] == pytest.approx(3.0)
    assert r.ok


def test_tt_touch_voltage_fail():
    r = earth_fault_loop(transformer_kva=500, uk_pct=5, length_m=30,
                         size_mm2=2.5, breaker_in_a=16, breaker_curve="C",
                         earthing_system="TT", rcd_ma=300,
                         earth_electrode_ohm=2000)
    assert r.values["touch_voltage_v"] == pytest.approx(600.0)
    assert not r.ok
    assert "warn_rcd_tt" in r.warning_codes


def test_tt_without_rcd_fails():
    r = earth_fault_loop(transformer_kva=500, uk_pct=5, length_m=30,
                         size_mm2=2.5, breaker_in_a=16, breaker_curve="C",
                         earthing_system="TT", earth_electrode_ohm=10)
    assert not r.ok
    assert "warn_rcd_tt" in r.warning_codes


def test_it_first_fault_alarm():
    r = earth_fault_loop(transformer_kva=500, uk_pct=5, length_m=30,
                         size_mm2=2.5, breaker_in_a=16, breaker_curve="C",
                         earthing_system="IT")
    assert r.values["disc_mode"] == "it_first_fault_alarm"
    assert r.values["disc_mode_code"] == 0
    assert r.values["t_req_s"] == 0
    assert "warn_it_first_fault" in r.warning_codes


def test_pe_adiabatic_minimum():
    r = earth_fault_loop(transformer_kva=500, uk_pct=5, length_m=10,
                         size_mm2=16, pe_size_mm2=1.5, breaker_in_a=63,
                         breaker_curve="D")
    # If >= Ia -> t_eff = 0.02 s; S_min = If*sqrt(0.02)/115 (Cu PVC).
    expected = r.values["if_a"] * math.sqrt(0.02) / 115
    assert r.values["pe_min_size_mm2"] == pytest.approx(expected, rel=1e-9)
    assert r.values["pe_ok"] == 0
    assert not r.ok
    assert "warn_sc_thermal" in r.warning_codes


def test_distribution_circuit_time_class():
    r = earth_fault_loop(transformer_kva=500, uk_pct=5, length_m=30,
                         size_mm2=2.5, breaker_in_a=16, breaker_curve="C",
                         circuit_type="distribution")
    assert r.values["t_req_s"] == 5.0


def test_validation_errors_carry_codes():
    with pytest.raises(ValidationError) as exc:
        earth_fault_loop(transformer_kva=500, uk_pct=5, length_m=30,
                         size_mm2=2.5, breaker_in_a=16, breaker_curve="X")
    assert exc.value.field == "breaker_curve"
    assert exc.value.code == "err_choice"
    with pytest.raises(ValidationError) as exc:
        earth_fault_loop(transformer_kva=500, uk_pct=5, length_m=0,
                         size_mm2=2.5, breaker_in_a=16)
    assert exc.value.field == "length_m"
    assert exc.value.code == "err_positive"
