"""Voltage-drop calculator (single- and three-phase).

Formulas (conductor resistance at operating temperature):

    rhoT = rho20 * (1 + alpha * (T - 20))        [ohm*mm2/m]
    R    = rhoT * 1000 / S                        [ohm/km]
    3-phase:  dV = sqrt(3) * I * L_km * (R*cos(phi) + X*sin(phi))
    1-phase:  dV = 2       * I * L_km * (R*cos(phi) + X*sin(phi))
    dV%  = dV / V * 100

For single-phase circuits ``voltage_v`` is the phase (line-to-neutral)
voltage and the percentage drop is relative to it.
"""

from __future__ import annotations

import math
from typing import Any

from .clause_links import clause_refs_for
from .result import CalculationResult, add_warning
from .units import (
    ALPHA_PER_C,
    RESISTIVITY_OHM_MM2_PER_M,
    SQRT3,
    TMAX_C,
    normalize_insulation,
    normalize_material,
    resistivity_at_temp,
)
from .validation import (
    ValidationError,
    require_non_negative,
    require_number,
    require_pf,
    require_phases,
    require_positive,
)


def voltage_drop(
    *,
    current_a: float | None = None,
    length_m: float | None = None,
    size_mm2: float | None = None,
    material: str = "Cu",
    phases: int = 3,
    voltage_v: float | None = None,
    pf: float | None = None,
    conductor_temp_c: float | None = None,
    insulation: str | None = None,
    reactance_ohm_per_km: float = 0.08,
    limit_pct: float | None = None,
) -> CalculationResult:
    """Calculate the voltage drop of a cable run.

    Args:
        current_a: Load current Ib (A), > 0. Required.
        length_m: One-way route length (m), > 0. Required.
        size_mm2: Conductor cross-section (mm2), > 0. Required.
        material: ``"Cu"`` or ``"Al"``.
        phases: 1 or 3.
        voltage_v: System voltage (V) — line voltage for 3-phase, phase
            voltage for 1-phase. Required.
        pf: Load power factor in (0, 1]. Required.
        conductor_temp_c: Conductor operating temperature (degC). Defaults
            to the insulation Tmax when ``insulation`` is given, else 70 degC.
        insulation: Optional ``"PVC"`` / ``"XLPE"`` used for the default
            conductor temperature.
        reactance_ohm_per_km: Series reactance X (ohm/km), default 0.08.
        limit_pct: Optional maximum permitted drop (%). When given, the
            result reports ``within_limit`` and ``ok`` reflects the check.

    Returns:
        CalculationResult with values ``r_ohm_per_km``, ``x_ohm_per_km``,
        ``drop_v``, ``drop_pct`` and (when ``limit_pct`` is given)
        ``within_limit``.
    """
    current = require_positive("current_a", current_a)
    length = require_positive("length_m", length_m)
    size = require_positive("size_mm2", size_mm2)
    voltage = require_positive("voltage_v", voltage_v)
    power_factor = require_pf("pf", pf)
    phase_count = require_phases("phases", phases)
    conductor_material = normalize_material("material", material)
    reactance = require_non_negative("reactance_ohm_per_km", reactance_ohm_per_km)

    insulation_norm: str | None = None
    if insulation is not None:
        insulation_norm = normalize_insulation("insulation", insulation)

    assumptions: list[str] = []
    warnings: list[str] = []
    warning_codes: list[str] = []

    if conductor_temp_c is not None:
        conductor_temp = require_number("conductor_temp_c", conductor_temp_c)
        if insulation_norm is not None and conductor_temp > TMAX_C[insulation_norm]:
            add_warning(
                warnings, warning_codes, "warn_conductor_temp",
                f"Conductor temperature {conductor_temp:g} °C exceeds the "
                f"{insulation_norm} maximum of {TMAX_C[insulation_norm]:g} °C; "
                "verify the operating temperature."
            )
    elif insulation_norm is not None:
        conductor_temp = TMAX_C[insulation_norm]
        assumptions.append(
            f"Conductor temperature taken as the {insulation_norm} maximum "
            f"({conductor_temp:g} °C), which is conservative for voltage drop."
        )
    else:
        conductor_temp = 70.0
        assumptions.append(
            "Conductor temperature assumed 70 °C (no insulation type given)."
        )

    limit: float | None = None
    if limit_pct is not None:
        limit = require_positive("limit_pct", limit_pct)

    if power_factor < 0.8:
        add_warning(
            warnings, warning_codes, "warn_low_pf",
            f"Power factor {power_factor:g} is below 0.8 — review power-factor "
            "correction; low pf increases current and voltage drop."
        )

    rho20 = RESISTIVITY_OHM_MM2_PER_M[conductor_material]
    alpha = ALPHA_PER_C[conductor_material]
    rho_t = resistivity_at_temp(conductor_material, conductor_temp)
    resistance = rho_t * 1000.0 / size
    sin_phi = math.sqrt(max(0.0, 1.0 - power_factor**2))
    length_km = length / 1000.0
    impedance_term = resistance * power_factor + reactance * sin_phi

    if phase_count == 3:
        drop_v = SQRT3 * current * length_km * impedance_term
        drop_formula = "√3 × I × L × (R·cosφ + X·sinφ)"
        drop_substitution = (
            f"1.732 × {current:g} × {length_km:g} × "
            f"({resistance:.4f} × {power_factor:g} + {reactance:g} × {sin_phi:.4f})"
        )
    else:
        drop_v = 2.0 * current * length_km * impedance_term
        drop_formula = "2 × I × L × (R·cosφ + X·sinφ)"
        drop_substitution = (
            f"2 × {current:g} × {length_km:g} × "
            f"({resistance:.4f} × {power_factor:g} + {reactance:g} × {sin_phi:.4f})"
        )

    drop_pct = drop_v / voltage * 100.0

    steps = [
        (
            f"ρT = ρ20 × (1 + α × (T − 20)) = {rho20:g} × "
            f"(1 + {alpha:g} × ({conductor_temp:g} − 20)) = {rho_t:.6f} Ω·mm²/m"
        ),
        f"R = ρT × 1000 / S = {rho_t:.6f} × 1000 / {size:g} = {resistance:.4f} Ω/km",
        f"sinφ = √(1 − pf²) = √(1 − {power_factor:g}²) = {sin_phi:.4f}",
        f"ΔV = {drop_formula} = {drop_substitution} = {drop_v:.3f} V",
        f"ΔV% = ΔV / V × 100 = {drop_v:.3f} / {voltage:g} × 100 = {drop_pct:.3f} %",
    ]

    values: dict[str, Any] = {
        "r_ohm_per_km": resistance,
        "x_ohm_per_km": reactance,
        "drop_v": drop_v,
        "drop_pct": drop_pct,
    }

    ok = True
    if limit is not None:
        within_limit = drop_pct <= limit
        values["within_limit"] = within_limit
        steps.append(
            f"Limit check: ΔV% = {drop_pct:.3f} % "
            f"{'≤' if within_limit else '>'} limit {limit:g} % → "
            f"{'within limit' if within_limit else 'exceeds limit'}"
        )
        if not within_limit:
            ok = False
            add_warning(
                warnings, warning_codes, "warn_vd_exceeded",
                f"Voltage drop {drop_pct:.3f} % exceeds the limit of "
                f"{limit:g} % — increase the cable size or reduce the run length."
            )

    if phase_count == 1:
        assumptions.append(
            "Single-phase drop uses the go-and-return loop (factor 2); the "
            "percentage is relative to the phase voltage."
        )
    assumptions.append(
        f"Series reactance X = {reactance:g} Ω/km (typical LV multicore value; "
        "use manufacturer data for detailed design)."
    )

    inputs: dict[str, Any] = {
        "current_a": current,
        "length_m": length,
        "size_mm2": size,
        "material": conductor_material,
        "phases": phase_count,
        "voltage_v": voltage,
        "pf": power_factor,
        "conductor_temp_c": conductor_temp,
        "insulation": insulation_norm,
        "reactance_ohm_per_km": reactance,
        "limit_pct": limit,
    }

    return CalculationResult(
        calculator="voltage_drop",
        inputs=inputs,
        values=values,
        steps=steps,
        assumptions=assumptions,
        warnings=warnings,
        warning_codes=warning_codes,
        references=[
            "IEC 60364-5-52, Annex G (voltage drop) — verify against licensed current edition",
            "Egyptian Code for electrical installations — verify current edition and applicable voltage-drop limits",
        ],
        clause_refs=clause_refs_for("voltage_drop"),
        ok=ok,
    )
