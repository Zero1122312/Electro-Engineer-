"""Site & testing calculators (Phase 7): insulation-resistance
evaluation, earth-fault loop impedance (Zs) checking, RCD trip-test
evaluation, earth-electrode (fall-of-potential) evaluation, R1+R2
continuity expected-value calculation, structured test records with
session summaries, and IEC 60364-6 style commissioning checklists.

Method summary
--------------
Insulation resistance (IEC 60364-6 Table 6.1 structure): the minimum
insulation resistance and the DC test voltage depend on the circuit
nominal voltage — SELV/PELV: 0.5 MOhm at 250 V; circuits up to
500 V: 0.5 MOhm at 500 V; above 500 V: 1.0 MOhm at 1000 V. A
temperature correction is available: insulation resistance roughly
halves for every 10 degC rise, so a reading taken at T is corrected
to the 20 degC reference by R_ref = R_meas x 2**((T - 20)/10). The
verdict uses the corrected value when a temperature is supplied.

Earth-fault loop impedance: the maximum permissible Zs for automatic
disconnection is Zs_max = U0 / Ia, with Ia the current ensuring
disconnection within the required time — the upper magnetic-trip
threshold of the MCB curve (B: 5xIn, C: 10xIn, D: 20xIn, as in
Phase 4), or, for RCD fault protection, the touch-voltage criterion
Zs_max = 50 V / I_dn. The prospective fault current is U0 / Zs.
Because testers measure at ambient temperature while fault
conditions heat the conductors, the customary 80 % rule of thumb
(measured Zs should not exceed 0.8 x Zs_max) is reported as a
warning band. Required disconnection times reuse the Phase 4
IEC 60364-4-41 structure.

RCD tests: general (non-delayed) RCDs must trip within 300 ms at
1xI_dn and within 40 ms at 5xI_dn (30 mA additional-protection
devices); S-type (time-delayed) devices trip between 130 ms and
500 ms at 1xI_dn and within 150 ms at 5xI_dn. The ramp (rising
current) test must trip above 0.5xI_dn and at or below 1xI_dn.

Earth electrode: the fall-of-potential method places the current
probe at least 5x the electrode length/depth away and the voltage
probe at 62 % of that distance. The measured resistance is compared
with the target — an explicit target, or the TT touch-voltage limit
Ra <= 50 V / I_dn (Phase 5) — after an optional seasonal correction
factor for dry/frozen soil.

Continuity (R1+R2): the expected loop resistance of phase + CPC is
(rho_T/S_phase + rho_T/S_cpc) x L with rho_T the conductor
resistivity at the test temperature (Phase 1 units). A measured
value is accepted within a stated tolerance above the expected
value; with Ze supplied, the estimated Zs = Ze + (R1+R2) is checked
against Zs_max for the circuit device.

Test records: a record captures project/panel/circuit, test type,
instrument, measured values, verdict, tester and date. A session
summary counts pass/fail per test type and gives an overall verdict
(any failure fails the session). Commissioning checklists follow
the IEC 60364-6 sequence: visual inspection first, then the test
sequence (continuity, insulation, polarity, earth electrode, Zs,
RCD, functional), with panel-type additions.

All tabulated limits (insulation minima/test voltages, RCD trip
times, the 80 % Zs rule, probe-distance rules, continuity
tolerance) are guidance values — verify against licensed current
IEC 60364-6 / IEC 61008 / IEC 61557 and the Egyptian code before
professional release (see docs/TABLE_VERIFICATION.md).
"""

from __future__ import annotations

import math
from typing import Any

from .clause_links import clause_refs_for
from .panels import required_disconnection_time_s
from .result import CalculationResult
from .units import TMAX_C, resistivity_at_temp
from .validation import (
    ValidationError,
    require_choice,
    require_non_negative,
    require_positive,
    require_range,
)

_EPS = 1e-9

TESTING_GUIDANCE_DISCLAIMER = (
    "Insulation minima and test voltages, RCD trip-time limits, the "
    "80 % Zs rule of thumb, fall-of-potential probe rules and the "
    "continuity tolerance are guidance values — verify against "
    "licensed current IEC 60364-6, IEC 61008, IEC 61557 and the "
    "Egyptian code before professional release."
)

# ---------------------------------------------------------------------------
# Typical data tables (flagged — see docs/TABLE_VERIFICATION.md §2.27-2.31)
# ---------------------------------------------------------------------------

# Insulation resistance minima (MOhm) and DC test voltages (V) by
# circuit nominal voltage (IEC 60364-6 Table 6.1 structure).
INSULATION_TABLE: dict[str, tuple[float, float]] = {
    "selv_pelv": (0.5, 250.0),
    "up_to_500v": (0.5, 500.0),
    "above_500v": (1.0, 1000.0),
}
INSULATION_REFERENCE_TEMP_C = 20.0
INSULATION_TEMP_HALVING_C = 10.0  # resistance halves per 10 degC rise

# Upper magnetic-trip multiples of In per MCB curve (as Phase 4).
_CURVE_IA_MULTIPLE = {"B": 5.0, "C": 10.0, "D": 20.0}
ZS_AMBIENT_RULE_FACTOR = 0.8  # 80 % rule of thumb for ambient readings
TOUCH_VOLTAGE_LIMIT_V = 50.0

# RCD trip-time limits (ms): (max at 1xIdn, max at 5xIdn); S-type also
# has a minimum time at 1xIdn.
RCD_LIMITS_MS: dict[str, tuple[float, float, float]] = {
    # kind: (min_1x, max_1x, max_5x)
    "general": (0.0, 300.0, 40.0),
    "s_type": (130.0, 500.0, 150.0),
}
RCD_RAMP_MIN_FACTOR = 0.5  # must not trip at/below 0.5xIdn
RCD_RAMP_MAX_FACTOR = 1.0  # must trip at or below 1xIdn

# Fall-of-potential probe placement (guidance).
PROBE_CURRENT_DISTANCE_FACTOR = 5.0   # x electrode length/depth
PROBE_VOLTAGE_POSITION_FACTOR = 0.62  # 62 % rule

# Continuity acceptance tolerance above the expected value (%).
CONTINUITY_DEFAULT_TOLERANCE_PCT = 10.0

TEST_TYPES = (
    "insulation",
    "loop_impedance",
    "rcd",
    "earth_electrode",
    "continuity",
    "polarity",
    "functional",
)

PANEL_TYPES = ("main", "distribution", "final")

# Commissioning checklist item banks (IEC 60364-6 structure). Items
# are (id, English text); the app localises by id prefix groups.
_VISUAL_BASE: list[tuple[str, str]] = [
    ("vis_shock", "Protection against electric shock: basic protection (insulation, barriers, enclosures) intact"),
    ("vis_enclosures", "Enclosures and covers complete, IP rating suitable, no damage"),
    ("vis_identification", "Conductors and circuits identified; panel schedules and labels match the installation"),
    ("vis_cable_routing", "Cables correctly routed, supported and protected against mechanical damage"),
    ("vis_device_ratings", "Protective devices rated and set for the circuits they protect"),
    ("vis_earthing", "Earthing and bonding conductors present, correctly sized and terminated"),
    ("vis_connections", "Connections tight and accessible; no signs of overheating"),
    ("vis_diagrams", "Single-line diagrams, charts and warning notices in place"),
]
_TEST_SEQUENCE_BASE: list[tuple[str, str]] = [
    ("tst_continuity", "Continuity of protective conductors and ring final circuits (R1+R2)"),
    ("tst_insulation", "Insulation resistance of every circuit"),
    ("tst_polarity", "Polarity of all circuits and accessories"),
    ("tst_earth_electrode", "Earth electrode resistance (where applicable)"),
    ("tst_loop", "Earth fault loop impedance Zs at the furthest point of each circuit"),
    ("tst_rcd", "RCD operation: trip times at 1x and 5x Idn and ramp test"),
    ("tst_functional", "Functional tests: switchgear, interlocks, alarms and controls"),
]
_VISUAL_EXTRA: dict[str, list[tuple[str, str]]] = {
    "main": [
        ("vis_incoming", "Incoming device, metering and utility seals verified"),
        ("vis_surge", "Surge protective devices (SPD) status indicators healthy"),
    ],
    "distribution": [
        ("vis_busbar", "Busbar insulation, phase identification and spare ways blanked"),
    ],
    "final": [
        ("vis_accessories", "Accessories (sockets, switches) correctly wired and earthed"),
        ("vis_lighting", "Luminaires, emergency lighting and exit signs in place"),
    ],
}
_TEST_EXTRA: dict[str, list[tuple[str, str]]] = {
    "main": [
        ("tst_phase_sequence", "Phase sequence verified at the main board"),
        ("tst_voltage_drop", "Voltage drop within limits on the longest final circuit"),
    ],
    "distribution": [
        ("tst_phase_sequence", "Phase sequence verified at the distribution board"),
    ],
    "final": [
        ("tst_socket_polarity", "Socket-outlet polarity and earth continuity at every outlet"),
    ],
}


def commissioning_checklist_items(
    panel_type: str = "distribution",
    *,
    earthing_system: str = "TN",
    has_rcd: bool = True,
    phases: int = 3,
) -> list[dict[str, Any]]:
    """Return the ordered commissioning checklist for a panel type.

    Items follow the IEC 60364-6 sequence: visual inspection first,
    then tests. RCD items are dropped when ``has_rcd`` is false, the
    earth-electrode test is kept for TT/IT and electrode-based TN
    supplies, and phase-sequence items apply to 3-phase boards.
    """
    ptype = require_choice(
        "panel_type", str(panel_type).strip().lower(), PANEL_TYPES)
    system = require_choice(
        "earthing_system", str(earthing_system).strip().upper(),
        ("TN", "TT", "IT"))
    if phases not in (1, 3):
        raise ValidationError("phases", f"must be 1 or 3, got {phases!r}")

    items: list[dict[str, Any]] = []

    def add(group: str, bank: list[tuple[str, str]]) -> None:
        for item_id, text in bank:
            items.append({
                "id": item_id,
                "group": group,
                "text_en": text,
                "order": len(items) + 1,
            })

    add("visual", _VISUAL_BASE)
    add("visual", _VISUAL_EXTRA.get(ptype, []))
    tests = list(_TEST_SEQUENCE_BASE)
    if not has_rcd:
        tests = [t for t in tests if t[0] != "tst_rcd"]
    if system == "TN":
        # Electrode test only where an installation electrode exists;
        # kept as a conditional item for TN, mandatory for TT/IT.
        tests = [
            (i, t + " (where an installation earth electrode is provided)")
            if i == "tst_earth_electrode" else (i, t)
            for i, t in tests
        ]
    extra = list(_TEST_EXTRA.get(ptype, []))
    if phases == 1:
        extra = [t for t in extra if t[0] != "tst_phase_sequence"]
    add("tests", tests)
    add("tests", extra)
    return items


# ---------------------------------------------------------------------------
# 1. Insulation resistance
# ---------------------------------------------------------------------------


def insulation_resistance_test(
    *,
    measured_mohm: float,
    circuit_voltage_v: float = 230.0,
    circuit_kind: str = "power",
    test_voltage_v: float | None = None,
    ambient_temp_c: float | None = None,
    min_required_mohm: float | None = None,
) -> CalculationResult:
    """Evaluate a measured insulation resistance against the minimum.

    The minimum and recommended DC test voltage follow the
    IEC 60364-6 Table 6.1 structure (SELV/PELV 0.5 MOhm @ 250 V;
    up to 500 V: 0.5 MOhm @ 500 V; above 500 V: 1.0 MOhm @ 1000 V).
    With ``ambient_temp_c`` the reading is corrected to the 20 degC
    reference (resistance halves per 10 degC rise) and the verdict
    uses the corrected value.
    """
    measured = require_positive("measured_mohm", measured_mohm)
    voltage = require_positive("circuit_voltage_v", circuit_voltage_v)
    kind = require_choice(
        "circuit_kind", str(circuit_kind).strip().lower(),
        ("power", "selv_pelv"))

    if kind == "selv_pelv":
        band = "selv_pelv"
    elif voltage <= 500.0:
        band = "up_to_500v"
    else:
        band = "above_500v"
    table_min, table_test_v = INSULATION_TABLE[band]
    minimum = (
        require_positive("min_required_mohm", min_required_mohm)
        if min_required_mohm is not None else table_min
    )
    test_v = (
        require_positive("test_voltage_v", test_voltage_v)
        if test_voltage_v is not None else table_test_v
    )

    corrected = measured
    temp_factor = 1.0
    if ambient_temp_c is not None:
        temp = require_range("ambient_temp_c", ambient_temp_c, -20.0, 80.0)
        temp_factor = 2.0 ** (
            (temp - INSULATION_REFERENCE_TEMP_C) / INSULATION_TEMP_HALVING_C)
        corrected = measured * temp_factor
    else:
        temp = None

    passed = corrected + _EPS >= minimum
    margin = corrected / minimum

    steps = [
        f"Circuit band {band}: minimum {minimum:g} MOhm, "
        f"recommended test voltage {table_test_v:g} V DC",
        f"Measured {measured:g} MOhm at {test_v:g} V DC",
    ]
    if temp is not None:
        steps.append(
            f"Temperature correction to 20 degC: "
            f"{measured:g} x 2^( ({temp:g} - 20) / 10 ) = {corrected:.3f} MOhm")
    steps.append(
        f"Margin = {corrected:.3f} / {minimum:g} = {margin:.2f} -> "
        f"{'PASS' if passed else 'FAIL'}")

    warnings = [TESTING_GUIDANCE_DISCLAIMER]
    if test_v + _EPS < table_test_v:
        warnings.append(
            f"Test voltage {test_v:g} V is below the recommended "
            f"{table_test_v:g} V DC for this circuit band; retest at "
            "the correct voltage.")
    if not passed:
        warnings.append(
            "Insulation resistance below the minimum: investigate "
            "moisture, damage or connected equipment and retest "
            "before energising.")
    elif margin < 2.0:
        warnings.append(
            "Reading passes but with less than 2x margin; record and "
            "monitor — insulation may be deteriorating.")

    return CalculationResult(
        calculator="insulation_test",
        inputs={
            "measured_mohm": measured,
            "circuit_voltage_v": voltage,
            "circuit_kind": kind,
            "test_voltage_v": test_v,
            "ambient_temp_c": temp,
            "min_required_mohm": min_required_mohm,
        },
        values={
            "min_required_mohm": minimum,
            "recommended_test_voltage_v": table_test_v,
            "corrected_resistance_mohm": corrected,
            "temperature_factor": temp_factor,
            "margin_ratio": margin,
            "passed": 1.0 if passed else 0.0,
        },
        steps=steps,
        assumptions=[
            "Minimum insulation resistance and test voltage follow the IEC 60364-6 Table 6.1 structure (guidance values).",
            "Temperature correction: resistance halves per 10 degC rise; corrected to 20 degC.",
            "Sensitive electronic equipment disconnected or protected before testing.",
        ],
        warnings=warnings,
        references=[
            "IEC 60364-6 Table 6.1 structure (insulation resistance minima)",
            "IEC 61557-2 (insulation resistance measuring equipment)",
        ],
        clause_refs=clause_refs_for("insulation_test"),
        ok=passed,
    )


# ---------------------------------------------------------------------------
# 2. Earth fault loop impedance
# ---------------------------------------------------------------------------


def earth_fault_loop_test(
    *,
    measured_zs_ohm: float,
    u0_v: float = 230.0,
    breaker_in_a: float = 16.0,
    breaker_curve: str = "C",
    device_type: str = "mcb",
    rcd_ma: float | None = None,
    earthing_system: str = "TN",
    circuit_type: str = "final",
) -> CalculationResult:
    """Check a measured Zs against the maximum for disconnection.

    MCB: Zs_max = U0 / Ia with Ia the upper magnetic-trip threshold
    of the curve (B 5x, C 10x, D 20x In). RCD fault protection:
    Zs_max = 50 V / I_dn (touch-voltage criterion). Reports the
    prospective fault current U0/Zs, the required disconnection
    time, and the 80 % ambient-reading rule band.
    """
    zs = require_positive("measured_zs_ohm", measured_zs_ohm)
    u0 = require_positive("u0_v", u0_v)
    in_a = require_positive("breaker_in_a", breaker_in_a)
    curve = require_choice(
        "breaker_curve", str(breaker_curve).strip().upper(),
        tuple(_CURVE_IA_MULTIPLE))
    device = require_choice(
        "device_type", str(device_type).strip().lower(), ("mcb", "rcd"))
    system = require_choice(
        "earthing_system", str(earthing_system).strip().upper(),
        ("TN", "TT", "IT"))
    ctype = require_choice(
        "circuit_type", str(circuit_type).strip().lower(),
        ("final", "distribution"))

    if device == "rcd":
        if rcd_ma is None:
            raise ValidationError(
                "rcd_ma", "is required when device_type is 'rcd'")
        idn_ma = require_positive("rcd_ma", rcd_ma)
        ia = idn_ma / 1000.0
        zs_max = TOUCH_VOLTAGE_LIMIT_V / ia
        ia_label = f"RCD I_dn = {idn_ma:g} mA (touch-voltage criterion)"
    else:
        idn_ma = None
        ia = _CURVE_IA_MULTIPLE[curve] * in_a
        zs_max = u0 / ia
        ia_label = f"Ia = {_CURVE_IA_MULTIPLE[curve]:g} x {in_a:g} A (curve {curve})"

    pfc_a = u0 / zs
    passed = zs <= zs_max + _EPS
    zs_80 = ZS_AMBIENT_RULE_FACTOR * zs_max
    margin = zs_max / zs
    t_req = required_disconnection_time_s(system, ctype, in_a)

    steps = [
        f"{ia_label} -> Ia = {ia:g} A",
        f"Zs_max = {'50' if device == 'rcd' else f'{u0:g}'} / {ia:g} "
        f"= {zs_max:.4f} ohm",
        f"Measured Zs = {zs:g} ohm -> {'PASS' if passed else 'FAIL'} "
        f"(margin {margin:.2f})",
        f"Prospective fault current = {u0:g} / {zs:g} = {pfc_a:.1f} A",
        f"80 % ambient rule limit = {zs_80:.4f} ohm",
    ]
    if t_req is not None:
        steps.append(
            f"Required disconnection time ({system}, {ctype}): {t_req:g} s")

    warnings = [TESTING_GUIDANCE_DISCLAIMER]
    if not passed:
        warnings.append(
            "Measured Zs exceeds Zs_max: the device may not disconnect "
            "within the required time. Shorten the circuit, increase "
            "the CPC size, change the curve, or provide RCD fault "
            "protection.")
    elif zs > zs_80:
        warnings.append(
            "Zs passes but exceeds 80 % of Zs_max: at fault "
            "temperature the loop resistance rises, so disconnection "
            "is not assured. Treat as marginal and improve.")
    if system == "IT":
        warnings.append(
            "IT systems: first-fault alarm philosophy — verify "
            "second-fault disconnection conditions separately.")

    values: dict[str, Any] = {
        "ia_a": ia,
        "zs_max_ohm": zs_max,
        "zs_80pct_limit_ohm": zs_80,
        "prospective_fault_current_a": pfc_a,
        "prospective_fault_current_ka": pfc_a / 1000.0,
        "margin_ratio": margin,
        "passed": 1.0 if passed else 0.0,
    }
    if t_req is not None:
        values["required_disconnection_time_s"] = t_req

    return CalculationResult(
        calculator="loop_impedance_test",
        inputs={
            "measured_zs_ohm": zs,
            "u0_v": u0,
            "breaker_in_a": in_a,
            "breaker_curve": curve,
            "device_type": device,
            "rcd_ma": idn_ma,
            "earthing_system": system,
            "circuit_type": ctype,
        },
        values=values,
        steps=steps,
        assumptions=[
            "Ia is the upper magnetic-trip threshold of the MCB curve, guaranteeing instantaneous disconnection when If >= Ia.",
            "RCD fault protection uses the 50 V touch-voltage criterion Zs_max = 50 / I_dn.",
            "80 % rule: ambient-temperature readings are compared with 0.8 x Zs_max to allow for conductor heating under fault.",
        ],
        warnings=warnings,
        references=[
            "IEC 60364-4-41 (automatic disconnection; Zs <= U0/Ia)",
            "IEC 60364-6 (loop impedance measurement)",
            "IEC 61557-3 (loop impedance measuring equipment)",
        ],
        clause_refs=clause_refs_for("loop_impedance_test"),
        ok=passed,
    )


# ---------------------------------------------------------------------------
# 3. RCD test
# ---------------------------------------------------------------------------


def rcd_test(
    *,
    idn_ma: float,
    trip_time_1x_ms: float | None = None,
    trip_time_5x_ms: float | None = None,
    ramp_trip_ma: float | None = None,
    rcd_type: str = "general",
) -> CalculationResult:
    """Evaluate RCD trip-test results (times and ramp).

    General RCDs: <= 300 ms at 1xI_dn, <= 40 ms at 5xI_dn. S-type:
    130-500 ms at 1xI_dn, <= 150 ms at 5xI_dn. Ramp: must trip
    above 0.5xI_dn and at or below 1xI_dn. At least one measurement
    is required; the overall verdict fails if any provided
    measurement fails.
    """
    idn = require_positive("idn_ma", idn_ma)
    kind = require_choice(
        "rcd_type", str(rcd_type).strip().lower(), tuple(RCD_LIMITS_MS))
    if trip_time_1x_ms is None and trip_time_5x_ms is None \
            and ramp_trip_ma is None:
        raise ValidationError(
            "trip_time_1x_ms",
            "at least one measurement (trip_time_1x_ms, "
            "trip_time_5x_ms or ramp_trip_ma) is required")

    min_1x, max_1x, max_5x = RCD_LIMITS_MS[kind]
    ramp_min = RCD_RAMP_MIN_FACTOR * idn
    ramp_max = RCD_RAMP_MAX_FACTOR * idn

    steps: list[str] = [
        f"RCD I_dn = {idn:g} mA ({kind}): limits 1x "
        f"{min_1x:g}-{max_1x:g} ms, 5x <= {max_5x:g} ms, "
        f"ramp {ramp_min:g} < I_trip <= {ramp_max:g} mA"]
    warnings = [TESTING_GUIDANCE_DISCLAIMER]
    values: dict[str, Any] = {
        "limit_1x_min_ms": min_1x,
        "limit_1x_max_ms": max_1x,
        "limit_5x_max_ms": max_5x,
        "ramp_min_ma": ramp_min,
        "ramp_max_ma": ramp_max,
    }
    passed = True

    if trip_time_1x_ms is not None:
        t1 = require_positive("trip_time_1x_ms", trip_time_1x_ms)
        ok1 = min_1x - _EPS <= t1 <= max_1x + _EPS
        values["trip_time_1x_ms"] = t1
        values["passed_1x"] = 1.0 if ok1 else 0.0
        steps.append(
            f"At 1xI_dn ({idn:g} mA): {t1:g} ms -> "
            f"{'PASS' if ok1 else 'FAIL'}")
        if not ok1:
            passed = False
            warnings.append(
                "Trip time at 1xI_dn outside limits: replace the RCD "
                "and retest.")
    if trip_time_5x_ms is not None:
        t5 = require_positive("trip_time_5x_ms", trip_time_5x_ms)
        ok5 = t5 <= max_5x + _EPS
        values["trip_time_5x_ms"] = t5
        values["passed_5x"] = 1.0 if ok5 else 0.0
        steps.append(
            f"At 5xI_dn ({5 * idn:g} mA): {t5:g} ms -> "
            f"{'PASS' if ok5 else 'FAIL'}")
        if not ok5:
            passed = False
            warnings.append(
                "Trip time at 5xI_dn exceeds the limit: the RCD does "
                "not provide the required fast disconnection.")
    if ramp_trip_ma is not None:
        ramp = require_positive("ramp_trip_ma", ramp_trip_ma)
        ok_ramp = ramp_min + _EPS < ramp <= ramp_max + _EPS
        values["ramp_trip_ma"] = ramp
        values["ramp_trip_factor"] = ramp / idn
        values["passed_ramp"] = 1.0 if ok_ramp else 0.0
        steps.append(
            f"Ramp trip at {ramp:g} mA ({ramp / idn:.2f} x I_dn) -> "
            f"{'PASS' if ok_ramp else 'FAIL'}")
        if not ok_ramp:
            passed = False
            if ramp <= ramp_min + _EPS:
                warnings.append(
                    "RCD trips at or below 0.5xI_dn: over-sensitive — "
                    "check for standing leakage or a faulty device.")
            else:
                warnings.append(
                    "RCD needs more than 1xI_dn to trip: it does not "
                    "meet its rated residual operating current.")

    values["passed"] = 1.0 if passed else 0.0
    return CalculationResult(
        calculator="rcd_test",
        inputs={
            "idn_ma": idn,
            "trip_time_1x_ms": trip_time_1x_ms,
            "trip_time_5x_ms": trip_time_5x_ms,
            "ramp_trip_ma": ramp_trip_ma,
            "rcd_type": kind,
        },
        values=values,
        steps=steps,
        assumptions=[
            "Trip-time limits follow the IEC 61008 general / S-type structure (guidance values).",
            "Tests performed at both 0 deg and 180 deg phase angles; the slower result governs.",
            "Standing leakage current on the circuit is small compared with I_dn.",
        ],
        warnings=warnings,
        references=[
            "IEC 61008 (RCD performance requirements)",
            "IEC 60364-6 (RCD testing)",
            "IEC 61557-6 (RCD measuring equipment)",
        ],
        clause_refs=clause_refs_for("rcd_test"),
        ok=passed,
    )


# ---------------------------------------------------------------------------
# 4. Earth electrode (fall of potential)
# ---------------------------------------------------------------------------


def earth_electrode_test(
    *,
    measured_ra_ohm: float,
    idn_ma: float | None = None,
    target_ra_ohm: float | None = None,
    electrode_length_m: float | None = None,
    seasonal_factor: float = 1.0,
) -> CalculationResult:
    """Evaluate a fall-of-potential earth-electrode measurement.

    Target: explicit ``target_ra_ohm``, else the TT touch-voltage
    limit 50 V / I_dn. The measured value is multiplied by
    ``seasonal_factor`` (>= 1 for dry/frozen soil correction) before
    comparison. With ``electrode_length_m`` the recommended probe
    distances are reported (current probe >= 5x length, voltage
    probe at 62 %).
    """
    measured = require_positive("measured_ra_ohm", measured_ra_ohm)
    factor = require_range("seasonal_factor", seasonal_factor, 1.0, 5.0)
    if target_ra_ohm is not None:
        target = require_positive("target_ra_ohm", target_ra_ohm)
        target_label = f"specified target {target:g} ohm"
        idn = (
            require_positive("idn_ma", idn_ma)
            if idn_ma is not None else None)
    elif idn_ma is not None:
        idn = require_positive("idn_ma", idn_ma)
        target = TOUCH_VOLTAGE_LIMIT_V / (idn / 1000.0)
        target_label = f"50 V / {idn:g} mA = {target:.1f} ohm (TT criterion)"
    else:
        raise ValidationError(
            "target_ra_ohm",
            "provide target_ra_ohm or idn_ma so a limit can be applied")

    corrected = measured * factor
    passed = corrected <= target + _EPS
    margin = target / corrected

    steps = [
        f"Target: {target_label}",
        f"Measured Ra = {measured:g} ohm"
        + (f" x seasonal factor {factor:g} = {corrected:.2f} ohm"
           if factor != 1.0 else ""),
        f"{corrected:.2f} ohm vs {target:.2f} ohm -> "
        f"{'PASS' if passed else 'FAIL'} (margin {margin:.2f})",
    ]
    values: dict[str, Any] = {
        "target_ra_ohm": target,
        "corrected_ra_ohm": corrected,
        "margin_ratio": margin,
        "passed": 1.0 if passed else 0.0,
    }
    if idn is not None:
        touch = corrected * idn / 1000.0
        values["touch_voltage_v"] = touch
        steps.append(
            f"Touch voltage at I_dn: {corrected:.2f} x {idn / 1000:g} "
            f"= {touch:.2f} V (limit 50 V)")
    if electrode_length_m is not None:
        length = require_positive("electrode_length_m", electrode_length_m)
        d_current = PROBE_CURRENT_DISTANCE_FACTOR * length
        d_voltage = PROBE_VOLTAGE_POSITION_FACTOR * d_current
        values["current_probe_distance_m"] = d_current
        values["voltage_probe_distance_m"] = d_voltage
        steps.append(
            f"Probe placement for a {length:g} m electrode: current "
            f"probe >= {d_current:g} m, voltage probe at 62 % = "
            f"{d_voltage:.1f} m")

    warnings = [TESTING_GUIDANCE_DISCLAIMER]
    if not passed:
        warnings.append(
            "Electrode resistance above target: add rods/electrodes "
            "or improve the electrode arrangement (Phase 5 earthing "
            "calculator) and retest.")
    if factor == 1.0:
        warnings.append(
            "No seasonal correction applied: dry or frozen soil "
            "raises Ra — retest in the driest season or apply a "
            "seasonal factor.")

    return CalculationResult(
        calculator="earth_electrode_test",
        inputs={
            "measured_ra_ohm": measured,
            "idn_ma": idn,
            "target_ra_ohm": target_ra_ohm,
            "electrode_length_m": electrode_length_m,
            "seasonal_factor": factor,
        },
        values=values,
        steps=steps,
        assumptions=[
            "Fall-of-potential (62 % rule) measurement with probes outside the electrode's resistance area.",
            "TT criterion Ra x I_dn <= 50 V where an RCD provides fault protection.",
            "Seasonal factor accounts for soil drying/freezing between test and worst-case conditions.",
        ],
        warnings=warnings,
        references=[
            "IEC 60364-5-54 (earthing arrangements)",
            "IEC 60364-6 (earth electrode resistance measurement)",
            "IEC 61557-5 (earth resistance measuring equipment)",
        ],
        clause_refs=clause_refs_for("earth_electrode_test"),
        ok=passed,
    )


# ---------------------------------------------------------------------------
# 5. Continuity R1+R2
# ---------------------------------------------------------------------------


def continuity_r1r2(
    *,
    length_m: float,
    phase_size_mm2: float,
    cpc_size_mm2: float,
    material: str = "Cu",
    insulation: str = "PVC",
    test_temp_c: float = 20.0,
    measured_ohm: float | None = None,
    tolerance_pct: float = CONTINUITY_DEFAULT_TOLERANCE_PCT,
    ze_ohm: float | None = None,
    breaker_in_a: float | None = None,
    breaker_curve: str = "C",
    u0_v: float = 230.0,
) -> CalculationResult:
    """Expected R1+R2 continuity value and optional verdicts.

    R1+R2 = (rho_T/S_phase + rho_T/S_cpc) x L at the test
    temperature, and at the insulation maximum operating
    temperature. A measured value passes within ``tolerance_pct``
    above the expected value at test temperature. With ``ze_ohm``
    (and breaker data) the estimated Zs = Ze + (R1+R2) at operating
    temperature is checked against Zs_max.
    """
    length = require_positive("length_m", length_m)
    s_phase = require_positive("phase_size_mm2", phase_size_mm2)
    s_cpc = require_positive("cpc_size_mm2", cpc_size_mm2)
    mat = require_choice(
        "material", str(material).strip(), ("Cu", "Al"))
    ins = require_choice(
        "insulation", str(insulation).strip().upper(), tuple(TMAX_C))
    temp = require_range("test_temp_c", test_temp_c, -20.0, 80.0)
    tol = require_range("tolerance_pct", tolerance_pct, 0.0, 100.0)
    u0 = require_positive("u0_v", u0_v)

    rho_test = resistivity_at_temp(mat, temp)
    r1 = rho_test / s_phase * length
    r2 = rho_test / s_cpc * length
    expected = r1 + r2
    rho_hot = resistivity_at_temp(mat, TMAX_C[ins])
    expected_hot = (rho_hot / s_phase + rho_hot / s_cpc) * length

    steps = [
        f"rho({mat}, {temp:g} degC) = {rho_test:.5f} ohm.mm2/m",
        f"R1 = {rho_test:.5f} / {s_phase:g} x {length:g} = {r1:.4f} ohm; "
        f"R2 = {rho_test:.5f} / {s_cpc:g} x {length:g} = {r2:.4f} ohm",
        f"R1+R2 expected = {expected:.4f} ohm "
        f"({expected_hot:.4f} ohm at {TMAX_C[ins]:g} degC operating)",
    ]
    values: dict[str, Any] = {
        "r1_ohm": r1,
        "r2_ohm": r2,
        "expected_r1r2_ohm": expected,
        "expected_r1r2_hot_ohm": expected_hot,
        "resistivity_ohm_mm2_per_m": rho_test,
    }
    warnings = [TESTING_GUIDANCE_DISCLAIMER]
    passed = True

    if measured_ohm is not None:
        measured = require_positive("measured_ohm", measured_ohm)
        deviation = (measured - expected) / expected * 100.0
        ok_meas = measured <= expected * (1.0 + tol / 100.0) + _EPS
        values["measured_ohm"] = measured
        values["deviation_pct"] = deviation
        values["passed_continuity"] = 1.0 if ok_meas else 0.0
        steps.append(
            f"Measured {measured:g} ohm vs expected {expected:.4f} ohm "
            f"({deviation:+.1f} %, tolerance +{tol:g} %) -> "
            f"{'PASS' if ok_meas else 'FAIL'}")
        if not ok_meas:
            passed = False
            warnings.append(
                "Measured R1+R2 well above the expected value: check "
                "for loose/high-resistance joints, longer route than "
                "assumed, or a smaller CPC than designed.")
        if deviation < -tol:
            warnings.append(
                "Measured value well below expected: verify the route "
                "length and conductor sizes used for the expectation.")

    if ze_ohm is not None:
        ze = require_non_negative("ze_ohm", ze_ohm)
        zs_est = ze + expected_hot
        values["zs_estimated_ohm"] = zs_est
        steps.append(
            f"Zs estimated = Ze {ze:g} + (R1+R2)hot {expected_hot:.4f} "
            f"= {zs_est:.4f} ohm")
        if breaker_in_a is not None:
            in_a = require_positive("breaker_in_a", breaker_in_a)
            curve = require_choice(
                "breaker_curve", str(breaker_curve).strip().upper(),
                tuple(_CURVE_IA_MULTIPLE))
            ia = _CURVE_IA_MULTIPLE[curve] * in_a
            zs_max = u0 / ia
            ok_zs = zs_est <= zs_max + _EPS
            values["zs_max_ohm"] = zs_max
            values["passed_zs_estimate"] = 1.0 if ok_zs else 0.0
            steps.append(
                f"Zs_max = {u0:g} / {ia:g} = {zs_max:.4f} ohm -> "
                f"{'PASS' if ok_zs else 'FAIL'}")
            if not ok_zs:
                passed = False
                warnings.append(
                    "Estimated Zs exceeds Zs_max: automatic "
                    "disconnection is not assured for this circuit.")

    values["passed"] = 1.0 if passed else 0.0
    return CalculationResult(
        calculator="continuity_test",
        inputs={
            "length_m": length,
            "phase_size_mm2": s_phase,
            "cpc_size_mm2": s_cpc,
            "material": mat,
            "insulation": ins,
            "test_temp_c": temp,
            "measured_ohm": measured_ohm,
            "tolerance_pct": tol,
            "ze_ohm": ze_ohm,
            "breaker_in_a": breaker_in_a,
            "breaker_curve": breaker_curve,
            "u0_v": u0,
        },
        values=values,
        steps=steps,
        assumptions=[
            "Expected R1+R2 uses conductor resistivity at the test temperature; the hot value uses the insulation maximum operating temperature.",
            "Test leads nulled/zeroed before measurement.",
            "Estimated Zs uses the hot R1+R2 (fault-temperature conductors).",
        ],
        warnings=warnings,
        references=[
            "IEC 60364-6 (continuity of protective conductors)",
            "IEC 61557-4 (low-resistance measuring equipment)",
        ],
        clause_refs=clause_refs_for("continuity_test"),
        ok=passed,
    )


# ---------------------------------------------------------------------------
# 6. Test records & session summary
# ---------------------------------------------------------------------------


def make_test_record(
    *,
    test_type: str,
    verdict: str,
    project_name: str = "",
    panel_name: str = "",
    circuit_ref: str = "",
    instrument: str = "",
    tester: str = "",
    date_iso: str = "",
    measured: dict[str, Any] | None = None,
    notes: str = "",
) -> dict[str, Any]:
    """Validate and build one structured test record (JSON-safe)."""
    ttype = require_choice(
        "test_type", str(test_type).strip().lower(), TEST_TYPES)
    verd = require_choice(
        "verdict", str(verdict).strip().lower(), ("pass", "fail"))
    if measured is not None and not isinstance(measured, dict):
        raise ValidationError("measured", "must be an object of readings")
    return {
        "test_type": ttype,
        "verdict": verd,
        "project_name": str(project_name),
        "panel_name": str(panel_name),
        "circuit_ref": str(circuit_ref),
        "instrument": str(instrument),
        "tester": str(tester),
        "date_iso": str(date_iso),
        "measured": dict(measured or {}),
        "notes": str(notes),
    }


def test_session_summary(
    *,
    records: list[dict[str, Any]],
    project_name: str = "",
    panel_name: str = "",
) -> CalculationResult:
    """Summarise a set of test records into a session verdict.

    Counts pass/fail overall and per test type. The session passes
    only when every record passes and at least one record exists.
    """
    if not isinstance(records, list) or not records:
        raise ValidationError("records", "must be a non-empty list")
    parsed = []
    for i, rec in enumerate(records):
        if not isinstance(rec, dict):
            raise ValidationError(f"records[{i}]", "must be an object")
        parsed.append(make_test_record(
            test_type=rec.get("test_type", ""),
            verdict=rec.get("verdict", ""),
            project_name=rec.get("project_name", project_name),
            panel_name=rec.get("panel_name", panel_name),
            circuit_ref=rec.get("circuit_ref", ""),
            instrument=rec.get("instrument", ""),
            tester=rec.get("tester", ""),
            date_iso=rec.get("date_iso", ""),
            measured=rec.get("measured"),
            notes=rec.get("notes", ""),
        ))

    total = len(parsed)
    passed_count = sum(1 for r in parsed if r["verdict"] == "pass")
    failed_count = total - passed_count
    pass_rate = passed_count / total * 100.0
    overall = failed_count == 0

    values: dict[str, Any] = {
        "total_records": float(total),
        "passed_records": float(passed_count),
        "failed_records": float(failed_count),
        "pass_rate_pct": pass_rate,
        "passed": 1.0 if overall else 0.0,
    }
    steps = [
        f"{total} records: {passed_count} pass, {failed_count} fail "
        f"({pass_rate:.1f} % pass rate)"]
    for ttype in TEST_TYPES:
        subset = [r for r in parsed if r["test_type"] == ttype]
        if not subset:
            continue
        p = sum(1 for r in subset if r["verdict"] == "pass")
        values[f"count_{ttype}"] = float(len(subset))
        values[f"passed_{ttype}"] = float(p)
        steps.append(f"{ttype}: {p}/{len(subset)} pass")
    steps.append(
        f"Session verdict: {'PASS' if overall else 'FAIL — failures must be rectified and retested'}")

    warnings = [TESTING_GUIDANCE_DISCLAIMER]
    if not overall:
        failed_refs = [
            f"{r['test_type']}:{r['circuit_ref'] or '-'}"
            for r in parsed if r["verdict"] == "fail"]
        warnings.append(
            "Failed records: " + ", ".join(failed_refs)
            + ". Rectify and retest before certification.")

    return CalculationResult(
        calculator="test_session",
        inputs={
            "project_name": project_name,
            "panel_name": panel_name,
            "records": parsed,
        },
        values=values,
        steps=steps,
        assumptions=[
            "Every record carries a final pass/fail verdict from its own test evaluation.",
            "A session passes only when all records pass (IEC 60364-6 verification philosophy).",
        ],
        warnings=warnings,
        references=[
            "IEC 60364-6 (verification reporting and certification)",
        ],
        clause_refs=clause_refs_for("test_session"),
        ok=overall,
    )


# ---------------------------------------------------------------------------
# 7. Commissioning checklist (as a calculator result)
# ---------------------------------------------------------------------------


def commissioning_checklist(
    *,
    panel_type: str = "distribution",
    earthing_system: str = "TN",
    has_rcd: bool = True,
    phases: int = 3,
) -> CalculationResult:
    """IEC 60364-6 style commissioning checklist for a panel.

    Returns item counts in ``values`` and the ordered items as
    ``steps`` (visual inspection first, then the test sequence).
    Use :func:`commissioning_checklist_items` for structured items.
    """
    items = commissioning_checklist_items(
        panel_type, earthing_system=earthing_system,
        has_rcd=has_rcd, phases=phases)
    visual = [i for i in items if i["group"] == "visual"]
    tests = [i for i in items if i["group"] == "tests"]

    steps = [f"Visual inspection ({len(visual)} items):"]
    steps += [f"{i['order']}. {i['text_en']}" for i in visual]
    steps.append(f"Tests ({len(tests)} items):")
    steps += [f"{i['order']}. {i['text_en']}" for i in tests]

    return CalculationResult(
        calculator="commissioning_checklist",
        inputs={
            "panel_type": str(panel_type).strip().lower(),
            "earthing_system": str(earthing_system).strip().upper(),
            "has_rcd": has_rcd,
            "phases": phases,
        },
        values={
            "visual_items": float(len(visual)),
            "test_items": float(len(tests)),
            "total_items": float(len(items)),
        },
        steps=steps,
        assumptions=[
            "Verification follows the IEC 60364-6 sequence: visual inspection before testing, dead tests before live tests.",
            "Checklist is a starting point — adapt to the installation and the authority's requirements.",
        ],
        warnings=[TESTING_GUIDANCE_DISCLAIMER],
        references=[
            "IEC 60364-6 (initial verification: inspection and testing)",
        ],
        clause_refs=clause_refs_for("commissioning_checklist"),
        ok=True,
    )
