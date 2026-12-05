"""Phase 7 site & testing tests — hand-computed vectors.

Reference hand calculations (independent of the engine):

Insulation (AF): 2.0 MOhm at 30 degC corrects to
2.0 x 2^((30-20)/10) = 4.0 MOhm at 20 degC; minimum 0.5 MOhm
(<= 500 V band) -> margin 8.0, PASS.

Loop (AG): C16 -> Ia = 10 x 16 = 160 A; Zs_max = 230/160 = 1.4375
ohm; PFC = 230/0.8 = 287.5 A; 80 % limit 1.15 ohm; TN final
disconnection 0.4 s.

RCD (AH): 30 mA general: 180 ms <= 300 PASS; 25 ms <= 40 PASS;
ramp 22 mA in (15, 30] PASS.

Earth electrode (AI): TT target 50/0.03 = 1666.67 ohm; touch
voltage 18 x 0.03 = 0.54 V; probes for 3 m electrode: 15 m and
0.62 x 15 = 9.3 m.

Continuity (AJ): rho Cu 20C = 0.0175; R1 = 0.0175/2.5x30 = 0.21;
R2 = 0.0175/1.5x30 = 0.35; R1+R2 = 0.56 ohm. rho at 70C =
0.0175 x (1+0.00393x50) = 0.02093875 -> hot 0.67004 ohm. Measured
0.58 -> +3.571 %. Zs = 0.35 + 0.67004 = 1.02004 <= 1.4375 PASS.

Session (AK): 4/5 pass -> 80 %, overall FAIL (one RCD failure).

Checklist (AL): final panel = 8 base visual + 2 final visual = 10;
7 base tests + 1 final test = 8; total 18.
"""

import pytest

from calculation_engine import (
    ValidationError,
    commissioning_checklist,
    commissioning_checklist_items,
    continuity_r1r2,
    earth_electrode_test,
    earth_fault_loop_test,
    insulation_resistance_test,
    make_test_record,
    rcd_test,
)
from calculation_engine import test_session_summary as session_summary


def test_insulation_pass_with_temperature_correction():
    r = insulation_resistance_test(
        measured_mohm=2.0, circuit_voltage_v=400,
        test_voltage_v=500, ambient_temp_c=30)
    assert r.ok
    assert r.values["corrected_resistance_mohm"] == pytest.approx(4.0)
    assert r.values["margin_ratio"] == pytest.approx(8.0)
    assert r.engine_version == "1.13.1"
    assert r.clause_refs  # IEC 60364-6 linked


def test_insulation_bands_and_failure():
    r = insulation_resistance_test(measured_mohm=0.4, circuit_voltage_v=230)
    assert not r.ok
    assert r.values["min_required_mohm"] == 0.5
    assert r.values["recommended_test_voltage_v"] == 500.0
    r = insulation_resistance_test(measured_mohm=0.8, circuit_voltage_v=690)
    assert not r.ok
    assert r.values["min_required_mohm"] == 1.0
    assert r.values["recommended_test_voltage_v"] == 1000.0
    r = insulation_resistance_test(
        measured_mohm=0.6, circuit_kind="selv_pelv")
    assert r.ok
    assert r.values["recommended_test_voltage_v"] == 250.0


def test_insulation_low_test_voltage_warns():
    r = insulation_resistance_test(
        measured_mohm=5.0, circuit_voltage_v=400, test_voltage_v=250)
    assert r.ok
    assert any("below the recommended" in w for w in r.warnings)


def test_loop_impedance_pass_and_values():
    r = earth_fault_loop_test(
        measured_zs_ohm=0.8, u0_v=230, breaker_in_a=16, breaker_curve="C")
    assert r.ok
    assert r.values["zs_max_ohm"] == pytest.approx(1.4375)
    assert r.values["prospective_fault_current_a"] == pytest.approx(287.5)
    assert r.values["required_disconnection_time_s"] == 0.4


def test_loop_impedance_fail_and_80pct_band():
    r = earth_fault_loop_test(
        measured_zs_ohm=2.0, breaker_in_a=16, breaker_curve="C")
    assert not r.ok
    r = earth_fault_loop_test(
        measured_zs_ohm=1.3, breaker_in_a=16, breaker_curve="C")
    assert r.ok  # passes Zs_max but above the 80 % band
    assert any("80 %" in w for w in r.warnings)


def test_loop_impedance_rcd_criterion():
    r = earth_fault_loop_test(
        measured_zs_ohm=100.0, device_type="rcd", rcd_ma=30,
        earthing_system="TT")
    assert r.ok
    assert r.values["zs_max_ohm"] == pytest.approx(50 / 0.03)
    assert r.values["required_disconnection_time_s"] == 0.2
    with pytest.raises(ValidationError):
        earth_fault_loop_test(measured_zs_ohm=1.0, device_type="rcd")


def test_rcd_pass():
    r = rcd_test(idn_ma=30, trip_time_1x_ms=180, trip_time_5x_ms=25,
                 ramp_trip_ma=22)
    assert r.ok
    assert r.values["ramp_trip_factor"] == pytest.approx(22 / 30)


def test_rcd_failures():
    assert not rcd_test(idn_ma=30, trip_time_1x_ms=350).ok
    assert not rcd_test(idn_ma=30, trip_time_5x_ms=60).ok
    assert not rcd_test(idn_ma=30, ramp_trip_ma=12).ok   # trips too early
    assert not rcd_test(idn_ma=30, ramp_trip_ma=45).ok   # needs > 1xIdn
    # S-type: too fast at 1x fails the minimum time.
    assert not rcd_test(
        idn_ma=100, trip_time_1x_ms=50, rcd_type="s_type").ok
    assert rcd_test(
        idn_ma=100, trip_time_1x_ms=300, trip_time_5x_ms=100,
        rcd_type="s_type").ok
    with pytest.raises(ValidationError):
        rcd_test(idn_ma=30)


def test_earth_electrode_tt_and_probes():
    r = earth_electrode_test(
        measured_ra_ohm=18, idn_ma=30, electrode_length_m=3)
    assert r.ok
    assert r.values["target_ra_ohm"] == pytest.approx(50 / 0.03)
    assert r.values["touch_voltage_v"] == pytest.approx(0.54)
    assert r.values["current_probe_distance_m"] == 15.0
    assert r.values["voltage_probe_distance_m"] == pytest.approx(9.3)


def test_earth_electrode_target_and_seasonal():
    r = earth_electrode_test(
        measured_ra_ohm=8, target_ra_ohm=10, seasonal_factor=1.5)
    assert not r.ok  # 12 > 10 after correction
    assert r.values["corrected_ra_ohm"] == pytest.approx(12.0)
    with pytest.raises(ValidationError):
        earth_electrode_test(measured_ra_ohm=5)


def test_continuity_expected_and_verdicts():
    r = continuity_r1r2(
        length_m=30, phase_size_mm2=2.5, cpc_size_mm2=1.5,
        measured_ohm=0.58, ze_ohm=0.35, breaker_in_a=16,
        breaker_curve="C")
    assert r.ok
    assert r.values["expected_r1r2_ohm"] == pytest.approx(0.56)
    assert r.values["expected_r1r2_hot_ohm"] == pytest.approx(0.67004)
    assert r.values["zs_estimated_ohm"] == pytest.approx(1.02004)
    r = continuity_r1r2(
        length_m=30, phase_size_mm2=2.5, cpc_size_mm2=1.5,
        measured_ohm=0.9)
    assert not r.ok  # +60 % above expected


def test_session_summary_counts():
    r = session_summary(records=[
        {"test_type": "insulation", "verdict": "pass"},
        {"test_type": "insulation", "verdict": "pass"},
        {"test_type": "loop_impedance", "verdict": "pass"},
        {"test_type": "rcd", "verdict": "fail", "circuit_ref": "DB1"},
        {"test_type": "continuity", "verdict": "pass"},
    ])
    assert not r.ok
    assert r.values["pass_rate_pct"] == 80.0
    assert r.values["count_insulation"] == 2.0
    assert any("rcd:DB1" in w for w in r.warnings)
    with pytest.raises(ValidationError):
        session_summary(records=[])


def test_make_test_record_validation():
    rec = make_test_record(test_type="rcd", verdict="pass", tester="M.")
    assert rec["test_type"] == "rcd"
    with pytest.raises(ValidationError):
        make_test_record(test_type="bogus", verdict="pass")


def test_checklist_counts_and_variants():
    r = commissioning_checklist(panel_type="final")
    assert r.values["visual_items"] == 10.0
    assert r.values["test_items"] == 8.0
    items = commissioning_checklist_items(
        "main", earthing_system="TT", has_rcd=False, phases=1)
    ids = [i["id"] for i in items]
    assert "tst_rcd" not in ids
    assert "tst_phase_sequence" not in ids
    assert "vis_incoming" in ids
    assert items[0]["group"] == "visual"
    assert [i["order"] for i in items] == list(range(1, len(items) + 1))
