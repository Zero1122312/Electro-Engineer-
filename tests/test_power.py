"""Phase 5 power calculators: hand-computed checks + behaviour tests.

Expected values below were computed by hand from the specification
formulas (see calculation_engine/power.py docstring), independently of
the implementation. Reference vectors S-X in reference_vectors.json
lock the same numbers for the Dart mirror.
"""

import math

import pytest

from calculation_engine import (
    ValidationError,
    earthing_resistance,
    generate_sld,
    pf_correction,
    select_incoming_device,
    size_generator,
    size_transformer,
    size_ups,
)
from calculation_engine.power import EXTENDED_BREAKER_SERIES

SQRT3 = math.sqrt(3.0)


# ---------------------------------------------------------------------------
# Transformer
# ---------------------------------------------------------------------------

def test_transformer_hand_computed():
    r = size_transformer(demand_kva=400, loading_target=0.8, pf=0.9)
    v = r.values
    assert v["required_kva"] == pytest.approx(500.0, rel=1e-9)
    assert v["selected_kva"] == 500
    assert v["loading_pct"] == pytest.approx(80.0, rel=1e-9)
    assert v["rated_current_a"] == pytest.approx(500000 / (SQRT3 * 400), rel=1e-9)
    # Typical losses for 500 kVA: P0=930 W, Pk=5500 W.
    assert v["total_loss_w"] == pytest.approx(930 + 5500 * 0.64, rel=1e-9)
    assert v["efficiency_pct"] == pytest.approx(
        360000 / (360000 + 4450) * 100, rel=1e-9)
    assert v["annual_loss_kwh"] == pytest.approx(
        (930 + 5500 * 0.36) * 8760 / 1000, rel=1e-9)
    assert v["uk_pct_used"] == 4.0
    assert v["ik_terminal_ka"] == pytest.approx(
        500 / (SQRT3 * 0.4 * 0.04) / 1000, rel=1e-9)
    assert r.ok is True
    assert r.engine_version == "1.13.1"
    assert any(c["clause_id"] == "eg-code:power-supply" for c in r.clause_refs)


def test_transformer_kw_input_growth_and_parallel():
    r = size_transformer(demand_kw=360, pf=0.9, loading_target=0.8,
                         future_growth_pct=25, parallel_units=2)
    v = r.values
    assert v["demand_kva"] == pytest.approx(400.0, rel=1e-9)
    assert v["design_kva"] == pytest.approx(500.0, rel=1e-9)
    assert v["required_kva"] == pytest.approx(625.0, rel=1e-9)
    assert v["required_unit_kva"] == pytest.approx(312.5, rel=1e-9)
    assert v["selected_kva"] == 315
    assert v["loading_pct"] == pytest.approx(500 / 630 * 100, rel=1e-9)
    assert v["loading_now_pct"] == pytest.approx(400 / 630 * 100, rel=1e-9)
    assert any("Parallel operation" in w for w in r.warnings)


def test_transformer_oversize_and_validation():
    r = size_transformer(demand_kva=3000, loading_target=0.8)
    assert r.ok is False
    assert r.values["selected_kva"] is None
    with pytest.raises(ValidationError):
        size_transformer()
    with pytest.raises(ValidationError):
        size_transformer(demand_kva=100, demand_kw=90)
    with pytest.raises(ValidationError):
        size_transformer(demand_kva=100, loading_target=0)
    with pytest.raises(ValidationError):
        size_transformer(demand_kva=100, parallel_units=5)


# ---------------------------------------------------------------------------
# Generator
# ---------------------------------------------------------------------------

def test_generator_hand_computed_dol():
    r = size_generator(running_kw=100, running_pf=0.8,
                       largest_motor_kw=30, start_method="dol",
                       tank_litres=500)
    v = r.values
    motor_kva = 30 / (0.9 * 0.85)
    assert v["motor_kva"] == pytest.approx(motor_kva, rel=1e-9)
    assert v["starting_kva"] == pytest.approx(motor_kva * 6, rel=1e-9)
    assert v["peak_kva"] == pytest.approx(87.5 + motor_kva * 6, rel=1e-9)
    assert v["required_kva"] == pytest.approx(
        max(125 / 0.85, (motor_kva * 6 - motor_kva) / 0.6), rel=1e-9)
    assert v["selected_kva"] == 400
    assert v["voltage_dip_pct"] == pytest.approx(
        motor_kva * 6 / (motor_kva * 6 + 400 / 0.12) * 100, rel=1e-9)
    assert v["fuel_lph"] == pytest.approx(320 * (0.06 + 0.21 * (100 / 320)), rel=1e-9)
    assert v["runtime_h"] == pytest.approx(500 / v["fuel_lph"], rel=1e-9)
    assert r.ok is True


def test_generator_vsd_reduces_size():
    dol = size_generator(running_kw=100, largest_motor_kw=30, start_method="dol")
    vsd = size_generator(running_kw=100, largest_motor_kw=30, start_method="vsd")
    assert vsd.values["selected_kva"] < dol.values["selected_kva"]
    # Running requirement governs with VSD: 125/0.85 = 147.06 -> 150 kVA.
    assert vsd.values["selected_kva"] == 150


def test_generator_no_motor_and_validation():
    r = size_generator(running_kw=80, running_pf=0.8)
    assert r.values["starting_kva"] == 0.0
    assert r.values["selected_kva"] == 125  # 100/0.85 = 117.6 -> 125
    with pytest.raises(ValidationError):
        size_generator(running_kw=50, largest_motor_kw=60)
    with pytest.raises(ValidationError):
        size_generator(running_kw=50, start_method="magic")


# ---------------------------------------------------------------------------
# UPS
# ---------------------------------------------------------------------------

def test_ups_hand_computed():
    r = size_ups(load_kw=18, load_pf=0.9, autonomy_min=15)
    v = r.values
    assert v["load_kva"] == pytest.approx(20.0, rel=1e-9)
    assert v["selected_kva"] == 30
    wh = 18000 * 0.25 / (0.92 * 0.85 * 0.8)
    assert v["battery_wh"] == pytest.approx(wh, rel=1e-9)
    assert v["battery_ah"] == pytest.approx(wh / 192, rel=1e-9)
    assert v["blocks_per_string"] == 16
    assert v["block_ah"] == 38
    assert v["total_blocks"] == 16
    assert r.ok is True


def test_ups_parallel_strings_and_validation():
    r = size_ups(load_kw=100, autonomy_min=60, battery_voltage_v=240)
    assert r.values["strings"] >= 2
    assert r.values["total_blocks"] == 20 * r.values["strings"]
    with pytest.raises(ValidationError):
        size_ups(load_kw=10, battery_voltage_v=100)  # not a multiple of 12
    with pytest.raises(ValidationError):
        size_ups(load_kw=10, autonomy_min=0)


# ---------------------------------------------------------------------------
# PF correction
# ---------------------------------------------------------------------------

def test_pf_correction_hand_computed():
    r = pf_correction(load_kw=100, pf_initial=0.75, pf_target=0.95,
                      short_circuit_kva=10000)
    v = r.values
    tan = lambda pf: math.sqrt(1 - pf * pf) / pf
    assert v["q1_kvar"] == pytest.approx(100 * tan(0.75), rel=1e-9)
    assert v["qc_required_kvar"] == pytest.approx(
        100 * (tan(0.75) - tan(0.95)), rel=1e-9)
    assert v["bank_kvar"] == 60
    assert v["step_kvar"] == 5
    assert v["steps_count"] == 12
    assert v["achieved_pf"] == pytest.approx(
        100 / math.hypot(100, 100 * tan(0.75) - 60), rel=1e-9)
    assert v["capacitor_current_a"] == pytest.approx(60000 / (SQRT3 * 400), rel=1e-9)
    assert v["recommended_breaker_a"] == 160
    assert v["resonance_order"] == pytest.approx(math.sqrt(10000 / 60), rel=1e-9)
    assert v["detuned_recommended"] is False
    assert r.ok is True


def test_pf_resonance_and_harmonics_warnings():
    # Ssc chosen so hr = sqrt(Ssc/60) = 5 exactly -> detuned warning.
    r = pf_correction(load_kw=100, pf_initial=0.75, pf_target=0.95,
                      short_circuit_kva=1500)
    assert r.values["resonance_order"] == pytest.approx(5.0, rel=1e-9)
    assert r.values["detuned_recommended"] is True
    r2 = pf_correction(load_kw=100, pf_initial=0.75, harmonics_present=True)
    assert r2.values["detuned_recommended"] is True
    assert r2.values["resonance_order"] is None


def test_pf_validation():
    with pytest.raises(ValidationError):
        pf_correction(load_kw=100, pf_initial=0.95, pf_target=0.9)


# ---------------------------------------------------------------------------
# Earthing
# ---------------------------------------------------------------------------

def test_earthing_hand_computed():
    r = earthing_resistance(soil_resistivity_ohm_m=100, rod_count=4,
                            target_ohm=10, rcd_ma=30, plate_area_m2=0.5,
                            grid_area_m2=100, grid_length_m=120)
    v = r.values
    r1 = 100 / (2 * math.pi * 3) * math.log(4 * 3 / 0.016)
    assert v["r_single_rod_ohm"] == pytest.approx(r1, rel=1e-9)
    assert v["utilization_factor"] == pytest.approx(0.75, rel=1e-9)
    assert v["r_rods_ohm"] == pytest.approx(r1 / 3, rel=1e-9)
    assert v["required_rods"] == 5
    assert v["target_met"] is False
    assert r.ok is False
    assert v["r_plate_ohm"] == pytest.approx(
        100 / (4 * math.sqrt(0.5 / math.pi)), rel=1e-9)
    s20 = math.sqrt(2000)
    assert v["r_grid_ohm"] == pytest.approx(
        100 * (1 / 120 + 1 / s20 * (1 + 1 / (1 + 0.5 * s20))), rel=1e-9)
    assert v["max_ra_for_rcd_ohm"] == pytest.approx(50 / 0.03, rel=1e-9)


def test_earthing_tt_rcd_failure_and_spacing():
    r = earthing_resistance(soil_resistivity_ohm_m=500, rod_count=1,
                            rcd_ma=300)
    # R1 = 500/(2pi*3)*ln(750) ~ 175.6 ohm; max Ra for 300 mA = 166.7 ohm.
    assert r.ok is False
    assert any("TT with 300 mA RCD" in w for w in r.warnings)
    wide = earthing_resistance(soil_resistivity_ohm_m=100, rod_count=4,
                               rod_spacing_m=6)
    assert wide.values["utilization_factor"] == pytest.approx(0.80, rel=1e-9)
    assert wide.values["r_rods_ohm"] < earthing_resistance(
        soil_resistivity_ohm_m=100, rod_count=4).values["r_rods_ohm"]


def test_earthing_validation():
    with pytest.raises(ValidationError):
        earthing_resistance(soil_resistivity_ohm_m=100, grid_area_m2=50)
    with pytest.raises(ValidationError):
        earthing_resistance(soil_resistivity_ohm_m=-1)


# ---------------------------------------------------------------------------
# Extended incoming devices + panel integration
# ---------------------------------------------------------------------------

def test_select_incoming_device_extended():
    d = select_incoming_device(900, ik_ka=40)
    assert d == {"rating_a": 1000.0, "device_type": "MCCB",
                 "icu_ka": 50.0, "icu_ok": True}
    d = select_incoming_device(1700, ik_ka=70)
    assert d["rating_a"] == 2000.0 and d["device_type"] == "ACB"
    assert d["icu_ok"] is False  # 65 kA frame < 70 kA fault
    assert select_incoming_device(4000) is None
    ratings = [r for r, _, _ in EXTENDED_BREAKER_SERIES]
    assert ratings == sorted(ratings) and ratings[0] == 800 and ratings[-1] == 3200


def test_panel_incoming_above_630_uses_mccb():
    from calculation_engine import design_panel

    circuits = [
        {"name": f"C{i}", "current_a": 100, "pf": 0.9, "phases": 3,
         "length_m": 20, "breaker_in_a": 125, "cable_size_mm2": 50}
        for i in range(8)
    ]
    r = design_panel(
        panel={"name": "MDB", "phases": 3, "voltage_v": 400,
               "earthing_system": "TN"},
        circuits=circuits, ik_ka=25)
    v = r.values
    # Demand 8 x 100 A = 800 A -> 800 A MCCB incoming (Phase 5 data).
    assert v["incoming_in_a"] == 800
    assert v["incoming_device_type"] == "MCCB"
    assert v["incoming_icu_ka"] == 50.0
    assert v["incoming_icu_ok"] is True
    assert v["incoming_ok"] is True


# ---------------------------------------------------------------------------
# SLD generation
# ---------------------------------------------------------------------------

_PANEL = {"name": "MDB-1", "voltage_v": 400, "phases": 3,
          "earthing_system": "TN", "incoming_in_a": 250,
          "incoming_curve": "C", "busbar_suggested_a": 250, "ik_ka": 18.0}
_CIRCUITS = [
    {"name": "Lighting", "phases": 1, "assigned_phase": "L1",
     "breaker_in_a": 16, "breaker_curve": "B", "cable_size_mm2": 2.5,
     "length_m": 30, "demand_kw": 2.3, "rcd_ma": 30, "ok": True},
    {"name": "Sockets", "phases": 1, "assigned_phase": "L2",
     "breaker_in_a": 20, "breaker_curve": "C", "cable_size_mm2": 4,
     "length_m": 25, "demand_kw": 3.0, "rcd_ma": 30, "ok": True},
    {"name": "AC", "phases": 3, "breaker_in_a": 32, "breaker_curve": "C",
     "cable_size_mm2": 10, "length_m": 40, "demand_kw": 15, "ok": True},
]


def test_sld_structure_and_svg():
    r = generate_sld(panel=_PANEL, circuits=_CIRCUITS,
                     source={"label": "Transformer 500 kVA", "detail": "uk 4%"})
    v = r.values
    assert v["feeder_count"] == 3
    assert v["width_px"] == 640.0 and v["height_px"] == 560.0
    assert v["first_feeder_x"] == 115.0 and v["last_feeder_x"] == 415.0
    data = v["sld_data"]
    assert [n["kind"] for n in data["nodes"][:3]] == ["source", "breaker", "busbar"]
    assert len(data["edges"]) == 5
    svg = v["sld_svg"]
    assert svg.startswith("<svg") and svg.rstrip().endswith("</svg>")
    assert "MDB-1" in svg and "Lighting" in svg and "B16 A" in svg
    assert "2.5 mm²" in svg and "Transformer 500 kVA" in svg
    assert r.ok is True


def test_sld_failed_feeder_and_width_scaling():
    circuits = [dict(c) for c in _CIRCUITS]
    circuits[1]["ok"] = False
    many = circuits + [dict(_CIRCUITS[0], name=f"Extra {i}") for i in range(5)]
    r = generate_sld(panel=_PANEL, circuits=many)
    assert r.values["feeder_count"] == 8
    assert r.values["width_px"] == 2 * 40 + 8 * 150
    assert r.values["failed_feeders"] == 1
    assert r.ok is False
    assert "#c62828" in r.values["sld_svg"]


def test_sld_validation_and_escaping():
    with pytest.raises(ValidationError):
        generate_sld(panel=_PANEL, circuits=[])
    r = generate_sld(panel=dict(_PANEL, name="A & B <MDB>"),
                     circuits=_CIRCUITS[:1])
    assert "A &amp; B &lt;MDB&gt;" in r.values["sld_svg"]
