"""Load-schedule tests. Expected values are hand-computed in each test
from the specification formulas — never by calling engine internals.
"""

import math

import pytest

from calculation_engine import ValidationError, load_schedule

SQ3 = math.sqrt(3.0)

REFERENCE_ITEMS = [
    {"name": "Lighting", "quantity": 10, "unit_power_w": 36, "pf": 0.95,
     "demand_factor": 0.9, "phases": 1},
    {"name": "Sockets", "quantity": 5, "unit_power_w": 200, "pf": 0.9,
     "demand_factor": 0.5, "phases": 1},
    {"name": "AC", "quantity": 1, "unit_power_w": 3000, "pf": 0.85,
     "demand_factor": 1.0, "phases": 3},
]


def test_reference_case_d():
    # Hand calculation (spec reference case D):
    # Connected = 360 + 1000 + 3000 = 4360 W
    # Demand W: lighting 324, sockets 500, AC 3000 -> 3824 W
    # Demand kVA: lighting 0.324/0.95=0.3411, sockets 0.5/0.9=0.5556,
    #             AC 3/0.85=3.5294 (1.1765/phase)
    # Greedy: sockets -> L1 (1.7320), lighting -> L2 (1.5175), L3 = 1.1765
    # avg = 1.4753; imbalance = (1.7320-1.1765)/1.4753 = 37.66 % -> warning
    # Demand current = 4426.0/(sqrt3*400) = 6.39 A -> breaker 10 A
    # Transformer: 4.4260*1.25 = 5.53 -> 25 kVA
    lighting_kva = 0.324 / 0.95
    sockets_kva = 0.5 / 0.9
    ac_kva = 3 / 0.85
    ac_per_phase = ac_kva / 3
    l1 = ac_per_phase + sockets_kva
    l2 = ac_per_phase + lighting_kva
    l3 = ac_per_phase
    demand_kva = lighting_kva + sockets_kva + ac_kva
    imbalance = (max(l1, l2, l3) - min(l1, l2, l3)) / (demand_kva / 3) * 100
    current = demand_kva * 1000 / (SQ3 * 400)

    result = load_schedule(REFERENCE_ITEMS)
    v = result.values

    # Phase 15C parity: ok is gated on the 15 % imbalance limit (Dart
    # semantics); case D imbalances at 37.66 % so ok is False.
    assert result.ok is False
    assert v["connected_kw"] == pytest.approx(4.36, rel=1e-3)
    assert v["connected_kva"] == pytest.approx(
        0.36 / 0.95 + 1.0 / 0.9 + ac_kva, rel=1e-3
    )
    assert v["demand_kw"] == pytest.approx(3.824, rel=1e-3)
    assert v["demand_kva"] == pytest.approx(demand_kva, rel=1e-3)
    assert v["demand_kva"] == pytest.approx(4.426, rel=1e-3)
    assert v["phase_l1_kva"] == pytest.approx(l1, rel=1e-3)
    assert v["phase_l1_kva"] == pytest.approx(1.7320, rel=1e-3)
    assert v["phase_l2_kva"] == pytest.approx(l2, rel=1e-3)
    assert v["phase_l2_kva"] == pytest.approx(1.5175, rel=1e-3)
    assert v["phase_l3_kva"] == pytest.approx(l3, rel=1e-3)
    assert v["phase_l3_kva"] == pytest.approx(1.1765, rel=1e-3)
    assert v["imbalance_pct"] == pytest.approx(imbalance, rel=1e-3)
    assert v["imbalance_pct"] == pytest.approx(37.66, rel=1e-3)
    assert v["demand_current_a"] == pytest.approx(current, rel=1e-3)
    assert v["demand_current_a"] == pytest.approx(6.39, rel=1e-3)
    assert v["suggested_breaker_a"] == 10
    assert v["suggested_transformer_kva"] == 25
    assert any("imbalance" in w.lower() for w in result.warnings)

    by_name = {item["name"]: item for item in v["items"]}
    assert by_name["Sockets"]["assigned_phase"] == "L1"
    assert by_name["Lighting"]["assigned_phase"] == "L2"
    assert by_name["AC"]["assigned_phases"] == ["L1", "L2", "L3"]
    assert by_name["Lighting"]["connected_w"] == pytest.approx(360)
    assert by_name["Lighting"]["demand_w"] == pytest.approx(324)
    assert by_name["Lighting"]["demand_kva"] == pytest.approx(lighting_kva, rel=1e-3)


def test_explicit_phase_assignment_is_honoured():
    items = [
        {"name": "Heater", "quantity": 1, "unit_power_w": 2000, "pf": 1.0,
         "demand_factor": 1.0, "phases": 1, "phase": "L3"},
        {"name": "Pump", "quantity": 1, "unit_power_w": 1000, "pf": 1.0,
         "demand_factor": 1.0, "phases": 1},
    ]
    result = load_schedule(items)
    v = result.values
    # Heater pinned to L3 (2 kVA); pump (1 kVA) greedily to lightest = L1.
    assert v["phase_l3_kva"] == pytest.approx(2.0, rel=1e-3)
    assert v["phase_l1_kva"] == pytest.approx(1.0, rel=1e-3)
    assert v["phase_l2_kva"] == pytest.approx(0.0, abs=1e-9)
    by_name = {item["name"]: item for item in v["items"]}
    assert by_name["Heater"]["assigned_phase"] == "L3"
    assert by_name["Pump"]["assigned_phase"] == "L1"


def test_balanced_three_phase_only_has_no_imbalance_warning():
    items = [
        {"name": "Motor", "quantity": 2, "unit_power_w": 5000, "pf": 0.9,
         "demand_factor": 0.8, "phases": 3},
    ]
    result = load_schedule(items)
    v = result.values
    demand_kva = 2 * 5000 * 0.8 / 1000 / 0.9
    assert v["demand_kva"] == pytest.approx(demand_kva, rel=1e-3)
    assert v["phase_l1_kva"] == pytest.approx(demand_kva / 3, rel=1e-3)
    assert v["imbalance_pct"] == pytest.approx(0.0, abs=1e-9)
    assert not any("imbalance" in w.lower() for w in result.warnings)
    # current = 8.8889 kVA -> 12.83 A -> breaker 16 A; transformer 11.11 -> 25
    assert v["demand_current_a"] == pytest.approx(
        demand_kva * 1000 / (SQ3 * 400), rel=1e-3
    )
    assert v["suggested_breaker_a"] == 16
    assert v["suggested_transformer_kva"] == 25


def test_overall_diversity_scales_demand_totals_and_phases():
    result = load_schedule(REFERENCE_ITEMS, overall_diversity=0.8)
    v = result.values
    # Connected totals unchanged; demand totals scaled by 0.8.
    assert v["connected_kw"] == pytest.approx(4.36, rel=1e-3)
    assert v["demand_kw"] == pytest.approx(3.824 * 0.8, rel=1e-3)
    assert v["demand_kva"] == pytest.approx(4.42602 * 0.8, rel=1e-3)
    phase_sum = v["phase_l1_kva"] + v["phase_l2_kva"] + v["phase_l3_kva"]
    assert phase_sum == pytest.approx(v["demand_kva"], rel=1e-3)
    # Uniform scaling leaves imbalance unchanged.
    assert v["imbalance_pct"] == pytest.approx(37.66, rel=1e-3)
    assert v["demand_current_a"] == pytest.approx(6.3884 * 0.8, rel=1e-3)


def test_breaker_and_transformer_overflow_warnings():
    items = [
        {"name": "Plant", "quantity": 1, "unit_power_w": 500_000, "pf": 1.0,
         "demand_factor": 1.0, "phases": 3},
    ]
    result = load_schedule(items)
    v = result.values
    # 500 kVA -> current 721.7 A > 630 A -> no breaker; transformer 625 -> 630
    assert v["demand_current_a"] == pytest.approx(500_000 / (SQ3 * 400), rel=1e-3)
    assert v["suggested_breaker_a"] is None
    assert v["suggested_transformer_kva"] == 630
    assert any("630 A" in w for w in result.warnings)

    huge = [
        {"name": "Plant", "quantity": 1, "unit_power_w": 3_000_000, "pf": 1.0,
         "demand_factor": 1.0, "phases": 3},
    ]
    result2 = load_schedule(huge)
    assert result2.values["suggested_transformer_kva"] is None
    assert any("2500 kVA" in w for w in result2.warnings)


def test_zero_demand_is_flagged_not_fatal():
    items = [
        {"name": "Spare", "quantity": 1, "unit_power_w": 1000, "pf": 0.9,
         "demand_factor": 0.0, "phases": 1},
    ]
    result = load_schedule(items)
    assert result.values["demand_kva"] == pytest.approx(0.0, abs=1e-12)
    assert result.values["imbalance_pct"] == pytest.approx(0.0, abs=1e-12)
    assert any("zero" in w.lower() for w in result.warnings)


def test_empty_items_rejected():
    with pytest.raises(ValidationError) as excinfo:
        load_schedule([])
    assert excinfo.value.field == "items"
    with pytest.raises(ValidationError):
        load_schedule(None)


@pytest.mark.parametrize(
    "item,field",
    [
        ({"name": "X", "quantity": 0, "unit_power_w": 100, "pf": 0.9, "phases": 1},
         "items[0].quantity"),
        ({"name": "X", "quantity": 2.5, "unit_power_w": 100, "pf": 0.9, "phases": 1},
         "items[0].quantity"),
        ({"name": "X", "quantity": 1, "unit_power_w": -100, "pf": 0.9, "phases": 1},
         "items[0].unit_power_w"),
        ({"name": "X", "quantity": 1, "unit_power_w": 100, "pf": 0, "phases": 1},
         "items[0].pf"),
        ({"name": "X", "quantity": 1, "unit_power_w": 100, "pf": 1.2, "phases": 1},
         "items[0].pf"),
        ({"name": "X", "quantity": 1, "unit_power_w": 100, "pf": 0.9,
          "demand_factor": 1.1, "phases": 1}, "items[0].demand_factor"),
        ({"name": "X", "quantity": 1, "unit_power_w": 100, "pf": 0.9,
          "demand_factor": -0.1, "phases": 1}, "items[0].demand_factor"),
        ({"name": "X", "quantity": 1, "unit_power_w": 100, "pf": 0.9, "phases": 2},
         "items[0].phases"),
        ({"name": "X", "quantity": 1, "unit_power_w": 100, "pf": 0.9, "phases": 1,
          "phase": "L4"}, "items[0].phase"),
        ({"name": "X", "quantity": 1, "unit_power_w": 100, "pf": 0.9, "phases": 3,
          "phase": "L1"}, "items[0].phase"),
        ({"quantity": 1, "unit_power_w": 100, "pf": 0.9, "phases": 1},
         "items[0].name"),
        ({"name": "X", "quantity": 1, "unit_power_w": 100, "phases": 1},
         "items[0].pf"),
    ],
)
def test_invalid_items_raise_validation_error(item, field):
    with pytest.raises(ValidationError) as excinfo:
        load_schedule([item])
    assert excinfo.value.field == field


@pytest.mark.parametrize("diversity", [0, -0.5, 1.5])
def test_invalid_overall_diversity_rejected(diversity):
    with pytest.raises(ValidationError) as excinfo:
        load_schedule(REFERENCE_ITEMS, overall_diversity=diversity)
    assert excinfo.value.field == "overall_diversity"


def test_invalid_voltage_rejected():
    with pytest.raises(ValidationError) as excinfo:
        load_schedule(REFERENCE_ITEMS, voltage_v=0)
    assert excinfo.value.field == "voltage_v"
