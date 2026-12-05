"""Lighting lumen-method calculator (preliminary room lighting design).

    hm = ceiling_height - working_plane_height        mounting height (m)
    K  = L * W / (hm * (L + W))                       room index
    UF = utilisation factor from the typical table (linear interpolation)
    N_exact = E * A / (Phi * UF * MF)                 luminaires required
    N = ceil(N_exact), arranged in a rows x cols grid
    achieved lux = N_grid * Phi * UF * MF / A

Utilisation factors are typical values for a direct-distribution luminaire;
manufacturer photometry (IES/LDT) is required for detailed design. The
lumen method gives average illuminance only — uniformity, glare (UGR) and
point-by-point checks need photometric simulation.
"""

from __future__ import annotations

import math
from typing import Any

from .clause_links import clause_refs_for
from .result import CalculationResult, add_warning
from .units import REFLECTANCE_SETS, UF_DISCLAIMER, utilisation_factor
from .validation import (
    ValidationError,
    require_choice,
    require_non_negative,
    require_pf,
    require_positive,
)

_EPS = 1e-9


def lumen_method(
    *,
    length_m: float | None = None,
    width_m: float | None = None,
    ceiling_height_m: float | None = None,
    working_plane_height_m: float | None = None,
    target_lux: float | None = None,
    luminaire_lumens: float | None = None,
    luminaire_watts: float | None = None,
    maintenance_factor: float = 0.8,
    reflectance_set: str = "70/50/20",
    shr_max: float = 1.5,
) -> CalculationResult:
    """Estimate luminaire quantity and layout by the lumen method.

    Args:
        length_m: Room length (m), > 0. Required.
        width_m: Room width (m), > 0. Required.
        ceiling_height_m: Ceiling height (m), > 0. Required.
        working_plane_height_m: Working-plane height (m),
            0 <= wp < ceiling height. Required.
        target_lux: Target average illuminance E (lux), > 0. Required.
        luminaire_lumens: Luminaire luminous flux Phi (lm), > 0. Required.
        luminaire_watts: Luminaire power (W), > 0. Required.
        maintenance_factor: Maintenance factor MF in (0, 1], default 0.8.
        reflectance_set: ``"70/50/20"``, ``"50/30/20"`` or ``"30/10/10"``
            (ceiling/wall/floor reflectance, %).
        shr_max: Maximum spacing-to-height ratio, default 1.5.

    Returns:
        CalculationResult with values ``room_index_k``, ``uf``, ``n_exact``,
        ``n_required``, ``rows``, ``cols``, ``n_installed``,
        ``spacing_x_m``, ``spacing_y_m``, ``wall_offset_x_m``,
        ``wall_offset_y_m``, ``achieved_lux``, ``total_power_w`` and
        ``lpd_w_per_m2``.
    """
    length = require_positive("length_m", length_m)
    width = require_positive("width_m", width_m)
    ceiling = require_positive("ceiling_height_m", ceiling_height_m)
    working_plane = require_non_negative(
        "working_plane_height_m", working_plane_height_m
    )
    if working_plane >= ceiling:
        raise ValidationError(
            "working_plane_height_m",
            f"must be below the ceiling height ({ceiling:g} m), got {working_plane:g}",
            code="err_range",
        )
    lux = require_positive("target_lux", target_lux)
    lumens = require_positive("luminaire_lumens", luminaire_lumens)
    watts = require_positive("luminaire_watts", luminaire_watts)
    mf = require_pf("maintenance_factor", maintenance_factor)
    reflectance = require_choice("reflectance_set", reflectance_set, REFLECTANCE_SETS)
    shr_limit = require_positive("shr_max", shr_max)

    warnings: list[str] = []
    warning_codes: list[str] = []
    steps: list[str] = []

    area = length * width
    mounting_height = ceiling - working_plane
    room_index = area / (mounting_height * (length + width))
    steps.append(
        f"hm = ceiling − working plane = {ceiling:g} − {working_plane:g} = "
        f"{mounting_height:g} m"
    )
    steps.append(
        f"K = L × W / (hm × (L + W)) = {length:g} × {width:g} / "
        f"({mounting_height:g} × ({length:g} + {width:g})) = {room_index:.4f}"
    )

    uf, clamp = utilisation_factor(reflectance, room_index)
    if clamp == "low":
        add_warning(
            warnings, warning_codes, "warn_uf_clamped",
            f"Room index K = {room_index:.3f} is below the UF table range "
            "(0.6–5.0); the K = 0.6 utilisation factor was used — treat the "
            "result as approximate and verify with manufacturer photometry."
        )
        steps.append(
            f"UF ({reflectance}, K = {room_index:.4f} < 0.6 → K = 0.6 value) = {uf:.3f}"
        )
    elif clamp == "high":
        add_warning(
            warnings, warning_codes, "warn_uf_clamped",
            f"Room index K = {room_index:.3f} is above the UF table range "
            "(0.6–5.0); the K = 5.0 utilisation factor was used — treat the "
            "result as approximate and verify with manufacturer photometry."
        )
        steps.append(
            f"UF ({reflectance}, K = {room_index:.4f} > 5.0 → K = 5.0 value) = {uf:.3f}"
        )
    else:
        steps.append(
            f"UF ({reflectance}, K = {room_index:.4f}, interpolated) = {uf:.4f}"
        )

    n_exact = lux * area / (lumens * uf * mf)
    n_required = int(math.ceil(n_exact - _EPS))
    if n_required < 1:
        n_required = 1
    steps.append(
        f"N = E × A / (Φ × UF × MF) = {lux:g} × {area:g} / "
        f"({lumens:g} × {uf:.4f} × {mf:g}) = {n_exact:.3f} → {n_required} luminaires"
    )

    cols = int(math.ceil(math.sqrt(n_required * length / width)))
    cols = max(cols, 1)
    rows = int(math.ceil(n_required / cols))
    rows = max(rows, 1)
    while rows * cols < n_required:  # defensive; ceil division already ensures this
        rows += 1
    n_installed = rows * cols
    steps.append(
        f"Grid: cols = ⌈√(N × L / W)⌉ = ⌈√({n_required} × {length:g} / "
        f"{width:g})⌉ = {cols}; rows = ⌈N / cols⌉ = {rows} → "
        f"{n_installed} luminaires installed"
    )

    spacing_x = length / cols
    spacing_y = width / rows
    wall_offset_x = spacing_x / 2.0
    wall_offset_y = spacing_y / 2.0
    steps.append(
        f"Spacing: x = L / cols = {length:g} / {cols} = {spacing_x:.3f} m; "
        f"y = W / rows = {width:g} / {rows} = {spacing_y:.3f} m; "
        f"wall offsets = {wall_offset_x:.3f} m / {wall_offset_y:.3f} m"
    )

    ratio_x = spacing_x / mounting_height
    ratio_y = spacing_y / mounting_height
    steps.append(
        f"Spacing-to-height: x/hm = {ratio_x:.3f}, y/hm = {ratio_y:.3f} "
        f"(max {shr_limit:g})"
    )
    spacing_ok = ratio_x <= shr_limit and ratio_y <= shr_limit
    if not spacing_ok:
        add_warning(
            warnings, warning_codes, "warn_spacing",
            f"Spacing-to-height ratio exceeds {shr_limit:g} "
            f"(x: {ratio_x:.3f}, y: {ratio_y:.3f}) — uniformity may suffer; "
            "add luminaires or reduce spacing."
        )

    achieved_lux = n_installed * lumens * uf * mf / area
    steps.append(
        f"Achieved illuminance = N × Φ × UF × MF / A = {n_installed} × "
        f"{lumens:g} × {uf:.4f} × {mf:g} / {area:g} = {achieved_lux:.1f} lux"
    )

    total_power = n_installed * watts
    lpd = total_power / area
    steps.append(
        f"Total power = {n_installed} × {watts:g} W = {total_power:g} W; "
        f"LPD = {total_power:g} / {area:g} = {lpd:.2f} W/m²"
    )

    if mf < 0.6 or mf > 0.9:
        add_warning(
            warnings, warning_codes, "warn_mf",
            f"Maintenance factor {mf:g} is outside the usual guidance range "
            "0.6–0.9 — confirm the maintenance regime and luminaire dirt "
            "depreciation behind this value."
        )

    assumptions = [
        "Lumen (utilisation-factor) method: average illuminance only; uniformity, glare and point-by-point distribution require photometric simulation with IES/LDT files.",
        UF_DISCLAIMER,
        f"Surface reflectances {reflectance} (ceiling/wall/floor, %); luminaires assumed ceiling-mounted in a regular grid at hm = {mounting_height:g} m above the working plane.",
        f"Maintenance factor MF = {mf:g} covers lamp lumen depreciation and dirt depreciation over the maintenance cycle.",
        "Target illuminance is a design input; confirm the required lux level for the room activity against the applicable standard (e.g. EN 12464-1 / Egyptian code) — guidance values are not mandatory unless the governing code adopts them.",
    ]

    values: dict[str, Any] = {
        "room_index_k": room_index,
        "uf": uf,
        "n_exact": n_exact,
        "n_required": n_required,
        "rows": rows,
        "cols": cols,
        "n_installed": n_installed,
        "spacing_x_m": spacing_x,
        "spacing_y_m": spacing_y,
        "wall_offset_x_m": wall_offset_x,
        "wall_offset_y_m": wall_offset_y,
        "achieved_lux": achieved_lux,
        "total_power_w": total_power,
        "lpd_w_per_m2": lpd,
        "area_m2": area,
        "mounting_height_m": mounting_height,
    }

    return CalculationResult(
        calculator="lumen_method",
        inputs={
            "length_m": length,
            "width_m": width,
            "ceiling_height_m": ceiling,
            "working_plane_height_m": working_plane,
            "target_lux": lux,
            "luminaire_lumens": lumens,
            "luminaire_watts": watts,
            "maintenance_factor": mf,
            "reflectance_set": reflectance,
            "shr_max": shr_limit,
        },
        values=values,
        steps=steps,
        assumptions=assumptions,
        warnings=warnings,
        warning_codes=warning_codes,
        references=[
            "Lumen (utilisation-factor) method — CIES / IES / CIBSE room-index practice",
            "EN 12464-1 (lighting of work places) for target illuminance guidance — verify applicability and current edition",
            "Manufacturer photometry (IES/LDT) required for detailed design verification",
        ],
        clause_refs=clause_refs_for("lumen_method"),
        ok=spacing_ok,
    )
