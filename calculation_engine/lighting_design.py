"""Lighting design depth (Phase 3): point-by-point, layout, emergency.

Methods (documented in docs/ENGINEERING_RULES.md §6):

Point-by-point illuminance (direct component)
    For a luminaire at height hm above the workplane, the horizontal
    illuminance at a point offset by angle theta from the downward
    vertical is

        E = I(theta) * cos(theta) / d^2 = I(theta) * cos^3(theta) / hm^2

    summed over all luminaires and multiplied by the maintenance
    factor. I(theta) comes from the luminaire photometry
    (:mod:`calculation_engine.luminaires`).

Photometric utilisation factor (split-flux / flux-balance)
    UF = DR + IRC where DR (direct ratio) is the fraction of luminaire
    flux reaching the workplane directly — computed by grid integration
    of the point-by-point direct component for a representative regular
    layout (spacing ~= hm) — and IRC is the interreflected component
    from the integrating-room flux balance:

        IRC = (F_ceil*rho_c + F_wall*rho_w + F_wp*rho_f)
              / (1 - rho_avg) * (A_wp / A_total)

    with F_* the direct flux fractions to ceiling/walls/workplane and
    rho_avg the area-weighted mean room reflectance. This replaces the
    Phase 1 typical UF table when photometry is known; the table method
    remains available for luminaires without photometry.

Grid illuminance with interreflection
    E(point) = E_direct(point) + E_indirect, where the (uniform)
    interreflected component is E_indirect = N * Phi * IRC * MF / A.
    The grid average then matches the lumen-method average
    N*Phi*UF*MF/A up to grid sampling, tying the two methods together.

Layout assistant
    Starts from the lumen estimate with the photometric UF, then adds
    rows/columns (to the axis with the larger spacing ratio) until the
    grid average meets the target, uniformity U0 = Emin/Eavg meets its
    target, and the spacing-to-height ratio is within the luminaire
    guidance — or reports why it could not converge.

Emergency lighting (guidance level)
    Escape-route check along the route centre line at floor level:
    minimum illuminance (default 1 lux) and max:min ratio (default
    40:1) per EN 1838 metadata, plus a maximum-spacing estimate and a
    battery energy estimate for 1 h / 3 h rated durations. All values
    are flagged for licensed verification.
"""

from __future__ import annotations

import math
from typing import Any

from .clause_links import clause_refs_for
from .luminaires import (
    MANUFACTURER_FILE_NOTE,
    PHOTOMETRY_DISCLAIMER,
    Luminaire,
    resolve_luminaire,
)
from .result import CalculationResult, add_warning
from .units import REFLECTANCE_SETS
from .validation import (
    ValidationError,
    require_choice,
    require_int_at_least,
    require_non_negative,
    require_positive,
    require_pf,
    require_range,
)

_EPS = 1e-9

# ---------------------------------------------------------------------------
# Space types: target illuminance + uniformity guidance (EN 12464-1
# metadata level — every value flagged for licensed verification).
# ---------------------------------------------------------------------------

SPACE_TYPES: dict[str, dict[str, Any]] = {
    "office": {
        "name_en": "Office (reading/writing/data processing)",
        "name_ar": "مكتب (قراءة وكتابة ومعالجة بيانات)",
        "target_lux": 500.0,
        "u0_target": 0.6,
        "ugr_limit": 19.0,
        "ra_min": 80.0,
    },
    "classroom": {
        "name_en": "Classroom (daytime)",
        "name_ar": "فصل دراسي (نهاري)",
        "target_lux": 300.0,
        "u0_target": 0.6,
        "ugr_limit": 19.0,
        "ra_min": 80.0,
    },
    "lecture_hall": {
        "name_en": "Lecture hall / classroom (adult evening)",
        "name_ar": "قاعة محاضرات / فصل (مسائي للكبار)",
        "target_lux": 500.0,
        "u0_target": 0.6,
        "ugr_limit": 19.0,
        "ra_min": 80.0,
    },
    "corridor": {
        "name_en": "Corridor / circulation",
        "name_ar": "ممر / حركة",
        "target_lux": 100.0,
        "u0_target": 0.4,
        "ugr_limit": 25.0,
        "ra_min": 40.0,
    },
    "stairs": {
        "name_en": "Stairs",
        "name_ar": "سلالم",
        "target_lux": 100.0,
        "u0_target": 0.4,
        "ugr_limit": 25.0,
        "ra_min": 40.0,
    },
    "warehouse": {
        "name_en": "Warehouse (storage aisles)",
        "name_ar": "مخزن (ممرات تخزين)",
        "target_lux": 200.0,
        "u0_target": 0.4,
        "ugr_limit": 25.0,
        "ra_min": 60.0,
    },
    "retail": {
        "name_en": "Retail sales area",
        "name_ar": "منطقة بيع بالتجزئة",
        "target_lux": 300.0,
        "u0_target": 0.6,
        "ugr_limit": 22.0,
        "ra_min": 80.0,
    },
    "workshop": {
        "name_en": "Workshop (medium machining/assembly)",
        "name_ar": "ورشة (تشغيل وتجميع متوسط)",
        "target_lux": 300.0,
        "u0_target": 0.6,
        "ugr_limit": 22.0,
        "ra_min": 60.0,
    },
    "parking_indoor": {
        "name_en": "Indoor car park",
        "name_ar": "موقف سيارات داخلي",
        "target_lux": 75.0,
        "u0_target": 0.4,
        "ugr_limit": 25.0,
        "ra_min": 40.0,
    },
    "hospital_ward": {
        "name_en": "Hospital ward (general)",
        "name_ar": "عنبر مستشفى (عام)",
        "target_lux": 100.0,
        "u0_target": 0.6,
        "ugr_limit": 19.0,
        "ra_min": 80.0,
    },
    "kitchen": {
        "name_en": "Kitchen (general)",
        "name_ar": "مطبخ (عام)",
        "target_lux": 300.0,
        "u0_target": 0.6,
        "ugr_limit": 22.0,
        "ra_min": 80.0,
    },
    "bathroom": {
        "name_en": "Bathroom (general)",
        "name_ar": "حمام (عام)",
        "target_lux": 200.0,
        "u0_target": 0.6,
        "ugr_limit": 22.0,
        "ra_min": 80.0,
    },
    "living_room": {
        "name_en": "Living room (general)",
        "name_ar": "غرفة معيشة (عام)",
        "target_lux": 100.0,
        "u0_target": 0.6,
        "ugr_limit": 22.0,
        "ra_min": 80.0,
    },
    "bedroom": {
        "name_en": "Bedroom (general)",
        "name_ar": "غرفة نوم (عام)",
        "target_lux": 100.0,
        "u0_target": 0.6,
        "ugr_limit": 22.0,
        "ra_min": 80.0,
    },
    "clinic_exam": {
        "name_en": "Clinic examination room",
        "name_ar": "غرفة كشف طبي",
        "target_lux": 500.0,
        "u0_target": 0.6,
        "ugr_limit": 19.0,
        "ra_min": 90.0,
    },
}

SPACE_TYPE_DISCLAIMER = (
    "Target illuminance and uniformity values are EN 12464-1 guidance at "
    "metadata level — verify the required values for the exact task/area "
    "against the licensed standard and the governing Egyptian/Saudi code "
    "before professional release."
)

EMERGENCY_DISCLAIMER = (
    "Emergency-lighting criteria (1 lux escape-route minimum, 40:1 "
    "max:min ratio, 1 h/3 h durations) are EN 1838 guidance at metadata "
    "level — verify against the licensed standard and the governing "
    "fire/building code; final design requires a risk assessment."
)

#: Emergency rated durations (h) offered by the checker.
EMERGENCY_DURATIONS_H = (1.0, 3.0)

_MAX_GRID_POINTS = 41
_MIN_GRID_POINTS = 5
_LAYOUT_GRID_CAP = 21
_MAX_LAYOUT_ITERATIONS = 40


# ---------------------------------------------------------------------------
# Room / grid helpers
# ---------------------------------------------------------------------------


def _round_half_up(value: float) -> int:
    """Round half up (identical in Python and the Dart mirror).

    The 1e-9 epsilon guards float boundaries such as 6/2.4000000000000004
    (from 3.2 - 0.8) rounding to 2 instead of 3.
    """
    return int(math.floor(value + 0.5 + 1e-9))


def default_grid_counts(length_m: float, width_m: float) -> tuple[int, int]:
    """Default calculation-grid counts (~0.5 m spacing, clamped 5..41)."""
    nx = max(_MIN_GRID_POINTS, min(_MAX_GRID_POINTS, _round_half_up(length_m / 0.5)))
    ny = max(_MIN_GRID_POINTS, min(_MAX_GRID_POINTS, _round_half_up(width_m / 0.5)))
    return nx, ny


def grid_axes(
    length_m: float,
    width_m: float,
    nx: int,
    ny: int,
    wall_margin_m: float = 0.0,
) -> tuple[list[float], list[float]]:
    """Cell-centre grid coordinates over the calculation area.

    The calculation area is inset by ``wall_margin_m`` from each wall
    (EN 12464-1 assesses task-area illuminance/uniformity excluding the
    wall margin zone; 0.5 m is the usual inset). With margin 0 the grid
    covers the full workplane: x_i = (i+0.5)*L/nx.
    """
    span_x = length_m - 2.0 * wall_margin_m
    span_y = width_m - 2.0 * wall_margin_m
    xs = [wall_margin_m + (i + 0.5) * span_x / nx for i in range(nx)]
    ys = [wall_margin_m + (j + 0.5) * span_y / ny for j in range(ny)]
    return xs, ys


def _validate_wall_margin(
    wall_margin_m: Any, length_m: float, width_m: float
) -> float:
    margin = require_non_negative("wall_margin_m", wall_margin_m)
    if 2.0 * margin >= min(length_m, width_m):
        raise ValidationError(
            "wall_margin_m",
            f"must be less than half the smaller room dimension "
            f"({min(length_m, width_m) / 2:g} m), got {margin:g}",
        )
    return margin


def layout_positions(
    length_m: float, width_m: float, rows: int, cols: int
) -> list[tuple[float, float]]:
    """Regular-grid luminaire positions (cell centres, wall offset = half spacing)."""
    return [
        ((c + 0.5) * length_m / cols, (r + 0.5) * width_m / rows)
        for r in range(rows)
        for c in range(cols)
    ]


def parse_reflectances(
    reflectance_set: str | None,
    rho_ceiling: float | None,
    rho_wall: float | None,
    rho_floor: float | None,
) -> tuple[float, float, float, str]:
    """Resolve reflectance inputs to (rho_c, rho_w, rho_f, label).

    Either a preset set (``"70/50/20"``) or explicit fractions in
    [0, 1] may be given; explicit values win when all three are present.
    """
    if rho_ceiling is not None or rho_wall is not None or rho_floor is not None:
        rc = require_range("rho_ceiling", rho_ceiling, 0, 1)
        rw = require_range("rho_wall", rho_wall, 0, 1)
        rf = require_range("rho_floor", rho_floor, 0, 1)
        label = f"{rc * 100:.0f}/{rw * 100:.0f}/{rf * 100:.0f}"
        return rc, rw, rf, label
    preset = require_choice(
        "reflectance_set", reflectance_set or "70/50/20", REFLECTANCE_SETS
    )
    parts = [float(p) / 100.0 for p in preset.split("/")]
    return parts[0], parts[1], parts[2], preset


def _validate_room(
    length_m: Any,
    width_m: Any,
    ceiling_height_m: Any,
    working_plane_height_m: Any,
) -> tuple[float, float, float, float, float]:
    length = require_positive("length_m", length_m)
    width = require_positive("width_m", width_m)
    ceiling = require_positive("ceiling_height_m", ceiling_height_m)
    workplane = require_non_negative(
        "working_plane_height_m", working_plane_height_m
    )
    if workplane >= ceiling:
        raise ValidationError(
            "working_plane_height_m",
            f"must be below the ceiling height ({ceiling:g} m), got {workplane:g}",
        )
    return length, width, ceiling, workplane, ceiling - workplane


# ---------------------------------------------------------------------------
# Photometry core
# ---------------------------------------------------------------------------


def point_illuminance_direct(
    luminaire: Luminaire,
    positions: list[tuple[float, float]],
    x_m: float,
    y_m: float,
    mounting_height_m: float,
    maintenance_factor: float = 1.0,
) -> float:
    """Direct horizontal illuminance (lux) at one workplane point.

    E = sum_i I(theta_i) * cos^3(theta_i) / hm^2 * MF, with theta_i the
    angle from the downward vertical to the point as seen from
    luminaire i.
    """
    hm = mounting_height_m
    total = 0.0
    for lx, ly in positions:
        dx = x_m - lx
        dy = y_m - ly
        horizontal = math.hypot(dx, dy)
        theta_deg = math.degrees(math.atan2(horizontal, hm))
        if theta_deg >= 90.0:
            continue
        cos_theta = hm / math.hypot(horizontal, hm)
        phi_deg = math.degrees(math.atan2(dy, dx)) % 360.0
        total += (
            luminaire.intensity_cd_phi(theta_deg, phi_deg)
            * cos_theta**3
            / (hm * hm)
        )
    return total * maintenance_factor


def _grid_direct(
    luminaire: Luminaire,
    positions: list[tuple[float, float]],
    xs: list[float],
    ys: list[float],
    hm: float,
    mf: float,
) -> list[list[float]]:
    return [
        [point_illuminance_direct(luminaire, positions, x, y, hm, mf) for x in xs]
        for y in ys
    ]


def _grid_stats(grid: list[list[float]]) -> tuple[float, float, float]:
    flat = [v for row in grid for v in row]
    return sum(flat) / len(flat), min(flat), max(flat)


def photometric_uf(
    luminaire: Luminaire,
    *,
    length_m: float,
    width_m: float,
    mounting_height_m: float,
    rho_ceiling: float,
    rho_wall: float,
    rho_floor: float,
) -> dict[str, float]:
    """Photometric utilisation factor via the split-flux method.

    Returns a breakdown dict: ``uf``, ``direct_ratio``,
    ``indirect_component``, ``f_down``, ``f_up``, ``rho_avg``,
    ``rep_rows``, ``rep_cols`` and ``room_index_k``.
    """
    area = length_m * width_m
    hm = mounting_height_m
    room_index = area / (hm * (length_m + width_m))

    # Representative regular layout: spacing ~= hm on both axes.
    rep_cols = max(1, _round_half_up(length_m / hm))
    rep_rows = max(1, _round_half_up(width_m / hm))
    positions = layout_positions(length_m, width_m, rep_rows, rep_cols)
    nx, ny = default_grid_counts(length_m, width_m)
    nx = min(nx, _LAYOUT_GRID_CAP)
    ny = min(ny, _LAYOUT_GRID_CAP)
    xs, ys = grid_axes(length_m, width_m, nx, ny)
    grid = _grid_direct(luminaire, positions, xs, ys, hm, 1.0)
    e_avg_direct, _, _ = _grid_stats(grid)
    direct_ratio = e_avg_direct * area / (len(positions) * luminaire.lumens)

    f_down, f_up, _total = luminaire.flux_fractions()
    f_wall = max(f_down - direct_ratio, 0.0)
    f_ceil = f_up
    f_wp = direct_ratio

    a_wall = 2.0 * (length_m + width_m) * hm
    a_total = 2.0 * area + a_wall
    rho_avg = (
        rho_ceiling * area + rho_wall * a_wall + rho_floor * area
    ) / a_total
    reflected = f_ceil * rho_ceiling + f_wall * rho_wall + f_wp * rho_floor
    if rho_avg >= 1.0:  # pragma: no cover - reflectances validated <= 1
        indirect = 0.0
    else:
        indirect = reflected / (1.0 - rho_avg) * (area / a_total)

    uf = direct_ratio + indirect
    clamped = 0.0
    if uf > 0.98:
        uf = 0.98
        clamped = 1.0
    return {
        "uf": uf,
        "direct_ratio": direct_ratio,
        "indirect_component": indirect,
        "f_down": f_down,
        "f_up": f_up,
        "rho_avg": rho_avg,
        "rep_rows": float(rep_rows),
        "rep_cols": float(rep_cols),
        "room_index_k": room_index,
        "uf_clamped": clamped,
    }


# ---------------------------------------------------------------------------
# Point-by-point grid calculator
# ---------------------------------------------------------------------------


def lighting_point_grid(
    *,
    length_m: float | None = None,
    width_m: float | None = None,
    ceiling_height_m: float | None = None,
    working_plane_height_m: float | None = None,
    luminaire: Any = None,
    luminaire_id: Any = None,
    rows: Any = None,
    cols: Any = None,
    positions: Any = None,
    maintenance_factor: float = 0.8,
    reflectance_set: str | None = "70/50/20",
    rho_ceiling: float | None = None,
    rho_wall: float | None = None,
    rho_floor: float | None = None,
    grid_nx: Any = None,
    grid_ny: Any = None,
    include_indirect: bool = True,
    target_lux: float | None = None,
    u0_target: float | None = None,
    shr_max: float | None = None,
    wall_margin_m: float = 0.5,
) -> CalculationResult:
    """Point-by-point illuminance grid for a room and luminaire layout.

    The layout is given either as ``rows`` x ``cols`` (regular grid,
    wall offset = half spacing) or as explicit ``positions``
    (list of ``[x_m, y_m]``). Returns grid statistics (average, min,
    max, uniformity U0 = Emin/Eavg, U1 = Emin/Emax), the full lux
    grid, and design checks against optional targets. Statistics are
    assessed over the calculation area inset by ``wall_margin_m``
    (default 0.5 m, EN 12464-1 task-area practice; 0 = full plane).
    """
    length, width, ceiling, workplane, hm = _validate_room(
        length_m, width_m, ceiling_height_m, working_plane_height_m
    )
    lum = resolve_luminaire(luminaire, luminaire_id)
    mf = require_pf("maintenance_factor", maintenance_factor)
    rc, rw, rf, refl_label = parse_reflectances(
        reflectance_set, rho_ceiling, rho_wall, rho_floor
    )

    pos, rows_v, cols_v = _resolve_positions(
        positions, rows, cols, length, width
    )
    n_luminaires = len(pos)

    nx = (
        require_int_at_least("grid_nx", grid_nx, 2)
        if grid_nx is not None
        else default_grid_counts(length, width)[0]
    )
    ny = (
        require_int_at_least("grid_ny", grid_ny, 2)
        if grid_ny is not None
        else default_grid_counts(length, width)[1]
    )
    if nx > 101 or ny > 101:
        raise ValidationError("grid_nx", "grid counts must be <= 101 per axis")

    target = (
        require_positive("target_lux", target_lux)
        if target_lux is not None
        else None
    )
    u0_goal = (
        require_range("u0_target", u0_target, 0, 1, min_inclusive=False)
        if u0_target is not None
        else None
    )
    shr_limit = (
        require_positive("shr_max", shr_max) if shr_max is not None else lum.shr_max
    )

    margin = _validate_wall_margin(wall_margin_m, length, width)
    area = length * width
    xs, ys = grid_axes(length, width, nx, ny, margin)
    direct_grid = _grid_direct(lum, pos, xs, ys, hm, mf)
    e_avg_direct, _, _ = _grid_stats(direct_grid)

    uf_info = photometric_uf(
        lum,
        length_m=length,
        width_m=width,
        mounting_height_m=hm,
        rho_ceiling=rc,
        rho_wall=rw,
        rho_floor=rf,
    )
    e_indirect = 0.0
    if include_indirect:
        e_indirect = (
            n_luminaires * lum.lumens * uf_info["indirect_component"] * mf / area
        )
    grid = [[v + e_indirect for v in row] for row in direct_grid]
    e_avg, e_min, e_max = _grid_stats(grid)
    u0 = e_min / e_avg if e_avg > 0 else 0.0
    u1 = e_min / e_max if e_max > 0 else 0.0

    spacing_x = length / cols_v if cols_v else 0.0
    spacing_y = width / rows_v if rows_v else 0.0
    shr_x = spacing_x / hm if cols_v else 0.0
    shr_y = spacing_y / hm if rows_v else 0.0

    total_power = n_luminaires * lum.watts
    lpd = total_power / area

    warnings: list[str] = []
    warning_codes: list[str] = []
    steps: list[str] = []
    ok = True

    steps.append(
        f"hm = ceiling − working plane = {ceiling:g} − {workplane:g} = {hm:g} m; "
        f"area A = {length:g} × {width:g} = {area:g} m²"
    )
    steps.append(
        f"Luminaire: {lum.name_en} — Φ = {lum.lumens:g} lm, {lum.watts:g} W, "
        f"I(0°) = {lum.intensity_cd(0):.1f} cd"
    )
    steps.append(
        "Point illuminance: E = Σ I(θ)·cos³θ / hm² × MF "
        f"(MF = {mf:g}), evaluated on a {nx}×{ny} cell-centre grid over "
        f"the calculation area (wall margin {margin:g} m)"
    )
    steps.append(
        f"Direct component: Eavg,direct = {e_avg_direct:.1f} lux; "
        f"photometric UF = {uf_info['uf']:.3f} "
        f"(direct ratio {uf_info['direct_ratio']:.3f} + interreflected "
        f"{uf_info['indirect_component']:.3f}, reflectances {refl_label})"
    )
    if include_indirect:
        steps.append(
            f"Interreflected component (uniform): E_ind = N·Φ·IRC·MF/A = "
            f"{n_luminaires} × {lum.lumens:g} × "
            f"{uf_info['indirect_component']:.3f} × {mf:g} / {area:g} = "
            f"{e_indirect:.1f} lux"
        )
    else:
        steps.append("Interreflected component excluded (direct only).")
    steps.append(
        f"Grid results: Eavg = {e_avg:.1f} lux, Emin = {e_min:.1f} lux, "
        f"Emax = {e_max:.1f} lux"
    )
    steps.append(
        f"Uniformity: U0 = Emin/Eavg = {u0:.3f}; U1 = Emin/Emax = {u1:.3f}"
    )
    if cols_v:
        steps.append(
            f"Spacing: x = {spacing_x:.3f} m (SHR {shr_x:.3f}), "
            f"y = {spacing_y:.3f} m (SHR {shr_y:.3f}); luminaire SHRmax "
            f"guidance = {shr_limit:g}"
        )
    steps.append(
        f"Total power = {n_luminaires} × {lum.watts:g} W = {total_power:g} W; "
        f"LPD = {lpd:.2f} W/m²"
    )

    if target is not None:
        if e_avg + _EPS < target:
            ok = False
            add_warning(
                warnings, warning_codes, "warn_below_target_lux",
                f"Average illuminance {e_avg:.1f} lux is below the target "
                f"{target:g} lux — add luminaires or choose a higher-output "
                "luminaire."
            )
        else:
            steps.append(
                f"Target check: Eavg {e_avg:.1f} lux ≥ target {target:g} lux ✓"
            )
    if u0_goal is not None:
        if u0 + _EPS < u0_goal:
            ok = False
            add_warning(
                warnings, warning_codes, "warn_u0_below_target",
                f"Uniformity U0 = {u0:.3f} is below the target {u0_goal:g} — "
                "reduce spacing (more luminaires) or use a wider "
                "distribution."
            )
        else:
            steps.append(
                f"Uniformity check: U0 {u0:.3f} ≥ target {u0_goal:g} ✓"
            )
    if cols_v and (shr_x > shr_limit or shr_y > shr_limit):
        ok = False
        add_warning(
            warnings, warning_codes, "warn_spacing",
            f"Spacing-to-height ratio exceeds the luminaire guidance "
            f"{shr_limit:g} (x: {shr_x:.3f}, y: {shr_y:.3f}) — uniformity "
            "may suffer; add luminaires or reduce spacing."
        )
    if not include_indirect:
        add_warning(
            warnings, warning_codes, "warn_direct_only",
            "Direct component only: interreflected light is excluded, so "
            "values are conservative (real illuminance will be higher, "
            "especially near walls)."
        )
    if uf_info["uf_clamped"]:
        add_warning(
            warnings, warning_codes, "warn_uf_clamped",
            "Photometric UF exceeded 0.98 and was clamped — check the "
            "reflectance inputs."
        )
    if mf < 0.6 or mf > 0.9:
        add_warning(
            warnings, warning_codes, "warn_mf",
            f"Maintenance factor {mf:g} is outside the usual guidance "
            "range 0.6–0.9 — confirm the maintenance regime behind it."
        )
    if lum.verification_status == "typical_photometry":
        add_warning(warnings, warning_codes, "warn_photometry_typical",
                    PHOTOMETRY_DISCLAIMER)
    elif lum.verification_status == "manufacturer_file":
        add_warning(warnings, warning_codes, "warn_manufacturer_file",
                    MANUFACTURER_FILE_NOTE)

    assumptions = [
        "Point-by-point direct illuminance from rotationally symmetric photometry I(θ); luminaires treated as point sources at the ceiling plane.",
        "Interreflected light is added as a uniform component from the split-flux (flux-balance) UF breakdown; detailed design should use full photometric simulation (e.g. DIALux) with manufacturer files.",
        f"Surface reflectances {refl_label} (ceiling/wall/floor); maintenance factor MF = {mf:g}.",
        f"Statistics cover the calculation area inset {margin:g} m from the walls (EN 12464-1 task-area practice); wall-adjacent points will read lower — verify critical points in detailed design.",
        "Glare (UGR), colour rendering and daylight are not assessed by this calculation.",
    ]

    values: dict[str, Any] = {
        "e_avg_lux": e_avg,
        "e_min_lux": e_min,
        "e_max_lux": e_max,
        "u0": u0,
        "u1": u1,
        "e_avg_direct_lux": e_avg_direct,
        "e_indirect_lux": e_indirect,
        "uf_photometric": uf_info["uf"],
        "direct_ratio": uf_info["direct_ratio"],
        "indirect_component": uf_info["indirect_component"],
        "room_index_k": uf_info["room_index_k"],
        "n_luminaires": n_luminaires,
        "rows": rows_v,
        "cols": cols_v,
        "spacing_x_m": spacing_x,
        "spacing_y_m": spacing_y,
        "shr_x": shr_x,
        "shr_y": shr_y,
        "total_power_w": total_power,
        "lpd_w_per_m2": lpd,
        "area_m2": area,
        "mounting_height_m": hm,
        "wall_margin_m": margin,
        "grid_nx": nx,
        "grid_ny": ny,
        "grid_lux": grid,
        "grid_x_m": xs,
        "grid_y_m": ys,
        "positions": [[x, y] for x, y in pos],
    }

    return CalculationResult(
        calculator="lighting_point_grid",
        inputs={
            "length_m": length,
            "width_m": width,
            "ceiling_height_m": ceiling,
            "working_plane_height_m": workplane,
            "luminaire_id": lum.id,
            "luminaire": lum.to_dict(),
            "rows": rows_v,
            "cols": cols_v,
            "positions": [[x, y] for x, y in pos],
            "maintenance_factor": mf,
            "reflectance_set": refl_label,
            "grid_nx": nx,
            "grid_ny": ny,
            "include_indirect": include_indirect,
            "target_lux": target,
            "u0_target": u0_goal,
            "shr_max": shr_limit,
            "wall_margin_m": margin,
        },
        values=values,
        steps=steps,
        assumptions=assumptions,
        warnings=warnings,
        warning_codes=warning_codes,
        references=[
            "Point-by-point (inverse-square + cosine) method — CIE/IES lighting calculation practice",
            "EN 12464-1 (lighting of work places) for illuminance and uniformity requirements — verify applicability and current edition",
            "Manufacturer photometry (IES/LDT) required for detailed design verification",
        ],
        clause_refs=clause_refs_for("lighting_point_grid"),
        ok=ok,
    )


def _resolve_positions(
    positions: Any,
    rows: Any,
    cols: Any,
    length: float,
    width: float,
) -> tuple[list[tuple[float, float]], int, int]:
    if positions is not None:
        if rows is not None or cols is not None:
            raise ValidationError(
                "positions", "give either positions or rows/cols, not both"
            )
        if not isinstance(positions, (list, tuple)) or not positions:
            raise ValidationError(
                "positions", "must be a non-empty list of [x_m, y_m] pairs"
            )
        pos: list[tuple[float, float]] = []
        for idx, entry in enumerate(positions):
            if isinstance(entry, dict):
                x = entry.get("x_m", entry.get("x"))
                y = entry.get("y_m", entry.get("y"))
            elif isinstance(entry, (list, tuple)) and len(entry) == 2:
                x, y = entry
            else:
                raise ValidationError(
                    f"positions[{idx}]", "must be [x_m, y_m] or {x_m, y_m}"
                )
            xf = require_range(f"positions[{idx}].x_m", x, 0, length)
            yf = require_range(f"positions[{idx}].y_m", y, 0, width)
            pos.append((xf, yf))
        return pos, 0, 0
    rows_v = require_int_at_least("rows", rows if rows is not None else 1, 1)
    cols_v = require_int_at_least("cols", cols if cols is not None else 1, 1)
    return layout_positions(length, width, rows_v, cols_v), rows_v, cols_v


# ---------------------------------------------------------------------------
# Layout assistant
# ---------------------------------------------------------------------------


def lighting_layout(
    *,
    length_m: float | None = None,
    width_m: float | None = None,
    ceiling_height_m: float | None = None,
    working_plane_height_m: float | None = None,
    luminaire: Any = None,
    luminaire_id: Any = None,
    space_type: str | None = None,
    target_lux: float | None = None,
    u0_target: float | None = None,
    maintenance_factor: float = 0.8,
    reflectance_set: str | None = "70/50/20",
    rho_ceiling: float | None = None,
    rho_wall: float | None = None,
    rho_floor: float | None = None,
    shr_max: float | None = None,
    max_luminaires: Any = 200,
    wall_margin_m: float = 0.5,
) -> CalculationResult:
    """Propose a regular luminaire layout meeting lux + uniformity targets.

    Starts from the lumen estimate (photometric UF) and iteratively
    adds a row or column — to the axis with the larger spacing ratio —
    until the point-by-point grid meets the average-illuminance target,
    the uniformity target and the spacing guidance, or the luminaire
    cap / iteration limit is reached (reported as a failed check).
    """
    length, width, ceiling, workplane, hm = _validate_room(
        length_m, width_m, ceiling_height_m, working_plane_height_m
    )
    lum = resolve_luminaire(luminaire, luminaire_id)
    mf = require_pf("maintenance_factor", maintenance_factor)
    rc, rw, rf, refl_label = parse_reflectances(
        reflectance_set, rho_ceiling, rho_wall, rho_floor
    )
    max_n = require_int_at_least("max_luminaires", max_luminaires, 1)

    space = None
    if space_type is not None:
        space = require_choice("space_type", space_type, SPACE_TYPES.keys())
    if target_lux is not None:
        target = require_positive("target_lux", target_lux)
    elif space is not None:
        target = float(SPACE_TYPES[space]["target_lux"])
    else:
        raise ValidationError(
            "target_lux", "is required (or choose a space_type)"
        )
    if u0_target is not None:
        u0_goal = require_range("u0_target", u0_target, 0, 1, min_inclusive=False)
    elif space is not None:
        u0_goal = float(SPACE_TYPES[space]["u0_target"])
    else:
        u0_goal = 0.6
    shr_limit = (
        require_positive("shr_max", shr_max) if shr_max is not None else lum.shr_max
    )

    area = length * width
    uf_info = photometric_uf(
        lum,
        length_m=length,
        width_m=width,
        mounting_height_m=hm,
        rho_ceiling=rc,
        rho_wall=rw,
        rho_floor=rf,
    )
    uf = uf_info["uf"]
    margin = _validate_wall_margin(wall_margin_m, length, width)
    n_exact = target * area / (lum.lumens * uf * mf)
    n_start = max(1, int(math.ceil(n_exact - _EPS)))
    cols = max(1, int(math.ceil(math.sqrt(n_start * length / width))))
    rows = max(1, int(math.ceil(n_start / cols)))
    # The luminaire cap is a hard constraint: shrink the start grid to fit.
    while rows * cols > max_n:
        if cols >= rows and cols > 1:
            cols -= 1
        elif rows > 1:
            rows -= 1
        else:
            break

    nx, ny = default_grid_counts(length, width)
    iter_nx, iter_ny = min(nx, _LAYOUT_GRID_CAP), min(ny, _LAYOUT_GRID_CAP)
    iter_xs, iter_ys = grid_axes(length, width, iter_nx, iter_ny, margin)

    def evaluate(r: int, c: int, xs: list[float], ys: list[float]):
        pos = layout_positions(length, width, r, c)
        direct = _grid_direct(lum, pos, xs, ys, hm, mf)
        e_ind = (
            len(pos) * lum.lumens * uf_info["indirect_component"] * mf / area
        )
        grid = [[v + e_ind for v in row] for row in direct]
        e_avg, e_min, e_max = _grid_stats(grid)
        u0 = e_min / e_avg if e_avg > 0 else 0.0
        shr_x = (length / c) / hm
        shr_y = (width / r) / hm
        passed = (
            e_avg + _EPS >= target
            and u0 + _EPS >= u0_goal
            and shr_x <= shr_limit + _EPS
            and shr_y <= shr_limit + _EPS
        )
        return grid, e_avg, e_min, e_max, u0, shr_x, shr_y, passed

    iterations = 0
    while True:
        _g, e_avg, e_min, e_max, u0, shr_x, shr_y, passed = evaluate(
            rows, cols, iter_xs, iter_ys
        )
        if passed or iterations >= _MAX_LAYOUT_ITERATIONS:
            break
        # Add to the axis with the larger spacing ratio (ties -> cols),
        # respecting the luminaire cap; stop when neither axis fits.
        if shr_x >= shr_y:
            if rows * (cols + 1) <= max_n:
                cols += 1
            elif (rows + 1) * cols <= max_n:
                rows += 1
            else:
                break
        else:
            if (rows + 1) * cols <= max_n:
                rows += 1
            elif rows * (cols + 1) <= max_n:
                cols += 1
            else:
                break
        iterations += 1

    # Final evaluation on the full default grid.
    xs, ys = grid_axes(length, width, nx, ny, margin)
    grid, e_avg, e_min, e_max, u0, shr_x, shr_y, passed = evaluate(
        rows, cols, xs, ys
    )
    u1 = e_min / e_max if e_max > 0 else 0.0
    n_installed = rows * cols
    spacing_x = length / cols
    spacing_y = width / rows
    e_indirect = (
        n_installed * lum.lumens * uf_info["indirect_component"] * mf / area
    )
    total_power = n_installed * lum.watts
    lpd = total_power / area

    warnings: list[str] = []
    warning_codes: list[str] = []
    steps: list[str] = []
    steps.append(
        f"hm = {ceiling:g} − {workplane:g} = {hm:g} m; A = {area:g} m²; "
        f"K = {uf_info['room_index_k']:.3f}"
    )
    steps.append(
        f"Photometric UF = {uf:.3f} (direct ratio "
        f"{uf_info['direct_ratio']:.3f} + interreflected "
        f"{uf_info['indirect_component']:.3f}, reflectances {refl_label})"
    )
    if space is not None:
        steps.append(
            f"Space type '{space}': target {target:g} lux, U0 ≥ {u0_goal:g} "
            "(EN 12464-1 guidance, metadata level)"
        )
    steps.append(
        f"Lumen estimate: N = E·A/(Φ·UF·MF) = {target:g} × {area:g} / "
        f"({lum.lumens:g} × {uf:.3f} × {mf:g}) = {n_exact:.2f} → start "
        f"{n_start} luminaires"
    )
    steps.append(
        f"Layout search: {iterations} adjustment(s) → {cols} cols × "
        f"{rows} rows = {n_installed} luminaires; spacing "
        f"{spacing_x:.2f} × {spacing_y:.2f} m (SHR {shr_x:.2f}/{shr_y:.2f}, "
        f"max {shr_limit:g}); wall offsets {spacing_x / 2:.2f} / "
        f"{spacing_y / 2:.2f} m"
    )
    steps.append(
        f"Verified on {nx}×{ny} grid: Eavg = {e_avg:.1f} lux "
        f"(target {target:g}), Emin = {e_min:.1f}, Emax = {e_max:.1f}, "
        f"U0 = {u0:.3f} (target {u0_goal:g})"
    )
    steps.append(
        f"Total power = {total_power:g} W; LPD = {lpd:.2f} W/m²"
    )

    if not passed:
        add_warning(
            warnings, warning_codes, "warn_layout_not_converged",
            "The layout search did not reach all targets within the "
            "luminaire cap — see the specific shortfalls below.")
        if e_avg + _EPS < target:
            add_warning(
                warnings, warning_codes, "warn_below_target_lux",
                f"Layout reaches only {e_avg:.1f} lux average vs target "
                f"{target:g} lux within the {max_n}-luminaire cap — choose "
                "a higher-output luminaire."
            )
        if u0 + _EPS < u0_goal:
            add_warning(
                warnings, warning_codes, "warn_u0_below_target",
                f"Uniformity U0 = {u0:.3f} remains below {u0_goal:g} — "
                "consider a wider distribution, lower mounting height "
                "ratio, or a higher luminaire count."
            )
        if shr_x > shr_limit or shr_y > shr_limit:
            add_warning(
                warnings, warning_codes, "warn_spacing",
                f"Spacing-to-height ratio exceeds {shr_limit:g} "
                f"(x: {shr_x:.3f}, y: {shr_y:.3f}) at the luminaire cap."
            )
    if space is not None:
        add_warning(warnings, warning_codes, "warn_space_guidance",
                    SPACE_TYPE_DISCLAIMER)
    if lum.verification_status == "typical_photometry":
        add_warning(warnings, warning_codes, "warn_photometry_typical",
                    PHOTOMETRY_DISCLAIMER)
    elif lum.verification_status == "manufacturer_file":
        add_warning(warnings, warning_codes, "warn_manufacturer_file",
                    MANUFACTURER_FILE_NOTE)
    if mf < 0.6 or mf > 0.9:
        add_warning(
            warnings, warning_codes, "warn_mf",
            f"Maintenance factor {mf:g} is outside the usual guidance "
            "range 0.6–0.9 — confirm the maintenance regime behind it."
        )

    assumptions = [
        "Regular grid layout with wall offset = half spacing; luminaires ceiling-mounted at hm above the workplane.",
        "Layout verified with the point-by-point grid including the uniform interreflected component (split-flux UF breakdown).",
        f"Reflectances {refl_label} (ceiling/wall/floor); maintenance factor MF = {mf:g}.",
        f"Uniformity is assessed over the calculation area inset {margin:g} m from the walls (EN 12464-1 task-area practice); wall-adjacent points will read lower.",
        "Glare (UGR), daylight and controls are not assessed; verify in detailed photometric design.",
    ]

    values: dict[str, Any] = {
        "rows": rows,
        "cols": cols,
        "n_installed": n_installed,
        "n_exact": n_exact,
        "iterations": iterations,
        "spacing_x_m": spacing_x,
        "spacing_y_m": spacing_y,
        "wall_offset_x_m": spacing_x / 2.0,
        "wall_offset_y_m": spacing_y / 2.0,
        "shr_x": shr_x,
        "shr_y": shr_y,
        "e_avg_lux": e_avg,
        "e_min_lux": e_min,
        "e_max_lux": e_max,
        "u0": u0,
        "u1": u1,
        "e_indirect_lux": e_indirect,
        "uf_photometric": uf,
        "direct_ratio": uf_info["direct_ratio"],
        "indirect_component": uf_info["indirect_component"],
        "room_index_k": uf_info["room_index_k"],
        "total_power_w": total_power,
        "lpd_w_per_m2": lpd,
        "area_m2": area,
        "mounting_height_m": hm,
        "wall_margin_m": margin,
        "grid_nx": nx,
        "grid_ny": ny,
        "grid_lux": grid,
        "grid_x_m": xs,
        "grid_y_m": ys,
        "positions": [
            [x, y] for x, y in layout_positions(length, width, rows, cols)
        ],
    }

    return CalculationResult(
        calculator="lighting_layout",
        inputs={
            "length_m": length,
            "width_m": width,
            "ceiling_height_m": ceiling,
            "working_plane_height_m": workplane,
            "luminaire_id": lum.id,
            "luminaire": lum.to_dict(),
            "space_type": space,
            "target_lux": target,
            "u0_target": u0_goal,
            "maintenance_factor": mf,
            "reflectance_set": refl_label,
            "shr_max": shr_limit,
            "max_luminaires": max_n,
            "wall_margin_m": margin,
        },
        values=values,
        steps=steps,
        assumptions=assumptions,
        warnings=warnings,
        warning_codes=warning_codes,
        references=[
            "Lumen method with photometric utilisation factor (split-flux) + point-by-point verification",
            "EN 12464-1 (lighting of work places) for illuminance and uniformity requirements — verify applicability and current edition",
            "Manufacturer photometry (IES/LDT) required for detailed design verification",
        ],
        clause_refs=clause_refs_for("lighting_layout"),
        ok=passed,
    )


# ---------------------------------------------------------------------------
# Emergency lighting checker (guidance level)
# ---------------------------------------------------------------------------


def _route_centre_line_stats(
    luminaire: Luminaire,
    route_length_m: float,
    mounting_height_m: float,
    spacing_m: float,
    maintenance_factor: float,
) -> tuple[float, float, int, list[float]]:
    """(Emin, Emax, n_luminaires, sample_xs) along the route centre line.

    Luminaires sit on the centre line at (i+0.5)*spacing; illuminance is
    sampled every 0.25 m at floor level, direct component only
    (conservative for emergency design).
    """
    n = max(1, int(math.ceil(route_length_m / spacing_m - _EPS)))
    positions = [((i + 0.5) * spacing_m, 0.0) for i in range(n)]
    samples = max(9, int(route_length_m / 0.25) + 1)
    xs = [route_length_m * i / (samples - 1) for i in range(samples)]
    values = [
        point_illuminance_direct(
            luminaire, positions, x, 0.0, mounting_height_m, maintenance_factor
        )
        for x in xs
    ]
    return min(values), max(values), n, xs


def _max_spacing_for_min_lux(
    luminaire: Luminaire,
    mounting_height_m: float,
    min_lux: float,
    maintenance_factor: float,
) -> float:
    """Largest spacing (0.1 m steps, 0.5..30 m) keeping centre-line Emin >= min_lux.

    Evaluated on a long reference route (60 m) so end effects do not
    dominate; returns 0.0 when even 0.5 m spacing cannot reach min_lux.
    """
    best = 0.0
    spacing = 0.5
    while spacing <= 30.0 + _EPS:
        e_min, _e_max, _n, _xs = _route_centre_line_stats(
            luminaire, 60.0, mounting_height_m, spacing, maintenance_factor
        )
        if e_min + _EPS >= min_lux:
            best = spacing
        spacing = round(spacing + 0.1, 10)
    return best


def emergency_lighting_check(
    *,
    route_length_m: float | None = None,
    route_width_m: float | None = None,
    mounting_height_m: float | None = None,
    spacing_m: float | None = None,
    luminaire: Any = None,
    luminaire_id: Any = None,
    duration_h: float = 1.0,
    min_lux: float = 1.0,
    max_min_ratio: float = 40.0,
    maintenance_factor: float = 1.0,
    battery_voltage_v: float = 3.6,
    driver_efficiency: float = 0.85,
    aging_factor: float = 0.8,
) -> CalculationResult:
    """Escape-route emergency-lighting check (guidance level, EN 1838).

    Luminaires are placed along the route centre line at ``spacing_m``;
    illuminance is evaluated at floor level on the centre line (direct
    component only). Checks: Emin >= ``min_lux`` and Emax/Emin <=
    ``max_min_ratio``. Also estimates the maximum spacing that still
    meets ``min_lux`` and the battery energy per luminaire for the
    rated duration.
    """
    route_length = require_positive("route_length_m", route_length_m)
    route_width = require_positive("route_width_m", route_width_m)
    hm = require_positive("mounting_height_m", mounting_height_m)
    spacing = require_positive("spacing_m", spacing_m)
    lum = resolve_luminaire(
        luminaire,
        luminaire_id
        if (luminaire_id is not None or luminaire is not None)
        else "led_emergency_3w",
    )
    duration = require_choice(
        "duration_h", float(duration_h), [float(d) for d in EMERGENCY_DURATIONS_H]
    )
    min_lux_v = require_positive("min_lux", min_lux)
    ratio_limit = require_positive("max_min_ratio", max_min_ratio)
    mf = require_pf("maintenance_factor", maintenance_factor)
    batt_v = require_positive("battery_voltage_v", battery_voltage_v)
    eff = require_pf("driver_efficiency", driver_efficiency)
    aging = require_pf("aging_factor", aging_factor)

    e_min, e_max, n_luminaires, _xs = _route_centre_line_stats(
        lum, route_length, hm, spacing, mf
    )
    ratio = e_max / e_min if e_min > 0 else float("inf")
    max_spacing = _max_spacing_for_min_lux(lum, hm, min_lux_v, mf)

    battery_wh = lum.watts * duration / (eff * aging)
    battery_ah = battery_wh / batt_v
    total_power = n_luminaires * lum.watts

    ok = e_min + _EPS >= min_lux_v and ratio <= ratio_limit + _EPS
    warnings: list[str] = []
    warning_codes: list[str] = []
    steps: list[str] = []
    steps.append(
        f"Route {route_length:g} m × {route_width:g} m; luminaires on the "
        f"centre line at {hm:g} m above floor, spacing {spacing:g} m → "
        f"{n_luminaires} luminaires"
    )
    steps.append(
        f"Centre-line illuminance at floor (direct only, MF = {mf:g}): "
        f"Emin = {e_min:.2f} lux, Emax = {e_max:.2f} lux"
    )
    steps.append(
        f"Checks: Emin ≥ {min_lux_v:g} lux → "
        f"{'✓' if e_min + _EPS >= min_lux_v else '✗'}; "
        f"Emax/Emin = {ratio:.1f} ≤ {ratio_limit:g} → "
        f"{'✓' if ratio <= ratio_limit + _EPS else '✗'}"
    )
    if max_spacing > 0:
        steps.append(
            f"Maximum spacing for {min_lux_v:g} lux at {hm:g} m mounting "
            f"height ≈ {max_spacing:.1f} m (long-route estimate)"
        )
    steps.append(
        f"Battery per luminaire: {lum.watts:g} W × {duration:g} h / "
        f"(η {eff:g} × aging {aging:g}) = {battery_wh:.1f} Wh ≈ "
        f"{battery_ah:.2f} Ah at {batt_v:g} V"
    )

    if e_min + _EPS < min_lux_v:
        add_warning(
            warnings, warning_codes, "warn_emergency_min_lux",
            f"Centre-line minimum {e_min:.2f} lux is below the "
            f"{min_lux_v:g} lux escape-route guidance — reduce spacing "
            f"(max ≈ {max_spacing:.1f} m at this height) or use a "
            "higher-output emergency luminaire."
        )
    if ratio > ratio_limit + _EPS:
        add_warning(
            warnings, warning_codes, "warn_emergency_ratio",
            f"Max:min ratio {ratio:.1f}:1 exceeds the {ratio_limit:g}:1 "
            "guidance — closer spacing evens out the route illuminance."
        )
    if spacing > max_spacing > 0:
        add_warning(
            warnings, warning_codes, "warn_emergency_spacing",
            f"Spacing {spacing:g} m exceeds the estimated maximum "
            f"{max_spacing:.1f} m for {min_lux_v:g} lux at {hm:g} m."
        )
    if route_width > 2.0:
        add_warning(
            warnings, warning_codes, "warn_emergency_wide_route",
            "Route wider than 2 m: EN 1838 also addresses the central "
            "band (half the route width) and anti-panic/open-area "
            "lighting — verify the full route cross-section in detailed "
            "design."
        )
    add_warning(warnings, warning_codes, "warn_emergency_guidance",
                EMERGENCY_DISCLAIMER)
    if lum.verification_status == "typical_photometry":
        add_warning(warnings, warning_codes, "warn_photometry_typical",
                    PHOTOMETRY_DISCLAIMER)
    elif lum.verification_status == "manufacturer_file":
        add_warning(warnings, warning_codes, "warn_manufacturer_file",
                    MANUFACTURER_FILE_NOTE)

    assumptions = [
        "Direct component only (interreflection excluded) — conservative for emergency design.",
        "Luminaire lumens are the emergency-mode output maintained at the end of the rated duration; confirm from the manufacturer datasheet.",
        "Centre-line evaluation at floor level; luminaires assumed on the route centre line at uniform spacing.",
        f"Battery estimate: driver efficiency {eff:g}, aging/usable-capacity factor {aging:g}, nominal {batt_v:g} V — size the actual battery per the luminaire manufacturer data.",
        "Escape-route geometry, exit signage, glare limits and changeover/testing requirements must be verified against the governing fire/building code and a risk assessment.",
    ]

    values: dict[str, Any] = {
        "e_min_lux": e_min,
        "e_max_lux": e_max,
        "ratio_max_min": ratio if math.isfinite(ratio) else 999.0,
        "n_luminaires": n_luminaires,
        "max_spacing_m": max_spacing,
        "battery_wh": battery_wh,
        "battery_ah": battery_ah,
        "total_power_w": total_power,
        "duration_h": duration,
    }

    return CalculationResult(
        calculator="emergency_lighting",
        inputs={
            "route_length_m": route_length,
            "route_width_m": route_width,
            "mounting_height_m": hm,
            "spacing_m": spacing,
            "luminaire_id": lum.id,
            "luminaire": lum.to_dict(),
            "duration_h": duration,
            "min_lux": min_lux_v,
            "max_min_ratio": ratio_limit,
            "maintenance_factor": mf,
            "battery_voltage_v": batt_v,
            "driver_efficiency": eff,
            "aging_factor": aging,
        },
        values=values,
        steps=steps,
        assumptions=assumptions,
        warnings=warnings,
        warning_codes=warning_codes,
        references=[
            "EN 1838 (emergency lighting applications) — escape-route illuminance, uniformity and duration guidance; verify current edition",
            "EN 12464-1 for normal-lighting design of the same spaces",
            "Manufacturer emergency-luminaire data (maintained output, battery) required for detailed design",
        ],
        clause_refs=clause_refs_for("emergency_lighting"),
        ok=ok,
    )
