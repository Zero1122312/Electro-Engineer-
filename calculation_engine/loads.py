"""Load schedule calculator: connected/demand loads, phase balancing,
demand current, and preliminary breaker / transformer suggestions.

Per item:
    connected W  = quantity * unit_power_w
    demand W     = connected W * demand_factor
    kVA          = kW / pf

Totals apply ``overall_diversity`` to the demand totals (and to the
per-phase demand sums, so the phases add up to the diversified demand
total). Phase assignment is on a demand-kVA basis: three-phase items split
equally, single-phase items with an explicit ``phase`` use it, and the rest
are assigned greedily (largest demand first) to the currently lightest
phase.
"""

from __future__ import annotations

from typing import Any

from .clause_links import clause_refs_for
from .result import CalculationResult, add_warning
from .units import SQRT3, smallest_breaker_at_least, smallest_transformer_at_least
from .validation import (
    ValidationError,
    require_choice,
    require_int_at_least,
    require_non_empty_str,
    require_pf,
    require_phases,
    require_positive,
    require_range,
)

_PHASES = ("L1", "L2", "L3")
TRANSFORMER_MARGIN = 1.25
IMBALANCE_WARN_PCT = 15.0


def _validate_item(index: int, item: Any) -> dict[str, Any]:
    prefix = f"items[{index}]"
    if not isinstance(item, dict):
        raise ValidationError(prefix, f"must be a dict, got {item!r}")
    name = require_non_empty_str(f"{prefix}.name", item.get("name"))
    quantity = require_int_at_least(f"{prefix}.quantity", item.get("quantity"), 1)
    unit_power_w = require_positive(f"{prefix}.unit_power_w", item.get("unit_power_w"))
    power_factor = require_pf(f"{prefix}.pf", item.get("pf"))
    demand_factor = require_range(
        f"{prefix}.demand_factor", item.get("demand_factor", 1.0), 0.0, 1.0,
        code="err_df",
    )
    phases = require_phases(f"{prefix}.phases", item.get("phases"))
    phase = item.get("phase")
    if phase is not None:
        phase = require_choice(f"{prefix}.phase", phase, _PHASES)
        if phases == 3:
            raise ValidationError(
                f"{prefix}.phase",
                "an explicit phase applies only to single-phase items",
                code="err_choice",
            )
    return {
        "name": name,
        "quantity": quantity,
        "unit_power_w": unit_power_w,
        "pf": power_factor,
        "demand_factor": demand_factor,
        "phases": phases,
        "phase": phase,
    }


def load_schedule(
    items: list[dict[str, Any]] | None = None,
    *,
    voltage_v: float = 400.0,
    overall_diversity: float = 1.0,
) -> CalculationResult:
    """Build a load schedule with phase balancing.

    Args:
        items: Non-empty list of load dicts with keys ``name``,
            ``quantity`` (int > 0), ``unit_power_w`` (> 0), ``pf`` in (0, 1],
            ``demand_factor`` in [0, 1] (default 1.0), ``phases`` (1 or 3)
            and optional ``phase`` ("L1"/"L2"/"L3", single-phase items only).
        voltage_v: Three-phase line voltage (V) used for the demand current.
        overall_diversity: Overall diversity factor in (0, 1], applied to
            the demand totals.

    Returns:
        CalculationResult with per-item breakdown (including assigned
        phase(s)), connected/demand kW and kVA totals, per-phase demand kVA,
        ``imbalance_pct``, ``demand_current_a``, ``suggested_breaker_a`` and
        ``suggested_transformer_kva`` (transformer sized at demand kVA x
        1.25 margin).
    """
    if items is None or (isinstance(items, list) and len(items) == 0):
        raise ValidationError(
            "items", "must contain at least one load item", code="err_required")
    if not isinstance(items, list):
        raise ValidationError("items", f"must be a list of load dicts, got {items!r}")
    voltage = require_positive("voltage_v", voltage_v)
    diversity = require_range(
        "overall_diversity", overall_diversity, 0.0, 1.0, min_inclusive=False
    )

    validated = [_validate_item(i, item) for i, item in enumerate(items)]

    steps: list[str] = []
    breakdown: list[dict[str, Any]] = []
    for item in validated:
        connected_w = item["quantity"] * item["unit_power_w"]
        demand_w = connected_w * item["demand_factor"]
        connected_kva = connected_w / 1000.0 / item["pf"]
        demand_kva = demand_w / 1000.0 / item["pf"]
        entry = {
            "name": item["name"],
            "quantity": item["quantity"],
            "unit_power_w": item["unit_power_w"],
            "pf": item["pf"],
            "demand_factor": item["demand_factor"],
            "phases": item["phases"],
            "connected_w": connected_w,
            "connected_kva": connected_kva,
            "demand_w": demand_w,
            "demand_kva": demand_kva,
            "assigned_phase": None,
            "assigned_phases": None,
        }
        breakdown.append(entry)
        steps.append(
            f"{item['name']}: connected = {item['quantity']} × "
            f"{item['unit_power_w']:g} W = {connected_w:g} W; demand = "
            f"{connected_w:g} × {item['demand_factor']:g} = {demand_w:g} W "
            f"= {demand_kva:.4f} kVA (pf {item['pf']:g})"
        )

    connected_kw = sum(e["connected_w"] for e in breakdown) / 1000.0
    connected_kva = sum(e["connected_kva"] for e in breakdown)
    demand_kw_raw = sum(e["demand_w"] for e in breakdown) / 1000.0
    demand_kva_raw = sum(e["demand_kva"] for e in breakdown)
    demand_kw = demand_kw_raw * diversity
    demand_kva = demand_kva_raw * diversity

    steps.append(
        f"Connected total = {connected_kw:.3f} kW ({connected_kva:.4f} kVA)"
    )
    if diversity != 1.0:
        steps.append(
            f"Demand total before overall diversity = {demand_kw_raw:.3f} kW "
            f"({demand_kva_raw:.4f} kVA); × overall diversity {diversity:g} → "
            f"{demand_kw:.3f} kW ({demand_kva:.4f} kVA)"
        )
    else:
        steps.append(
            f"Demand total = {demand_kw:.3f} kW ({demand_kva:.4f} kVA)"
        )

    # --- phase assignment (demand-kVA basis) --------------------------------
    phase_loads: dict[str, float] = {phase: 0.0 for phase in _PHASES}

    for entry, item in zip(breakdown, validated):
        if item["phases"] == 3:
            share = entry["demand_kva"] / 3.0
            for phase in _PHASES:
                phase_loads[phase] += share
            entry["assigned_phases"] = list(_PHASES)
            steps.append(
                f"{entry['name']} (3-phase): {entry['demand_kva']:.4f} kVA split "
                f"equally → {share:.4f} kVA per phase"
            )
        elif item["phase"] is not None:
            phase_loads[item["phase"]] += entry["demand_kva"]
            entry["assigned_phase"] = item["phase"]
            steps.append(
                f"{entry['name']}: assigned to {item['phase']} (explicit) "
                f"→ {entry['demand_kva']:.4f} kVA"
            )

    unassigned = [
        entry
        for entry, item in zip(breakdown, validated)
        if item["phases"] == 1 and item["phase"] is None
    ]
    # Greedy: largest demand first, onto the currently lightest phase.
    for entry in sorted(unassigned, key=lambda e: e["demand_kva"], reverse=True):
        lightest = min(_PHASES, key=lambda p: (phase_loads[p], _PHASES.index(p)))
        phase_loads[lightest] += entry["demand_kva"]
        entry["assigned_phase"] = lightest
        steps.append(
            f"{entry['name']}: assigned to {lightest} (lightest phase) "
            f"→ {entry['demand_kva']:.4f} kVA"
        )

    # Apply overall diversity to the phase sums so they total the diversified
    # demand kVA (uniform scaling leaves the imbalance unchanged).
    phase_kva = {phase: load * diversity for phase, load in phase_loads.items()}
    phase_values = [phase_kva[phase] for phase in _PHASES]
    average = sum(phase_values) / 3.0
    if average > 0:
        imbalance_pct = (max(phase_values) - min(phase_values)) / average * 100.0
    else:
        imbalance_pct = 0.0
    steps.append(
        f"Phase demand: L1 = {phase_kva['L1']:.4f} kVA, "
        f"L2 = {phase_kva['L2']:.4f} kVA, L3 = {phase_kva['L3']:.4f} kVA"
    )
    steps.append(
        f"Imbalance = (max − min) / avg × 100 = "
        f"({max(phase_values):.4f} − {min(phase_values):.4f}) / "
        f"{average:.4f} × 100 = {imbalance_pct:.2f} %"
    )

    demand_current = demand_kva * 1000.0 / (SQRT3 * voltage)
    steps.append(
        f"Demand current = demand kVA × 1000 / (√3 × V) = "
        f"{demand_kva:.4f} × 1000 / (1.732 × {voltage:g}) = "
        f"{demand_current:.2f} A"
    )

    suggested_breaker = smallest_breaker_at_least(demand_current)
    if suggested_breaker is not None:
        steps.append(
            f"Suggested breaker = {suggested_breaker} A (smallest standard "
            f"≥ {demand_current:.2f} A)"
        )
    else:
        steps.append(
            f"Suggested breaker: demand current {demand_current:.2f} A exceeds "
            "the largest standard breaker (630 A)"
        )

    transformer_required = demand_kva * TRANSFORMER_MARGIN
    suggested_transformer = smallest_transformer_at_least(transformer_required)
    if suggested_transformer is not None:
        steps.append(
            f"Suggested transformer: demand {demand_kva:.4f} kVA × "
            f"{TRANSFORMER_MARGIN:g} margin = {transformer_required:.2f} kVA → "
            f"{suggested_transformer} kVA (smallest standard ≥ required)"
        )
    else:
        steps.append(
            f"Suggested transformer: required {transformer_required:.2f} kVA "
            "exceeds the largest standard size (2500 kVA)"
        )

    warnings: list[str] = []
    warning_codes: list[str] = []
    if imbalance_pct > IMBALANCE_WARN_PCT:
        add_warning(
            warnings, warning_codes, "warn_imbalance",
            f"Phase imbalance {imbalance_pct:.2f} % exceeds {IMBALANCE_WARN_PCT:g} % "
            "— rebalance single-phase loads across L1/L2/L3."
        )
    if suggested_breaker is None:
        add_warning(
            warnings, warning_codes, "warn_no_size",
            f"Demand current {demand_current:.2f} A exceeds the largest standard "
            "breaker (630 A) — split the supply or use a larger protection scheme."
        )
    if suggested_transformer is None:
        add_warning(
            warnings, warning_codes, "warn_transformer_size",
            f"Required transformer capacity {transformer_required:.2f} kVA exceeds "
            "the largest standard size (2500 kVA) — consider multiple transformers."
        )
    if demand_kva == 0:
        add_warning(
            warnings, warning_codes, "warn_zero_demand",
            "Total demand is zero (all demand factors are 0) — check the load data."
        )
    elif demand_kw / demand_kva < 0.8:
        add_warning(
            warnings, warning_codes, "warn_low_pf",
            f"Overall demand power factor {demand_kw / demand_kva:.3f} is below "
            "0.8 — review power-factor correction."
        )

    assumptions = [
        "Demand kVA per item = demand kW / pf; item demand = connected load × item demand factor.",
        f"Overall diversity {diversity:g} applied to the demand totals and per-phase demand sums only (connected totals are undiversified); per-item demand values are before overall diversity.",
        "Phase assignment: 3-phase items split equally; explicit single-phase assignments are honoured; remaining single-phase items are assigned greedily (largest demand first) to the lightest phase.",
        f"Demand current assumes a balanced three-phase supply at {voltage:g} V line voltage.",
        f"Suggested transformer = smallest standard size ≥ demand kVA × {TRANSFORMER_MARGIN:g} (25 % margin); preliminary only — confirm loading, harmonics, starting currents and future expansion.",
        "Suggested breaker is a preliminary rating from the demand current only; cable coordination, fault level and selectivity must be checked separately.",
    ]

    values: dict[str, Any] = {
        "connected_kw": connected_kw,
        "connected_kva": connected_kva,
        "demand_kw": demand_kw,
        "demand_kva": demand_kva,
        "phase_l1_kva": phase_kva["L1"],
        "phase_l2_kva": phase_kva["L2"],
        "phase_l3_kva": phase_kva["L3"],
        "imbalance_pct": imbalance_pct,
        "demand_current_a": demand_current,
        "suggested_breaker_a": suggested_breaker,
        "suggested_transformer_kva": suggested_transformer,
        "items": breakdown,
    }

    return CalculationResult(
        calculator="load_schedule",
        inputs={
            "items": validated,
            "voltage_v": voltage,
            "overall_diversity": diversity,
        },
        values=values,
        steps=steps,
        assumptions=assumptions,
        warnings=warnings,
        warning_codes=warning_codes,
        references=[
            "IEC 60364-1 / Egyptian Code load-estimation practice — verify current edition and applicable demand/diversity guidance",
            "Preliminary sizing only: confirm with the project load study and utility requirements",
        ],
        clause_refs=clause_refs_for("load_schedule"),
        # Phase 15C parity: ok mirrors the Dart engine (imbalance gate).
        ok=imbalance_pct <= IMBALANCE_WARN_PCT,
    )
