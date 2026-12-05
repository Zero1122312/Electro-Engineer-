"""Phase 4 panel-design tests: fault level, protection checks, balancing.

Expected values are hand-computed from the specification formulas
(independent of the engine implementation) — see the arithmetic in the
test comments.
"""

import math

import pytest

from calculation_engine import (
    ValidationError,
    design_panel,
    fault_level,
    required_disconnection_time_s,
)

VPH = 400 / math.sqrt(3)


# ---------------------------------------------------------------------------
# Fault level
# ---------------------------------------------------------------------------

def test_fault_transformer_hand_computed():
    # Zt = 0.05 * 400^2 / 500000 = 0.016 ohm; X/R=5 -> R=0.0031379, X=0.0156893
    # Cable 20 m 240 mm2 Cu: R = 0.0175*20/240 = 0.0014583, X = 0.08*0.02 = 0.0016
    # Ztot = hypot(0.0045962, 0.0172893) = 0.0178898
    # Ik = 1.05*230.9401/0.0178898 = 13.554 kA; kappa = 1.02+0.98*exp(-3*0.26584)
    r = fault_level(
        transformer_kva=500, uk_pct=5, xr_ratio=5,
        cable_chain=[{"length_m": 20, "size_mm2": 240}],
    )
    assert r.values["z_source_ohm"] == pytest.approx(0.016, rel=1e-9)
    assert r.values["ik_ka"] == pytest.approx(13.554498160610985, rel=1e-9)
    assert r.values["kappa"] == pytest.approx(1.461435296972859, rel=1e-9)
    assert r.values["ip_ka"] == pytest.approx(28.014187632920763, rel=1e-9)
    assert r.values["source_ik_ka"] == pytest.approx(15.155444566227676, rel=1e-9)
    assert r.values["ik_1ph_ka"] < r.values["ik_3ph_ka"]
    assert r.ok


def test_fault_utility_mva_and_no_cable():
    # Z = 400^2 / 250e6 = 0.00064 ohm -> Ik = 1.05*230.94/0.00064 = 378.9 kA
    r = fault_level(source_type="utility", utility_fault_mva=250, xr_ratio=10)
    assert r.values["ik_ka"] == pytest.approx(378.89, rel=1e-3)
    assert any("100 kA" in w for w in r.warnings)


def test_fault_single_phase_system():
    r = fault_level(
        voltage_v=230, phases=1, transformer_kva=100, uk_pct=4, xr_ratio=4,
        cable_chain=[{"length_m": 30, "size_mm2": 35}],
    )
    # Primary fault is the L-N loop fault.
    assert r.values["ik_ka"] == pytest.approx(r.values["ik_1ph_ka"], rel=1e-12)
    assert r.values["ik_ka"] > 0


def test_fault_validation():
    with pytest.raises(ValidationError):
        fault_level(source_type="transformer")  # missing kva/uk
    with pytest.raises(ValidationError):
        fault_level(source_type="utility")  # missing fault data
    with pytest.raises(ValidationError):
        fault_level(
            source_type="utility", utility_fault_mva=100, utility_ik_ka=10
        )  # both given
    with pytest.raises(ValidationError):
        fault_level(transformer_kva=500, uk_pct=5, cable_chain=[{"length_m": 0, "size_mm2": 50}])


def test_disconnection_times():
    assert required_disconnection_time_s("TN", "final", 16) == 0.4
    assert required_disconnection_time_s("TN", "final", 63) == 5.0
    assert required_disconnection_time_s("TN", "distribution", 16) == 5.0
    assert required_disconnection_time_s("TT", "final", 16) == 0.2
    assert required_disconnection_time_s("TT", "distribution", 16) == 1.0
    assert required_disconnection_time_s("IT", "final", 16) is None


# ---------------------------------------------------------------------------
# Panel design
# ---------------------------------------------------------------------------

def _db1():
    return design_panel(
        panel={"name": "DB-1", "phases": 3, "voltage_v": 400,
               "earthing_system": "TN", "diversity": 0.9},
        circuits=[
            {"name": "Lighting", "load_kw": 2.3, "pf": 0.95, "phases": 1,
             "phase": "L1", "length_m": 30, "breaker_curve": "B", "rcd_ma": 30},
            {"name": "Sockets", "load_kw": 3.68, "pf": 0.9, "phases": 1,
             "phase": "L2", "length_m": 25, "rcd_ma": 30},
            {"name": "AC", "load_kw": 7.5, "pf": 0.85, "phases": 3, "length_m": 20},
            {"name": "Water heater", "load_kw": 2.3, "pf": 1.0, "phases": 1,
             "length_m": 15, "rcd_ma": 30},
        ],
        fault={"source_type": "transformer", "transformer_kva": 500,
               "uk_pct": 5, "xr_ratio": 5,
               "cable_chain": [{"length_m": 20, "size_mm2": 240}]},
    )


def test_panel_hand_computed_totals():
    # Ib: Lighting 2300/(230.94*0.95)=10.4835; Sockets 3680/(230.94*0.9)=17.7054
    # AC 7500/(sqrt3*400*0.85)=12.7357; Heater 2300/230.94=9.9593 (auto -> L3)
    # Phases x0.9: L1=(10.4835+12.7357)*.9=20.8972; L2=(17.7054+12.7357)*.9=27.3970
    # L3=(9.9593+12.7357)*.9=20.4255; imbalance=(27.3970-20.4255)/22.9066=30.43%
    r = _db1()
    v = r.values
    assert v["phase_l1_a"] == pytest.approx(20.89721980525051, rel=1e-9)
    assert v["phase_l2_a"] == pytest.approx(27.39696836207477, rel=1e-9)
    assert v["phase_l3_a"] == pytest.approx(20.42546386161004, rel=1e-9)
    assert v["imbalance_pct"] == pytest.approx(30.43454511758566, rel=1e-9)
    assert v["demand_current_a"] == pytest.approx(27.39696836207477, rel=1e-9)
    assert v["incoming_in_a"] == 32
    assert v["busbar_suggested_a"] == 63
    assert v["neutral_current_a"] == pytest.approx(6.74800563026956, rel=1e-9)
    assert v["circuits_passed"] == 4 and v["circuits_failed"] == 0
    assert r.ok
    assert any("imbalance" in w.lower() for w in r.warnings)


def test_panel_circuit_checks():
    r = _db1()
    by_name = {c["name"]: c for c in r.values["circuits"]}
    light = by_name["Lighting"]
    # In=16 (B), It=16 -> 2.5 mm2 (Iz0=21); VD hand-check 2.174%;
    # Zs loop -> If = 430.9 A >= Ia = 5*16 = 80 A (instantaneous).
    # Hand check (Phase 15C supply-PE convention): source Z=0.016 ohm
    # (500 kVA, uk 5%), X/R=5 -> R=0.003138, X=0.015689; chain 20 m
    # 240 mm2 per conductor R=0.001458, X=0.0016, loop counts phase+PE
    # (x2) -> R0=0.006055, X0=0.018889; circuit 30 m 2.5/2.5 mm2 hot
    # rho=0.020939 -> Rloop=0.50253, Xloop=0.0048; Zs=0.509136 ohm;
    # If=0.95*230.94/0.509136=430.91 A.
    assert light["breaker_in_a"] == 16
    assert light["cable_size_mm2"] == 2.5
    assert light["vd_pct"] == pytest.approx(2.1739643859772024, rel=1e-6)
    assert light["fault_current_end_a"] == pytest.approx(430.91262421378707, rel=1e-6)
    assert light["disconnection_ok"] and light["disconnection_mode"] == "instantaneous"
    assert light["icu_required_ka"] == 15  # Ik = 13.55 kA -> next series 15
    assert light["coordination_ok"] and light["ok"]
    assert by_name["Water heater"]["assigned_phase"] == "L3"
    assert by_name["AC"]["assigned_phase"] == "L1+L2+L3"
    # Selectivity: incoming 32 / Sockets 20 = 1.6 -> partial indicative.
    assert by_name["Sockets"]["selectivity"] == "partial_indicative"
    assert by_name["Lighting"]["selectivity"] == "likely_indicative"  # 32/16 = 2.0


def test_panel_balance_suggestion():
    # Two heavy 1ph loads both pinned to L1 (movable): suggestion moves one.
    r = design_panel(
        panel={"name": "DB-B", "earthing_system": "TN"},
        circuits=[
            {"name": "A", "current_a": 20, "phases": 1, "phase": "L1", "length_m": 10},
            {"name": "B", "current_a": 20, "phases": 1, "phase": "L1", "length_m": 10},
            {"name": "C", "current_a": 5, "phases": 1, "phase": "L2", "length_m": 10},
        ],
        ik_ka=10,
    )
    sug = r.values["balance_suggestion"]
    assert sug, "expected a balance suggestion"
    assert sug["imbalance_pct"] < r.values["imbalance_pct"]
    assert len(sug["changes"]) >= 1


def test_panel_fixed_phase_not_moved():
    r = design_panel(
        panel={"name": "DB-F", "earthing_system": "TN"},
        circuits=[
            {"name": "A", "current_a": 20, "phases": 1, "phase": "L1",
             "fixed_phase": True, "length_m": 10},
            {"name": "B", "current_a": 20, "phases": 1, "phase": "L1",
             "fixed_phase": True, "length_m": 10},
        ],
        ik_ka=10,
    )
    assert r.values["balance_suggestion"] == {}


def test_panel_icu_failure():
    r = design_panel(
        panel={"name": "DB-I", "earthing_system": "TN"},
        circuits=[
            {"name": "Sockets", "current_a": 16, "phases": 1, "length_m": 10,
             "breaker_icu_ka": 6},
        ],
        ik_ka=13.55,
    )
    c = r.values["circuits"][0]
    assert c["icu_required_ka"] == 15
    assert c["icu_ok"] is False
    assert c["ok"] is False and r.ok is False


def test_panel_tt_disconnection_and_rcd():
    base = {"name": "Long run", "current_a": 16, "phases": 1,
            "length_m": 120, "breaker_curve": "C"}
    r = design_panel(panel={"name": "DB-T", "earthing_system": "TT"},
                     circuits=[dict(base)], ik_ka=6)
    c = r.values["circuits"][0]
    # TT loop includes Ra=20 ohm -> If ~ 10.7 A << Ia=160 A.
    assert c["fault_current_end_a"] < 20
    assert c["disconnection_ok"] is False
    assert c["rcd_ok"] is False
    assert r.ok is False
    # With a 30 mA RCD, fault protection is satisfied (If >> 5*Idn).
    r2 = design_panel(panel={"name": "DB-T", "earthing_system": "TT"},
                      circuits=[dict(base, rcd_ma=30)], ik_ka=6)
    c2 = r2.values["circuits"][0]
    assert c2["disconnection_ok"] is True
    assert c2["disconnection_mode"] == "rcd"
    assert c2["ok"] is True


def test_panel_long_circuit_disconnection_fail_tn():
    # 200 m of 2.5 mm2 given explicitly: Zs too high for C20 (Ia=200 A).
    r = design_panel(
        panel={"name": "DB-L", "earthing_system": "TN"},
        circuits=[{"name": "Far socket", "current_a": 16, "phases": 1,
                   "length_m": 200, "breaker_curve": "C",
                   "cable_size_mm2": 2.5, "vd_limit_pct": 50}],
        ik_ka=10,
    )
    c = r.values["circuits"][0]
    assert c["disconnection_ok"] is False
    assert c["max_length_m"] < 200
    assert r.ok is False


def test_panel_busbar_and_incoming_checks():
    r = design_panel(
        panel={"name": "DB-BB", "earthing_system": "TN",
               "incoming_in_a": 16, "busbar_rating_a": 63},
        circuits=[{"name": "Load", "current_a": 25, "phases": 3, "length_m": 10}],
        ik_ka=10,
    )
    assert r.values["incoming_ok"] is False  # 16 A < 25 A demand
    assert r.ok is False
    r2 = design_panel(
        panel={"name": "DB-BB", "earthing_system": "TN",
               "incoming_in_a": 100, "busbar_rating_a": 63},
        circuits=[{"name": "Load", "current_a": 25, "phases": 3, "length_m": 10}],
        ik_ka=10,
    )
    assert r2.values["busbar_ok"] is False
    assert r2.ok is False


def test_panel_enclosure_estimate():
    r = _db1()
    # incoming 32 A -> 4 modules; Lighting 2 (RCD), Sockets 2 (RCD),
    # AC 3, Heater 2 (RCD) = 13; +20% spare -> ceil(15.6)=16; rows=ceil(16/18)=1
    assert r.values["modules_used"] == 13
    assert r.values["modules_with_spare"] == 16
    assert r.values["enclosure_rows"] == 1


def test_panel_single_phase_panel():
    r = design_panel(
        panel={"name": "DB-1P", "phases": 1, "voltage_v": 230, "earthing_system": "TN"},
        circuits=[{"name": "Lights", "load_kw": 1.15, "pf": 1.0, "phases": 1, "length_m": 20}],
        ik_ka=6,
    )
    assert r.values["demand_current_a"] == pytest.approx(5.0, rel=1e-9)
    assert r.values["imbalance_pct"] == 0.0
    assert r.values["circuits"][0]["assigned_phase"] == "L1"
    assert r.ok


def test_panel_validation():
    with pytest.raises(ValidationError):
        design_panel(panel={"name": "X"}, circuits=[], ik_ka=10)
    with pytest.raises(ValidationError):
        design_panel(panel={"name": "X"},
                     circuits=[{"name": "A", "length_m": 10}], ik_ka=10)  # no load
    with pytest.raises(ValidationError):
        design_panel(panel={"name": "X"},
                     circuits=[{"name": "A", "current_a": 10, "length_m": 10}])  # no fault
    with pytest.raises(ValidationError):
        design_panel(panel={"name": "X", "phases": 1},
                     circuits=[{"name": "A", "current_a": 10, "phases": 3, "length_m": 10}],
                     ik_ka=10)
    with pytest.raises(ValidationError):
        design_panel(panel={"name": "X", "earthing_system": "XX"},
                     circuits=[{"name": "A", "current_a": 10, "length_m": 10}], ik_ka=10)


def test_panel_clause_refs_linked():
    r = _db1()
    ids = {c["clause_id"] for c in r.clause_refs}
    assert "iec60364-4-41:411" in ids
    assert "iec60364-4-43:433" in ids
    assert "iec60364-5-53:533" in ids
