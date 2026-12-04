"""Cable-sizing tests. Expected values are hand-computed in each test from
the specification formulas and tables (written out literally here) — never
by calling engine internals.
"""

import math

import pytest

from calculation_engine import ValidationError, size_cable

SQ3 = math.sqrt(3.0)


def _ib_3ph(power_kw, voltage_v, pf):
    return power_kw * 1000 / (SQ3 * voltage_v * pf)


def _drop_3ph(current, length_m, size, pf, temp_c=70.0):
    rho_t = 0.0175 * (1 + 0.00393 * (temp_c - 20))  # copper
    r = rho_t * 1000 / size
    sin_phi = math.sqrt(1 - pf**2)
    return SQ3 * current * (length_m / 1000) * (r * pf + 0.08 * sin_phi)


def test_reference_case_b():
    # Hand calculation (spec reference case B):
    # Ib = 15000/(sqrt3*400*0.85) = 25.47 A; In = 32 A
    # kt = sqrt(30/40) = 0.86603; It = 36.95 A -> 6 mm2 (36 A) insufficient
    # -> 10 mm2 (Iz0 = 50 A); Iz = 43.30 A; 25.47 <= 32 <= 43.30 OK
    # dV = sqrt3*25.47*0.03*(2.093875*0.85 + 0.08*0.52678) = 2.411 V (0.603 %)
    ib = _ib_3ph(15, 400, 0.85)
    kt = math.sqrt(30 / 40)
    it = 32 / kt
    iz = 50 * kt
    dv = _drop_3ph(ib, 30, 10, 0.85)

    result = size_cable(reference="iec_typical", 
        load_power_kw=15, phases=3, voltage_v=400, pf=0.85, material="Cu",
        insulation="PVC", ambient_temp_c=40, grouped_circuits=1, length_m=30,
        voltage_drop_limit_pct=5.0,
    )

    v = result.values
    assert result.ok is True
    assert v["ib_a"] == pytest.approx(ib, rel=1e-3)
    assert v["ib_a"] == pytest.approx(25.47, rel=1e-3)
    assert v["breaker_in_a"] == 32
    assert v["kt"] == pytest.approx(0.86603, rel=1e-3)
    assert v["kg"] == pytest.approx(1.0)
    assert v["it_a"] == pytest.approx(it, rel=1e-3)
    assert v["it_a"] == pytest.approx(36.95, rel=1e-3)
    assert v["selected_size_mm2"] == 10
    assert v["iz0_a"] == pytest.approx(50)
    assert v["iz_a"] == pytest.approx(iz, rel=1e-3)
    assert v["iz_a"] == pytest.approx(43.30, rel=1e-3)
    assert v["coordination_ok"] is True
    assert v["voltage_drop_v"] == pytest.approx(dv, rel=1e-3)
    assert v["voltage_drop_v"] == pytest.approx(2.411, rel=1e-3)
    assert v["voltage_drop_pct"] == pytest.approx(0.603, rel=1e-3)
    assert "sc_min_size_mm2" not in v  # SC check not requested
    # Typical-data disclaimer must ride along with the result.
    assert any("verify against licensed current IEC 60364-5-52" in a
               for a in result.assumptions)


def test_design_current_path_matches_power_path():
    ib = _ib_3ph(15, 400, 0.85)
    result = size_cable(reference="iec_typical", 
        design_current_a=ib, phases=3, voltage_v=400, pf=0.85, material="Cu",
        insulation="PVC", ambient_temp_c=40, grouped_circuits=1, length_m=30,
    )
    assert result.values["breaker_in_a"] == 32
    assert result.values["selected_size_mm2"] == 10
    assert result.ok is True


def test_voltage_drop_drives_upsize_on_long_run():
    # Ta=30 -> kt=1, It=32 A -> ampacity size is 6 mm2 (Iz0=36 A).
    # At 200 m the 6 mm2 drop is 6.64 % > 5 %, so the engine must upsize
    # to 10 mm2 (drop 4.02 %).
    ib = _ib_3ph(15, 400, 0.85)
    dv6 = _drop_3ph(ib, 200, 6, 0.85)
    dv10 = _drop_3ph(ib, 200, 10, 0.85)
    assert dv6 / 400 * 100 > 5.0  # hand check: 6 mm2 really fails
    assert dv10 / 400 * 100 < 5.0

    result = size_cable(reference="iec_typical", 
        load_power_kw=15, phases=3, voltage_v=400, pf=0.85, material="Cu",
        insulation="PVC", ambient_temp_c=30, grouped_circuits=1, length_m=200,
        voltage_drop_limit_pct=5.0,
    )
    v = result.values
    assert result.ok is True
    assert v["it_a"] == pytest.approx(32.0, rel=1e-3)
    assert v["selected_size_mm2"] == 10
    assert v["voltage_drop_v"] == pytest.approx(dv10, rel=1e-3)
    assert v["voltage_drop_pct"] == pytest.approx(dv10 / 400 * 100, rel=1e-3)
    assert any("increase size" in s for s in result.steps)


def test_short_circuit_thermal_check_increases_size():
    # S >= Isc*sqrt(t)/k = 6000*sqrt(0.4)/115 = 33.0 mm2 -> 35 mm2.
    # Ampacity alone would give 6 mm2 (It=32 A at Ta=30).
    sc_min = 6000 * math.sqrt(0.4) / 115
    assert 25 < sc_min <= 35

    result = size_cable(reference="iec_typical", 
        load_power_kw=15, phases=3, voltage_v=400, pf=0.85, material="Cu",
        insulation="PVC", ambient_temp_c=30, grouped_circuits=1, length_m=30,
        short_circuit_ka=6, disconnection_time_s=0.4,
    )
    v = result.values
    assert result.ok is True
    assert v["sc_min_size_mm2"] == pytest.approx(sc_min, rel=1e-3)
    assert v["sc_min_size_mm2"] == pytest.approx(33.0, rel=1e-3)
    assert v["selected_size_mm2"] == 35
    assert v["iz0_a"] == pytest.approx(103)
    ib = _ib_3ph(15, 400, 0.85)
    assert v["voltage_drop_v"] == pytest.approx(_drop_3ph(ib, 30, 35, 0.85), rel=1e-3)


def test_grouping_factor_three_circuits():
    # kg(3) = 0.70; It = 32/0.70 = 45.71 A -> 10 mm2 (50 A); Iz = 35 A.
    result = size_cable(reference="iec_typical", 
        load_power_kw=15, phases=3, voltage_v=400, pf=0.85, material="Cu",
        insulation="PVC", ambient_temp_c=30, grouped_circuits=3, length_m=30,
    )
    v = result.values
    assert v["kg"] == pytest.approx(0.70, rel=1e-3)
    assert v["it_a"] == pytest.approx(32 / 0.70, rel=1e-3)
    assert v["selected_size_mm2"] == 10
    assert v["iz_a"] == pytest.approx(35.0, rel=1e-3)
    assert v["coordination_ok"] is True
    assert result.ok is True


def test_grouping_between_table_keys_uses_next_lower_factor():
    # 10 grouped circuits: tabulated keys 9 (0.50) and 12 (0.45); the
    # conservative next-lower factor 0.45 must be used and noted.
    result = size_cable(reference="iec_typical", 
        load_power_kw=15, phases=3, voltage_v=400, pf=0.85, material="Cu",
        insulation="PVC", ambient_temp_c=30, grouped_circuits=10, length_m=30,
    )
    assert result.values["kg"] == pytest.approx(0.45, rel=1e-3)
    assert any("next-lower" in a for a in result.assumptions)


def test_aluminium_xlpe_selection():
    # P=30 kW: Ib = 50.94 A; In = 63 A; kt=1 (Ta=30); It=63 A.
    # Al/XLPE: 16 mm2 = 60 A (insufficient) -> 25 mm2 = 76 A.
    ib = _ib_3ph(30, 400, 0.85)
    assert ib == pytest.approx(50.94, rel=1e-3)
    rho_t_al = 0.0282 * (1 + 0.00403 * 70)  # at XLPE Tmax 90 C
    r25 = rho_t_al * 1000 / 25
    sin_phi = math.sqrt(1 - 0.85**2)
    dv = SQ3 * ib * 0.05 * (r25 * 0.85 + 0.08 * sin_phi)

    result = size_cable(reference="iec_typical", 
        load_power_kw=30, phases=3, voltage_v=400, pf=0.85, material="Al",
        insulation="XLPE", ambient_temp_c=30, grouped_circuits=1, length_m=50,
    )
    v = result.values
    assert result.ok is True
    assert v["breaker_in_a"] == 63
    assert v["selected_size_mm2"] == 25
    assert v["iz0_a"] == pytest.approx(76)
    assert v["voltage_drop_v"] == pytest.approx(dv, rel=1e-3)
    assert v["voltage_drop_pct"] == pytest.approx(dv / 400 * 100, rel=1e-3)
    assert any("below 16 mm² are not offered" in a for a in result.assumptions)


def test_single_phase_sizing():
    # P=3 kW, 230 V, pf 0.95: Ib = 3000/(230*0.95) = 13.73 A; In = 16 A.
    # Ta=30 -> kt=1; It=16 A -> 2.5 mm2 (21 A). Drop at 2.5 mm2 over 20 m:
    ib = 3000 / (230 * 0.95)
    rho_t = 0.0175 * (1 + 0.00393 * 50)
    r = rho_t * 1000 / 2.5
    sin_phi = math.sqrt(1 - 0.95**2)
    dv = 2 * ib * 0.02 * (r * 0.95 + 0.08 * sin_phi)

    result = size_cable(reference="iec_typical", 
        load_power_kw=3, phases=1, voltage_v=230, pf=0.95, material="Cu",
        insulation="PVC", ambient_temp_c=30, grouped_circuits=1, length_m=20,
    )
    v = result.values
    assert v["ib_a"] == pytest.approx(ib, rel=1e-3)
    assert v["breaker_in_a"] == 16
    assert v["selected_size_mm2"] == 2.5
    assert v["voltage_drop_v"] == pytest.approx(dv, rel=1e-3)
    assert result.ok is True


def test_current_above_largest_breaker_fails_cleanly():
    result = size_cable(reference="iec_typical", design_current_a=700, phases=3, voltage_v=400, pf=0.9,
                        length_m=50)
    assert result.ok is False
    assert result.values["breaker_in_a"] is None
    assert result.values["selected_size_mm2"] is None
    assert any("630 A" in w for w in result.warnings)


def test_voltage_drop_impossible_even_at_largest_size():
    # 5 km run: even 300 mm2 drops ~5.6 % > 5 % limit.
    ib = _ib_3ph(15, 400, 0.85)
    dv300 = _drop_3ph(ib, 5000, 300, 0.85)
    assert dv300 / 400 * 100 > 5.0

    result = size_cable(reference="iec_typical", 
        load_power_kw=15, phases=3, voltage_v=400, pf=0.85, material="Cu",
        insulation="PVC", ambient_temp_c=30, grouped_circuits=1, length_m=5000,
        voltage_drop_limit_pct=5.0,
    )
    assert result.ok is False
    assert result.values["selected_size_mm2"] == 300
    assert result.values["voltage_drop_pct"] == pytest.approx(
        dv300 / 400 * 100, rel=1e-3
    )
    assert any("exceeds the limit" in w for w in result.warnings)


def test_ampacity_beyond_largest_cable_fails_cleanly():
    # Ib=620 A -> In=630 A; grouped=20 -> kg=0.38; It=1658 A >> 461 A max.
    result = size_cable(reference="iec_typical", 
        design_current_a=620, phases=3, voltage_v=400, pf=0.9,
        material="Cu", insulation="XLPE", ambient_temp_c=30,
        grouped_circuits=20, length_m=10,
    )
    assert result.ok is False
    assert result.values["selected_size_mm2"] is None
    assert result.values["breaker_in_a"] == 630
    assert result.values["it_a"] == pytest.approx(630 / 0.38, rel=1e-3)


@pytest.mark.parametrize(
    "overrides,field",
    [
        ({"pf": 0}, "pf"),
        ({"pf": 1.2}, "pf"),
        ({"length_m": -5}, "length_m"),
        ({"length_m": 0}, "length_m"),
        ({"load_power_kw": 0}, "load_power_kw"),
        ({"ambient_temp_c": 70}, "ambient_temp_c"),   # Ta >= Tmax (PVC)
        ({"ambient_temp_c": 61}, "ambient_temp_c"),   # outside -10..60
        ({"ambient_temp_c": -20}, "ambient_temp_c"),
        ({"grouped_circuits": 21}, "grouped_circuits"),
        ({"grouped_circuits": 0}, "grouped_circuits"),
        ({"phases": 2}, "phases"),
        ({"material": "Steel"}, "material"),
        ({"insulation": "EPR"}, "insulation"),
        ({"voltage_drop_limit_pct": 0}, "voltage_drop_limit_pct"),
        ({"short_circuit_ka": 6}, "short_circuit_ka"),  # t missing
        ({"disconnection_time_s": 0.4}, "short_circuit_ka"),  # Isc missing
        ({"short_circuit_ka": 0, "disconnection_time_s": 0.4}, "short_circuit_ka"),
        ({"short_circuit_ka": 6, "disconnection_time_s": 0}, "disconnection_time_s"),
    ],
)
def test_invalid_inputs_raise_validation_error(overrides, field):
    kwargs = dict(
        load_power_kw=15, phases=3, voltage_v=400, pf=0.85, material="Cu",
        insulation="PVC", ambient_temp_c=30, grouped_circuits=1, length_m=30,
    )
    kwargs.update(overrides)
    with pytest.raises(ValidationError) as excinfo:
        size_cable(reference="iec_typical", **kwargs)
    assert excinfo.value.field == field


def test_both_and_neither_load_definitions_rejected():
    with pytest.raises(ValidationError):
        size_cable(reference="iec_typical", load_power_kw=15, design_current_a=25, phases=3,
                   voltage_v=400, pf=0.85, length_m=30)
    with pytest.raises(ValidationError):
        size_cable(reference="iec_typical", phases=3, voltage_v=400, pf=0.85, length_m=30)


def test_power_path_requires_voltage_and_pf():
    with pytest.raises(ValidationError) as excinfo:
        size_cable(reference="iec_typical", load_power_kw=15, phases=3, pf=0.85, length_m=30)
    assert excinfo.value.field == "voltage_v"
    with pytest.raises(ValidationError) as excinfo:
        size_cable(reference="iec_typical", load_power_kw=15, phases=3, voltage_v=400, length_m=30)
    assert excinfo.value.field == "pf"


def test_missing_length_rejected():
    with pytest.raises(ValidationError) as excinfo:
        size_cable(reference="iec_typical", load_power_kw=15, phases=3, voltage_v=400, pf=0.85)
    assert excinfo.value.field == "length_m"
