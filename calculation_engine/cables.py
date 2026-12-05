"""Cable sizing calculator: ampacity, protection coordination, voltage drop
and short-circuit thermal withstand.

Method (IEC 60364-5-52 / IEC 60364-4-43 structure):

    Ib  = design (load) current
    In  = smallest standard breaker rating >= Ib
    kt  = sqrt((Tmax - Ta) / (Tmax - 30))         temperature correction (air)
    kg  = grouping correction factor
    It  = In / (kt * kg)                          required tabulated ampacity
    Iz0 = tabulated ampacity of the selected size (method C, 30 degC)
    Iz  = Iz0 * kt * kg                           installed ampacity
    Coordination check: Ib <= In <= Iz
    Voltage drop at Ib (conductor at Tmax) must be <= the limit; the size is
    increased until it is.
    Optional short-circuit check: S >= Isc * sqrt(t) / k.

Tabulated ampacities are typical values — verify against licensed current
IEC 60364-5-52 / Egyptian code before professional release.
"""

from __future__ import annotations

import math
from typing import Any

from .clause_links import clause_refs_for
from .elsewedy import (
    ELSEWEDY_CITATION,
    ELSEWEDY_MC_PAGE,
    elsewedy_iz0,
    elsewedy_kg,
    elsewedy_kt,
    elsewedy_rx_ohm_km,
    elsewedy_sc_k,
    elsewedy_sc_ok,
    elsewedy_sizes,
)
from .result import CalculationResult, add_warning
from .units import (
    AMPACITY_DISCLAIMER,
    K_FACTORS,
    MAX_GROUPED_CIRCUITS,
    SQRT3,
    TMAX_C,
    ampacity_iz0,
    available_cable_sizes,
    grouping_factor,
    normalize_insulation,
    normalize_material,
    smallest_breaker_at_least,
    temperature_correction_factor,
)
from .validation import (
    ValidationError,
    require_int_at_least,
    require_non_negative,
    require_number,
    require_pf,
    require_phases,
    require_positive,
    require_range,
)
from .voltage_drop import voltage_drop

_EPS = 1e-9


def size_cable(
    *,
    load_power_kw: float | None = None,
    design_current_a: float | None = None,
    phases: int = 3,
    voltage_v: float | None = None,
    pf: float | None = None,
    material: str = "Cu",
    insulation: str = "PVC",
    ambient_temp_c: float = 30.0,
    grouped_circuits: int = 1,
    length_m: float | None = None,
    voltage_drop_limit_pct: float = 5.0,
    reactance_ohm_per_km: float = 0.08,
    short_circuit_ka: float | None = None,
    disconnection_time_s: float | None = None,
    reference: str = "elsewedy_eg",
    installation: str = "free_air",
) -> CalculationResult:
    """Size a cable and its protective breaker for a load.

    Exactly one of ``load_power_kw`` / ``design_current_a`` must be given.
    When power is given, ``phases``, ``voltage_v`` and ``pf`` are required to
    derive Ib. When design current is given directly, ``voltage_v`` defaults
    to 400 V (3-phase) / 230 V (1-phase) and ``pf`` defaults to 1.0 for the
    voltage-drop check (both noted in the result assumptions).

    Args:
        load_power_kw: Load active power (kW), > 0.
        design_current_a: Design current Ib (A), > 0.
        phases: 1 or 3.
        voltage_v: System voltage (V).
        pf: Load power factor in (0, 1].
        material: ``"Cu"`` or ``"Al"`` (aluminium below 16 mm2 not offered).
        insulation: ``"PVC"`` or ``"XLPE"``.
        ambient_temp_c: Ambient temperature Ta (degC), -10..60 and < Tmax.
        grouped_circuits: Number of grouped circuits, 1..20.
        length_m: One-way route length (m), > 0. Required.
        voltage_drop_limit_pct: Maximum permitted voltage drop (%).
        reactance_ohm_per_km: Series reactance X (ohm/km).
        short_circuit_ka: Prospective short-circuit current (kA). Must be
            given together with ``disconnection_time_s``.
        disconnection_time_s: Fault disconnection time t (s), > 0.
        reference: Ampacity reference dataset: ``"elsewedy_eg"`` (default
            since 2026-12-04 — Elsewedy Power Cables Catalogue, Egyptian
            manufacturer data, approved as the Egyptian reference by
            Mohamed; see docs/TABLE_VERIFICATION.md §2.26) or
            ``"iec_typical"`` (typical IEC 60364-5-52 method C values).
        installation: Elsewedy installation method: ``"free_air"``
            (laid in free air, shaded — default), ``"ground"`` (laid in
            ground) or ``"duct"`` (laid in duct). Only used when
            ``reference="elsewedy_eg"``.

    Returns:
        CalculationResult with values ``ib_a``, ``breaker_in_a``, ``kt``,
        ``kg``, ``it_a``, ``selected_size_mm2``, ``iz0_a``, ``iz_a``,
        ``voltage_drop_v``, ``voltage_drop_pct``, ``coordination_ok`` and,
        when the short-circuit check is requested, ``sc_min_size_mm2``.
        ``ok`` is False (with explanatory warnings) when no standard breaker
        or cable size can satisfy the checks.
    """
    # --- validate the load definition -------------------------------------
    if (load_power_kw is None) == (design_current_a is None):
        raise ValidationError(
            "load_power_kw",
            "exactly one of load_power_kw and design_current_a must be given",
            code="err_required",
        )
    phase_count = require_phases("phases", phases)
    conductor_material = normalize_material("material", material)
    insulation_norm = normalize_insulation("insulation", insulation)
    length = require_positive("length_m", length_m)
    vd_limit = require_positive("voltage_drop_limit_pct", voltage_drop_limit_pct)
    reactance = require_non_negative("reactance_ohm_per_km", reactance_ohm_per_km)

    ambient = require_range("ambient_temp_c", ambient_temp_c, -10.0, 60.0)
    tmax = TMAX_C[insulation_norm]
    if ambient >= tmax:
        raise ValidationError(
            "ambient_temp_c",
            f"must be below the {insulation_norm} maximum conductor temperature "
            f"of {tmax:g} °C, got {ambient:g}",
            code="err_range",
        )

    grouped = require_int_at_least("grouped_circuits", grouped_circuits, 1)
    if grouped > MAX_GROUPED_CIRCUITS:
        raise ValidationError(
            "grouped_circuits",
            f"must be at most {MAX_GROUPED_CIRCUITS}, got {grouped}",
            code="err_range",
        )

    reference_norm = str(reference).strip().lower()
    if reference_norm not in ("iec_typical", "elsewedy_eg"):
        raise ValidationError(
            "reference",
            f"must be 'iec_typical' or 'elsewedy_eg', got {reference!r}",
            code="err_choice",
        )
    installation_norm = str(installation).strip().lower()
    if installation_norm not in ("free_air", "ground", "duct"):
        raise ValidationError(
            "installation",
            f"must be 'free_air', 'ground' or 'duct', got {installation!r}",
            code="err_choice",
        )
    use_elsewedy = reference_norm == "elsewedy_eg"

    if (short_circuit_ka is None) != (disconnection_time_s is None):
        raise ValidationError(
            "short_circuit_ka",
            "short_circuit_ka and disconnection_time_s must be given together",
            code="err_required",
        )
    sc_min_size: float | None = None
    k_factor: float | None = None
    if short_circuit_ka is not None:
        isc_ka = require_positive("short_circuit_ka", short_circuit_ka)
        disc_time = require_positive("disconnection_time_s", disconnection_time_s)
        if use_elsewedy:
            k_factor = elsewedy_sc_k(conductor_material, insulation_norm)
        else:
            k_factor = K_FACTORS[(conductor_material, insulation_norm)]
        sc_min_size = isc_ka * 1000.0 * math.sqrt(disc_time) / k_factor
    else:
        isc_ka = None
        disc_time = None

    if use_elsewedy:
        assumptions: list[str] = [
            "Elsewedy Cables catalogue data (Egyptian manufacturer reference): "
            f"multicore unarmoured 0.6/1 kV cable, {phase_count}-phase uses the "
            f"{'3-core' if phase_count == 3 else '2-core'} table, installation: "
            f"{installation_norm.replace('_', ' ')}.",
            "Elsewedy ratings are per IEC 60287 at catalog conditions (air "
            "30 °C shaded / ground 20 °C, soil 1.0 K·m/W, burial 0.5 m, "
            "50 Hz, unity load factor — catalog p.18); they are NOT IEC "
            "60364-5-52 reference method C values.",
            "Elsewedy dataset status: approved Egyptian reference "
            "(Mohamed, 2026-12-04; docs/TABLE_VERIFICATION.md §2.26). "
            "Manufacturer data does not by itself establish Egyptian "
            "Code compliance.",
            f"Voltage drop evaluated at Ib with the conductor at {tmax:g} °C "
            f"({insulation_norm} maximum), using catalog R (DC20 + Table 1 "
            "alpha) and X derived from catalog Table 19 (p.27).",
        ]
    else:
        assumptions = [
            "Reference method C (clipped direct), multicore cable.",
            AMPACITY_DISCLAIMER,
            f"Voltage drop evaluated at Ib with the conductor at {tmax:g} °C "
            f"({insulation_norm} maximum), which is conservative.",
        ]
    warnings: list[str] = []
    warning_codes: list[str] = []
    steps: list[str] = []

    # --- design current Ib --------------------------------------------------
    if load_power_kw is not None:
        power_kw = require_positive("load_power_kw", load_power_kw)
        voltage = require_positive("voltage_v", voltage_v)
        power_factor = require_pf("pf", pf)
        if phase_count == 3:
            ib = power_kw * 1000.0 / (SQRT3 * voltage * power_factor)
            steps.append(
                f"Ib = P × 1000 / (√3 × V × pf) = {power_kw * 1000:g} / "
                f"(1.732 × {voltage:g} × {power_factor:g}) = {ib:.2f} A"
            )
        else:
            ib = power_kw * 1000.0 / (voltage * power_factor)
            steps.append(
                f"Ib = P × 1000 / (V × pf) = {power_kw * 1000:g} / "
                f"({voltage:g} × {power_factor:g}) = {ib:.2f} A"
            )
    else:
        power_kw = None
        ib = require_positive("design_current_a", design_current_a)
        steps.append(f"Ib = {ib:.2f} A (design current given directly)")
        if voltage_v is None:
            voltage = 400.0 if phase_count == 3 else 230.0
            assumptions.append(
                f"System voltage not supplied; assumed {voltage:g} V "
                f"({'three-phase line' if phase_count == 3 else 'single-phase'} voltage) "
                "for the voltage-drop check."
            )
        else:
            voltage = require_positive("voltage_v", voltage_v)
        if pf is None:
            power_factor = 1.0
            assumptions.append(
                "Power factor not supplied; assumed 1.0 for the voltage-drop check."
            )
        else:
            power_factor = require_pf("pf", pf)

    if power_factor < 0.8:
        add_warning(
            warnings, warning_codes, "warn_low_pf",
            f"Power factor {power_factor:g} is below 0.8 — review power-factor "
            "correction; low pf increases current and voltage drop."
        )

    # --- correction factors -------------------------------------------------
    if use_elsewedy:
        kt, kt_clamped = elsewedy_kt(insulation_norm, ambient, installation_norm)
        kt_table = "Table 3 (air)" if installation_norm == "free_air" else "Table 4 (ground)"
        steps.append(
            f"kt = {kt:.4f} (Elsewedy {kt_table}, p.19, linear interpolation; "
            f"T = {ambient:g} °C)"
        )
        if kt_clamped:
            add_warning(
                warnings, warning_codes, "warn_kt_clamped",
                f"Temperature {ambient:g} °C is outside the Elsewedy "
                f"{kt_table} range (15–55 °C); kt clamped to {kt:.4f} — "
                "verify the installation temperature."
            )
        if installation_norm != "free_air":
            assumptions.append(
                "For buried/duct installation the supplied ambient "
                "temperature is treated as the ground temperature for "
                "Elsewedy Table 4 (base 20 °C)."
            )
        kg_catalog, kg_clamped = elsewedy_kg(grouped, installation_norm)
        if kg_catalog is None:
            kg, _kg_exact = grouping_factor(grouped)
            steps.append(
                f"kg = {kg:.2f} (grouped circuits = {grouped}; no Elsewedy "
                "duct-grouping table — IEC-typical grouping factor used)"
            )
            assumptions.append(
                "Elsewedy publishes no grouping table for cables in ducts; "
                "the IEC-typical grouping factor is used for the duct "
                "installation (fallback approved by Mohamed, 2026-12-04)."
            )
        else:
            kg = kg_catalog
            kg_table = (
                "Table 10 (multicore in air, perforated trays touching, 1 tray)"
                if installation_norm == "free_air"
                else "Table 9 (multicore in ground, touching trefoil)"
            )
            steps.append(
                f"kg = {kg:.2f} (Elsewedy {kg_table}, p.21; "
                f"grouped circuits = {grouped})"
            )
            if kg_clamped:
                add_warning(
                    warnings, warning_codes, "warn_kg_clamped",
                    f"Grouped circuits ({grouped}) exceed the Elsewedy "
                    f"{kg_table} range; kg clamped to {kg:.2f}."
                )
    else:
        kt = temperature_correction_factor(insulation_norm, ambient)
        steps.append(
            f"kt = √((Tmax − Ta) / (Tmax − 30)) = √(({tmax:g} − {ambient:g}) / "
            f"({tmax:g} − 30)) = {kt:.4f}"
        )
        kg, kg_exact = grouping_factor(grouped)
        steps.append(f"kg = {kg:.2f} (grouped circuits = {grouped})")
        if not kg_exact:
            assumptions.append(
                f"Grouping factor for {grouped} circuits taken as the next-lower "
                f"tabulated factor ({kg:.2f}), which is conservative."
            )
    if conductor_material == "Al":
        assumptions.append(
            "Aluminium cable sizes below 16 mm² are not offered; selection is "
            "restricted to 16 mm² and above."
        )

    inputs: dict[str, Any] = {
        "load_power_kw": power_kw,
        "design_current_a": ib if load_power_kw is None else None,
        "phases": phase_count,
        "voltage_v": voltage,
        "pf": power_factor,
        "material": conductor_material,
        "insulation": insulation_norm,
        "ambient_temp_c": ambient,
        "grouped_circuits": grouped,
        "length_m": length,
        "voltage_drop_limit_pct": vd_limit,
        "reactance_ohm_per_km": reactance,
        "short_circuit_ka": isc_ka,
        "disconnection_time_s": disc_time,
        "reference": reference_norm,
        "installation": installation_norm if use_elsewedy else None,
    }

    if use_elsewedy:
        mc_page = ELSEWEDY_MC_PAGE[(conductor_material, insulation_norm)]
        references = [
            f"{ELSEWEDY_CITATION}, p.{mc_page} ({conductor_material}/{insulation_norm} multicore current ratings, {installation_norm.replace('_', ' ')}) — approved reference (Mohamed, 2026-12-04)",
            f"{ELSEWEDY_CITATION}, p.19 (temperature derating Tables 3–4), p.21 (grouping Tables 9–10), p.18 (rating conditions, IEC 60287)",
            f"{ELSEWEDY_CITATION}, p.27 (voltage-drop Table 19) and pp.24–25 (short-circuit Tables 14–17)",
            "IEC 60364-4-43, cl. 433.1 (overcurrent protection coordination: Ib ≤ In ≤ Iz)",
            "IEC 60364-4-43, cl. 434.5.2 (adiabatic short-circuit check S ≥ Isc·√t/k)",
            "Egyptian Code for electrical installations — verify current edition before professional release",
        ]
    else:
        references = [
            "IEC 60364-5-52 (current-carrying capacities, reference method C) — typical values, verify against licensed current edition",
            "IEC 60364-4-43, cl. 433.1 (overcurrent protection coordination: Ib ≤ In ≤ Iz)",
            "IEC 60364-4-43, cl. 434.5.2 (adiabatic short-circuit check S ≥ Isc·√t/k)",
            "IEC 60364-5-52, Annex G (voltage drop) — verify against licensed current edition",
            "Egyptian Code for electrical installations — verify current edition before professional release",
        ]

    def _result(values: dict[str, Any], ok: bool) -> CalculationResult:
        return CalculationResult(
            calculator="size_cable",
            inputs=inputs,
            values=values,
            steps=steps,
            assumptions=assumptions,
            warnings=warnings,
            warning_codes=warning_codes,
            references=references,
            clause_refs=clause_refs_for("size_cable"),
            ok=ok,
        )

    base_values: dict[str, Any] = {
        "ib_a": ib,
        "breaker_in_a": None,
        "kt": kt,
        "kg": kg,
        "it_a": None,
        "selected_size_mm2": None,
        "iz0_a": None,
        "iz_a": None,
        "voltage_drop_v": None,
        "voltage_drop_pct": None,
        "coordination_ok": False,
    }
    if sc_min_size is not None:
        base_values["sc_min_size_mm2"] = sc_min_size

    # --- breaker selection ----------------------------------------------------
    breaker = smallest_breaker_at_least(ib)
    if breaker is None:
        steps.append(
            f"In: Ib = {ib:.2f} A exceeds the largest standard breaker (630 A)"
        )
        add_warning(
            warnings, warning_codes, "warn_no_size",
            f"Design current {ib:.2f} A exceeds the largest standard breaker "
            "rating (630 A) — split the load or use a larger protection scheme; "
            "no cable size selected."
        )
        return _result(base_values, ok=False)
    steps.append(f"In = {breaker} A (smallest standard breaker ≥ Ib = {ib:.2f} A)")

    it = breaker / (kt * kg)
    steps.append(
        f"It = In / (kt × kg) = {breaker} / ({kt:.4f} × {kg:.2f}) = {it:.2f} A"
    )

    # --- ampacity selection ---------------------------------------------------
    if use_elsewedy:
        sizes = elsewedy_sizes(conductor_material, insulation_norm, phase_count)

        def iz0_of(size: float) -> float:
            return elsewedy_iz0(
                conductor_material, insulation_norm, phase_count, size, installation_norm
            )

    else:
        sizes = available_cable_sizes(conductor_material, insulation_norm)

        def iz0_of(size: float) -> float:
            return ampacity_iz0(conductor_material, insulation_norm, size)

    ampacity_index: int | None = None
    for index, size in enumerate(sizes):
        if iz0_of(size) >= it - _EPS:
            ampacity_index = index
            break
    if ampacity_index is None:
        largest = sizes[-1]
        steps.append(
            f"No offered size reaches It = {it:.2f} A (largest size "
            f"{largest:g} mm² has Iz0 = "
            f"{iz0_of(largest):g} A)"
        )
        add_warning(
            warnings, warning_codes, "warn_no_size",
            f"Required tabulated ampacity It = {it:.2f} A exceeds the largest "
            f"offered {conductor_material}/{insulation_norm} cable "
            f"({largest:g} mm²) — consider parallel cable runs or a different "
            "installation method; no cable size selected."
        )
        values = dict(base_values)
        values.update({"breaker_in_a": breaker, "it_a": it})
        return _result(values, ok=False)

    ampacity_size = sizes[ampacity_index]
    steps.append(
        f"Ampacity: smallest size with Iz0 ≥ It ({it:.2f} A) is "
        f"{ampacity_size:g} mm² (Iz0 = "
        f"{iz0_of(ampacity_size):g} A)"
    )

    # --- short-circuit minimum size -------------------------------------------
    start_index = ampacity_index
    sc_satisfied = True
    if sc_min_size is not None:
        steps.append(
            f"Short-circuit check: S ≥ Isc × √t / k = {isc_ka * 1000:g} × "
            f"√{disc_time:g} / {k_factor:g} = {sc_min_size:.2f} mm²"
        )
        sc_index: int | None = None
        for index, size in enumerate(sizes):
            if size >= sc_min_size - _EPS and (
                not use_elsewedy
                or elsewedy_sc_ok(
                    conductor_material, insulation_norm, size, isc_ka, disc_time
                )
            ):
                sc_index = index
                break
        if sc_index is None:
            sc_satisfied = False
            start_index = len(sizes) - 1
            add_warning(
                warnings, warning_codes, "warn_sc_upsize",
                f"Short-circuit thermal check requires S ≥ {sc_min_size:.2f} mm², "
                f"above the largest offered size ({sizes[-1]:g} mm²) — reduce the "
                "fault level or disconnection time, or use parallel runs."
            )
            add_warning(
                warnings, warning_codes, "warn_no_size",
                "No offered cable size satisfies the short-circuit thermal "
                "check; the largest size is reported for review."
            )
            steps.append(
                "Short-circuit check cannot be met by any offered size; "
                f"largest size {sizes[-1]:g} mm² carried forward for reporting."
            )
        elif sc_index > ampacity_index:
            start_index = sc_index
            add_warning(
                warnings, warning_codes, "warn_sc_upsize",
                f"Short-circuit thermal check (S ≥ {sc_min_size:.2f} mm²) "
                f"increases the cable size from {ampacity_size:g} mm² to "
                f"{sizes[sc_index]:g} mm²."
            )
            steps.append(
                f"Short-circuit check increases the size to {sizes[sc_index]:g} mm²"
            )
        else:
            steps.append(
                f"Short-circuit check satisfied by {ampacity_size:g} mm² "
                f"(≥ {sc_min_size:.2f} mm²)"
            )

    # --- voltage-drop upsizing --------------------------------------------------
    def _drop_for(size: float) -> tuple[float, float]:
        if use_elsewedy:
            r_ohm_km, x_ohm_km = elsewedy_rx_ohm_km(
                conductor_material, insulation_norm, size
            )
            r_m = r_ohm_km / 1000.0
            x_m = x_ohm_km / 1000.0
            cos_phi = power_factor
            sin_phi = math.sqrt(max(0.0, 1.0 - power_factor**2))
            if phase_count == 3:
                drop_v = SQRT3 * ib * length * (r_m * cos_phi + x_m * sin_phi)
            else:
                drop_v = 2.0 * ib * length * (r_m * cos_phi + x_m * sin_phi)
            return drop_v, drop_v / voltage * 100.0
        vd = voltage_drop(
            current_a=ib,
            length_m=length,
            size_mm2=size,
            material=conductor_material,
            phases=phase_count,
            voltage_v=voltage,
            pf=power_factor,
            conductor_temp_c=tmax,
            insulation=insulation_norm,
            reactance_ohm_per_km=reactance,
            limit_pct=vd_limit,
        )
        return vd.values["drop_v"], vd.values["drop_pct"]

    index = start_index
    while True:
        size = sizes[index]
        drop_v, drop_pct = _drop_for(size)
        if drop_pct <= vd_limit + _EPS:
            steps.append(
                f"Voltage drop at {size:g} mm²: ΔV = {drop_v:.3f} V "
                f"({drop_pct:.3f} %) ≤ limit {vd_limit:g} % → OK"
            )
            vd_satisfied = True
            break
        if index >= len(sizes) - 1:
            steps.append(
                f"Voltage drop at {size:g} mm²: ΔV = {drop_v:.3f} V "
                f"({drop_pct:.3f} %) > limit {vd_limit:g} % and no larger "
                "size is available"
            )
            vd_satisfied = False
            break
        next_size = sizes[index + 1]
        steps.append(
            f"Voltage drop at {size:g} mm²: ΔV = {drop_v:.3f} V "
            f"({drop_pct:.3f} %) > limit {vd_limit:g} % → increase size "
            f"to {next_size:g} mm²"
        )
        index += 1

    selected_size = sizes[index]
    if (
        use_elsewedy
        and conductor_material == "Cu"
        and insulation_norm == "PVC"
        and selected_size == 10.0
        and installation_norm == "free_air"
    ):
        # Catalog anomaly A1 (p.63): the single-core Cu/PVC 10 mm2
        # free-air "Flat Touched" rating prints "9" (dropped digit).
        # Disposition approved by Mohamed (2026-12-04): treat as 69 A.
        # This multicore result uses the p.70 multicore table, not the
        # p.63 single-core row; the warning flags the corrected print.
        add_warning(
            warnings, warning_codes, "warn_elsewedy_a1",
            "Elsewedy catalog anomaly A1 (p.63): the single-core Cu/PVC "
            "10 mm² free-air 'Flat Touched' rating prints '9' — treated "
            "as 69 A (print error; disposition approved by Mohamed, "
            "2026-12-04). This result uses the p.70 multicore table."
        )
    iz0 = iz0_of(selected_size)
    iz = iz0 * kt * kg
    steps.append(
        f"Iz = Iz0 × kt × kg = {iz0:g} × {kt:.4f} × {kg:.2f} = {iz:.2f} A"
    )
    coordination_ok = ib <= breaker + _EPS and breaker <= iz + _EPS
    steps.append(
        f"Coordination: Ib ≤ In ≤ Iz → {ib:.2f} ≤ {breaker} ≤ {iz:.2f} → "
        f"{'OK' if coordination_ok else 'NOT satisfied'}"
    )
    if not coordination_ok:
        add_warning(
            warnings, warning_codes, "warn_coordination",
            "Protection coordination Ib ≤ In ≤ Iz is not satisfied — review "
            "the breaker rating and cable size."
        )
    if not vd_satisfied:
        add_warning(
            warnings, warning_codes, "warn_vd_exceeded",
            f"Voltage drop {drop_pct:.3f} % exceeds the limit of {vd_limit:g} % "
            f"even at the largest offered size ({selected_size:g} mm²) — "
            "shorten the run, split the load, or raise the distribution voltage."
        )

    values = dict(base_values)
    values.update(
        {
            "breaker_in_a": breaker,
            "it_a": it,
            "selected_size_mm2": selected_size,
            "iz0_a": iz0,
            "iz_a": iz,
            "voltage_drop_v": drop_v,
            "voltage_drop_pct": drop_pct,
            "coordination_ok": coordination_ok,
        }
    )
    ok = coordination_ok and vd_satisfied and sc_satisfied
    return _result(values, ok=ok)
