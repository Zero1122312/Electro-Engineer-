"""Lighting Studio Pro (Phase 16): room geometry + lighting advisor.

``room_geometry`` turns a traced room polygon into the numbers the
lighting design needs: floor area, perimeter, per-wall lengths,
bounding-box dimensions, centroid and the room index
K = A / (hm * (L + W)).

``lighting_advisor`` answers Mohamed's question — "we pick the
luminaire, it studies the lighting and tells us: fine, or add
another luminaire, or change the luminaire type, or any solution":
it evaluates a chosen luminaire + layout with the lumen method
(photometric UF) and the point-by-point grid, checks Eavg / U0 /
UGR / Ra against EN 12464-1 guidance for the space type, and for
every shortfall computes a concrete fix by actually running the
candidate layout/model through the same engine (add units, remove
units, closer spacing, swap to a named alternative) and reporting
the resulting numbers. Nothing is guessed.

Non-rectangular rooms: the layout grid spans the polygon bounding
box; luminaire positions and grid points outside the polygon are
excluded, and the polygon area replaces L*W in flux averages.
This is a documented approximation for traced rooms.
"""

from __future__ import annotations

import math
from typing import Any

from .clause_links import clause_refs_for
from .lighting_design import (
    SPACE_TYPES,
    SPACE_TYPE_DISCLAIMER,
    _grid_direct,
    _grid_stats,
    _validate_room,
    default_grid_counts,
    grid_axes,
    layout_positions,
    parse_reflectances,
    photometric_uf,
)
from .luminaires import (
    MANUFACTURER_FILE_NOTE,
    PHOTOMETRY_DISCLAIMER,
    Luminaire,
    resolve_luminaire,
)
from .photometry import ugr_calculation
from .result import CalculationResult, add_warning
from .validation import (
    ValidationError,
    require_choice,
    require_non_negative,
    require_number,
    require_pf,
    require_positive,
    require_range,
)

_EPS = 1e-9
_MAX_FIX_ITERATIONS = 40
_MAX_LUMINAIRES = 400
_OVERLIT_FACTOR = 1.3
_EFFICACY_GAIN = 1.15


# ---------------------------------------------------------------------------
# Polygon helpers
# ---------------------------------------------------------------------------


def _parse_points(raw: Any, field: str = "points") -> list[tuple[float, float]]:
    if not isinstance(raw, (list, tuple)) or len(raw) < 3:
        raise ValidationError(field, "a room polygon needs at least 3 points")
    pts: list[tuple[float, float]] = []
    for i, entry in enumerate(raw):
        if isinstance(entry, dict):
            x, y = entry.get("x_m", entry.get("x")), entry.get("y_m", entry.get("y"))
        else:
            try:
                x, y = entry[0], entry[1]
            except Exception:
                raise ValidationError(f"{field}[{i}]", "must be [x, y]") from None
        pts.append((
            require_number(f"{field}[{i}].x_m", x),
            require_number(f"{field}[{i}].y_m", y),
        ))
    # Drop a repeated closing vertex.
    if len(pts) > 3 and pts[0] == pts[-1]:
        pts = pts[:-1]
    return pts


def _polygon_area2(pts: list[tuple[float, float]]) -> float:
    total = 0.0
    for i in range(len(pts)):
        x1, y1 = pts[i]
        x2, y2 = pts[(i + 1) % len(pts)]
        total += x1 * y2 - x2 * y1
    return total


def _seg_cross(a, b, c, d) -> bool:
    """Proper crossing of segments ab and cd (shared endpoints excluded)."""
    def orient(p, q, r):
        v = (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0])
        return 0 if abs(v) <= _EPS else (1 if v > 0 else -1)

    o1, o2, o3, o4 = orient(a, b, c), orient(a, b, d), orient(c, d, a), orient(c, d, b)
    return o1 * o2 < 0 and o3 * o4 < 0


def _validate_polygon(pts: list[tuple[float, float]], field: str = "points") -> float:
    """Validate a simple polygon; return its (positive) area."""
    n = len(pts)
    for i in range(n):
        a, b = pts[i], pts[(i + 1) % n]
        if math.hypot(b[0] - a[0], b[1] - a[1]) <= _EPS:
            raise ValidationError(f"{field}[{i}]", "zero-length wall (repeated point)")
    for i in range(n):
        a, b = pts[i], pts[(i + 1) % n]
        for j in range(i + 1, n):
            if j == i or (j + 1) % n == i or (i + 1) % n == j:
                continue  # adjacent edges share a vertex
            c, d = pts[j], pts[(j + 1) % n]
            if _seg_cross(a, b, c, d):
                raise ValidationError(field, f"polygon self-intersects at walls {i + 1}/{j + 1}")
    area = abs(_polygon_area2(pts)) / 2.0
    if area <= 1e-6:
        raise ValidationError(field, "polygon area is zero (collinear points?)")
    return area


def _point_in_polygon(x: float, y: float, pts: list[tuple[float, float]]) -> bool:
    """Even-odd ray casting; boundary points count as inside."""
    n = len(pts)
    for i in range(n):
        ax, ay = pts[i]
        bx, by = pts[(i + 1) % n]
        # On-segment check (collinear + within bounds).
        cross = (x - ax) * (by - ay) - (y - ay) * (bx - ax)
        if abs(cross) <= 1e-9:
            if min(ax, bx) - 1e-9 <= x <= max(ax, bx) + 1e-9 and \
                    min(ay, by) - 1e-9 <= y <= max(ay, by) + 1e-9:
                return True
    inside = False
    for i in range(n):
        ax, ay = pts[i]
        bx, by = pts[(i + 1) % n]
        if (ay > y) != (by > y):
            x_hit = ax + (y - ay) * (bx - ax) / (by - ay)
            if x < x_hit:
                inside = not inside
    return inside


def _polygon_metrics(pts: list[tuple[float, float]]) -> dict[str, Any]:
    area = _validate_polygon(pts)
    walls = []
    perimeter = 0.0
    for i in range(len(pts)):
        a, b = pts[i], pts[(i + 1) % len(pts)]
        length = math.hypot(b[0] - a[0], b[1] - a[1])
        perimeter += length
        walls.append({"index": i + 1, "length_m": length})
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    # Polygon centroid (shoelace-weighted).
    a2 = _polygon_area2(pts)
    cx = cy = 0.0
    for i in range(len(pts)):
        x1, y1 = pts[i]
        x2, y2 = pts[(i + 1) % len(pts)]
        cross = x1 * y2 - x2 * y1
        cx += (x1 + x2) * cross
        cy += (y1 + y2) * cross
    if abs(a2) > _EPS:
        cx /= 3.0 * a2
        cy /= 3.0 * a2
    else:  # pragma: no cover - area validated > 0
        cx, cy = sum(xs) / len(xs), sum(ys) / len(ys)
    return {
        "area_m2": area,
        "perimeter_m": perimeter,
        "walls": walls,
        "bbox_length_m": max(xs) - min(xs),
        "bbox_width_m": max(ys) - min(ys),
        "centroid_x_m": cx,
        "centroid_y_m": cy,
        "vertex_count": len(pts),
    }


# ---------------------------------------------------------------------------
# Room geometry calculator
# ---------------------------------------------------------------------------


def room_geometry(
    *,
    points: Any = None,
    ceiling_height_m: Any = None,
    working_plane_height_m: float = 0.8,
) -> CalculationResult:
    """Geometry of a traced room polygon (area, walls, room index K)."""
    pts = _parse_points(points)
    ceiling = require_positive("ceiling_height_m", ceiling_height_m)
    workplane = require_non_negative("working_plane_height_m", working_plane_height_m)
    if workplane >= ceiling:
        raise ValidationError(
            "working_plane_height_m",
            f"must be below the ceiling height ({ceiling:g} m), got {workplane:g}",
        )
    hm = ceiling - workplane
    m = _polygon_metrics(pts)
    length, width = m["bbox_length_m"], m["bbox_width_m"]
    room_index = m["area_m2"] / (hm * (length + width))
    wall_text = ", ".join(
        f"W{w['index']} {w['length_m']:.2f} m" for w in m["walls"]
    )
    steps = [
        f"Polygon with {m['vertex_count']} corners; walls: {wall_text}.",
        f"Area (shoelace) = {m['area_m2']:.3f} m²; perimeter = {m['perimeter_m']:.3f} m.",
        f"Bounding box {length:.3f} × {width:.3f} m; centroid "
        f"({m['centroid_x_m']:.3f}, {m['centroid_y_m']:.3f}) m.",
        f"hm = {ceiling:g} − {workplane:g} = {hm:g} m; room index "
        f"K = A/(hm·(L+W)) = {m['area_m2']:.3f}/({hm:g} × {length + width:.3f}) "
        f"= {room_index:.4f}.",
    ]
    return CalculationResult(
        calculator="room_geometry",
        inputs={
            "points": [[x, y] for x, y in pts],
            "ceiling_height_m": ceiling,
            "working_plane_height_m": workplane,
        },
        values={
            "area_m2": m["area_m2"],
            "perimeter_m": m["perimeter_m"],
            "bbox_length_m": length,
            "bbox_width_m": width,
            "centroid_x_m": m["centroid_x_m"],
            "centroid_y_m": m["centroid_y_m"],
            "vertex_count": m["vertex_count"],
            "mounting_height_m": hm,
            "room_index_k": room_index,
            "walls": m["walls"],
        },
        steps=steps,
        assumptions=[
            "Room index uses the bounding-box L/W with the true polygon area (rectangular rooms: identical to the classic K).",
            "Wall lengths are centreline lengths between traced corners; wall thickness is not deducted.",
        ],
        warnings=[],
        references=[
            "EN 12464-1 room index / utilisation-factor method (verify current edition)",
        ],
        clause_refs=clause_refs_for("room_geometry"),
        ok=True,
    )


# ---------------------------------------------------------------------------
# Lighting advisor
# ---------------------------------------------------------------------------


def _resolve_alternatives(raw: Any) -> list[Luminaire]:
    if raw is None:
        return []
    if not isinstance(raw, (list, tuple)):
        raise ValidationError("alternatives", "must be a list of luminaires")
    out: list[Luminaire] = []
    for i, entry in enumerate(raw):
        if isinstance(entry, dict) and "id" in entry and len(entry) == 1:
            out.append(resolve_luminaire(None, entry["id"]))
        elif isinstance(entry, str):
            out.append(resolve_luminaire(None, entry))
        else:
            out.append(resolve_luminaire(entry, None))
    return out


def lighting_advisor(
    *,
    length_m: float | None = None,
    width_m: float | None = None,
    points: Any = None,
    ceiling_height_m: float | None = None,
    working_plane_height_m: float = 0.8,
    luminaire: Any = None,
    luminaire_id: Any = None,
    alternatives: Any = None,
    space_type: str | None = None,
    target_lux: float | None = None,
    u0_target: float | None = None,
    ugr_limit: float | None = None,
    ra_min: float | None = None,
    rows: Any = None,
    cols: Any = None,
    maintenance_factor: float = 0.8,
    reflectance_set: str | None = "70/50/20",
    rho_ceiling: float | None = None,
    rho_wall: float | None = None,
    rho_floor: float | None = None,
    operating_hours: float = 2500.0,
    occupancy_factor: float = 1.0,
    daylight_factor: float = 1.0,
) -> CalculationResult:
    """Evaluate a luminaire choice and compute fixes for shortfalls.

    The current design is ``rows`` × ``cols`` when given, else the
    lumen-method starting grid. Every suggested fix is produced by
    running the candidate layout/model through the point-by-point
    grid and the CIE 117 UGR calculation.
    """
    # --- Room -------------------------------------------------------------
    polygon: list[tuple[float, float]] | None = None
    if points is not None:
        polygon = _parse_points(points)
        metrics = _polygon_metrics(polygon)
        area = metrics["area_m2"]
        length, width = metrics["bbox_length_m"], metrics["bbox_width_m"]
        min_x = min(p[0] for p in polygon)
        min_y = min(p[1] for p in polygon)
        # Normalise to the bounding-box origin for layout/grid work.
        polygon = [(x - min_x, y - min_y) for x, y in polygon]
        ceiling = require_positive("ceiling_height_m", ceiling_height_m)
        workplane = require_non_negative("working_plane_height_m", working_plane_height_m)
        if workplane >= ceiling:
            raise ValidationError(
                "working_plane_height_m",
                f"must be below the ceiling height ({ceiling:g} m), got {workplane:g}",
            )
        hm = ceiling - workplane
    else:
        length, width, ceiling, workplane, hm = _validate_room(
            length_m, width_m, ceiling_height_m, working_plane_height_m
        )
        area = length * width

    lum = resolve_luminaire(luminaire, luminaire_id)
    alts = _resolve_alternatives(alternatives)
    mf = require_pf("maintenance_factor", maintenance_factor)
    rc, rw, rf, refl_label = parse_reflectances(
        reflectance_set, rho_ceiling, rho_wall, rho_floor
    )
    hours = require_positive("operating_hours", operating_hours)
    fo = require_range("occupancy_factor", occupancy_factor, 0, 1, min_inclusive=False)
    fd = require_range("daylight_factor", daylight_factor, 0, 1, min_inclusive=False)

    space = None
    if space_type is not None:
        space = require_choice("space_type", space_type, SPACE_TYPES.keys())
    spec = SPACE_TYPES[space] if space else {}
    if target_lux is not None:
        target = require_positive("target_lux", target_lux)
    elif space is not None:
        target = float(spec["target_lux"])
    else:
        raise ValidationError("target_lux", "is required (or choose a space_type)")
    u0_req = (
        require_range("u0_target", u0_target, 0, 1, min_inclusive=False)
        if u0_target is not None
        else float(spec.get("u0_target", 0.6))
    )
    ugr_req = (
        require_positive("ugr_limit", ugr_limit)
        if ugr_limit is not None
        else (float(spec["ugr_limit"]) if space else None)
    )
    ra_req = (
        require_range("ra_min", ra_min, 0, 100)
        if ra_min is not None
        else (float(spec["ra_min"]) if space else None)
    )

    # --- Evaluation core --------------------------------------------------
    nx, ny = default_grid_counts(length, width)
    xs_all, ys_all = grid_axes(length, width, nx, ny, 0.5)
    if polygon is not None:
        grid_pts = [
            (x, y) for y in ys_all for x in xs_all if _point_in_polygon(x, y, polygon)
        ]
        if not grid_pts:
            raise ValidationError("points", "no calculation grid points inside the polygon")
    else:
        grid_pts = [(x, y) for y in ys_all for x in xs_all]

    def evaluate(candidate: Luminaire, r: int, c: int) -> dict[str, Any]:
        uf_info = photometric_uf(
            candidate, length_m=length, width_m=width, mounting_height_m=hm,
            rho_ceiling=rc, rho_wall=rw, rho_floor=rf,
        )
        pos = layout_positions(length, width, r, c)
        if polygon is not None:
            pos = [p for p in pos if _point_in_polygon(p[0], p[1], polygon)]
            if not pos:
                pos = [(length / 2.0, width / 2.0)]
        xs = sorted({p[0] for p in grid_pts})
        ys = sorted({p[1] for p in grid_pts})
        direct = _grid_direct(candidate, pos, xs, ys, hm, mf)
        e_ind = len(pos) * candidate.lumens * uf_info["indirect_component"] * mf / area
        flat = [
            direct[ys.index(y)][xs.index(x)] + e_ind for x, y in grid_pts
        ]
        e_avg = sum(flat) / len(flat)
        e_min, e_max = min(flat), max(flat)
        u0 = e_min / e_avg if e_avg > 0 else 0.0
        ugr = None
        if candidate.luminous_area_m2 > 0:
            ugr_res = ugr_calculation(
                length_m=length, width_m=width, ceiling_height_m=ceiling,
                working_plane_height_m=workplane, luminaire=candidate,
                positions=[list(p) for p in pos],
                maintenance_factor=mf, reflectance_set=refl_label,
            )
            ugr = float(ugr_res.values["ugr_max"])
        power = len(pos) * candidate.watts
        return {
            "luminaire_id": candidate.id,
            "rows": r, "cols": c, "count": len(pos),
            "positions": [[x, y] for x, y in pos],
            "e_avg_lux": e_avg, "e_min_lux": e_min, "e_max_lux": e_max,
            "u0": u0, "ugr": ugr,
            "uf": uf_info["uf"], "room_index_k": uf_info["room_index_k"],
            "total_power_w": power,
            "lpd_w_per_m2": power / area,
            "leni_kwh_m2_year": power * hours * fo * fd / 1000.0 / area,
            "shr_x": (length / c) / hm, "shr_y": (width / r) / hm,
        }

    def lumen_start(candidate: Luminaire) -> tuple[int, int, float]:
        uf_info = photometric_uf(
            candidate, length_m=length, width_m=width, mounting_height_m=hm,
            rho_ceiling=rc, rho_wall=rw, rho_floor=rf,
        )
        n_exact = target * area / (candidate.lumens * uf_info["uf"] * mf)
        n_start = max(1, int(math.ceil(n_exact - _EPS)))
        c = max(1, int(math.ceil(math.sqrt(n_start * length / width))))
        r = max(1, int(math.ceil(n_start / c)))
        return r, c, n_exact

    def grow_until(candidate: Luminaire, r: int, c: int, need_e: bool, need_u0: bool):
        """Add rows/cols (larger spacing ratio first) until targets met."""
        ev = evaluate(candidate, r, c)
        for _ in range(_MAX_FIX_ITERATIONS):
            ok_e = ev["e_avg_lux"] + _EPS >= target
            ok_u = ev["u0"] + _EPS >= u0_req
            if (ok_e or not need_e) and (ok_u or not need_u0):
                break
            if ev["count"] >= _MAX_LUMINAIRES:
                break
            if ev["shr_x"] >= ev["shr_y"]:
                c += 1
            else:
                r += 1
            ev = evaluate(candidate, r, c)
        return ev

    def passes_core(candidate: Luminaire, ev: dict[str, Any]) -> bool:
        """E/U0/UGR/Ra pass (overlit handled separately)."""
        if ev["e_avg_lux"] + _EPS < target or ev["u0"] + _EPS < u0_req:
            return False
        if ugr_req is not None and (ev["ugr"] is None or ev["ugr"] > ugr_req + _EPS):
            return False
        if ra_req is not None and candidate.cri + _EPS < ra_req:
            return False
        return True

    def shrink_while_passing(candidate: Luminaire, ev: dict[str, Any]) -> dict[str, Any]:
        """Remove rows/cols while the design still passes E/U0/UGR/Ra.

        Preferred removal: a column when cols >= rows (and cols > 1),
        else a row; if the preferred removal breaks a core check, try
        the other axis before stopping. Used so a candidate layout is
        not left overlit when a smaller passing layout exists.
        """
        r, c = ev["rows"], ev["cols"]
        for _ in range(_MAX_FIX_ITERATIONS):
            trials: list[tuple[int, int]] = []
            if c >= r and c > 1:
                trials.append((r, c - 1))
            if r > 1:
                trials.append((r - 1, c))
            if c < r and c > 1:
                trials.append((r, c - 1))
            accepted = None
            for tr, tc in trials:
                cand = evaluate(candidate, tr, tc)
                if passes_core(candidate, cand):
                    accepted = cand
                    r, c = tr, tc
                    break
            if accepted is None:
                break
            ev = accepted
        return ev

    def candidate_layout(candidate: Luminaire) -> dict[str, Any]:
        """Lumen start -> grow to pass E/U0 -> shrink while still passing."""
        r0, c0, _ = lumen_start(candidate)
        ev = grow_until(candidate, r0, c0, True, True)
        if passes_core(candidate, ev):
            ev = shrink_while_passing(candidate, ev)
        return ev

    def fix_layout(candidate: Luminaire, r: int, c: int,
                   need_e: bool, need_u0: bool) -> dict[str, Any]:
        """Grow from an existing layout, then shrink while still passing."""
        ev = grow_until(candidate, r, c, need_e, need_u0)
        if passes_core(candidate, ev):
            ev = shrink_while_passing(candidate, ev)
        return ev

    # --- Current design ---------------------------------------------------
    if rows is not None or cols is not None:
        cur_r = int(rows) if rows is not None else 1
        cur_c = int(cols) if cols is not None else 1
        if cur_r < 1 or cur_c < 1:
            raise ValidationError("rows", "rows/cols must be >= 1")
        n_exact = target * area / (lum.lumens * photometric_uf(
            lum, length_m=length, width_m=width, mounting_height_m=hm,
            rho_ceiling=rc, rho_wall=rw, rho_floor=rf)["uf"] * mf)
    else:
        cur_r, cur_c, n_exact = lumen_start(lum)
    cur = evaluate(lum, cur_r, cur_c)

    pass_e = cur["e_avg_lux"] + _EPS >= target
    pass_u0 = cur["u0"] + _EPS >= u0_req
    pass_ugr = ugr_req is None or (cur["ugr"] is not None and cur["ugr"] <= ugr_req + _EPS)
    pass_ra = ra_req is None or lum.cri + _EPS >= ra_req
    overlit = cur["e_avg_lux"] > target * _OVERLIT_FACTOR + _EPS

    findings: list[str] = []
    if not pass_e:
        findings.append("need_more")
    if not pass_u0:
        findings.append("uniformity_fail")
    if not pass_ugr:
        findings.append("glare_fail")
    if not pass_ra:
        findings.append("ra_fail")
    if overlit:
        findings.append("overlit")

    # --- Computed fixes ---------------------------------------------------
    suggestions: list[dict[str, Any]] = []

    def suggestion(kind: str, ev: dict[str, Any], saving_w: float = 0.0):
        suggestions.append({
            "kind": kind,
            "luminaire_id": ev["luminaire_id"],
            "rows": ev["rows"], "cols": ev["cols"], "count": ev["count"],
            "e_avg_lux": ev["e_avg_lux"], "u0": ev["u0"], "ugr": ev["ugr"],
            "total_power_w": ev["total_power_w"], "saving_w": saving_w,
            "leni_kwh_m2_year": ev["leni_kwh_m2_year"],
        })

    def alt_passing(candidate: Luminaire) -> dict[str, Any] | None:
        ev = candidate_layout(candidate)
        if not passes_core(candidate, ev):
            return None
        if ev["e_avg_lux"] > target * _OVERLIT_FACTOR + _EPS:
            return None
        return ev

    if not pass_e:
        suggestion("need_more", fix_layout(lum, cur_r, cur_c, True, True))
    if not pass_u0:
        ev = fix_layout(lum, cur_r, cur_c, False, True)
        if not (passes_core(lum, ev)
                and ev["e_avg_lux"] <= target * _OVERLIT_FACTOR + _EPS):
            for alt in alts:
                alt_ev = alt_passing(alt)
                if alt_ev is not None:
                    ev = alt_ev
                    break
        suggestion("uniformity_fail", ev,
                   cur["total_power_w"] - ev["total_power_w"])
    if overlit:
        ev = shrink_while_passing(lum, cur) if passes_core(lum, cur) else cur
        if ev["count"] < cur["count"]:
            suggestion("overlit", ev, cur["total_power_w"] - ev["total_power_w"])

    if not pass_ugr:
        chosen = None
        best = None
        for alt in alts:
            ev = candidate_layout(alt)
            if best is None or (ev["ugr"] or 999) < (best["ugr"] or 999):
                best = ev
            if passes_core(alt, ev) \
                    and ev["e_avg_lux"] <= target * _OVERLIT_FACTOR + _EPS:
                chosen = ev
                break
        suggestion("glare_fail", chosen or best or cur,
                   cur["total_power_w"] - (chosen or best or cur)["total_power_w"])
    if not pass_ra:
        for alt in alts:
            if alt.cri + _EPS < ra_req:
                continue
            ev = alt_passing(alt)
            if ev is not None:
                suggestion("ra_fail", ev, cur["total_power_w"] - ev["total_power_w"])
                break
    # Efficacy tip: a materially more efficacious alternative that passes.
    for alt in alts:
        if alt.efficacy_lm_per_w >= lum.efficacy_lm_per_w * _EFFICACY_GAIN:
            ev = alt_passing(alt)
            if ev is not None and ev["total_power_w"] < cur["total_power_w"]:
                findings.append("efficacy_tip")
                suggestion("efficacy_tip", ev,
                           cur["total_power_w"] - ev["total_power_w"])
                break

    overall_pass = pass_e and pass_u0 and pass_ugr and pass_ra and not overlit
    verdict = "pass" if overall_pass else findings[0]
    # Reported room index uses the true (polygon) area; the photometric
    # UF itself is evaluated on the bounding-box rectangle (documented
    # approximation for traced non-rectangular rooms).
    room_index_report = area / (hm * (length + width))

    # --- Report -----------------------------------------------------------
    warnings: list[str] = []
    warning_codes: list[str] = []
    steps: list[str] = [
        f"Room {length:g} × {width:g} m (A = {area:.2f} m²), hm = {hm:g} m, "
        f"K = {room_index_report:.3f}; reflectances {refl_label}, MF = {mf:g}.",
        f"Lumen method: N = E·A/(Φ·UF·MF) = {target:g} × {area:.2f} / "
        f"({lum.lumens:g} × {cur['uf']:.3f} × {mf:g}) = {n_exact:.2f}.",
        f"Current design: {cur['cols']} cols × {cur['rows']} rows = "
        f"{cur['count']} × {lum.name_en} ({lum.lumens:g} lm, {lum.watts:g} W).",
        f"Point-by-point: Eavg = {cur['e_avg_lux']:.1f} lx (target {target:g}), "
        f"Emin = {cur['e_min_lux']:.1f}, U0 = {cur['u0']:.3f} (required {u0_req:g})"
        + (f", UGR = {cur['ugr']:.1f} (limit {ugr_req:g})" if cur["ugr"] is not None and ugr_req is not None else "")
        + (f", Ra = {lum.cri:g} (required {ra_req:g})" if ra_req is not None else "")
        + ".",
        f"Power {cur['total_power_w']:g} W, LPD {cur['lpd_w_per_m2']:.2f} W/m², "
        f"simplified LENI {cur['leni_kwh_m2_year']:.2f} kWh/m²·yr "
        f"({hours:g} h, Fo {fo:g}, Fd {fd:g}).",
    ]
    verdict_text = {
        "pass": "PASS — the design meets Eavg, U0, UGR and Ra requirements.",
        "need_more": "NEED MORE — average illuminance is below target; add luminaires (see suggestion).",
        "uniformity_fail": "UNIFORMITY FAIL — U0 is below requirement; closer spacing (see suggestion).",
        "glare_fail": "GLARE FAIL — UGR exceeds the limit; swap to a lower-luminance/shielded model (see suggestion).",
        "ra_fail": "COLOUR RENDERING FAIL — Ra is below requirement; swap model (see suggestion).",
        "overlit": "OVERLIT — average illuminance exceeds 1.3× target; fewer units save energy (see suggestion).",
    }
    steps.append(f"Verdict: {verdict_text[verdict]}")
    for s in suggestions:
        steps.append(
            f"Suggestion [{s['kind']}]: {s['count']} × {s['luminaire_id']} "
            f"({s['cols']}×{s['rows']}) → Eavg {s['e_avg_lux']:.1f} lx, "
            f"U0 {s['u0']:.3f}"
            + (f", UGR {s['ugr']:.1f}" if s["ugr"] is not None else "")
            + f", {s['total_power_w']:g} W"
            + (f" (saves {s['saving_w']:g} W)" if s["saving_w"] > 0 else "")
            + " — computed by re-running the grid + UGR engine on the candidate."
        )
    if not pass_e:
        add_warning(warnings, warning_codes, "warn_advisor_need_more",
                    f"Eavg {cur['e_avg_lux']:.1f} lx is below the {target:g} lx target.")
    if not pass_u0:
        add_warning(warnings, warning_codes, "warn_advisor_uniformity",
                    f"U0 {cur['u0']:.3f} is below the required {u0_req:g}.")
    if not pass_ugr:
        add_warning(warnings, warning_codes, "warn_advisor_glare",
                    f"UGR {cur['ugr']:.1f} exceeds the {ugr_req:g} limit.")
    if not pass_ra:
        add_warning(warnings, warning_codes, "warn_advisor_ra",
                    f"Luminaire Ra {lum.cri:g} is below the required {ra_req:g}.")
    if overlit:
        add_warning(warnings, warning_codes, "warn_advisor_overlit",
                    f"Eavg {cur['e_avg_lux']:.1f} lx exceeds 1.3× the {target:g} lx target.")
    if space is not None:
        add_warning(warnings, warning_codes, "warn_space_guidance", SPACE_TYPE_DISCLAIMER)
    if lum.verification_status == "typical_photometry":
        add_warning(warnings, warning_codes, "warn_photometry_typical", PHOTOMETRY_DISCLAIMER)
    elif lum.verification_status == "published_specs":
        add_warning(
            warnings, warning_codes, "warn_photometry_published_specs",
            "Photometry is an analytic distribution fitted to the "
            "manufacturer's published lumens and beam angle — import "
            "the manufacturer IES/LDT file for certified results.",
        )
    elif lum.verification_status == "manufacturer_file":
        add_warning(warnings, warning_codes, "warn_manufacturer_file", MANUFACTURER_FILE_NOTE)

    values: dict[str, Any] = {
        "e_avg_lux": cur["e_avg_lux"],
        "e_min_lux": cur["e_min_lux"],
        "e_max_lux": cur["e_max_lux"],
        "u0": cur["u0"],
        "ugr": cur["ugr"],
        "target_lux": target,
        "u0_required": u0_req,
        "ugr_limit": ugr_req,
        "ra_required": ra_req,
        "ra_luminaire": lum.cri,
        "e_margin_pct": (cur["e_avg_lux"] / target - 1.0) * 100.0,
        "u0_margin": cur["u0"] - u0_req,
        "ugr_margin": (ugr_req - cur["ugr"]) if (ugr_req is not None and cur["ugr"] is not None) else None,
        "pass_eavg": 1 if pass_e else 0,
        "pass_u0": 1 if pass_u0 else 0,
        "pass_ugr": 1 if pass_ugr else 0,
        "pass_ra": 1 if pass_ra else 0,
        "overall_pass": 1 if overall_pass else 0,
        "rows": cur["rows"], "cols": cur["cols"], "n_installed": cur["count"],
        "n_exact": n_exact,
        "uf_photometric": cur["uf"],
        "room_index_k": room_index_report,
        "area_m2": area,
        "total_power_w": cur["total_power_w"],
        "lpd_w_per_m2": cur["lpd_w_per_m2"],
        "leni_kwh_m2_year": cur["leni_kwh_m2_year"],
        "efficacy_lm_per_w": lum.efficacy_lm_per_w,
        "finding_count": len(findings),
        "suggestion_count": len(suggestions),
    }
    values["verdict"] = verdict
    values["findings"] = findings
    values["suggestions"] = suggestions
    values["positions"] = cur["positions"]
    return CalculationResult(
        calculator="lighting_advisor",
        inputs={
            "length_m": length, "width_m": width,
            "points": [[x, y] for x, y in polygon] if polygon else None,
            "ceiling_height_m": ceiling,
            "working_plane_height_m": workplane,
            "luminaire_id": lum.id, "luminaire": lum.to_dict(),
            "alternative_ids": [a.id for a in alts],
            "space_type": space,
            "target_lux": target, "u0_target": u0_req,
            "ugr_limit": ugr_req, "ra_min": ra_req,
            "rows": cur_r, "cols": cur_c,
            "maintenance_factor": mf, "reflectance_set": refl_label,
            "operating_hours": hours,
            "occupancy_factor": fo, "daylight_factor": fd,
        },
        values=values,
        steps=steps,
        assumptions=[
            "Regular grid layout (wall offset = half spacing), ceiling-mounted at hm; grid verified point-by-point with the uniform interreflected component.",
            "UGR by the CIE 117 tabular method at the room-centre observer (two view directions), as in lighting_ugr.",
            "LENI is a simplified EN 15193 estimate: installed power × operating hours × Fo × Fd / area (no daylight credit unless Fd < 1 is supplied).",
            "Every suggestion was computed by re-running the grid + UGR engine on the candidate layout/model.",
            "Non-rectangular rooms: layout spans the bounding box; positions/grid points outside the polygon are excluded and the polygon area is used for flux averages.",
        ],
        warnings=warnings,
        warning_codes=warning_codes,
        references=[
            "EN 12464-1 maintained illuminance, uniformity, UGR and Ra per task/area — verify current edition",
            "CIE 117 discomfort glare (UGR tabular method)",
            "EN 15193 LENI (simplified estimate)",
        ],
        clause_refs=clause_refs_for("lighting_advisor"),
        ok=overall_pass,
    )
