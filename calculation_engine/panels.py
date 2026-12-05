"""Panel design calculator (Phase 4): fault level at the panel, panel
schedules with phase balancing, per-circuit protection checks
(Ib <= In <= Iz, breaking capacity, disconnection time, RCD guidance),
indicative selectivity, busbar sizing and enclosure space estimation.

Method summary
--------------
Fault level (ohmic / per-phase impedance method, IEC 60909 structure):

    Z_source (per phase) from transformer uk% or utility fault data
    Z_cable  (per conductor) accumulated over the supply cable chain
    Ik'' = c * Uph / |Z_total|        (c = voltage factor, default 1.05)
    kappa = 1.02 + 0.98 * exp(-3R/X)  ip = kappa * sqrt(2) * Ik''

For a single-phase (L-N) fault the loop impedance is
Z_source + 2 * Z_cable (phase + neutral conductors); zero-sequence /
earth-return differences are neglected (documented simplification).

Disconnection check (IEC 60364-4-41 structure): the earth-fault current
at the circuit end is If = 0.95 * U0 / Zs with Zs built from the source
phase impedance plus the phase+PE loop at operating temperature. The
current ensuring disconnection Ia is taken as the upper magnetic-trip
threshold of the MCB curve (B: 5*In, C: 10*In, D: 20*In), so
If >= Ia guarantees instantaneous disconnection. Anything less is
reported as not guaranteed and must be verified against manufacturer
time-current curves (or cleared by an RCD where applicable).

Selectivity is assessed by rating ratio only (indicative) — final
selectivity always requires manufacturer selectivity tables.

All tabulated guidance values (disconnection times, Icu series, busbar
ratings, enclosure space) are typical values — verify against licensed
current IEC 60364-4-41 / -4-43 / -5-53 and the Egyptian code before
professional release (see docs/TABLE_VERIFICATION.md).
"""

from __future__ import annotations

import math
from typing import Any

from .clause_links import clause_refs_for
from .result import CalculationResult, add_warning
from .units import (
    AMPACITY_DISCLAIMER,
    K_FACTORS,
    SQRT3,
    TMAX_C,
    ampacity_iz0,
    available_cable_sizes,
    grouping_factor,
    normalize_insulation,
    normalize_material,
    resistivity_at_temp,
    smallest_breaker_at_least,
    temperature_correction_factor,
)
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
from .power import select_incoming_device
from .voltage_drop import voltage_drop

_EPS = 1e-9
_PHASES = ("L1", "L2", "L3")
_CURVES = ("B", "C", "D")
# Upper magnetic-trip multiples of In per MCB curve (IEC 60898 structure).
_CURVE_IA_MULTIPLE = {"B": 5.0, "C": 10.0, "D": 20.0}
# Standard breaking-capacity series (kA), typical device offerings.
STANDARD_ICU_KA: list[float] = [4.5, 6, 10, 15, 25, 36, 50, 65, 80, 100]
# Standard busbar ratings (A), typical panel offerings.
STANDARD_BUSBAR_A: list[int] = [
    63, 100, 125, 160, 200, 250, 315, 400, 500, 630, 800, 1000, 1250, 1600,
    2000, 2500, 3200, 4000,
]
EARTHING_SYSTEMS = ("TN", "TT", "IT")
IMBALANCE_WARN_PCT = 15.0
C_MIN_FAULT = 0.95  # minimum-fault voltage factor for disconnection checks

GUIDANCE_DISCLAIMER = (
    "Disconnection times, Icu series, busbar ratings, selectivity ratios "
    "and enclosure space figures are typical guidance values — verify "
    "against licensed current IEC 60364-4-41 / -4-43 / -5-53, the "
    "Egyptian code and manufacturer data before professional release."
)


def _kappa(r_ohm: float, x_ohm: float) -> float:
    """Peak factor kappa = 1.02 + 0.98*exp(-3R/X) (IEC 60909)."""
    if x_ohm <= 0:
        return 1.02
    return 1.02 + 0.98 * math.exp(-3.0 * r_ohm / x_ohm)


def _split_rx(z_mag: float, xr_ratio: float) -> tuple[float, float]:
    r = z_mag / math.sqrt(1.0 + xr_ratio * xr_ratio)
    return r, xr_ratio * r


def _validate_cable_chain(chain: Any) -> list[dict[str, Any]]:
    if chain is None:
        return []
    if not isinstance(chain, list):
        raise ValidationError("cable_chain", f"must be a list, got {chain!r}")
    validated = []
    for i, seg in enumerate(chain):
        prefix = f"cable_chain[{i}]"
        if not isinstance(seg, dict):
            raise ValidationError(prefix, f"must be a dict, got {seg!r}")
        validated.append(
            {
                "length_m": require_positive(f"{prefix}.length_m", seg.get("length_m")),
                "size_mm2": require_positive(f"{prefix}.size_mm2", seg.get("size_mm2")),
                "material": normalize_material(f"{prefix}.material", seg.get("material", "Cu")),
                "parallel_runs": require_int_at_least(
                    f"{prefix}.parallel_runs", seg.get("parallel_runs", 1), 1
                ),
                "reactance_ohm_per_km": require_non_negative(
                    f"{prefix}.reactance_ohm_per_km", seg.get("reactance_ohm_per_km", 0.08)
                ),
                "resistance_temp_c": require_range(
                    f"{prefix}.resistance_temp_c", seg.get("resistance_temp_c", 20.0), -10.0, 90.0
                ),
            }
        )
    return validated


def fault_level(
    *,
    voltage_v: float = 400.0,
    phases: int = 3,
    source_type: str = "transformer",
    transformer_kva: float | None = None,
    uk_pct: float | None = None,
    xr_ratio: float | None = None,
    utility_fault_mva: float | None = None,
    utility_ik_ka: float | None = None,
    voltage_factor: float = 1.05,
    cable_chain: list[dict[str, Any]] | None = None,
) -> CalculationResult:
    """Prospective short-circuit current at a panel.

    Args:
        voltage_v: Line voltage (3-phase) or phase voltage (1-phase), V.
        phases: 1 or 3.
        source_type: ``"transformer"`` (needs ``transformer_kva`` and
            ``uk_pct``) or ``"utility"`` (needs ``utility_fault_mva`` or
            ``utility_ik_ka``).
        xr_ratio: Source X/R ratio; defaults to 5 (transformer) or 10
            (utility) when omitted (noted as an assumption).
        voltage_factor: IEC 60909 voltage factor c (default 1.05, max fault).
        cable_chain: Supply cable segments between source and panel, each
            ``{length_m, size_mm2, material, parallel_runs,
            reactance_ohm_per_km, resistance_temp_c}``. Conductor resistance
            defaults to 20 °C (maximum fault current basis).

    Returns:
        CalculationResult with ``ik_ka`` (primary fault type for the
        system), ``ik_3ph_ka``, ``ik_1ph_ka``, ``ip_ka``, ``kappa``,
        impedance breakdown and ``source_ik_ka`` at the source terminals.
    """
    phase_count = require_phases("phases", phases)
    voltage = require_positive("voltage_v", voltage_v)
    c_factor = require_range("voltage_factor", voltage_factor, 0.5, 1.2)
    source = require_choice("source_type", str(source_type).strip().lower(), ("transformer", "utility"))
    chain = _validate_cable_chain(cable_chain)

    v_ll = voltage if phase_count == 3 else voltage * SQRT3
    v_ph = v_ll / SQRT3

    assumptions: list[str] = []
    steps: list[str] = []

    # --- source impedance (per phase) ---------------------------------------
    if source == "transformer":
        kva = require_positive("transformer_kva", transformer_kva)
        uk = require_range("uk_pct", uk_pct, 0.0, 30.0, min_inclusive=False)
        z_src = (uk / 100.0) * v_ll * v_ll / (kva * 1000.0)
        xr = xr_ratio if xr_ratio is not None else 5.0
        xr = require_positive("xr_ratio", xr)
        if xr_ratio is None:
            assumptions.append("Transformer X/R not supplied; assumed 5.")
        steps.append(
            f"Z_transformer = (uk/100) × V² / S = {uk / 100:g} × {v_ll:g}² / "
            f"{kva * 1000:g} = {z_src:.5f} Ω/phase (X/R = {xr:g})"
        )
        source_inputs: dict[str, Any] = {"transformer_kva": kva, "uk_pct": uk}
    else:
        if (utility_fault_mva is None) == (utility_ik_ka is None):
            raise ValidationError(
                "utility_fault_mva",
                "exactly one of utility_fault_mva and utility_ik_ka must be given",
                code="err_required",
            )
        xr = xr_ratio if xr_ratio is not None else 10.0
        xr = require_positive("xr_ratio", xr)
        if xr_ratio is None:
            assumptions.append("Utility X/R not supplied; assumed 10.")
        if utility_fault_mva is not None:
            mva = require_positive("utility_fault_mva", utility_fault_mva)
            z_src = v_ll * v_ll / (mva * 1e6)
            steps.append(
                f"Z_utility = V² / S_sc = {v_ll:g}² / {mva * 1e6:g} = "
                f"{z_src:.5f} Ω/phase (X/R = {xr:g})"
            )
            source_inputs = {"utility_fault_mva": mva}
        else:
            ik_u = require_positive("utility_ik_ka", utility_ik_ka)
            z_src = v_ph / (ik_u * 1000.0)
            steps.append(
                f"Z_utility = Uph / Ik = {v_ph:.2f} / {ik_u * 1000:g} = "
                f"{z_src:.5f} Ω/phase (X/R = {xr:g})"
            )
            source_inputs = {"utility_ik_ka": ik_u}
    r_src, x_src = _split_rx(z_src, xr)

    # --- cable chain impedance (per conductor) --------------------------------
    r_cab = 0.0
    x_cab = 0.0
    for seg in chain:
        rho = resistivity_at_temp(seg["material"], seg["resistance_temp_c"])
        r_seg = rho * seg["length_m"] / seg["size_mm2"] / seg["parallel_runs"]
        x_seg = seg["reactance_ohm_per_km"] * seg["length_m"] / 1000.0 / seg["parallel_runs"]
        r_cab += r_seg
        x_cab += x_seg
        steps.append(
            f"Cable {seg['length_m']:g} m × {seg['size_mm2']:g} mm² "
            f"{seg['material']} (×{seg['parallel_runs']}): R = {r_seg:.5f} Ω, "
            f"X = {x_seg:.5f} Ω"
        )
    z_cab = math.hypot(r_cab, x_cab)
    if chain:
        steps.append(f"Cable chain total (per conductor): R = {r_cab:.5f} Ω, X = {x_cab:.5f} Ω")

    assumptions += [
        "Ohmic per-phase impedance method (IEC 60909 structure); motor contribution, arc resistance and pre-fault load current neglected.",
        "Cable resistance evaluated at the stated conductor temperature (default 20 °C, maximum-fault basis).",
        "Single-phase fault loop = source phase impedance + 2 × cable conductor impedance; zero-sequence/earth-return differences neglected.",
        GUIDANCE_DISCLAIMER,
    ]

    def _fault(r_tot: float, x_tot: float) -> tuple[float, float, float]:
        z = math.hypot(r_tot, x_tot)
        ik = c_factor * v_ph / z / 1000.0
        kap = _kappa(r_tot, x_tot)
        ip = kap * math.sqrt(2.0) * ik
        return ik, kap, ip

    ik_3ph, kap_3ph, ip_3ph = _fault(r_src + r_cab, x_src + x_cab)
    ik_1ph, kap_1ph, ip_1ph = _fault(r_src + 2 * r_cab, x_src + 2 * x_cab)
    src_ik_3ph, _, _ = _fault(r_src, x_src)

    if phase_count == 3:
        ik, kap, ip = ik_3ph, kap_3ph, ip_3ph
        r_tot, x_tot = r_src + r_cab, x_src + x_cab
        source_ik = src_ik_3ph
        steps.append(
            f"Ik'' (3-phase) = c × Uph / |Z| = {c_factor:g} × {v_ph:.2f} / "
            f"{math.hypot(r_tot, x_tot):.5f} = {ik:.3f} kA"
        )
    else:
        ik, kap, ip = ik_1ph, kap_1ph, ip_1ph
        r_tot, x_tot = r_src + 2 * r_cab, x_src + 2 * x_cab
        source_ik, _, _ = _fault(r_src, x_src)
        steps.append(
            f"Ik (1-phase L-N) = c × Uph / |Z_loop| = {c_factor:g} × {v_ph:.2f} / "
            f"{math.hypot(r_tot, x_tot):.5f} = {ik:.3f} kA"
        )
    steps.append(
        f"κ = 1.02 + 0.98·exp(−3R/X) = {kap:.3f}; ip = κ·√2·Ik'' = {ip:.3f} kA"
    )
    steps.append(f"Source-terminal fault level = {source_ik:.3f} kA")

    warnings: list[str] = []
    warning_codes: list[str] = []
    add_warning(warnings, warning_codes, "warn_panel_guidance",
                GUIDANCE_DISCLAIMER)
    if ik > 100:
        add_warning(
            warnings, warning_codes, "warn_icu",
            f"Prospective fault current {ik:.1f} kA exceeds the standard Icu "
            "series (100 kA) — specialist switchgear study required."
        )

    values: dict[str, Any] = {
        "ik_ka": ik,
        "ik_3ph_ka": ik_3ph,
        "ik_1ph_ka": ik_1ph,
        "ip_ka": ip,
        "kappa": kap,
        "source_ik_ka": source_ik,
        "z_source_ohm": z_src,
        "r_source_ohm": r_src,
        "x_source_ohm": x_src,
        "z_cable_ohm": z_cab,
        "r_cable_ohm": r_cab,
        "x_cable_ohm": x_cab,
        "z_total_ohm": math.hypot(r_tot, x_tot),
        "r_total_ohm": r_tot,
        "x_total_ohm": x_tot,
        "rx_ratio": (r_tot / x_tot) if x_tot > 0 else float("inf"),
        "v_ph_v": v_ph,
    }
    inputs: dict[str, Any] = {
        "voltage_v": voltage,
        "phases": phase_count,
        "source_type": source,
        "xr_ratio": xr,
        "voltage_factor": c_factor,
        "cable_chain": chain,
        **source_inputs,
    }
    return CalculationResult(
        calculator="fault_level",
        inputs=inputs,
        values=values,
        steps=steps,
        assumptions=assumptions,
        warnings=warnings,
        warning_codes=warning_codes,
        references=[
            "IEC 60909 (short-circuit currents; voltage factor c, peak factor κ) — verify licensed current edition",
            "IEC 60364-4-43 (protection against overcurrent; breaking capacity) — verify licensed current edition",
            "Egyptian Code for electrical installations — verify current edition before professional release",
        ],
        clause_refs=clause_refs_for("fault_level"),
        ok=True,
    )


def required_disconnection_time_s(
    earthing_system: str, circuit_type: str, breaker_in_a: float
) -> float | None:
    """Maximum disconnection time (s) per IEC 60364-4-41 structure.

    TN: 0.4 s for final circuits ≤ 32 A, 5 s otherwise.
    TT: 0.2 s for final circuits ≤ 32 A, 1 s otherwise.
    IT: None (first-fault alarm philosophy; verify second-fault conditions).
    Guidance values — verify against the licensed standard.
    """
    final = circuit_type == "final" and breaker_in_a <= 32
    if earthing_system == "TN":
        return 0.4 if final else 5.0
    if earthing_system == "TT":
        return 0.2 if final else 1.0
    return None


def earth_fault_loop(
    *,
    voltage_v: float = 400.0,
    phases: int = 3,
    earthing_system: str = "TN",
    source_type: str = "transformer",
    transformer_kva: float | None = None,
    uk_pct: float | None = None,
    xr_ratio: float | None = None,
    utility_fault_mva: float | None = None,
    utility_ik_ka: float | None = None,
    cable_chain: list[dict[str, Any]] | None = None,
    length_m: float,
    size_mm2: float,
    pe_size_mm2: float | None = None,
    material: str = "Cu",
    insulation: str = "PVC",
    breaker_in_a: float,
    breaker_curve: str = "C",
    circuit_type: str = "final",
    rcd_ma: float | None = None,
    earth_electrode_ohm: float | None = None,
    reactance_ohm_per_km: float = 0.08,
) -> CalculationResult:
    """Earth-fault loop impedance and automatic-disconnection check.

    Standalone Zs verification (Phase 15C) following the IEC 60364-4-41
    structure already used inside :func:`design_panel`, surfaced as its
    own calculator so a single circuit can be checked without a full
    panel design:

        Zs  = |Z_source + Z_supply(phase+PE) + Z_circuit(phase+PE)|
        If  = 0.95 * U0 / Zs          (minimum-fault voltage factor)
        Ia  = curve multiple * In     (B: 5, C: 10, D: 20)
        condition: Zs * Ia <= 0.95 * U0   (equivalently If >= Ia)

    Circuit conductors are evaluated hot (Tmax); the supply chain uses
    its stated ``resistance_temp_c`` (default 20 °C). TT loops add the
    installation earth-electrode resistance Ra (20 Ω assumed when not
    measured, as in design_panel) and are checked against both the
    overcurrent device and the RCD touch-voltage condition
    Ra * Idn <= 50 V. IT reports the first-fault alarm philosophy.

    The maximum circuit length for guaranteed disconnection is solved
    exactly from the quadratic |Z(L)| = Zs_max (design_panel uses a
    linear estimate). The PE adiabatic minimum size uses
    S >= If * sqrt(t_eff) / k with t_eff = 0.02 s when If >= Ia
    (instantaneous current-limiting trip), else the required
    disconnection time.

    Indicative pending licensed-code sign-off: disconnection times,
    Ia multiples, the 0.95 factor and the 50 V TT limit are guidance
    values (sign-off rows 18, 19, 24, 48 stay open); manufacturer
    time-current curves and selectivity tables govern final designs.
    """
    phase_count = require_phases("phases", phases)
    voltage = require_positive("voltage_v", voltage_v)
    system = require_choice(
        "earthing_system", str(earthing_system).strip().upper(),
        EARTHING_SYSTEMS)
    length = require_positive("length_m", length_m)
    size = require_positive("size_mm2", size_mm2)
    pe_size = (require_positive("pe_size_mm2", pe_size_mm2)
               if pe_size_mm2 is not None else size)
    mat = normalize_material("material", material)
    ins = normalize_insulation("insulation", insulation)
    breaker_in = require_positive("breaker_in_a", breaker_in_a)
    curve = require_choice(
        "breaker_curve", str(breaker_curve).strip().upper(), _CURVES)
    ctype = require_choice(
        "circuit_type", str(circuit_type).strip().lower(),
        ("final", "distribution"))
    rcd = (require_positive("rcd_ma", rcd_ma)
           if rcd_ma is not None else None)
    ra_given = (require_non_negative("earth_electrode_ohm", earth_electrode_ohm)
                if earth_electrode_ohm is not None else None)
    x_km = require_non_negative("reactance_ohm_per_km", reactance_ohm_per_km)

    v_ll = voltage if phase_count == 3 else voltage * SQRT3
    u0 = v_ll / SQRT3

    # Source + supply-chain impedance from the fault_level engine.
    fault = fault_level(
        voltage_v=voltage, phases=phase_count, source_type=source_type,
        transformer_kva=transformer_kva, uk_pct=uk_pct, xr_ratio=xr_ratio,
        utility_fault_mva=utility_fault_mva, utility_ik_ka=utility_ik_ka,
        cable_chain=cable_chain)
    fv = fault.values
    # Loop source term: source winding + supply phase AND PE conductors
    # (2x the per-conductor chain impedance, fault_level 1ph convention).
    r0 = fv["r_source_ohm"] + 2 * fv["r_cable_ohm"]
    x0 = fv["x_source_ohm"] + 2 * fv["x_cable_ohm"]

    warnings: list[str] = []
    warning_codes: list[str] = []
    add_warning(warnings, warning_codes, "warn_panel_guidance",
                GUIDANCE_DISCLAIMER)
    steps: list[str] = [
        f"U0 = {u0:.2f} V; source Z = {fv['r_source_ohm']:.5f} + "
        f"j{fv['x_source_ohm']:.5f} Ω, supply chain (per conductor) "
        f"R = {fv['r_cable_ohm']:.5f} Ω, X = {fv['x_cable_ohm']:.5f} Ω",
        f"Loop source term (phase+PE): R0 = {r0:.5f} Ω, X0 = {x0:.5f} Ω",
    ]
    assumptions: list[str] = [
        "Minimum-fault basis: 0.95 voltage factor and circuit "
        "conductors at Tmax; supply-chain resistance at its stated "
        "temperature (default 20 °C).",
        "Ia is the upper magnetic-trip threshold of the MCB curve "
        "(B: 5xIn, C: 10xIn, D: 20xIn), so If >= Ia guarantees "
        "instantaneous disconnection; lower fault currents must be "
        "verified against manufacturer time-current curves.",
        "Supply PE is taken as the same impedance as the supply phase "
        "conductor (TN-S/TN-C-S loop through the supply cable).",
        "Zero-sequence and earth-return impedance differences are "
        "neglected (ohmic loop model).",
        "Indicative pending licensed-code sign-off (rows 18/19/24/48): "
        "disconnection times, Ia multiples and the TT 50 V limit are "
        "guidance values.",
        GUIDANCE_DISCLAIMER,
    ]

    rho_hot = resistivity_at_temp(mat, TMAX_C[ins])
    r_per_m = rho_hot * (1.0 / size + 1.0 / pe_size)
    x_per_m = 2 * x_km / 1000.0
    r_loop = r_per_m * length
    x_loop = x_per_m * length
    ra = 0.0
    if system == "TT":
        ra = ra_given if ra_given is not None else 20.0
        if ra_given is None:
            assumptions.append(
                "TT earth-electrode resistance not measured; Ra = 20 Ω assumed.")
        r_loop += ra
    steps.append(
        f"Circuit loop: R = ρ(Tmax) × L × (1/{size:g} + 1/{pe_size:g})"
        + (f" + Ra {ra:g}" if system == "TT" else "")
        + f" = {r_loop:.5f} Ω; X = {x_loop:.5f} Ω")

    zs = math.hypot(r0 + r_loop, x0 + x_loop)
    if_a = C_MIN_FAULT * u0 / zs
    ia = _CURVE_IA_MULTIPLE[curve] * breaker_in
    zs_max = C_MIN_FAULT * u0 / ia
    zs_ok = zs <= zs_max + _EPS
    steps.append(f"Zs = |Z0 + Zloop| = {zs:.5f} Ω; If = 0.95×U0/Zs = {if_a:.2f} A")
    steps.append(
        f"Ia = {_CURVE_IA_MULTIPLE[curve]:g} × {breaker_in:g} = {ia:g} A; "
        f"Zs_max = 0.95×U0/Ia = {zs_max:.5f} Ω; "
        f"Zs×Ia = {zs * ia:.2f} V vs 0.95×U0 = {C_MIN_FAULT * u0:.2f} V")

    t_req = required_disconnection_time_s(system, ctype, breaker_in)
    if t_req is None:
        disc_ok = True
        disc_mode, disc_mode_code = "it_first_fault_alarm", 0
        add_warning(
            warnings, warning_codes, "warn_it_first_fault",
            "IT system — disconnection on first fault is not required; "
            "verify insulation monitoring and second-fault disconnection "
            "conditions.")
    elif if_a >= ia - _EPS:
        disc_ok = True
        disc_mode, disc_mode_code = "instantaneous", 1
    else:
        disc_ok = False
        disc_mode, disc_mode_code = "not_guaranteed", 3
        add_warning(
            warnings, warning_codes, "warn_disconnection",
            f"Earth-fault current at circuit end {if_a:.1f} A < Ia {ia:g} A "
            f"({curve}{breaker_in:g}) — disconnection within {t_req:g} s is "
            "not guaranteed; increase cable/PE size, choose a faster curve, "
            "or provide RCD fault protection. Verify with manufacturer curves.")
    if not disc_ok and rcd is not None and t_req is not None:
        if if_a >= 5 * rcd / 1000.0:
            disc_ok = True
            disc_mode, disc_mode_code = "rcd", 2
            kept = [(w, c) for w, c in zip(warnings, warning_codes)
                    if c != "warn_disconnection"]
            warnings = [w for w, _ in kept]
            warning_codes = [c for _, c in kept]
            steps.append(
                f"RCD {rcd:g} mA trips instantaneously (If >= 5×Idn = "
                f"{5 * rcd / 1000:g} A) — disconnection satisfied by RCD.")

    # TT touch-voltage condition and RCD requirement.
    touch_v = ra * rcd / 1000.0 if (system == "TT" and rcd is not None) else 0.0
    touch_ok = True
    rcd_ok = True
    if system == "TT":
        rcd_ok = rcd is not None
        if not rcd_ok:
            add_warning(
                warnings, warning_codes, "warn_rcd_tt",
                "TT system — RCD fault protection is required; none specified.")
        elif touch_v > 50:
            touch_ok = False
            add_warning(
                warnings, warning_codes, "warn_rcd_tt",
                f"Ra × Idn = {touch_v:.1f} V exceeds 50 V — reduce the "
                "earth electrode resistance or the RCD rating.")
    if rcd is not None and ctype == "final" and rcd > 30:
        add_warning(
            warnings, warning_codes, "warn_rcd_tt",
            f"RCD {rcd:g} mA on a final circuit does not provide 30 mA "
            "additional (personnel) protection.")

    # Maximum length for guaranteed disconnection (exact quadratic).
    a_q = r_per_m * r_per_m + x_per_m * x_per_m
    b_q = 2 * (r0 * r_per_m + x0 * x_per_m)
    c_q = r0 * r0 + x0 * x0 - zs_max * zs_max
    if c_q >= 0:
        max_length = 0.0
    elif a_q > 0:
        max_length = (-b_q + math.sqrt(b_q * b_q - 4 * a_q * c_q)) / (2 * a_q)
    else:
        max_length = float("inf")
    if system == "TT":
        # Ra is length-independent; it is already inside r_loop via r0 shift.
        r0_tt = r0 + ra
        c_q = r0_tt * r0_tt + x0 * x0 - zs_max * zs_max
        b_q = 2 * (r0_tt * r_per_m + x0 * x_per_m)
        if c_q >= 0:
            max_length = 0.0
        elif a_q > 0:
            max_length = (-b_q + math.sqrt(b_q * b_q - 4 * a_q * c_q)) / (2 * a_q)
    steps.append(
        f"Maximum length for guaranteed disconnection: {max_length:.2f} m "
        f"(circuit length {length:g} m)")

    # PE adiabatic minimum size.
    k_fac = K_FACTORS[(mat, ins)]
    t_eff = 0.02 if if_a >= ia else (t_req if t_req is not None else 5.0)
    pe_min = if_a * math.sqrt(t_eff) / k_fac
    pe_ok = pe_size >= pe_min - _EPS
    if not pe_ok:
        add_warning(
            warnings, warning_codes, "warn_sc_thermal",
            f"PE conductor {pe_size:g} mm² below the adiabatic minimum "
            f"{pe_min:.2f} mm² (If = {if_a:.1f} A, t_eff = {t_eff:g} s, "
            f"k = {k_fac:g}) — increase the PE size.")
    steps.append(
        f"PE adiabatic check: S_min = If×√t/k = {if_a:.2f}×√{t_eff:g}/"
        f"{k_fac:g} = {pe_min:.3f} mm² vs PE {pe_size:g} mm²")

    ok = bool(disc_ok and pe_ok and touch_ok and rcd_ok)
    values: dict[str, Any] = {
        "u0_v": u0,
        "zs_ohm": zs,
        "zs_max_ohm": zs_max,
        "zs_x_ia_v": zs * ia,
        "u0_check_v": C_MIN_FAULT * u0,
        "if_a": if_a,
        "ia_a": ia,
        "zs_ok": 1.0 if zs_ok else 0.0,
        "t_req_s": t_req if t_req is not None else 0.0,
        "disc_mode_code": float(disc_mode_code),
        "disconnection_ok": 1.0 if disc_ok else 0.0,
        "max_length_m": max_length,
        "r_loop_ohm": r_loop,
        "x_loop_ohm": x_loop,
        "r_source_loop_ohm": r0,
        "x_source_loop_ohm": x0,
        "ra_ohm": ra,
        "touch_voltage_v": touch_v,
        "touch_ok": 1.0 if touch_ok else 0.0,
        "pe_min_size_mm2": pe_min,
        "pe_ok": 1.0 if pe_ok else 0.0,
        "disc_mode": disc_mode,
    }
    inputs: dict[str, Any] = {
        "voltage_v": voltage, "phases": phase_count,
        "earthing_system": system, "source_type": source_type,
        "transformer_kva": transformer_kva, "uk_pct": uk_pct,
        "xr_ratio": xr_ratio, "utility_fault_mva": utility_fault_mva,
        "utility_ik_ka": utility_ik_ka, "cable_chain": cable_chain,
        "length_m": length, "size_mm2": size, "pe_size_mm2": pe_size,
        "material": mat, "insulation": ins, "breaker_in_a": breaker_in,
        "breaker_curve": curve, "circuit_type": ctype, "rcd_ma": rcd,
        "earth_electrode_ohm": ra_given,
        "reactance_ohm_per_km": x_km,
    }
    return CalculationResult(
        calculator="earth_fault_loop",
        inputs=inputs,
        values=values,
        steps=steps,
        assumptions=assumptions,
        warnings=warnings,
        warning_codes=warning_codes,
        references=[
            "IEC 60364-4-41 (protection against electric shock; automatic disconnection, Zs x Ia <= U0) — verify licensed current edition",
            "IEC 60364-4-43 (overcurrent protection; PE adiabatic S >= If*sqrt(t)/k) — verify licensed current edition",
            "IEC 60364-5-54 (earthing arrangements and protective conductors) — verify licensed current edition",
            "IEC 60909 (source impedance structure) — verify licensed current edition",
            "Egyptian Code for electrical installations — verify current edition before professional release",
        ],
        clause_refs=clause_refs_for("earth_fault_loop"),
        ok=ok,
    )


def _validate_panel(panel: Any) -> dict[str, Any]:
    if not isinstance(panel, dict):
        raise ValidationError("panel", f"must be a dict, got {panel!r}")
    phases = require_phases("panel.phases", panel.get("phases", 3))
    voltage = require_positive(
        "panel.voltage_v", panel.get("voltage_v", 400.0 if phases == 3 else 230.0)
    )
    earthing = require_choice(
        "panel.earthing_system",
        str(panel.get("earthing_system", "TN")).strip().upper(),
        EARTHING_SYSTEMS,
    )
    incoming_in = panel.get("incoming_in_a")
    if incoming_in is not None:
        incoming_in = require_positive("panel.incoming_in_a", incoming_in)
    incoming_curve = require_choice(
        "panel.incoming_curve",
        str(panel.get("incoming_curve", "C")).strip().upper(),
        _CURVES,
    )
    busbar = panel.get("busbar_rating_a")
    if busbar is not None:
        busbar = require_positive("panel.busbar_rating_a", busbar)
    grouped = require_int_at_least(
        "panel.grouped_circuits", panel.get("grouped_circuits", 1), 1
    )
    if grouped > 20:
        raise ValidationError("panel.grouped_circuits", f"must be at most 20, got {grouped}", code="err_range")
    return {
        "name": require_non_empty_str("panel.name", panel.get("name")),
        "phases": phases,
        "voltage_v": voltage,
        "earthing_system": earthing,
        "incoming_in_a": incoming_in,
        "incoming_curve": incoming_curve,
        "incoming_spare_factor": require_range(
            "panel.incoming_spare_factor", panel.get("incoming_spare_factor", 1.0), 1.0, 2.0
        ),
        "busbar_rating_a": busbar,
        "busbar_derating": require_range(
            "panel.busbar_derating", panel.get("busbar_derating", 1.0), 0.0, 1.0,
            min_inclusive=False,
        ),
        "diversity": require_range(
            "panel.diversity", panel.get("diversity", 1.0), 0.0, 1.0, min_inclusive=False
        ),
        "ambient_temp_c": require_range(
            "panel.ambient_temp_c", panel.get("ambient_temp_c", 30.0), -10.0, 60.0
        ),
        "grouped_circuits": grouped,
        "spare_modules_pct": require_range(
            "panel.spare_modules_pct", panel.get("spare_modules_pct", 20.0), 0.0, 100.0
        ),
        "modules_per_row": require_int_at_least(
            "panel.modules_per_row", panel.get("modules_per_row", 18), 1
        ),
        "earth_electrode_ohm": (
            require_non_negative("panel.earth_electrode_ohm", panel.get("earth_electrode_ohm"))
            if panel.get("earth_electrode_ohm") is not None
            else None
        ),
    }


def _validate_circuit(index: int, circuit: Any, panel: dict[str, Any]) -> dict[str, Any]:
    prefix = f"circuits[{index}]"
    if not isinstance(circuit, dict):
        raise ValidationError(prefix, f"must be a dict, got {circuit!r}")
    load_kw = circuit.get("load_kw")
    current_a = circuit.get("current_a")
    if (load_kw is None) == (current_a is None):
        raise ValidationError(
            f"{prefix}.load_kw",
            "exactly one of load_kw and current_a must be given",
            code="err_required",
        )
    phases = require_phases(f"{prefix}.phases", circuit.get("phases", 1))
    if panel["phases"] == 1 and phases == 3:
        raise ValidationError(f"{prefix}.phases", "3-phase circuit on a single-phase panel", code="err_range")
    phase = circuit.get("phase")
    if phase is not None:
        phase = require_choice(f"{prefix}.phase", phase, _PHASES)
        if phases == 3:
            raise ValidationError(f"{prefix}.phase", "an explicit phase applies only to single-phase circuits", code="err_choice")
        if panel["phases"] == 1:
            phase = "L1"
    pf_raw = circuit.get("pf")
    if load_kw is not None:
        load_kw = require_positive(f"{prefix}.load_kw", load_kw)
        pf = require_pf(f"{prefix}.pf", pf_raw)
    else:
        current_a = require_positive(f"{prefix}.current_a", current_a)
        pf = require_pf(f"{prefix}.pf", pf_raw) if pf_raw is not None else 1.0
    breaker_in = circuit.get("breaker_in_a")
    if breaker_in is not None:
        breaker_in = require_positive(f"{prefix}.breaker_in_a", breaker_in)
    breaker_icu = circuit.get("breaker_icu_ka")
    if breaker_icu is not None:
        breaker_icu = require_positive(f"{prefix}.breaker_icu_ka", breaker_icu)
    cable_size = circuit.get("cable_size_mm2")
    if cable_size is not None:
        cable_size = require_positive(f"{prefix}.cable_size_mm2", cable_size)
    pe_size = circuit.get("pe_size_mm2")
    if pe_size is not None:
        pe_size = require_positive(f"{prefix}.pe_size_mm2", pe_size)
    rcd_ma = circuit.get("rcd_ma")
    if rcd_ma is not None:
        rcd_ma = require_positive(f"{prefix}.rcd_ma", rcd_ma)
    ambient = require_range(
        f"{prefix}.ambient_temp_c",
        circuit.get("ambient_temp_c", panel["ambient_temp_c"]),
        -10.0, 60.0,
    )
    insulation = normalize_insulation(f"{prefix}.insulation", circuit.get("insulation", "PVC"))
    if ambient >= TMAX_C[insulation]:
        raise ValidationError(
            f"{prefix}.ambient_temp_c",
            f"must be below the {insulation} maximum conductor temperature",
            code="err_range",
        )
    grouped = require_int_at_least(
        f"{prefix}.grouped_circuits",
        circuit.get("grouped_circuits", panel["grouped_circuits"]),
        1,
    )
    if grouped > 20:
        raise ValidationError(f"{prefix}.grouped_circuits", f"must be at most 20, got {grouped}", code="err_range")
    return {
        "name": require_non_empty_str(f"{prefix}.name", circuit.get("name")),
        "load_kw": load_kw,
        "current_a": current_a,
        "pf": pf,
        "phases": phases,
        "phase": phase,
        "fixed_phase": bool(circuit.get("fixed_phase", False)),
        "demand_factor": require_range(
            f"{prefix}.demand_factor", circuit.get("demand_factor", 1.0), 0.0, 1.0
        ),
        "length_m": require_positive(f"{prefix}.length_m", circuit.get("length_m")),
        "material": normalize_material(f"{prefix}.material", circuit.get("material", "Cu")),
        "insulation": insulation,
        "ambient_temp_c": ambient,
        "grouped_circuits": grouped,
        "vd_limit_pct": require_positive(f"{prefix}.vd_limit_pct", circuit.get("vd_limit_pct", 5.0)),
        "breaker_in_a": breaker_in,
        "breaker_curve": require_choice(
            f"{prefix}.breaker_curve",
            str(circuit.get("breaker_curve", "C")).strip().upper(),
            _CURVES,
        ),
        "breaker_icu_ka": breaker_icu,
        "cable_size_mm2": cable_size,
        "pe_size_mm2": pe_size,
        "circuit_type": require_choice(
            f"{prefix}.circuit_type",
            str(circuit.get("circuit_type", "final")).strip().lower(),
            ("final", "distribution"),
        ),
        "rcd_ma": rcd_ma,
    }


def _smallest_at_least(series: list, value: float):
    for item in series:
        if item >= value - _EPS:
            return item
    return None


def design_panel(
    *,
    panel: dict[str, Any] | None = None,
    circuits: list[dict[str, Any]] | None = None,
    fault: dict[str, Any] | None = None,
    ik_ka: float | None = None,
) -> CalculationResult:
    """Design/check a distribution panel and its circuits.

    Args:
        panel: ``{name, phases, voltage_v, earthing_system,
            incoming_in_a, incoming_curve, incoming_spare_factor,
            busbar_rating_a, busbar_derating, diversity, ambient_temp_c,
            grouped_circuits, spare_modules_pct, modules_per_row}``.
        circuits: Non-empty list of circuit dicts (see module docstring;
            each needs ``name``, ``load_kw`` xor ``current_a``, and
            ``length_m``; cable/breaker auto-selected unless given).
        fault: Fault-level inputs for :func:`fault_level` (voltage/phases
            default from the panel). Exactly one of ``fault`` / ``ik_ka``.
        ik_ka: Prospective fault current at the panel (kA) given directly;
            source impedance is then derived as Uph/Ik with X/R = 5
            (documented assumption) for the disconnection checks.

    Returns:
        CalculationResult (``panel_design``) with panel totals, phase
        currents/imbalance, incoming/busbar/neutral/enclosure results, a
        per-circuit check breakdown in ``values["circuits"]`` and the
        fault-level breakdown in ``values["fault"]``.
    """
    panel_v = _validate_panel(panel)
    if circuits is None or (isinstance(circuits, list) and len(circuits) == 0):
        raise ValidationError("circuits", "must contain at least one circuit", code="err_required")
    if not isinstance(circuits, list):
        raise ValidationError("circuits", f"must be a list of circuit dicts, got {circuits!r}")
    if (fault is None) == (ik_ka is None):
        raise ValidationError("fault", "exactly one of fault and ik_ka must be given", code="err_required")

    validated = [_validate_circuit(i, c, panel_v) for i, c in enumerate(circuits)]

    v_ll = panel_v["voltage_v"] if panel_v["phases"] == 3 else panel_v["voltage_v"] * SQRT3
    v_ph = v_ll / SQRT3 if panel_v["phases"] == 3 else panel_v["voltage_v"]

    steps: list[str] = []
    warnings: list[str] = []
    warning_codes: list[str] = []
    add_warning(warnings, warning_codes, "warn_panel_guidance",
                GUIDANCE_DISCLAIMER)
    assumptions: list[str] = [
        AMPACITY_DISCLAIMER,
        GUIDANCE_DISCLAIMER,
        "Cable selection reuses the Phase 1 method-C ampacity tables with kt/kg corrections; voltage drop is evaluated at Ib with the conductor at Tmax.",
        "Disconnection: earth-fault current uses the 0.95 minimum-fault voltage factor and hot (Tmax) conductor resistance; Ia is the upper magnetic-trip threshold of the MCB curve, so If >= Ia guarantees instantaneous disconnection.",
        "Short-circuit thermal check uses the far-end fault with t_eff = 0.02 s when If >= Ia (instantaneous current-limiting trip), otherwise the required disconnection time; verify final designs against manufacturer let-through I²t data.",
        "TT earth-fault loop includes the earth electrode resistance Ra (panel.earth_electrode_ohm; 20 Ω assumed when not measured).",
        "Selectivity is assessed by breaker rating ratio only (indicative) — verify against manufacturer selectivity tables.",
        "Neutral current estimate assumes equal power-factor angles on all phases.",
        "Enclosure space is a module-count estimate; final enclosure selection needs manufacturer dimensions, heat-dissipation and short-circuit withstand (Icw/Ipk) verification.",
    ]

    # --- fault level at the panel -------------------------------------------
    if fault is not None:
        fault_inputs = dict(fault)
        fault_inputs.setdefault("voltage_v", panel_v["voltage_v"])
        fault_inputs.setdefault("phases", panel_v["phases"])
        fault_result = fault_level(**fault_inputs)
        fault_values = fault_result.values
        ik = fault_values["ik_ka"]
        r_src, x_src = fault_values["r_source_ohm"], fault_values["x_source_ohm"]
        # Include the supply cable chain in the source impedance seen by
        # circuit earth-fault loops. Phase 15C: the loop includes the
        # supply PE conductor as well as the phase conductor (2x the
        # per-conductor chain impedance), matching the fault_level
        # single-phase loop convention.
        r_src += 2 * fault_values["r_cable_ohm"]
        x_src += 2 * fault_values["x_cable_ohm"]
        steps.append(
            f"Fault level at panel: Ik = {ik:.3f} kA, ip = {fault_values['ip_ka']:.3f} kA "
            f"(κ = {fault_values['kappa']:.3f})"
        )
        fault_dict = dict(fault_values)
    else:
        ik = require_positive("ik_ka", ik_ka)
        z_src = v_ph / (ik * 1000.0)
        r_src, x_src = _split_rx(z_src, 5.0)
        assumptions.append(
            "Fault current given directly; source impedance derived as Uph/Ik with assumed X/R = 5 for disconnection checks."
        )
        steps.append(f"Fault level at panel: Ik = {ik:.3f} kA (given)")
        fault_dict = {"ik_ka": ik, "z_source_ohm": z_src, "r_source_ohm": r_src, "x_source_ohm": x_src}

    # --- per-circuit design/checks --------------------------------------------
    circuit_results: list[dict[str, Any]] = []
    for c in validated:
        if c["load_kw"] is not None:
            if c["phases"] == 3:
                ib = c["load_kw"] * 1000.0 / (SQRT3 * v_ll * c["pf"])
            else:
                ib = c["load_kw"] * 1000.0 / (v_ph * c["pf"])
        else:
            ib = c["current_a"]
        demand_ib = ib * c["demand_factor"]
        if c["phases"] == 3:
            demand_kva = SQRT3 * v_ll * demand_ib / 1000.0
            demand_kw = demand_kva * c["pf"]
        else:
            demand_kva = v_ph * demand_ib / 1000.0
            demand_kw = demand_kva * c["pf"]

        breaker_in = c["breaker_in_a"] if c["breaker_in_a"] is not None else smallest_breaker_at_least(ib)
        entry: dict[str, Any] = {
            "name": c["name"],
            "phases": c["phases"],
            "phase": c["phase"],
            "ib_a": ib,
            "demand_current_a": demand_ib,
            "demand_kw": demand_kw,
            "demand_kva": demand_kva,
            "breaker_in_a": breaker_in,
            "breaker_curve": c["breaker_curve"],
            "circuit_type": c["circuit_type"],
            "rcd_ma": c["rcd_ma"],
            "length_m": c["length_m"],
        }
        c_warnings: list[str] = []
        c_codes: list[str] = []
        if breaker_in is None:
            entry.update(
                {
                    "cable_size_mm2": None, "iz_a": None, "coordination_ok": False,
                    "vd_pct": None, "vd_ok": False, "sc_thermal_ok": False,
                    "icu_required_ka": _smallest_at_least(STANDARD_ICU_KA, ik),
                    "icu_ok": False, "disconnection_ok": False,
                    "rcd_ok": False, "selectivity": "not_assessed", "ok": False,
                }
            )
            add_warning(
                c_warnings, c_codes, "warn_no_size",
                f"{c['name']}: Ib = {ib:.2f} A exceeds the largest standard breaker (630 A)."
            )
            entry["warnings"] = c_warnings
            entry["warning_codes"] = c_codes
            circuit_results.append(entry)
            continue

        t_disc = required_disconnection_time_s(panel_v["earthing_system"], c["circuit_type"], breaker_in)
        kt = temperature_correction_factor(c["insulation"], c["ambient_temp_c"])
        kg, _ = grouping_factor(c["grouped_circuits"])
        sizes = available_cable_sizes(c["material"], c["insulation"])
        k_fac = K_FACTORS[(c["material"], c["insulation"])]
        ia = _CURVE_IA_MULTIPLE[c["breaker_curve"]] * breaker_in
        rho_hot = resistivity_at_temp(c["material"], TMAX_C[c["insulation"]])

        def _vd(size: float) -> tuple[float, float]:
            vd = voltage_drop(
                current_a=ib, length_m=c["length_m"], size_mm2=size,
                material=c["material"], phases=c["phases"],
                voltage_v=v_ll if c["phases"] == 3 else v_ph, pf=c["pf"],
                conductor_temp_c=TMAX_C[c["insulation"]],
                insulation=c["insulation"], limit_pct=c["vd_limit_pct"],
            )
            return vd.values["drop_v"], vd.values["drop_pct"]

        def _fault_at_end(size: float, pe: float) -> tuple[float, float, float, float]:
            r_loop = rho_hot * c["length_m"] * (1.0 / size + 1.0 / pe)
            if panel_v["earthing_system"] == "TT":
                # TT earth-fault loop includes the installation earth
                # electrode resistance Ra (default 20 Ω when not measured).
                r_loop += panel_v["earth_electrode_ohm"] or 20.0
            x_loop = 2 * 0.08 * c["length_m"] / 1000.0
            zs = math.hypot(r_src + r_loop, x_src + x_loop)
            return C_MIN_FAULT * v_ph / zs, zs, r_loop, x_loop

        def _sc_min_size(size: float, pe: float) -> tuple[float, float]:
            """Adiabatic minimum size at the far-end fault.

            The binding thermal case is a fault at the circuit end cleared
            in t_eff: 0.02 s when the fault current reaches the magnetic
            threshold Ia (instantaneous, current-limiting MCB behaviour),
            otherwise the required disconnection time. Near-panel faults
            clear instantaneously with device let-through energy below
            Ik²·t; verify against manufacturer I²t data for final design.
            """
            if_end, _, _, _ = _fault_at_end(size, pe)
            if t_disc is None:
                t_eff = 0.02 if if_end >= ia else 5.0
            else:
                t_eff = 0.02 if if_end >= ia else t_disc
            return if_end * math.sqrt(t_eff) / k_fac, t_eff

        if c["cable_size_mm2"] is not None:
            size = c["cable_size_mm2"]
            if size not in sizes:
                raise ValidationError(
                    f"circuits[{validated.index(c)}].cable_size_mm2",
                    f"{size:g} mm² is not an offered {c['material']}/{c['insulation']} size",
                )
            pe_size = c["pe_size_mm2"] if c["pe_size_mm2"] is not None else size
            iz = ampacity_iz0(c["material"], c["insulation"], size) * kt * kg
            drop_v, drop_pct = _vd(size)
            vd_ok = drop_pct <= c["vd_limit_pct"] + _EPS
            sc_min_size, sc_t_eff = _sc_min_size(size, pe_size)
            sc_ok = size >= sc_min_size - _EPS
        else:
            it = breaker_in / (kt * kg)
            size = None
            for candidate in sizes:
                if ampacity_iz0(c["material"], c["insulation"], candidate) >= it - _EPS:
                    size = candidate
                    break
            if size is None:
                size = sizes[-1]
            drop_v, drop_pct = _vd(size)
            while drop_pct > c["vd_limit_pct"] + _EPS and sizes.index(size) < len(sizes) - 1:
                size = sizes[sizes.index(size) + 1]
                drop_v, drop_pct = _vd(size)
            # Upsize for short-circuit thermal withstand at the far-end fault.
            pe_size = c["pe_size_mm2"] if c["pe_size_mm2"] is not None else size
            sc_min_size, sc_t_eff = _sc_min_size(size, pe_size)
            while size < sc_min_size - _EPS and sizes.index(size) < len(sizes) - 1:
                size = sizes[sizes.index(size) + 1]
                pe_size = c["pe_size_mm2"] if c["pe_size_mm2"] is not None else size
                sc_min_size, sc_t_eff = _sc_min_size(size, pe_size)
            drop_v, drop_pct = _vd(size)
            iz = ampacity_iz0(c["material"], c["insulation"], size) * kt * kg
            vd_ok = drop_pct <= c["vd_limit_pct"] + _EPS
            sc_ok = size >= sc_min_size - _EPS

        coordination_ok = ib <= breaker_in + _EPS and breaker_in <= iz + _EPS
        if not coordination_ok:
            add_warning(
                c_warnings, c_codes, "warn_coordination",
                f"{c['name']}: coordination Ib ≤ In ≤ Iz not satisfied "
                f"({ib:.2f} ≤ {breaker_in:g} ≤ {iz:.2f})."
            )
        if not vd_ok:
            add_warning(
                c_warnings, c_codes, "warn_vd_exceeded",
                f"{c['name']}: voltage drop {drop_pct:.2f} % exceeds the "
                f"{c['vd_limit_pct']:g} % limit."
            )
        if not sc_ok:
            add_warning(
                c_warnings, c_codes, "warn_sc_thermal",
                f"{c['name']}: cable {size:g} mm² below the short-circuit thermal "
                f"minimum {sc_min_size:.2f} mm² (far-end fault, t_eff = {sc_t_eff:g} s) — "
                "verify against manufacturer let-through I²t data."
            )

        icu_required = _smallest_at_least(STANDARD_ICU_KA, ik)
        if c["breaker_icu_ka"] is not None:
            icu_ok = c["breaker_icu_ka"] >= ik - _EPS
            if not icu_ok:
                add_warning(
                    c_warnings, c_codes, "warn_icu",
                    f"{c['name']}: breaker Icu {c['breaker_icu_ka']:g} kA < Ik {ik:.2f} kA — "
                    "select a device with higher breaking capacity (or verify backup protection)."
                )
        else:
            icu_ok = icu_required is not None
            if not icu_ok:
                add_warning(
                    c_warnings, c_codes, "warn_icu",
                    f"{c['name']}: Ik {ik:.2f} kA exceeds the standard Icu series (100 kA)."
                )

        # Disconnection (earth-fault loop).
        fault_current_end, zs, r_loop, x_loop = _fault_at_end(size, pe_size)
        zs_max = C_MIN_FAULT * v_ph / ia
        z_loop_per_m = math.hypot(r_loop, x_loop) / c["length_m"]
        z_src_mag = math.hypot(r_src, x_src)
        max_length = max(0.0, (zs_max - z_src_mag) / z_loop_per_m) if z_loop_per_m > 0 else 0.0
        if t_disc is None:
            disc_ok = True
            disc_mode = "it_first_fault_alarm"
            add_warning(
                c_warnings, c_codes, "warn_it_first_fault",
                f"{c['name']}: IT system — disconnection on first fault is not required; "
                "verify insulation monitoring and second-fault disconnection conditions."
            )
        elif fault_current_end >= ia - _EPS:
            disc_ok = True
            disc_mode = "instantaneous"
        else:
            disc_ok = False
            disc_mode = "not_guaranteed"
            add_warning(
                c_warnings, c_codes, "warn_disconnection",
                f"{c['name']}: earth-fault current at circuit end {fault_current_end:.1f} A < "
                f"Ia {ia:g} A ({c['breaker_curve']}{breaker_in:g}) — disconnection within "
                f"{t_disc:g} s is not guaranteed; increase cable/PE size, choose a faster "
                "curve, or provide RCD fault protection. Verify with manufacturer curves."
            )

        # RCD fault protection can satisfy disconnection where the
        # overcurrent device cannot (typical TT case): an RCD trips
        # instantaneously at 5 x Idn.
        if not disc_ok and c["rcd_ma"] is not None and t_disc is not None:
            if fault_current_end >= 5 * c["rcd_ma"] / 1000.0:
                disc_ok = True
                disc_mode = "rcd"
                kept = [
                    (w, code) for w, code in zip(c_warnings, c_codes)
                    if "disconnection within" not in w
                ]
                c_warnings = [w for w, _ in kept]
                c_codes = [code for _, code in kept]
            if panel_v["earthing_system"] == "TT":
                ra = panel_v["earth_electrode_ohm"] or 20.0
                if ra * c["rcd_ma"] / 1000.0 > 50:
                    add_warning(
                        c_warnings, c_codes, "warn_rcd_tt",
                        f"{c['name']}: Ra × Idn = {ra * c['rcd_ma'] / 1000:.1f} V exceeds "
                        "50 V — reduce the earth electrode resistance or the RCD rating."
                    )

        # RCD guidance.
        rcd_suggested = 30.0 if c["circuit_type"] == "final" else 300.0
        if panel_v["earthing_system"] == "TT":
            rcd_ok = c["rcd_ma"] is not None
            if not rcd_ok:
                add_warning(
                    c_warnings, c_codes, "warn_rcd_tt",
                    f"{c['name']}: TT system — RCD fault protection is required "
                    f"(suggested {rcd_suggested:g} mA); none specified."
                )
        else:
            rcd_ok = True
        if c["rcd_ma"] is not None and c["circuit_type"] == "final" and c["rcd_ma"] > 30:
            add_warning(
                c_warnings, c_codes, "warn_rcd_tt",
                f"{c['name']}: RCD {c['rcd_ma']:g} mA on a final circuit does not provide "
                "30 mA additional (personnel) protection."
            )

        entry.update(
            {
                "cable_size_mm2": size,
                "pe_size_mm2": pe_size,
                "iz_a": iz,
                "kt": kt,
                "kg": kg,
                "coordination_ok": coordination_ok,
                "vd_v": drop_v,
                "vd_pct": drop_pct,
                "vd_ok": vd_ok,
                "sc_min_size_mm2": sc_min_size,
                "sc_t_eff_s": sc_t_eff,
                "sc_thermal_ok": sc_ok,
                "icu_required_ka": icu_required,
                "icu_ok": icu_ok,
                "required_disconnection_time_s": t_disc,
                "zs_ohm": zs,
                "zs_max_ohm": zs_max,
                "fault_current_end_a": fault_current_end,
                "ia_a": ia,
                "max_length_m": max_length,
                "disconnection_ok": disc_ok,
                "disconnection_mode": disc_mode,
                "rcd_suggested_ma": rcd_suggested,
                "rcd_ok": rcd_ok,
                "warnings": c_warnings,
                "warning_codes": c_codes,
            }
        )
        steps.append(
            f"{c['name']}: Ib = {ib:.2f} A → In = {breaker_in:g} A "
            f"({c['breaker_curve']}), cable {size:g} mm² (Iz = {iz:.2f} A), "
            f"ΔV = {drop_pct:.2f} %, If(end) = {fault_current_end:.1f} A vs "
            f"Ia = {ia:g} A → {'OK' if disc_ok else 'CHECK'}"
        )
        circuit_results.append(entry)

    # --- phase assignment / balancing -----------------------------------------
    def _phase_currents(assignment: dict[int, str]) -> dict[str, float]:
        currents = {p: 0.0 for p in _PHASES}
        for i, entry in enumerate(circuit_results):
            if entry["phases"] == 3:
                for p in _PHASES:
                    currents[p] += entry["demand_current_a"]
            elif panel_v["phases"] == 1:
                currents["L1"] += entry["demand_current_a"]
            else:
                currents[assignment[i]] += entry["demand_current_a"]
        return currents

    def _imbalance(currents: dict[str, float]) -> float:
        vals = [currents[p] for p in _PHASES]
        avg = sum(vals) / 3.0
        return (max(vals) - min(vals)) / avg * 100.0 if avg > 0 else 0.0

    assignment: dict[int, str] = {}
    if panel_v["phases"] == 3:
        base = {p: 0.0 for p in _PHASES}
        for i, entry in enumerate(circuit_results):
            if entry["phases"] == 3:
                for p in _PHASES:
                    base[p] += entry["demand_current_a"]
            elif validated[i]["phase"] is not None:
                assignment[i] = validated[i]["phase"]
                base[assignment[i]] += entry["demand_current_a"]
        auto = [i for i, e in enumerate(circuit_results)
                if e["phases"] == 1 and i not in assignment]
        for i in sorted(auto, key=lambda j: circuit_results[j]["demand_current_a"], reverse=True):
            lightest = min(_PHASES, key=lambda p: (base[p], _PHASES.index(p)))
            assignment[i] = lightest
            base[lightest] += circuit_results[i]["demand_current_a"]
    for i, entry in enumerate(circuit_results):
        entry["assigned_phase"] = (
            "L1+L2+L3" if entry["phases"] == 3
            else ("L1" if panel_v["phases"] == 1 else assignment[i])
        )

    phase_currents_raw = _phase_currents(assignment)
    diversity = panel_v["diversity"]
    phase_currents = {p: v * diversity for p, v in phase_currents_raw.items()}
    imbalance = _imbalance(phase_currents) if panel_v["phases"] == 3 else 0.0
    demand_current = max(phase_currents.values())
    demand_kw = sum(e["demand_kw"] for e in circuit_results) * diversity
    demand_kva = sum(e["demand_kva"] for e in circuit_results) * diversity
    connected_kw = sum(
        (e["demand_kw"] / validated[i]["demand_factor"]) if validated[i]["demand_factor"] > 0 else 0.0
        for i, e in enumerate(circuit_results)
    )
    steps.append(
        f"Phase demand currents: L1 = {phase_currents['L1']:.2f} A, "
        f"L2 = {phase_currents['L2']:.2f} A, L3 = {phase_currents['L3']:.2f} A; "
        f"imbalance = {imbalance:.2f} %"
    )
    imbalance_warning = None
    if imbalance > IMBALANCE_WARN_PCT:
        imbalance_warning = (
            f"Phase imbalance {imbalance:.2f} % exceeds {IMBALANCE_WARN_PCT:g} % — "
            "redistribute single-phase circuits across L1/L2/L3."
        )

    # Suggested reassignment (movable single-phase circuits only).
    suggestion: dict[str, Any] = {}
    if panel_v["phases"] == 3:
        fixed_base = {p: 0.0 for p in _PHASES}
        movable: list[int] = []
        for i, entry in enumerate(circuit_results):
            if entry["phases"] == 3:
                for p in _PHASES:
                    fixed_base[p] += entry["demand_current_a"]
            elif validated[i]["fixed_phase"] and validated[i]["phase"] is not None:
                fixed_base[validated[i]["phase"]] += entry["demand_current_a"]
            else:
                movable.append(i)
        sug_assignment = dict(assignment)
        sug_base = dict(fixed_base)
        for i in sorted(movable, key=lambda j: circuit_results[j]["demand_current_a"], reverse=True):
            lightest = min(_PHASES, key=lambda p: (sug_base[p], _PHASES.index(p)))
            sug_assignment[i] = lightest
            sug_base[lightest] += circuit_results[i]["demand_current_a"]
        sug_currents = {p: v * diversity for p, v in sug_base.items()}
        sug_imbalance = _imbalance(sug_currents)
        changes = {
            circuit_results[i]["name"]: sug_assignment[i]
            for i in movable if sug_assignment[i] != assignment[i]
        }
        if changes and sug_imbalance < imbalance - _EPS:
            suggestion = {
                "changes": changes,
                "imbalance_pct": sug_imbalance,
                "phase_currents_a": sug_currents,
            }
            steps.append(
                f"Balance suggestion: move {len(changes)} circuit(s) → imbalance "
                f"{sug_imbalance:.2f} %"
            )
            if imbalance_warning:
                imbalance_warning = (
                    f"Phase imbalance {imbalance:.2f} % exceeds {IMBALANCE_WARN_PCT:g} % — "
                    f"apply the suggested reassignment (→ {sug_imbalance:.2f} %) or "
                    "redistribute single-phase circuits."
                )
    if imbalance_warning:
        add_warning(warnings, warning_codes, "warn_imbalance",
                    imbalance_warning)

    # --- incoming device, selectivity, busbar, neutral -------------------------
    # Phase 5: incoming selection uses the extended MCCB/ACB frame data
    # above 630 A (calculation_engine.power.select_incoming_device).
    required_incoming = demand_current * panel_v["incoming_spare_factor"]
    if panel_v["incoming_in_a"] is not None:
        incoming_in = panel_v["incoming_in_a"]
        incoming_device = select_incoming_device(incoming_in, ik)
    else:
        incoming_device = select_incoming_device(required_incoming, ik)
        incoming_in = incoming_device["rating_a"] if incoming_device else None
    incoming_device_type = incoming_device["device_type"] if incoming_device else None
    incoming_icu_ka = incoming_device["icu_ka"] if incoming_device else None
    incoming_icu_ok = incoming_device["icu_ok"] if incoming_device else None
    incoming_ok = (
        incoming_in is not None and incoming_in >= demand_current - _EPS
        and incoming_icu_ok is not False
    )
    if incoming_in is None:
        add_warning(
            warnings, warning_codes, "warn_incoming",
            f"Demand current {demand_current:.2f} A exceeds the largest standard "
            "incoming device (3200 A ACB) — split the panel / use parallel incomers."
        )
    elif incoming_in < demand_current - _EPS:
        add_warning(
            warnings, warning_codes, "warn_incoming",
            f"Incoming device {incoming_in:g} A is below the demand current "
            f"{demand_current:.2f} A."
        )
    if incoming_icu_ok is False:
        add_warning(
            warnings, warning_codes, "warn_icu",
            f"Incoming device Icu {incoming_icu_ka:g} kA ({incoming_device_type}) "
            f"is below the prospective fault current {ik:.2f} kA — select a "
            "higher-Icu frame or verify backup protection."
        )
    if incoming_in is not None and incoming_in > 630:
        add_warning(
            warnings, warning_codes, "warn_extended_frame",
            f"Incoming device {incoming_in:g} A is an {incoming_device_type} "
            "frame (Phase 5 extended data, typical Icu) — verify frame, "
            "trip unit and Icu/Ics against manufacturer data."
        )
    steps.append(
        f"Demand current (max phase) = {demand_current:.2f} A → incoming "
        f"{incoming_in if incoming_in is not None else '—'} A"
        + (f" ({incoming_device_type}, Icu {incoming_icu_ka:g} kA)"
           if incoming_device_type and incoming_icu_ka else "")
    )

    for entry in circuit_results:
        if incoming_in is None or entry["breaker_in_a"] is None:
            entry["selectivity"] = "not_assessed"
            entry["selectivity_ratio"] = None
        else:
            ratio = incoming_in / entry["breaker_in_a"]
            entry["selectivity_ratio"] = ratio
            if ratio >= 2.0:
                entry["selectivity"] = "likely_indicative"
            elif ratio >= 1.6:
                entry["selectivity"] = "partial_indicative"
            else:
                entry["selectivity"] = "unlikely_indicative"
                entry["warnings"].append(
                    f"{entry['name']}: selectivity ratio vs incoming is {ratio:.2f} — "
                    "full selectivity is unlikely; verify with manufacturer tables."
                )
                entry.setdefault("warning_codes", []).append("warn_selectivity")
        entry["ok"] = bool(
            entry["coordination_ok"] and entry["vd_ok"] and entry["sc_thermal_ok"]
            and entry["icu_ok"] and entry["disconnection_ok"] and entry["rcd_ok"]
        )

    busbar_required = (incoming_in / panel_v["busbar_derating"]) if incoming_in else None
    busbar_suggested = (
        _smallest_at_least(STANDARD_BUSBAR_A, busbar_required) if busbar_required else None
    )
    if panel_v["busbar_rating_a"] is not None:
        busbar_ok = (
            incoming_in is not None
            and panel_v["busbar_rating_a"] * panel_v["busbar_derating"] >= incoming_in - _EPS
        )
        if not busbar_ok:
            add_warning(
                warnings, warning_codes, "warn_busbar",
                f"Busbar rating {panel_v['busbar_rating_a']:g} A (derated "
                f"{panel_v['busbar_rating_a'] * panel_v['busbar_derating']:.1f} A) is below "
                f"the incoming device {incoming_in} A."
            )
    else:
        busbar_ok = busbar_suggested is not None
    steps.append(
        f"Busbar: required ≥ {busbar_required:.1f} A → suggested {busbar_suggested} A"
        if busbar_required else "Busbar: cannot size (no incoming device)"
    )

    i1, i2, i3 = phase_currents["L1"], phase_currents["L2"], phase_currents["L3"]
    neutral_current = math.sqrt(max(0.0, i1 * i1 + i2 * i2 + i3 * i3 - i1 * i2 - i2 * i3 - i3 * i1))
    neutral_guidance = max(neutral_current, 0.5 * incoming_in) if incoming_in else neutral_current
    steps.append(
        f"Neutral current (equal-pf estimate) = {neutral_current:.2f} A; "
        f"neutral bar guidance ≥ {neutral_guidance:.1f} A"
    )

    # --- enclosure space estimate ------------------------------------------------
    def _incoming_modules(rating: float | None) -> int:
        if rating is None:
            return 16
        if rating <= 63:
            return 4
        if rating <= 160:
            return 8
        if rating <= 250:
            return 12
        return 16

    modules_used = _incoming_modules(incoming_in)
    for entry in circuit_results:
        if entry["phases"] == 3:
            modules_used += 4 if entry["rcd_ma"] is not None else 3
        else:
            modules_used += 2 if entry["rcd_ma"] is not None else 1
    modules_with_spare = math.ceil(modules_used * (1 + panel_v["spare_modules_pct"] / 100.0))
    rows = math.ceil(modules_with_spare / panel_v["modules_per_row"])
    enclosure_height = rows * 150 + 200
    enclosure_width = panel_v["modules_per_row"] * 25 + 100
    steps.append(
        f"Enclosure estimate: {modules_used} modules used, {modules_with_spare} with "
        f"{panel_v['spare_modules_pct']:g} % spare → {rows} row(s) of "
        f"{panel_v['modules_per_row']} (≈{enclosure_width}×{enclosure_height} mm guidance)"
    )

    circuits_passed = sum(1 for e in circuit_results if e["ok"])
    circuits_failed = len(circuit_results) - circuits_passed
    for entry in circuit_results:
        warnings.extend(entry["warnings"])
        warning_codes.extend(entry.get("warning_codes", []))
    ok = circuits_failed == 0 and incoming_ok and busbar_ok

    values: dict[str, Any] = {
        "ik_ka": ik,
        "ip_ka": fault_dict.get("ip_ka"),
        "connected_kw": connected_kw,
        "demand_kw": demand_kw,
        "demand_kva": demand_kva,
        "demand_current_a": demand_current,
        "phase_l1_a": i1,
        "phase_l2_a": i2,
        "phase_l3_a": i3,
        "imbalance_pct": imbalance,
        "incoming_in_a": incoming_in,
        "incoming_ok": incoming_ok,
        "incoming_device_type": incoming_device_type,
        "incoming_icu_ka": incoming_icu_ka,
        "incoming_icu_ok": incoming_icu_ok,
        "busbar_required_a": busbar_required,
        "busbar_suggested_a": busbar_suggested,
        "busbar_ok": busbar_ok,
        "neutral_current_a": neutral_current,
        "neutral_guidance_a": neutral_guidance,
        "modules_used": modules_used,
        "modules_with_spare": modules_with_spare,
        "enclosure_rows": rows,
        "enclosure_width_mm": enclosure_width,
        "enclosure_height_mm": enclosure_height,
        "circuits_passed": circuits_passed,
        "circuits_failed": circuits_failed,
        "circuits": circuit_results,
        "fault": fault_dict,
        "balance_suggestion": suggestion,
    }
    return CalculationResult(
        calculator="panel_design",
        inputs={"panel": panel_v, "circuits": validated, "fault": fault, "ik_ka": ik_ka},
        values=values,
        steps=steps,
        assumptions=assumptions,
        warnings=warnings,
        warning_codes=warning_codes,
        references=[
            "IEC 60364-4-41 (protection against electric shock; disconnection times, RCD additional protection) — verify licensed current edition",
            "IEC 60364-4-43 (overcurrent protection: Ib ≤ In ≤ Iz, breaking capacity, selectivity principles) — verify licensed current edition",
            "IEC 60364-5-53 (selection and erection of protective devices) — verify licensed current edition",
            "IEC 60364-5-52 (cable ampacities, reference method C) — typical values, verify against licensed current edition",
            "IEC 60909 (short-circuit currents) — verify licensed current edition",
            "Egyptian Code for electrical installations — verify current edition before professional release",
        ],
        clause_refs=clause_refs_for("panel_design"),
        ok=ok,
    )
