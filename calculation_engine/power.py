"""Power distribution depth calculators (Phase 5): transformer, generator
and UPS sizing, power-factor correction, earthing electrodes, extended
MCCB/ACB incoming-device data above 630 A, and single-line diagram (SLD)
generation from a Phase 4 panel schedule.

Method summary
--------------
Transformer: required kVA = demand kVA x (1 + growth) / loading target,
rounded up to the standard size series; losses from a typical-values
table (no-load P0 + load Pk scaled with loading squared), efficiency and
annual loss energy at a stated load factor; terminal fault current from
uk% (Ik = S / (sqrt(3) x U x uk)).

Generator: running kVA plus the largest-motor starting case. Starting
kVA = motor rated kVA x starting multiple (DOL / star-delta / soft-start
/ VSD typical multiples). The set must cover the running load at the
target loading AND accept the starting step within the typical
step-acceptance fraction; the voltage dip during starting is estimated
with the subtransient reactance Xd''. Fuel use follows a typical
two-term diesel curve (fixed + load-proportional).

UPS: kVA from load kW / pf at a maximum loading fraction; battery
energy = load energy over the autonomy time divided by inverter
efficiency, discharge capacity factor, aging factor and temperature
factor; ampere-hours at the DC bus voltage, 12 V blocks and parallel
strings from a standard block-Ah series.

Power-factor correction: Qc = P x (tan phi1 - tan phi2); automatic bank
built from standard steps; capacitor current and a capacitor-duty
breaker recommendation (>= 1.5 x Ic); parallel-resonance harmonic order
hr = sqrt(Ssc / Qc) checked against the 5th/7th harmonics, with detuned
reactor guidance (5.67 % / 7 %).

Earthing: single vertical rod R = rho / (2 pi L) x ln(4L / d); multiple
rods R_n = R_1 / (n x eta) with a utilisation-factor table and spacing
adjustment; plate electrode R = rho / (4 x r_eq); grid resistance by the
IEEE 80 (Sverak) simplified formula. TT checks use Ra x Idn <= 50 V.

SLD: structured nodes/edges plus an SVG rendering laid out
deterministically (source -> incomer -> busbar -> feeders), mirrored by
the Dart CustomPainter renderer from the same layout numbers.

All tabulated guidance values (transformer losses and uk, generator
starting multiples / Xd'' / fuel curve, UPS battery factors, capacitor
step series, rod utilisation factors, soil-resistivity ranges, MCCB/ACB
Icu series) are typical values — verify against manufacturer data and
licensed current IEC 60364-1 / -4-41 / -5-53 / -5-54 and the Egyptian
code before professional release (see docs/TABLE_VERIFICATION.md).
"""

from __future__ import annotations

import math
from typing import Any

from .clause_links import clause_refs_for
from .result import CalculationResult, add_warning
from .units import SQRT3, STANDARD_TRANSFORMER_SIZES_KVA
from .validation import (
    ValidationError,
    require_choice,
    require_int_at_least,
    require_non_empty_str,
    require_non_negative,
    require_number,
    require_pf,
    require_phases,
    require_positive,
    require_range,
)

_EPS = 1e-9

POWER_GUIDANCE_DISCLAIMER = (
    "Transformer losses/uk, generator starting multiples, Xd'' and fuel "
    "curve, UPS battery factors, capacitor steps, rod utilisation "
    "factors, soil-resistivity ranges and MCCB/ACB Icu values are "
    "typical guidance values — verify against manufacturer data and "
    "licensed current IEC 60364-1 / -4-41 / -5-53 / -5-54 and the "
    "Egyptian code before professional release."
)

# ---------------------------------------------------------------------------
# Typical data tables (flagged — see docs/TABLE_VERIFICATION.md §2.14-2.19)
# ---------------------------------------------------------------------------

# Oil-immersed distribution transformer typical losses (W) by rating (kVA):
# (no-load loss P0, load loss Pk at rated load).
TRANSFORMER_LOSSES_W: dict[int, tuple[float, float]] = {
    100: (280, 1750), 125: (340, 2050), 160: (400, 2350), 200: (480, 2750),
    250: (560, 3250), 315: (650, 3850), 400: (750, 4600), 500: (930, 5500),
    630: (1100, 6500), 800: (1300, 7800), 1000: (1550, 9300),
    1250: (1850, 11000), 1600: (2200, 13000), 2000: (2600, 16000),
    2500: (3100, 19500),
}


def _transformer_uk_guidance(kva: float) -> float:
    """Typical short-circuit impedance uk (%) by rating (guidance)."""
    if kva <= 630:
        return 4.0
    if kva <= 1250:
        return 5.0
    if kva <= 2000:
        return 6.0
    return 7.0


def _transformer_losses(kva: float) -> tuple[float, float]:
    """Typical (P0, Pk) in W for a rating; linear interpolation between
    tabulated sizes, nearest value outside the table."""
    sizes = sorted(TRANSFORMER_LOSSES_W)
    if kva <= sizes[0]:
        return TRANSFORMER_LOSSES_W[sizes[0]]
    if kva >= sizes[-1]:
        return TRANSFORMER_LOSSES_W[sizes[-1]]
    for lo, hi in zip(sizes, sizes[1:]):
        if lo <= kva <= hi:
            f = (kva - lo) / (hi - lo)
            p0 = TRANSFORMER_LOSSES_W[lo][0] + f * (
                TRANSFORMER_LOSSES_W[hi][0] - TRANSFORMER_LOSSES_W[lo][0])
            pk = TRANSFORMER_LOSSES_W[lo][1] + f * (
                TRANSFORMER_LOSSES_W[hi][1] - TRANSFORMER_LOSSES_W[lo][1])
            return p0, pk
    return TRANSFORMER_LOSSES_W[sizes[-1]]  # pragma: no cover


# Standard diesel genset ratings (kVA, standby series guidance).
STANDARD_GENSET_KVA: list[int] = [
    10, 15, 20, 30, 40, 50, 60, 80, 100, 125, 150, 200, 250, 300, 400,
    500, 625, 750, 1000, 1250, 1500, 2000, 2500,
]
# Typical motor starting multiples (x motor rated kVA) by starting method.
MOTOR_START_MULTIPLES = {
    "dol": 6.0, "star_delta": 2.0, "soft_start": 3.0, "vsd": 1.2,
}
GENSET_XD_PU = 0.12          # typical subtransient reactance (per unit)
GENSET_STEP_ACCEPTANCE = 0.60  # typical single-step load acceptance
GENSET_FUEL_FIXED = 0.06     # fuel model: L/h = kW_rated x (a + b x load)
GENSET_FUEL_LOAD = 0.21

# Standard UPS ratings (kVA) and 12 V battery block capacities (Ah).
STANDARD_UPS_KVA: list[int] = [
    1, 2, 3, 5, 6, 10, 15, 20, 30, 40, 60, 80, 100, 120, 160, 200, 250,
    300, 400, 500, 600, 800, 1000,
]
BATTERY_BLOCK_AH: list[float] = [7, 9, 12, 18, 26, 38, 65, 100, 150, 200]
BATTERY_BLOCK_V = 12.0

# Standard capacitor step sizes (kvar) for automatic banks.
CAPACITOR_STEPS_KVAR: list[float] = [5, 10, 20, 25, 50]
CAPACITOR_MAX_STEPS = 12
CAPACITOR_BREAKER_FACTOR = 1.5  # capacitor-duty breaker >= 1.5 x Ic (guidance)

# Rod utilisation factors eta by rod count (spacing = rod length basis).
ROD_UTILIZATION: dict[int, float] = {
    1: 1.00, 2: 0.85, 3: 0.80, 4: 0.75, 5: 0.72, 6: 0.70, 7: 0.68,
    8: 0.67, 9: 0.66, 10: 0.65,
}
MAX_RODS_SEARCH = 20

# Extended incoming-device data above the 630 A Phase 1 breaker series:
# (frame rating A, device type, typical Icu kA). Guidance values.
EXTENDED_BREAKER_SERIES: list[tuple[int, str, float]] = [
    (800, "MCCB", 50.0), (1000, "MCCB", 50.0), (1250, "MCCB", 65.0),
    (1600, "MCCB", 65.0), (2000, "ACB", 65.0), (2500, "ACB", 80.0),
    (3200, "ACB", 100.0),
]
# Full incoming series: Phase 1 breakers (MCB/MCCB) + extended frames.
_INCOMING_BASE_A = [
    6, 10, 16, 20, 25, 32, 40, 50, 63, 80, 100, 125, 160, 200, 250, 315,
    400, 500, 630,
]


def select_incoming_device(
    required_a: float, ik_ka: float | None = None
) -> dict[str, Any] | None:
    """Select an incoming protective device for ``required_a``.

    Returns ``{rating_a, device_type, icu_ka, icu_ok}`` or ``None`` above
    3200 A. Ratings up to 630 A use the Phase 1 series (device type
    "MCB/MCCB", Icu from the standard series at/above ``ik_ka``); above
    630 A the extended MCCB/ACB frame data applies (typical Icu values —
    verify against manufacturer data). ``icu_ok`` is ``None`` when no
    fault level is given.
    """
    from .panels import STANDARD_ICU_KA

    required = require_positive("required_a", required_a)
    if ik_ka is not None:
        ik_ka = require_positive("ik_ka", ik_ka)
    for rating in _INCOMING_BASE_A:
        if rating >= required - _EPS:
            icu = None
            if ik_ka is not None:
                icu = next((v for v in STANDARD_ICU_KA if v >= ik_ka - _EPS), None)
            return {
                "rating_a": float(rating),
                "device_type": "MCB" if rating <= 63 else "MCCB",
                "icu_ka": icu,
                "icu_ok": (icu is not None) if ik_ka is not None else None,
            }
    for rating, dtype, icu in EXTENDED_BREAKER_SERIES:
        if rating >= required - _EPS:
            return {
                "rating_a": float(rating),
                "device_type": dtype,
                "icu_ka": icu,
                "icu_ok": (icu >= ik_ka - _EPS) if ik_ka is not None else None,
            }
    return None


def _smallest_at_least(series: list, value: float):
    for item in series:
        if item >= value - _EPS:
            return item
    return None


def _tan_phi(pf: float) -> float:
    return math.sqrt(max(0.0, 1.0 - pf * pf)) / pf


# ---------------------------------------------------------------------------
# Transformer sizing
# ---------------------------------------------------------------------------

def size_transformer(
    *,
    demand_kva: float | None = None,
    demand_kw: float | None = None,
    pf: float = 0.9,
    loading_target: float = 0.8,
    voltage_v: float = 400.0,
    future_growth_pct: float = 0.0,
    parallel_units: int = 1,
    uk_pct: float | None = None,
    load_factor: float = 0.6,
    operating_hours: float = 8760.0,
) -> CalculationResult:
    """Size a distribution transformer from the demand load.

    Exactly one of ``demand_kva`` / ``demand_kw`` (with ``pf``) is given.
    Required capacity = demand x (1 + growth) / loading target, split
    over ``parallel_units`` identical units and rounded up to the
    standard series. Losses/efficiency use the typical-values table.
    """
    if (demand_kva is None) == (demand_kw is None):
        raise ValidationError(
            "demand_kva", "exactly one of demand_kva and demand_kw must be given",
            code="err_required")
    pf_v = require_pf("pf", pf)
    if demand_kw is not None:
        kw = require_positive("demand_kw", demand_kw)
        kva = kw / pf_v
    else:
        kva = require_positive("demand_kva", demand_kva)
        kw = kva * pf_v
    target = require_range("loading_target", loading_target, 0.0, 1.0,
                           min_inclusive=False)
    voltage = require_positive("voltage_v", voltage_v)
    growth = require_range("future_growth_pct", future_growth_pct, 0.0, 200.0)
    units = require_int_at_least("parallel_units", parallel_units, 1)
    if units > 4:
        raise ValidationError("parallel_units", f"must be at most 4, got {units}", code="err_range")
    lf = require_range("load_factor", load_factor, 0.0, 1.0, min_inclusive=False)
    hours = require_positive("operating_hours", operating_hours)
    uk_given = None
    if uk_pct is not None:
        uk_given = require_range("uk_pct", uk_pct, 0.0, 30.0, min_inclusive=False)

    design_kva = kva * (1.0 + growth / 100.0)
    required_total = design_kva / target
    required_unit = required_total / units
    selected = _smallest_at_least(STANDARD_TRANSFORMER_SIZES_KVA, required_unit)

    steps = [
        f"Demand = {kva:.2f} kVA ({kw:.2f} kW at pf {pf_v:g})",
        f"Design demand with {growth:g} % growth = {design_kva:.2f} kVA",
        f"Required capacity = {design_kva:.2f} / {target:g} (loading target) "
        f"= {required_total:.2f} kVA"
        + (f" over {units} units = {required_unit:.2f} kVA each" if units > 1 else ""),
    ]
    warnings: list[str] = []
    warning_codes: list[str] = []
    add_warning(warnings, warning_codes, "warn_power_guidance",
                POWER_GUIDANCE_DISCLAIMER)
    values: dict[str, Any] = {
        "demand_kva": kva, "demand_kw": kw, "design_kva": design_kva,
        "required_kva": required_total, "required_unit_kva": required_unit,
        "parallel_units": units,
    }
    ok = selected is not None
    if selected is None:
        add_warning(
            warnings, warning_codes, "warn_no_size",
            f"Required unit capacity {required_unit:.1f} kVA exceeds the largest "
            "standard size (2500 kVA) — add parallel units or split the supply.")
        steps.append("No standard size is sufficient.")
        values.update({
            "selected_kva": None, "loading_pct": None, "loading_now_pct": None,
            "rated_current_a": None, "total_rated_current_a": None,
            "no_load_loss_w": None, "load_loss_w": None, "total_loss_w": None,
            "efficiency_pct": None, "annual_loss_kwh": None,
            "uk_pct_used": uk_given, "ik_terminal_ka": None,
        })
    else:
        total_selected = selected * units
        loading = design_kva / total_selected * 100.0
        loading_now = kva / total_selected * 100.0
        rated_current = selected * 1000.0 / (SQRT3 * voltage)
        p0, pk = _transformer_losses(float(selected))
        frac = design_kva / total_selected
        total_loss = units * (p0 + pk * frac * frac)
        p_out_w = design_kva * 1000.0 * pf_v
        efficiency = p_out_w / (p_out_w + total_loss) * 100.0
        annual_loss = units * (p0 + pk * lf * lf) * hours / 1000.0
        uk_used = uk_given if uk_given is not None else _transformer_uk_guidance(float(selected))
        ik_terminal = selected / (SQRT3 * (voltage / 1000.0) * uk_used / 100.0) / 1000.0
        steps.append(
            f"Selected = {selected} kVA"
            + (f" x {units} units" if units > 1 else "")
            + f" → loading {loading:.1f} % at design demand "
            f"({loading_now:.1f} % today)")
        steps.append(
            f"Rated current = {selected} x 1000 / (√3 x {voltage:g}) "
            f"= {rated_current:.1f} A per unit")
        steps.append(
            f"Losses (typical): P0 = {p0:.0f} W, Pk = {pk:.0f} W → at "
            f"{loading:.1f} % loading total = {total_loss:.0f} W; "
            f"efficiency = {efficiency:.2f} % at pf {pf_v:g}")
        steps.append(
            f"Annual loss energy at load factor {lf:g} over {hours:g} h "
            f"= {annual_loss:.0f} kWh")
        steps.append(
            f"uk = {uk_used:g} % → terminal fault current ≈ {ik_terminal:.2f} kA "
            "per unit (c = 1.0; use the fault-level calculator for design)")
        if loading > 100.0:
            add_warning(warnings, warning_codes, "warn_overload",
                        f"Loading {loading:.1f} % exceeds 100 % of rating.")
            ok = False
        elif loading > 90.0:
            add_warning(
                warnings, warning_codes, "warn_high_loading",
                f"Loading {loading:.1f} % leaves little margin — consider the "
                "next size up for thermal life and future load.")
        if loading_now < 30.0:
            add_warning(
                warnings, warning_codes, "warn_low_loading",
                f"Present loading {loading_now:.1f} % is low — no-load losses "
                "dominate; confirm the growth allowance justifies the size.")
        if units > 1:
            add_warning(
                warnings, warning_codes, "warn_parallel_transformer",
                "Parallel operation: units must match voltage ratio, vector "
                "group and uk (within ~±10 %); load shares in proportion to "
                "rating/uk — verify with manufacturer data.")
        values.update({
            "selected_kva": selected, "loading_pct": loading,
            "loading_now_pct": loading_now, "rated_current_a": rated_current,
            "total_rated_current_a": rated_current * units,
            "no_load_loss_w": p0, "load_loss_w": pk,
            "total_loss_w": total_loss, "efficiency_pct": efficiency,
            "annual_loss_kwh": annual_loss, "uk_pct_used": uk_used,
            "ik_terminal_ka": ik_terminal,
        })

    return CalculationResult(
        calculator="transformer_sizing",
        inputs={
            "demand_kva": kva, "demand_kw": kw, "pf": pf_v,
            "loading_target": target, "voltage_v": voltage,
            "future_growth_pct": growth, "parallel_units": units,
            "uk_pct": uk_given, "load_factor": lf,
            "operating_hours": hours,
        },
        values=values,
        steps=steps,
        assumptions=[
            POWER_GUIDANCE_DISCLAIMER,
            "Demand kVA comes from the load schedule (diversified demand); "
            "harmonic-rich loads may need K-factor derating (not modelled).",
            "Losses: typical oil-immersed values interpolated by rating; "
            "total loss = P0 + Pk x (loading fraction)^2 per unit.",
            "Annual loss energy uses the stated load factor as a constant "
            "average loading fraction.",
            "Terminal fault current is an estimate at c = 1.0 from uk only; "
            "use the Phase 4 fault-level calculator for protection design.",
        ],
        warnings=warnings,
        warning_codes=warning_codes,
        references=[
            "IEC 60076 (power transformers) — verify licensed current edition",
            "IEC 60364-1 (assessment of general characteristics) — verify licensed current edition",
            "Egyptian Code for electrical installations — verify current edition before professional release",
        ],
        clause_refs=clause_refs_for("transformer_sizing"),
        ok=ok,
    )


# ---------------------------------------------------------------------------
# Generator sizing
# ---------------------------------------------------------------------------

def size_generator(
    *,
    running_kw: float,
    running_pf: float = 0.8,
    largest_motor_kw: float = 0.0,
    motor_pf: float = 0.85,
    motor_efficiency: float = 0.9,
    start_method: str = "dol",
    loading_target: float = 0.85,
    step_acceptance: float = GENSET_STEP_ACCEPTANCE,
    xd_pu: float = GENSET_XD_PU,
    tank_litres: float | None = None,
) -> CalculationResult:
    """Size a diesel generator for running load + largest-motor starting.

    ``running_kw`` is the total running load including the largest motor
    at its running power. The required rating covers the running load at
    ``loading_target`` and the motor-starting step within
    ``step_acceptance`` of the set rating.
    """
    run_kw = require_positive("running_kw", running_kw)
    run_pf = require_pf("running_pf", running_pf)
    motor_kw = require_non_negative("largest_motor_kw", largest_motor_kw)
    if motor_kw > run_kw:
        raise ValidationError(
            "largest_motor_kw", "cannot exceed the total running load",
            code="err_range")
    m_pf = require_pf("motor_pf", motor_pf)
    m_eff = require_range("motor_efficiency", motor_efficiency, 0.0, 1.0,
                          min_inclusive=False)
    method = require_choice(
        "start_method", str(start_method).strip().lower(),
        tuple(MOTOR_START_MULTIPLES))
    target = require_range("loading_target", loading_target, 0.0, 1.0,
                           min_inclusive=False)
    step_acc = require_range("step_acceptance", step_acceptance, 0.0, 1.0,
                             min_inclusive=False)
    xd = require_range("xd_pu", xd_pu, 0.0, 0.5, min_inclusive=False)
    tank = None
    if tank_litres is not None:
        tank = require_positive("tank_litres", tank_litres)

    running_kva = run_kw / run_pf
    motor_kva = motor_kw / (m_eff * m_pf) if motor_kw > 0 else 0.0
    other_kva = (run_kw - motor_kw) / run_pf
    multiple = MOTOR_START_MULTIPLES[method]
    starting_kva = motor_kva * multiple
    peak_kva = other_kva + starting_kva
    step_kva = max(0.0, starting_kva - motor_kva)
    required_running = running_kva / target
    required_step = step_kva / step_acc if step_kva > 0 else 0.0
    required = max(required_running, required_step)
    selected = _smallest_at_least(STANDARD_GENSET_KVA, required)

    steps = [
        f"Running load = {run_kw:g} kW / {run_pf:g} = {running_kva:.2f} kVA",
    ]
    if motor_kw > 0:
        steps.append(
            f"Largest motor = {motor_kw:g} kW → rated {motor_kva:.2f} kVA "
            f"(eff {m_eff:g}, pf {m_pf:g}); starting ({method}) = "
            f"{multiple:g} x {motor_kva:.2f} = {starting_kva:.2f} kVA")
        steps.append(
            f"Peak during start = other load {other_kva:.2f} + starting "
            f"{starting_kva:.2f} = {peak_kva:.2f} kVA; starting step "
            f"= {step_kva:.2f} kVA")
    steps.append(
        f"Required: running {required_running:.2f} kVA "
        f"(at {target:g} loading), step {required_step:.2f} kVA "
        f"(step ≤ {step_acc:g} of rating) → {required:.2f} kVA")

    warnings: list[str] = []
    warning_codes: list[str] = []
    add_warning(warnings, warning_codes, "warn_power_guidance",
                POWER_GUIDANCE_DISCLAIMER)
    values: dict[str, Any] = {
        "running_kva": running_kva, "motor_kva": motor_kva,
        "starting_kva": starting_kva, "peak_kva": peak_kva,
        "step_kva": step_kva, "required_kva": required,
        "required_running_kva": required_running,
        "required_step_kva": required_step,
    }
    ok = selected is not None
    if selected is None:
        add_warning(
            warnings, warning_codes, "warn_no_size",
            f"Required rating {required:.1f} kVA exceeds the largest standard "
            "genset (2500 kVA) — consider parallel sets or load shedding.")
        values.update({
            "selected_kva": None, "loading_pct": None, "step_pct": None,
            "voltage_dip_pct": None, "fuel_lph": None, "runtime_h": None,
        })
    else:
        loading = running_kva / selected * 100.0
        step_pct = step_kva / selected * 100.0
        dip = (starting_kva / (starting_kva + selected / xd) * 100.0
               if starting_kva > 0 else 0.0)
        rated_kw = selected * 0.8
        load_fraction = run_kw / rated_kw
        fuel = rated_kw * (GENSET_FUEL_FIXED + GENSET_FUEL_LOAD * load_fraction)
        runtime = tank / fuel if tank is not None else None
        steps.append(
            f"Selected = {selected} kVA → running loading {loading:.1f} %, "
            f"starting step {step_pct:.1f} % of rating")
        if starting_kva > 0:
            steps.append(
                f"Voltage dip at start ≈ {dip:.1f} % "
                f"(Xd'' = {xd:g} pu typical)")
        steps.append(
            f"Fuel (typical diesel curve) ≈ {fuel:.1f} L/h at "
            f"{load_fraction * 100:.0f} % load"
            + (f" → runtime {runtime:.1f} h on {tank:g} L" if runtime else ""))
        if loading > 100.0:
            add_warning(warnings, warning_codes, "warn_overload",
                        f"Running loading {loading:.1f} % exceeds the rating.")
            ok = False
        if loading < 30.0:
            add_warning(
                warnings, warning_codes, "warn_low_loading",
                f"Running loading {loading:.1f} % is low — sustained light "
                "loading risks wet stacking; confirm the starting case governs.")
        if dip > 20.0:
            add_warning(
                warnings, warning_codes, "warn_voltage_dip",
                f"Estimated starting voltage dip {dip:.1f} % exceeds 20 % — "
                "consider soft-start/VSD or a larger set; verify with the "
                "manufacturer's motor-starting curves.")
        if method == "dol" and motor_kw > 0 and step_pct > 40.0:
            add_warning(
                warnings, warning_codes, "warn_dol_starting",
                "Direct-on-line starting of the largest motor dominates the "
                "sizing — star-delta/soft-start/VSD would reduce the set size.")
        values.update({
            "selected_kva": selected, "loading_pct": loading,
            "step_pct": step_pct, "voltage_dip_pct": dip,
            "fuel_lph": fuel, "runtime_h": runtime,
        })

    return CalculationResult(
        calculator="generator_sizing",
        inputs={
            "running_kw": run_kw, "running_pf": run_pf,
            "largest_motor_kw": motor_kw, "motor_pf": m_pf,
            "motor_efficiency": m_eff, "start_method": method,
            "loading_target": target, "step_acceptance": step_acc,
            "xd_pu": xd, "tank_litres": tank,
        },
        values=values,
        steps=steps,
        assumptions=[
            POWER_GUIDANCE_DISCLAIMER,
            "Starting multiples are typical (DOL 6x, star-delta 2x, "
            "soft-start 3x, VSD 1.2x motor rated kVA); actual locked-rotor "
            "kVA from the motor nameplate governs.",
            "Step acceptance and Xd'' are typical diesel-set values; "
            "voltage/frequency dip limits depend on the connected loads — "
            "verify with manufacturer data (ISO 8528 classes).",
            "Fuel model: L/h = rated kW x (0.06 + 0.21 x load fraction), "
            "typical diesel; site altitude/temperature derating not modelled.",
            "Running load must already include demand/diversity decisions "
            "from the load schedule.",
        ],
        warnings=warnings,
        warning_codes=warning_codes,
        references=[
            "ISO 8528 (reciprocating internal combustion engine driven generating sets) — verify licensed current edition",
            "IEC 60364-5-53 (selection and erection of protective devices) — verify licensed current edition",
            "Egyptian Code for electrical installations — verify current edition before professional release",
        ],
        clause_refs=clause_refs_for("generator_sizing"),
        ok=ok,
    )


# ---------------------------------------------------------------------------
# UPS sizing
# ---------------------------------------------------------------------------

def size_ups(
    *,
    load_kw: float,
    load_pf: float = 0.9,
    autonomy_min: float = 10.0,
    battery_voltage_v: float = 192.0,
    inverter_efficiency: float = 0.92,
    discharge_factor: float = 0.85,
    aging_factor: float = 0.8,
    temperature_factor: float = 1.0,
    max_loading: float = 0.8,
) -> CalculationResult:
    """Size a UPS and its battery for a stated autonomy.

    Battery energy = load energy over the autonomy time divided by
    inverter efficiency, discharge capacity factor, aging factor and
    temperature factor; blocks are 12 V units in series to the DC bus
    voltage, with parallel strings from the standard block-Ah series.
    """
    kw = require_positive("load_kw", load_kw)
    pf_v = require_pf("load_pf", load_pf)
    autonomy = require_positive("autonomy_min", autonomy_min)
    v_batt = require_positive("battery_voltage_v", battery_voltage_v)
    blocks_exact = v_batt / BATTERY_BLOCK_V
    if abs(blocks_exact - round(blocks_exact)) > 1e-6 or blocks_exact < 1:
        raise ValidationError(
            "battery_voltage_v",
            f"must be a multiple of {BATTERY_BLOCK_V:g} V (12 V blocks)",
            code="err_range")
    blocks = int(round(blocks_exact))
    eff = require_range("inverter_efficiency", inverter_efficiency, 0.0, 1.0,
                        min_inclusive=False)
    dis = require_range("discharge_factor", discharge_factor, 0.0, 1.0,
                        min_inclusive=False)
    aging = require_range("aging_factor", aging_factor, 0.0, 1.0,
                          min_inclusive=False)
    temp = require_range("temperature_factor", temperature_factor, 0.0, 1.0,
                         min_inclusive=False)
    max_load = require_range("max_loading", max_loading, 0.0, 1.0,
                             min_inclusive=False)

    load_kva = kw / pf_v
    required_kva = load_kva / max_load
    selected = _smallest_at_least(STANDARD_UPS_KVA, required_kva)
    battery_wh = kw * 1000.0 * (autonomy / 60.0) / (eff * dis * aging * temp)
    battery_ah = battery_wh / v_batt
    strings = max(1, math.ceil(battery_ah / BATTERY_BLOCK_AH[-1] - _EPS))
    block_ah = _smallest_at_least(BATTERY_BLOCK_AH, battery_ah / strings)

    steps = [
        f"Load = {kw:g} kW / {pf_v:g} = {load_kva:.2f} kVA → required "
        f"{required_kva:.2f} kVA at {max_load:g} max loading",
        f"Battery energy = {kw * 1000:g} W x {autonomy:g}/60 h / "
        f"({eff:g} x {dis:g} x {aging:g} x {temp:g}) = {battery_wh:.0f} Wh",
        f"Battery capacity = {battery_wh:.0f} Wh / {v_batt:g} V "
        f"= {battery_ah:.2f} Ah → {blocks} x 12 V blocks"
        + (f", {strings} parallel strings" if strings > 1 else "")
        + f" of {block_ah:g} Ah",
    ]
    warnings: list[str] = []
    warning_codes: list[str] = []
    add_warning(warnings, warning_codes, "warn_power_guidance",
                POWER_GUIDANCE_DISCLAIMER)
    ok = selected is not None
    if selected is None:
        add_warning(
            warnings, warning_codes, "warn_no_size",
            f"Required UPS rating {required_kva:.1f} kVA exceeds the largest "
            "standard size (1000 kVA) — consider modular/parallel UPS.")
    else:
        steps.insert(1, f"Selected UPS = {selected} kVA → loading "
                        f"{load_kva / selected * 100:.1f} %")
    if autonomy > 60:
        add_warning(
            warnings, warning_codes, "warn_long_autonomy",
            "Autonomy above 60 min: battery cost/size grows quickly — "
            "confirm a generator changeover is not the intended backup.")
    if dis < 0.7:
        add_warning(
            warnings, warning_codes, "warn_battery_discharge",
            "Low discharge factor: verify against the battery manufacturer's "
            "constant-power discharge tables for the actual autonomy.")

    return CalculationResult(
        calculator="ups_sizing",
        inputs={
            "load_kw": kw, "load_pf": pf_v, "autonomy_min": autonomy,
            "battery_voltage_v": v_batt, "inverter_efficiency": eff,
            "discharge_factor": dis, "aging_factor": aging,
            "temperature_factor": temp, "max_loading": max_load,
        },
        values={
            "load_kva": load_kva, "required_kva": required_kva,
            "selected_kva": selected,
            "loading_pct": (load_kva / selected * 100.0) if selected else None,
            "battery_wh": battery_wh, "battery_ah": battery_ah,
            "blocks_per_string": blocks, "strings": strings,
            "block_ah": block_ah, "total_blocks": blocks * strings,
        },
        steps=steps,
        assumptions=[
            POWER_GUIDANCE_DISCLAIMER,
            "Discharge factor is a single-value stand-in for the battery "
            "manufacturer's constant-power discharge tables (rate-dependent "
            "capacity); final selection must use those tables.",
            "Aging factor 0.8 sizes the battery at end-of-life capacity; "
            "temperature factor derates below 20 °C per manufacturer data.",
            "Recharge time, charger sizing and battery-room ventilation are "
            "outside this calculation.",
        ],
        warnings=warnings,
        warning_codes=warning_codes,
        references=[
            "IEC 62040 (uninterruptible power systems) — verify licensed current edition",
            "IEC 60364-5-53 (selection and erection of protective devices) — verify licensed current edition",
            "Egyptian Code for electrical installations — verify current edition before professional release",
        ],
        clause_refs=clause_refs_for("ups_sizing"),
        ok=ok,
    )


# ---------------------------------------------------------------------------
# Power-factor correction
# ---------------------------------------------------------------------------

def pf_correction(
    *,
    load_kw: float,
    pf_initial: float,
    pf_target: float = 0.95,
    voltage_v: float = 400.0,
    phases: int = 3,
    step_kvar: float | None = None,
    short_circuit_kva: float | None = None,
    harmonics_present: bool = False,
) -> CalculationResult:
    """Size a capacitor bank to correct power factor from initial to target.

    Qc = P x (tan phi1 - tan phi2). The automatic bank uses the smallest
    standard step keeping the step count within the controller range
    (or the given ``step_kvar``). Resonance order hr = sqrt(Ssc / Qc) is
    checked when the short-circuit power at the bus is given.
    """
    p_kw = require_positive("load_kw", load_kw)
    pf1 = require_pf("pf_initial", pf_initial)
    pf2 = require_pf("pf_target", pf_target)
    if pf2 <= pf1:
        raise ValidationError(
            "pf_target", "must be greater than pf_initial for correction",
            code="err_range")
    voltage = require_positive("voltage_v", voltage_v)
    ph = require_phases("phases", phases)
    ssc = None
    if short_circuit_kva is not None:
        ssc = require_positive("short_circuit_kva", short_circuit_kva)
    step_given = None
    if step_kvar is not None:
        step_given = require_positive("step_kvar", step_kvar)

    q1 = p_kw * _tan_phi(pf1)
    q2 = p_kw * _tan_phi(pf2)
    qc_required = q1 - q2
    if step_given is not None:
        step = step_given
    else:
        step = CAPACITOR_STEPS_KVAR[-1]
        for candidate in CAPACITOR_STEPS_KVAR:
            if math.ceil(qc_required / candidate - _EPS) <= CAPACITOR_MAX_STEPS:
                step = candidate
                break
    steps_count = max(1, math.ceil(qc_required / step - _EPS))
    bank_kvar = steps_count * step
    q2_achieved = q1 - bank_kvar
    achieved_pf = p_kw / math.hypot(p_kw, q2_achieved)
    leading = q2_achieved < 0
    if leading:
        achieved_pf = -achieved_pf  # negative sign marks leading pf

    ic = bank_kvar * 1000.0 / ((SQRT3 * voltage) if ph == 3 else voltage)
    device = select_incoming_device(CAPACITOR_BREAKER_FACTOR * ic)
    breaker_a = device["rating_a"] if device else None
    i1 = p_kw * 1000.0 / ((SQRT3 * voltage * pf1) if ph == 3 else (voltage * pf1))
    i2 = p_kw * 1000.0 / ((SQRT3 * voltage * abs(achieved_pf))
                          if ph == 3 else (voltage * abs(achieved_pf)))
    current_reduction = (i1 - i2) / i1 * 100.0

    resonance_order = math.sqrt(ssc / bank_kvar) if ssc is not None else None
    steps = [
        f"Q1 = {p_kw:g} x tan(phi1) = {q1:.2f} kvar (pf {pf1:g}); "
        f"Q2 = {q2:.2f} kvar (pf {pf2:g})",
        f"Required compensation Qc = {q1:.2f} - {q2:.2f} = {qc_required:.2f} kvar",
        f"Bank = {steps_count} step(s) x {step:g} kvar = {bank_kvar:g} kvar "
        f"→ achieved pf {abs(achieved_pf):.3f}"
        + (" (leading)" if leading else ""),
        f"Capacitor current Ic = {bank_kvar:g} x 1000 / "
        f"{'√3 x ' if ph == 3 else ''}{voltage:g} = {ic:.1f} A → "
        f"capacitor-duty breaker ≥ {CAPACITOR_BREAKER_FACTOR:g} x Ic "
        f"= {CAPACITOR_BREAKER_FACTOR * ic:.1f} A → {breaker_a:g} A"
        if breaker_a else
        f"Capacitor current Ic = {ic:.1f} A (breaker above standard series)",
        f"Load current {i1:.1f} A → {i2:.1f} A ({current_reduction:.1f} % reduction)",
    ]
    warnings: list[str] = []
    warning_codes: list[str] = []
    add_warning(warnings, warning_codes, "warn_power_guidance",
                POWER_GUIDANCE_DISCLAIMER)
    detuned_recommended = False
    if leading:
        add_warning(
            warnings, warning_codes, "warn_leading_pf",
            "The selected bank over-compensates at this load (leading pf) — "
            "the automatic controller must switch steps out at light load.")
    if resonance_order is not None:
        steps.append(
            f"Parallel resonance order hr = √({ssc:g} / {bank_kvar:g}) "
            f"= {resonance_order:.2f}")
        for h in (5.0, 7.0):
            if abs(resonance_order - h) <= 0.5:
                detuned_recommended = True
                add_warning(
                    warnings, warning_codes, "warn_resonance",
                    f"Resonance order {resonance_order:.2f} is close to the "
                    f"{h:g}th harmonic — use detuned (reactor) steps "
                    "(7 % detuning tunes to ~189 Hz; 5.67 % to ~210 Hz).")
    if harmonics_present and not detuned_recommended:
        detuned_recommended = True
        add_warning(
            warnings, warning_codes, "warn_detuned_harmonics",
            "Harmonics present: use detuned capacitor steps (5.67 % or 7 % "
            "reactors) and verify capacitor harmonic current rating.")
    if pf2 > 0.98:
        add_warning(
            warnings, warning_codes, "warn_high_pf_target",
            "Target pf above 0.98 risks leading pf at light load — confirm "
            "the utility tariff requirement.")

    return CalculationResult(
        calculator="pf_correction",
        inputs={
            "load_kw": p_kw, "pf_initial": pf1, "pf_target": pf2,
            "voltage_v": voltage, "phases": ph, "step_kvar": step_given,
            "short_circuit_kva": ssc, "harmonics_present": bool(harmonics_present),
        },
        values={
            "q1_kvar": q1, "q2_kvar": q2, "qc_required_kvar": qc_required,
            "bank_kvar": bank_kvar, "step_kvar": step,
            "steps_count": steps_count, "achieved_pf": achieved_pf,
            "capacitor_current_a": ic,
            "recommended_breaker_a": breaker_a,
            "current_before_a": i1, "current_after_a": i2,
            "current_reduction_pct": current_reduction,
            "resonance_order": resonance_order,
            "detuned_recommended": detuned_recommended,
        },
        steps=steps,
        assumptions=[
            POWER_GUIDANCE_DISCLAIMER,
            "Compensation is sized at the stated (maximum) load; the "
            "automatic controller switches steps with load variation.",
            "Capacitor-duty breaker >= 1.5 x Ic and cable sizing must also "
            "allow for harmonic currents and inrush (back-to-back switching) "
            "per manufacturer data.",
            "Resonance order uses the bus short-circuit power; detuned "
            "reactors (5.67 % / 7 %) move the tuning point below the 5th "
            "harmonic.",
        ],
        warnings=warnings,
        warning_codes=warning_codes,
        references=[
            "IEC 60364-1 (assessment of general characteristics) — verify licensed current edition",
            "IEC 61921 / IEC 60831 (power capacitors) — verify licensed current edition",
            "Egyptian Code for electrical installations — verify current edition before professional release",
        ],
        clause_refs=clause_refs_for("pf_correction"),
        ok=True,
    )


# ---------------------------------------------------------------------------
# Earthing electrodes
# ---------------------------------------------------------------------------

def _rod_utilization(count: int, spacing_m: float, length_m: float) -> float:
    """Utilisation factor eta for ``count`` rods (table + spacing adjustment)."""
    if count in ROD_UTILIZATION:
        eta = ROD_UTILIZATION[count]
    else:
        eta = ROD_UTILIZATION[10] - 0.005 * (count - 10)
    ratio = spacing_m / length_m
    if ratio < 1.0:
        eta -= 0.05
    elif ratio >= 2.0:
        eta += 0.05
    return min(0.95, max(0.30, eta))


def earthing_resistance(
    *,
    soil_resistivity_ohm_m: float,
    rod_length_m: float = 3.0,
    rod_diameter_mm: float = 16.0,
    rod_count: int = 1,
    rod_spacing_m: float | None = None,
    target_ohm: float | None = None,
    earthing_system: str = "TT",
    rcd_ma: float | None = None,
    plate_area_m2: float | None = None,
    grid_area_m2: float | None = None,
    grid_length_m: float | None = None,
    grid_depth_m: float = 0.5,
) -> CalculationResult:
    """Earth-electrode resistance: rods, plate and grid (IEEE 80 Sverak).

    Single rod R = rho / (2 pi L) x ln(4L / d). Multiple rods divide by
    n x eta. When ``target_ohm`` is given, the required rod count (same
    spacing basis) is searched up to 20 rods. TT systems with an RCD
    must satisfy Ra <= 50 V / Idn.
    """
    rho = require_positive("soil_resistivity_ohm_m", soil_resistivity_ohm_m)
    length = require_positive("rod_length_m", rod_length_m)
    diameter_mm = require_positive("rod_diameter_mm", rod_diameter_mm)
    count = require_int_at_least("rod_count", rod_count, 1)
    if count > 50:
        raise ValidationError("rod_count", f"must be at most 50, got {count}", code="err_range")
    spacing = length if rod_spacing_m is None else require_positive(
        "rod_spacing_m", rod_spacing_m)
    target = None
    if target_ohm is not None:
        target = require_positive("target_ohm", target_ohm)
    system = require_choice(
        "earthing_system", str(earthing_system).strip().upper(), ("TN", "TT", "IT"))
    rcd = None
    if rcd_ma is not None:
        rcd = require_positive("rcd_ma", rcd_ma)
    plate_area = None
    if plate_area_m2 is not None:
        plate_area = require_positive("plate_area_m2", plate_area_m2)
    grid_area = grid_len = None
    if (grid_area_m2 is None) != (grid_length_m is None):
        raise ValidationError(
            "grid_area_m2", "grid_area_m2 and grid_length_m must be given together",
            code="err_required")
    if grid_area_m2 is not None:
        grid_area = require_positive("grid_area_m2", grid_area_m2)
        grid_len = require_positive("grid_length_m", grid_length_m)
    depth = require_positive("grid_depth_m", grid_depth_m)

    d_m = diameter_mm / 1000.0
    r_single = rho / (2.0 * math.pi * length) * math.log(4.0 * length / d_m)
    eta = _rod_utilization(count, spacing, length)
    r_rods = r_single / (count * eta)
    steps = [
        f"Single rod: R = {rho:g} / (2π x {length:g}) x ln(4 x {length:g} / "
        f"{d_m:g}) = {r_single:.2f} Ω",
        f"{count} rod(s) at {spacing:g} m spacing: eta = {eta:.2f} → "
        f"R = {r_single:.2f} / ({count} x {eta:.2f}) = {r_rods:.2f} Ω",
    ]
    r_plate = None
    if plate_area is not None:
        r_eq = math.sqrt(plate_area / math.pi)
        r_plate = rho / (4.0 * r_eq)
        steps.append(
            f"Plate {plate_area:g} m²: r_eq = {r_eq:.3f} m → "
            f"R = {rho:g} / (4 x {r_eq:.3f}) = {r_plate:.2f} Ω")
    r_grid = None
    if grid_area is not None:
        sqrt20a = math.sqrt(20.0 * grid_area)
        r_grid = rho * (1.0 / grid_len + (1.0 / sqrt20a) *
                        (1.0 + 1.0 / (1.0 + depth * sqrt20a)))
        steps.append(
            f"Grid (Sverak): A = {grid_area:g} m², L = {grid_len:g} m, "
            f"h = {depth:g} m → R = {r_grid:.2f} Ω")

    required_rods = None
    if target is not None:
        for n in range(1, MAX_RODS_SEARCH + 1):
            if r_single / (n * _rod_utilization(n, spacing, length)) <= target + _EPS:
                required_rods = n
                break
        steps.append(
            f"Target {target:g} Ω → required rods = "
            f"{required_rods if required_rods is not None else f'> {MAX_RODS_SEARCH}'}")

    max_ra_rcd = 50.0 / (rcd / 1000.0) if rcd is not None else None
    warnings: list[str] = []
    warning_codes: list[str] = []
    add_warning(warnings, warning_codes, "warn_power_guidance",
                POWER_GUIDANCE_DISCLAIMER)
    ok = True
    if target is not None and r_rods > target + _EPS:
        ok = False
        add_warning(
            warnings, warning_codes, "warn_earth_target",
            f"Rod system resistance {r_rods:.2f} Ω exceeds the target "
            f"{target:g} Ω"
            + (f" — {required_rods} rods required at this spacing."
               if required_rods else
               " — rods alone are impractical here; consider a grid/ring."))
    if system == "TT" and rcd is not None and max_ra_rcd is not None:
        if r_rods > max_ra_rcd + _EPS:
            ok = False
            add_warning(
                warnings, warning_codes, "warn_earth_tt_rcd",
                f"TT with {rcd:g} mA RCD requires Ra ≤ 50/Idn = "
                f"{max_ra_rcd:.1f} Ω; achieved {r_rods:.2f} Ω — add rods or "
                "use a more sensitive RCD.")
        else:
            steps.append(
                f"TT/RCD check: Ra {r_rods:.2f} Ω ≤ 50/{rcd:g} mA = "
                f"{max_ra_rcd:.1f} Ω → OK")
    if system == "TT" and rcd is None:
        add_warning(
            warnings, warning_codes, "warn_rcd_tt",
            "TT system without an RCD: earth-fault disconnection by "
            "overcurrent devices alone is generally impractical — RCD fault "
            "protection is required (see Phase 4 panel checks).")
    if spacing < length:
        add_warning(
            warnings, warning_codes, "warn_rod_spacing",
            "Rod spacing below the rod length reduces utilisation — space "
            "rods at least one rod length apart where possible.")

    return CalculationResult(
        calculator="earthing",
        inputs={
            "soil_resistivity_ohm_m": rho, "rod_length_m": length,
            "rod_diameter_mm": diameter_mm, "rod_count": count,
            "rod_spacing_m": spacing, "target_ohm": target,
            "earthing_system": system, "rcd_ma": rcd,
            "plate_area_m2": plate_area, "grid_area_m2": grid_area,
            "grid_length_m": grid_len, "grid_depth_m": depth,
        },
        values={
            "r_single_rod_ohm": r_single, "utilization_factor": eta,
            "r_rods_ohm": r_rods, "r_plate_ohm": r_plate,
            "r_grid_ohm": r_grid, "required_rods": required_rods,
            "max_ra_for_rcd_ohm": max_ra_rcd,
            "target_met": (r_rods <= target + _EPS) if target is not None else None,
        },
        steps=steps,
        assumptions=[
            POWER_GUIDANCE_DISCLAIMER,
            "Soil is modelled as uniform with the stated resistivity; "
            "measure with the Wenner four-pin method (rho = 2πaR) and allow "
            "for seasonal variation (dry-season values govern).",
            "Typical soil resistivity ranges (guidance): wet clay 10-50, "
            "loam 50-100, sandy soil 200-1000, rock > 1000 Ω·m.",
            "Rod formula assumes a vertical rod in uniform soil; "
            "utilisation factors are typical values for rods in a line/ring.",
            "Grid resistance uses the IEEE 80 Sverak simplified formula; "
            "step/touch voltage verification is outside this calculation.",
            "The achieved Ra feeds the Phase 4 TT disconnection checks "
            "(panel.earth_electrode_ohm) — replace the 20 Ω default with "
            "the measured/calculated value.",
        ],
        warnings=warnings,
        warning_codes=warning_codes,
        references=[
            "IEC 60364-5-54 (earthing arrangements and protective conductors) — verify licensed current edition",
            "IEC 60364-4-41 (protection against electric shock; TT conditions) — verify licensed current edition",
            "IEEE 80 (substation grounding; Sverak formula) — verify licensed current edition",
            "Egyptian Code for electrical installations — verify current edition before professional release",
        ],
        clause_refs=clause_refs_for("earthing"),
        ok=ok,
    )


# ---------------------------------------------------------------------------
# Single-line diagram (SLD) generation
# ---------------------------------------------------------------------------

# Deterministic layout (pixels), mirrored by the Dart renderer.
SLD_MARGIN = 40.0
SLD_PITCH = 150.0
SLD_MIN_WIDTH = 640.0
SLD_HEIGHT = 560.0
SLD_SOURCE_Y = 24.0
SLD_SOURCE_H = 54.0
SLD_INCOMER_CY = 140.0
SLD_BUSBAR_Y = 200.0
SLD_BREAKER_Y = 240.0
SLD_BREAKER_H = 32.0
SLD_LOAD_Y = 320.0
SLD_LOAD_H = 36.0


def _sld_layout(feeder_count: int) -> dict[str, float]:
    width = max(SLD_MIN_WIDTH, 2 * SLD_MARGIN + feeder_count * SLD_PITCH)
    return {"width_px": width, "height_px": SLD_HEIGHT,
            "busbar_y": SLD_BUSBAR_Y, "center_x": width / 2.0}


def _feeder_x(index: int) -> float:
    return SLD_MARGIN + SLD_PITCH * (index + 0.5)


def _xml_escape(text: Any) -> str:
    return (str(text).replace("&", "&amp;").replace("<", "&lt;")
            .replace(">", "&gt;").replace('"', "&quot;"))


def _validate_sld_circuit(index: int, circuit: Any) -> dict[str, Any]:
    prefix = f"circuits[{index}]"
    if not isinstance(circuit, dict):
        raise ValidationError(prefix, f"must be a dict, got {circuit!r}")
    name = require_non_empty_str(f"{prefix}.name", circuit.get("name"))
    phases = circuit.get("phases", 1)
    phases = require_phases(f"{prefix}.phases", phases)
    phase = circuit.get("assigned_phase") or circuit.get("phase")
    if phases == 3:
        phase_label = "L1+L2+L3"
    elif phase in ("L1", "L2", "L3"):
        phase_label = phase
    else:
        phase_label = "L1"
    breaker_in = circuit.get("breaker_in_a")
    if breaker_in is not None:
        breaker_in = require_positive(f"{prefix}.breaker_in_a", breaker_in)
    curve = str(circuit.get("breaker_curve", "C")).strip().upper()
    if curve not in ("B", "C", "D"):
        curve = "C"
    cable = circuit.get("cable_size_mm2")
    if cable is not None:
        cable = require_positive(f"{prefix}.cable_size_mm2", cable)
    length = circuit.get("length_m")
    if length is not None:
        length = require_positive(f"{prefix}.length_m", length)
    kw = circuit.get("demand_kw", circuit.get("load_kw"))
    if kw is not None:
        kw = require_non_negative(f"{prefix}.demand_kw", kw)
    rcd = circuit.get("rcd_ma")
    if rcd is not None:
        rcd = require_positive(f"{prefix}.rcd_ma", rcd)
    return {
        "name": name, "phases": phases, "phase_label": phase_label,
        "breaker_in_a": breaker_in, "breaker_curve": curve,
        "cable_size_mm2": cable, "length_m": length, "demand_kw": kw,
        "rcd_ma": rcd, "ok": circuit.get("ok"),
    }


def generate_sld(
    *,
    panel: dict[str, Any] | None = None,
    circuits: list[dict[str, Any]] | None = None,
    source: dict[str, Any] | None = None,
) -> CalculationResult:
    """Generate a single-line diagram from a Phase 4 panel schedule.

    ``panel``: ``{name, voltage_v, phases, earthing_system,
    incoming_in_a, incoming_curve, busbar_suggested_a (or
    busbar_rating_a), ik_ka}``. ``circuits``: Phase 4 circuit result
    dicts (name, phases, assigned_phase, breaker_in_a, breaker_curve,
    cable_size_mm2, length_m, demand_kw, rcd_ma, ok). ``source``:
    ``{label, detail}`` describing the supply (e.g. transformer).

    Returns structured ``sld_data`` (nodes/edges/labels) plus a rendered
    ``sld_svg`` string in ``values``; layout numbers are locked for the
    Dart painter mirror.
    """
    if not isinstance(panel, dict):
        raise ValidationError("panel", f"must be a dict, got {panel!r}")
    if circuits is None or (isinstance(circuits, list) and len(circuits) == 0):
        raise ValidationError("circuits", "must contain at least one circuit")
    if not isinstance(circuits, list):
        raise ValidationError("circuits", f"must be a list, got {circuits!r}")
    if len(circuits) > 60:
        raise ValidationError("circuits", "at most 60 feeders per SLD sheet")

    panel_name = require_non_empty_str("panel.name", panel.get("name"))
    phases = require_phases("panel.phases", panel.get("phases", 3))
    voltage = require_positive(
        "panel.voltage_v", panel.get("voltage_v", 400.0 if phases == 3 else 230.0))
    earthing = str(panel.get("earthing_system", "TN")).strip().upper()
    if earthing not in ("TN", "TT", "IT"):
        earthing = "TN"
    incoming_in = panel.get("incoming_in_a")
    if incoming_in is not None:
        incoming_in = require_positive("panel.incoming_in_a", incoming_in)
    incoming_curve = str(panel.get("incoming_curve", "C")).strip().upper()
    if incoming_curve not in ("B", "C", "D"):
        incoming_curve = "C"
    busbar = panel.get("busbar_suggested_a", panel.get("busbar_rating_a"))
    if busbar is not None:
        busbar = require_positive("panel.busbar_suggested_a", busbar)
    ik = panel.get("ik_ka")
    if ik is not None:
        ik = require_positive("panel.ik_ka", ik)

    source_label = "Utility supply"
    source_detail = ""
    if isinstance(source, dict):
        source_label = str(source.get("label") or source_label)
        source_detail = str(source.get("detail") or "")

    feeders = [_validate_sld_circuit(i, c) for i, c in enumerate(circuits)]
    layout = _sld_layout(len(feeders))
    width, height, cx = layout["width_px"], layout["height_px"], layout["center_x"]

    nodes: list[dict[str, Any]] = [
        {"id": "source", "kind": "source", "x": cx, "y": SLD_SOURCE_Y,
         "label": source_label, "detail": source_detail},
        {"id": "incomer", "kind": "breaker", "x": cx, "y": SLD_INCOMER_CY,
         "label": (f"{incoming_curve}{incoming_in:g} A" if incoming_in else "Incomer"),
         "detail": "Main incomer"},
        {"id": "busbar", "kind": "busbar", "x": cx, "y": SLD_BUSBAR_Y,
         "label": f"Busbar {busbar:g} A" if busbar else "Busbar",
         "detail": f"{panel_name} · {voltage:g} V · {earthing}"
                   + (f" · Ik {ik:.1f} kA" if ik else "")},
    ]
    edges: list[dict[str, Any]] = [
        {"from": "source", "to": "incomer"},
        {"from": "incomer", "to": "busbar"},
    ]
    for i, f in enumerate(feeders):
        fid = f"feeder_{i + 1}"
        x = _feeder_x(i)
        breaker_label = (f"{f['breaker_curve']}{f['breaker_in_a']:g} A"
                         if f["breaker_in_a"] else "—")
        cable_label = (f"{f['cable_size_mm2']:g} mm²"
                       + (f" · {f['length_m']:g} m" if f["length_m"] else "")
                       ) if f["cable_size_mm2"] else "—"
        load_label = (f"{f['demand_kw']:.2f} kW" if f["demand_kw"] is not None else "")
        nodes.append({
            "id": fid, "kind": "feeder", "x": x, "y": SLD_BREAKER_Y,
            "label": f["name"], "phase": f["phase_label"],
            "breaker": breaker_label, "cable": cable_label,
            "load": load_label,
            "rcd": (f"RCD {f['rcd_ma']:g} mA" if f["rcd_ma"] else ""),
            "ok": f["ok"],
        })
        edges.append({"from": "busbar", "to": fid})

    sld_data = {
        "panel_name": panel_name, "voltage_v": voltage, "phases": phases,
        "earthing_system": earthing, "incoming_in_a": incoming_in,
        "incoming_curve": incoming_curve, "busbar_a": busbar, "ik_ka": ik,
        "source_label": source_label, "source_detail": source_detail,
        "layout": layout, "nodes": nodes, "edges": edges,
        "feeders": feeders,
    }
    svg = _render_sld_svg(sld_data)

    steps = [
        f"SLD for {panel_name}: {len(feeders)} feeder(s), sheet "
        f"{width:.0f} x {height:.0f} px",
        "Layout: source → incomer → busbar → feeders (breaker, cable, load)",
    ]
    warnings: list[str] = []
    warning_codes: list[str] = []
    failed = [f["name"] for f in feeders if f["ok"] is False]
    if failed:
        add_warning(
            warnings, warning_codes, "warn_sld_failed_feeders",
            f"{len(failed)} feeder(s) failed Phase 4 checks "
            f"({', '.join(failed[:5])}) — shown in red on the SLD; resolve "
            "before issuing for construction.")

    return CalculationResult(
        calculator="sld_generation",
        inputs={
            "panel": {"name": panel_name, "voltage_v": voltage,
                      "phases": phases, "earthing_system": earthing,
                      "incoming_in_a": incoming_in,
                      "incoming_curve": incoming_curve,
                      "busbar_suggested_a": busbar, "ik_ka": ik},
            "circuits": feeders,
            "source": {"label": source_label, "detail": source_detail},
        },
        values={
            "feeder_count": len(feeders),
            "width_px": width, "height_px": height,
            "busbar_y": SLD_BUSBAR_Y, "center_x": cx,
            "first_feeder_x": _feeder_x(0),
            "last_feeder_x": _feeder_x(len(feeders) - 1),
            "failed_feeders": len(failed),
            "sld_data": sld_data, "sld_svg": svg,
        },
        steps=steps,
        assumptions=[
            "The SLD reflects the Phase 4 panel schedule as calculated; "
            "device/cable labels come from the panel results.",
            "Single-line convention: one line per feeder with breaker, "
            "cable and load labels; PE/N conductors are not drawn.",
            "For construction issue, verify against the panel schedule "
            "PDF and manufacturer device data.",
        ],
        warnings=warnings,
        warning_codes=warning_codes,
        references=[
            "IEC 60364-5-53 (selection and erection of protective devices) — verify licensed current edition",
            "IEC 60617 (graphical symbols for diagrams) — verify licensed current edition",
        ],
        clause_refs=clause_refs_for("sld_generation"),
        ok=len(failed) == 0,
    )


def _render_sld_svg(data: dict[str, Any]) -> str:
    """Render the SLD as a standalone SVG string (deterministic layout)."""
    layout = data["layout"]
    width, height, cx = layout["width_px"], layout["height_px"], layout["center_x"]
    feeders = data["feeders"]
    esc = _xml_escape
    parts: list[str] = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width:.0f}" '
        f'height="{height:.0f}" viewBox="0 0 {width:.0f} {height:.0f}" '
        'font-family="sans-serif">',
        '<rect x="0" y="0" width="100%" height="100%" fill="#ffffff"/>',
        f'<text x="{cx:.0f}" y="16" text-anchor="middle" font-size="15" '
        f'font-weight="bold" fill="#123">{esc(data["panel_name"])} — '
        f'Single-Line Diagram</text>',
    ]
    # Source box.
    parts.append(
        f'<rect x="{cx - 110:.0f}" y="{SLD_SOURCE_Y:.0f}" width="220" '
        f'height="{SLD_SOURCE_H:.0f}" fill="#e8f0fe" stroke="#123"/>')
    parts.append(
        f'<text x="{cx:.0f}" y="{SLD_SOURCE_Y + 24:.0f}" text-anchor="middle" '
        f'font-size="13" font-weight="bold" fill="#123">'
        f'{esc(data["source_label"])}</text>')
    if data["source_detail"]:
        parts.append(
            f'<text x="{cx:.0f}" y="{SLD_SOURCE_Y + 42:.0f}" text-anchor="middle" '
            f'font-size="11" fill="#345">{esc(data["source_detail"])}</text>')
    # Source -> incomer -> busbar.
    parts.append(
        f'<line x1="{cx:.0f}" y1="{SLD_SOURCE_Y + SLD_SOURCE_H:.0f}" '
        f'x2="{cx:.0f}" y2="{SLD_BUSBAR_Y:.0f}" stroke="#123" stroke-width="2"/>')
    parts.append(
        f'<rect x="{cx - 15:.0f}" y="{SLD_INCOMER_CY - 16:.0f}" width="30" '
        'height="32" fill="#ffffff" stroke="#123" stroke-width="2"/>')
    parts.append(
        f'<line x1="{cx - 15:.0f}" y1="{SLD_INCOMER_CY + 16:.0f}" '
        f'x2="{cx + 15:.0f}" y2="{SLD_INCOMER_CY - 16:.0f}" stroke="#123"/>')
    inc_label = (f'{data["incoming_curve"]}{data["incoming_in_a"]:g} A'
                 if data["incoming_in_a"] else "Incomer")
    parts.append(
        f'<text x="{cx + 24:.0f}" y="{SLD_INCOMER_CY + 4:.0f}" font-size="12" '
        f'fill="#123">{esc(inc_label)} (main)</text>')
    # Busbar.
    parts.append(
        f'<line x1="{SLD_MARGIN:.0f}" y1="{SLD_BUSBAR_Y:.0f}" '
        f'x2="{width - SLD_MARGIN:.0f}" y2="{SLD_BUSBAR_Y:.0f}" '
        'stroke="#123" stroke-width="4"/>')
    bus_label = (f'Busbar {data["busbar_a"]:g} A' if data["busbar_a"] else "Busbar")
    parts.append(
        f'<text x="{SLD_MARGIN:.0f}" y="{SLD_BUSBAR_Y - 8:.0f}" font-size="12" '
        f'fill="#123">{esc(bus_label)} · {data["voltage_v"]:g} V · '
        f'{esc(data["earthing_system"])}'
        + (f' · Ik {data["ik_ka"]:.1f} kA' if data["ik_ka"] else "") + "</text>")
    # Feeders.
    for i, f in enumerate(feeders):
        x = _feeder_x(i)
        color = "#c62828" if f["ok"] is False else "#123"
        parts.append(
            f'<line x1="{x:.0f}" y1="{SLD_BUSBAR_Y:.0f}" x2="{x:.0f}" '
            f'y2="{SLD_LOAD_Y:.0f}" stroke="{color}" stroke-width="2"/>')
        parts.append(
            f'<rect x="{x - 15:.0f}" y="{SLD_BREAKER_Y:.0f}" width="30" '
            f'height="{SLD_BREAKER_H:.0f}" fill="#ffffff" stroke="{color}" '
            'stroke-width="2"/>')
        parts.append(
            f'<line x1="{x - 15:.0f}" y1="{SLD_BREAKER_Y + SLD_BREAKER_H:.0f}" '
            f'x2="{x + 15:.0f}" y2="{SLD_BREAKER_Y:.0f}" stroke="{color}"/>')
        parts.append(
            f'<rect x="{x - 55:.0f}" y="{SLD_LOAD_Y:.0f}" width="110" '
            f'height="{SLD_LOAD_H:.0f}" fill="#f4f6f8" stroke="{color}"/>')
        breaker_label = (f"{f['breaker_curve']}{f['breaker_in_a']:g} A"
                         if f["breaker_in_a"] else "—")
        cable_label = (f"{f['cable_size_mm2']:g} mm²"
                       + (f" · {f['length_m']:g} m" if f["length_m"] else "")
                       ) if f["cable_size_mm2"] else "—"
        load_label = (f"{f['demand_kw']:.2f} kW" if f["demand_kw"] is not None else "")
        texts = [
            (SLD_LOAD_Y + 22, f["name"], 12, True),
            (SLD_LOAD_Y + SLD_LOAD_H + 18, f"{f['phase_label']} · {breaker_label}", 11, False),
            (SLD_LOAD_Y + SLD_LOAD_H + 36, cable_label, 11, False),
            (SLD_LOAD_Y + SLD_LOAD_H + 54,
             " · ".join(t for t in [load_label,
                                    (f"RCD {f['rcd_ma']:g} mA" if f["rcd_ma"] else "")]
                        if t), 11, False),
        ]
        for y, text, size, bold in texts:
            if not text:
                continue
            weight = ' font-weight="bold"' if bold else ""
            parts.append(
                f'<text x="{x:.0f}" y="{y:.0f}" text-anchor="middle" '
                f'font-size="{size}"{weight} fill="{color}">{esc(text)}</text>')
    # Title block.
    tb_y = height - 64
    parts.append(
        f'<rect x="{SLD_MARGIN:.0f}" y="{tb_y:.0f}" '
        f'width="{width - 2 * SLD_MARGIN:.0f}" height="48" fill="#f4f6f8" '
        'stroke="#123"/>')
    parts.append(
        f'<text x="{SLD_MARGIN + 10:.0f}" y="{tb_y + 20:.0f}" font-size="12" '
        f'fill="#123">{esc(data["panel_name"])} · {data["voltage_v"]:g} V · '
        f'{data["phases"]}φ · {esc(data["earthing_system"])} · '
        f'{len(feeders)} feeders</text>')
    parts.append(
        f'<text x="{SLD_MARGIN + 10:.0f}" y="{tb_y + 38:.0f}" font-size="11" '
        'fill="#345">Electro Engineer — preliminary SLD, verify before '
        'construction</text>')
    parts.append("</svg>")
    return "\n".join(parts)
