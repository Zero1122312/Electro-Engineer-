"""Photometry depth (Phase 13): IES/LDT import, UGR, daylight, isolux.

Implemented from published formats/standards only (no DIALux code or
assets):

IES LM-63 parsing
    Header keywords, TILT=NONE and TILT=INCLUDE (tilt multiplying
    factors parsed; the factor at 0 deg luminaire tilt is applied,
    matching an untilted mounting), candela multiplier and ballast
    factor, vertical/horizontal angle grids, and the standard
    symmetry cases inferred from the stored C-plane range (axial:
    one plane; quadrant: 0-90; half: 0-180; full: beyond 180).
    ``lumens_per_lamp = -1`` is absolute photometry (candela values
    are absolute cd); otherwise values are relative photometry in
    cd per 1000 lamp lumens and are scaled by
    multiplier * ballast * lamp_lumens / 1000. One manufacturer
    variant is detected (Phase 16): LM-63-2002 LED files that store
    absolute candela with a positive lumens field — recognised
    because relative cd/klm data cannot integrate above 1000 lm
    per 1000 lamp lumens (LORL <= 100%), while their unscaled flux
    is the luminaire lumens. Luminaire flux is the integrated flux
    of the resulting distribution.

EULUMDAT (.ldt) parsing
    Symmetry indicator (0 none, 1 axial, 2 C0-C180 plane,
    3 C90-C270 plane, 4 both planes -> quadrant), candela values in
    cd/klm scaled by the conversion factor and the lamp-set flux.

UGR (CIE 117 tabular method)
    UGR = 8*log10( (0.25/Lb) * sum(L^2 * omega / p^2) ) over the
    luminaires in the observer's forward field. Luminaire luminance
    L = I(gamma, phi) / A_proj with A_proj = A_lum * cos(gamma);
    solid angle omega = A_proj / d^2; position index p from the
    CIE 117 Guth formula in (sigma, tau). Background luminance Lb
    is estimated from the room flux balance
    Lb = rho_avg * Eavg / pi with Eavg from the photometric-UF
    lumen method. Limits per EN 12464-1 task guidance (metadata
    level, flagged for licensed verification).

Daylight (BRE split-flux estimate)
    Average daylight factor by the BRE/Lynes formula
    DF = T * Aw * theta * M / (A_total * (1 - rho_avg^2)) [%],
    split into sky / externally-reflected / internally-reflected
    components by the documented flux fractions below, plus a
    simplified EN 15193 LENI estimate with DF-binned daylight
    dependency factors. All daylight outputs are estimates flagged
    for sign-off (docs/TABLE_VERIFICATION.md rows 57-60).

Isolux contours use marching squares on the lux grid; wall
illuminance evaluates the vertical-plane point illuminance
E_v = I(gamma, phi) * cos(incidence) / d^2 for the 3D false-colour
view. The Dart mirror implements identical rules.
"""

from __future__ import annotations

import math
import re
from typing import Any

from .clause_links import clause_refs_for
from .lighting_design import (
    SPACE_TYPES,
    layout_positions,
    parse_reflectances,
    photometric_uf,
)
from .luminaires import (
    Luminaire,
    photometry_average_table,
    photometry_flux,
    photometry_intensity_cd,
    resolve_luminaire,
)
from .result import CalculationResult
from .validation import (
    ValidationError,
    require_non_negative,
    require_number,
    require_positive,
    require_range,
)

_EPS = 1e-9

PHOTOMETRY_IMPORT_NOTE = (
    "Imported photometry is only as good as the source file: confirm the "
    "IES/LDT file is the manufacturer's current data for the exact "
    "product/optic before professional release."
)

UGR_DISCLAIMER = (
    "UGR values use the CIE 117 tabular method with the Guth position-"
    "index formula and a flux-balance background-luminance estimate; "
    "task limits are EN 12464-1 guidance at metadata level — verify "
    "against the licensed standard (TABLE_VERIFICATION row 57)."
)

DAYLIGHT_DISCLAIMER = (
    "Daylight factor and LENI are simplified BRE/EN 15193 estimates "
    "(uniform sky, no furniture or shading detail) — verify with a "
    "detailed daylight model for professional release "
    "(TABLE_VERIFICATION rows 58-59)."
)

# EN 15193-style daylight dependency factors by average DF bin (%).
# (upper DF bound, F_D) — simplified estimate, sign-off row 59.
_LENI_FD_BINS = ((1.0, 1.0), (2.0, 0.9), (3.0, 0.8), (5.0, 0.7), (float("inf"), 0.6))


def _slug(text: str) -> str:
    slug = re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")
    return slug or "luminaire"


def _floats(text: str) -> list[float]:
    out: list[float] = []
    for tok in re.split(r"[\s,]+", text.strip()):
        if not tok:
            continue
        try:
            out.append(float(tok))
        except ValueError:
            continue
    return out


# ---------------------------------------------------------------------------
# IES LM-63 parser
# ---------------------------------------------------------------------------


def parse_ies(text: str, *, source_file: str = "") -> dict[str, Any]:
    """Parse an IES LM-63 photometric file into a photometry dict."""
    if not isinstance(text, str) or "TILT=" not in text.upper():
        raise ValidationError("ies_text", "not an IES LM-63 file (no TILT= line)")
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    keywords: dict[str, str] = {}
    tilt_mode = "NONE"
    tilt_angles: list[float] = []
    tilt_factors: list[float] = []
    idx = 0
    while idx < len(lines):
        line = lines[idx].strip()
        idx += 1
        if line.upper().startswith("TILT="):
            tilt_mode = line.split("=", 1)[1].strip().upper()
            break
        m = re.match(r"\[([A-Z0-9_]+)\]\s*(.*)", line, re.IGNORECASE)
        if m:
            keywords[m.group(1).upper()] = m.group(2).strip()
    rest = "\n".join(lines[idx:])
    numbers = _floats(rest)
    pos = 0

    def take(count: int, what: str) -> list[float]:
        nonlocal pos
        if pos + count > len(numbers):
            raise ValidationError(
                "ies_text", f"file truncated while reading {what}"
            )
        out = numbers[pos : pos + count]
        pos += count
        return out

    tilt_factor = 1.0
    if tilt_mode == "INCLUDE":
        n_tilt = int(take(1, "tilt angle count")[0])
        tilt_angles = take(n_tilt, "tilt angles")
        tilt_factors = take(n_tilt, "tilt multiplying factors")
        # Untilted mounting: factor interpolated at 0 deg tilt.
        if tilt_angles:
            if 0.0 <= tilt_angles[0]:
                tilt_factor = tilt_factors[0]
            elif 0.0 >= tilt_angles[-1]:
                tilt_factor = tilt_factors[-1]
            else:
                for (a0, f0), (a1, f1) in zip(
                    zip(tilt_angles, tilt_factors),
                    zip(tilt_angles[1:], tilt_factors[1:]),
                ):
                    if a0 <= 0.0 <= a1:
                        tilt_factor = f0 + (f1 - f0) * (0.0 - a0) / (a1 - a0)
                        break
    elif tilt_mode != "NONE":
        raise ValidationError(
            "ies_text", f"unsupported TILT mode {tilt_mode!r} (file reference)"
        )

    header = take(10, "lamp/photometry header")
    n_lamps = int(header[0])
    lumens_per_lamp = header[1]
    multiplier = header[2]
    n_vertical = int(header[3])
    n_horizontal = int(header[4])
    units_type = int(header[6])
    width = header[7]
    length = header[8]
    height = header[9]
    ballast_factor, _future, input_watts = take(3, "ballast/watts line")
    gammas = take(n_vertical, "vertical angles")
    phis = take(n_horizontal, "horizontal angles")
    candela_flat = take(n_vertical * n_horizontal, "candela values")

    unit_scale = 0.3048 if units_type == 1 else 1.0  # 1 = feet, 2 = metres
    absolute = lumens_per_lamp < 0
    lamp_lumens = 0.0 if absolute else n_lamps * lumens_per_lamp
    base_scale = multiplier * ballast_factor * tilt_factor

    candela: list[list[float]] = []
    for h in range(n_horizontal):
        row = candela_flat[h * n_vertical : (h + 1) * n_vertical]
        candela.append([v * base_scale for v in row])

    if n_horizontal == 1:
        symmetry = "axial"
    elif phis[-1] <= 90.0 + _EPS:
        symmetry = "quadrant"
    elif phis[-1] <= 180.0 + _EPS:
        symmetry = "half"
    else:
        symmetry = "full"

    # Relative vs absolute candela (Phase 16, real Signify files):
    # relative photometry stores cd/klm, whose integrated flux cannot
    # exceed 1000 lm per 1000 lamp lumens (LORL <= 100%). Several
    # manufacturers (Signify LM-63-2002 LED files) store absolute
    # candela while still carrying a positive lumens-per-lamp field;
    # their unscaled integrated flux is the luminaire lumens
    # (> 1000 lm here). Detect that case and keep the absolute
    # candela; otherwise apply the relative lamp-lumens scaling.
    ies_scaling = "absolute" if absolute else "relative"
    if not absolute:
        probe = {
            "symmetry": symmetry,
            "vertical_angles_deg": gammas,
            "horizontal_angles_deg": phis,
            "candela_cd": candela,
        }
        _pd, _pu, flux_base = photometry_flux(probe)
        if flux_base > 1000.0 * (1.0 + _EPS):
            absolute = True
            ies_scaling = "absolute_detected"
        else:
            rel_scale = lamp_lumens / 1000.0
            candela = [[v * rel_scale for v in row] for row in candela]

    name = keywords.get("LUMINAIRE") or keywords.get("LAMP") or "Imported luminaire"
    photometry: dict[str, Any] = {
        "format": "ies",
        "source_file": source_file,
        "manufacturer": keywords.get("MANUFAC", ""),
        "name": name,
        "symmetry": symmetry,
        "vertical_angles_deg": gammas,
        "horizontal_angles_deg": phis,
        "candela_cd": candela,
        "lamp_lumens": lamp_lumens,
        "input_watts": input_watts,
        "cct_k": 0.0,
        "cri": 0.0,
        "absolute_photometry": absolute,
        "ies_scaling": ies_scaling,
        "candela_multiplier": multiplier,
        "ballast_factor": ballast_factor,
        "tilt_factor": tilt_factor,
        "luminous_length_m": length * unit_scale,
        "luminous_width_m": width * unit_scale,
        "luminaire_length_m": length * unit_scale,
        "luminaire_width_m": width * unit_scale,
        "luminaire_height_m": height * unit_scale,
        "keywords": keywords,
    }
    down, up, total = photometry_flux(photometry)
    photometry["downward_flux_lm"] = down
    photometry["upward_flux_lm"] = up
    photometry["total_flux_lm"] = total
    photometry["lorl_pct"] = (
        total / lamp_lumens * 100.0 if lamp_lumens > 0 else None
    )
    return photometry


# ---------------------------------------------------------------------------
# EULUMDAT (.ldt) parser
# ---------------------------------------------------------------------------

_LDT_SYMMETRY = {
    0: "full",
    1: "axial",
    2: "plane_c0_c180",
    3: "plane_c90_c270",
    4: "quadrant",
}


def parse_ldt(text: str, *, source_file: str = "") -> dict[str, Any]:
    """Parse an EULUMDAT (.ldt) photometric file into a photometry dict."""
    if not isinstance(text, str) or not text.strip():
        raise ValidationError("ldt_text", "empty EULUMDAT file")
    lines = [ln.strip() for ln in text.replace("\r\n", "\n").replace("\r", "\n").split("\n")]
    # Keep empty lines out of the numeric tail handling below by index.
    if len(lines) < 42:
        raise ValidationError("ldt_text", "file too short for EULUMDAT header")

    def num(i: int, what: str) -> float:
        try:
            return float(lines[i].replace(",", "."))
        except (ValueError, IndexError):
            raise ValidationError("ldt_text", f"bad numeric value for {what}: {lines[i]!r}")

    manufacturer = lines[0]
    symmetry_indicator = int(num(2, "symmetry indicator"))
    n_planes = int(num(3, "number of C-planes"))
    n_gammas = int(num(5, "number of gamma angles"))
    name = lines[8] or "Imported luminaire"
    length_mm = num(12, "luminaire length")
    width_mm = num(13, "luminaire width")
    height_mm = num(14, "luminaire height")
    lum_length_mm = num(15, "luminous length")
    lum_width_mm = num(16, "luminous width")
    lorl_pct = num(22, "LORL")
    conversion = num(23, "conversion factor")
    n_lamp_sets = int(num(25, "lamp sets"))
    idx = 26
    lamp_lumens = 0.0
    input_watts = 0.0
    cct = 0.0
    cri = 0.0
    for _ in range(max(1, n_lamp_sets)):
        n_lamps = num(idx, "lamp count")
        flux = num(idx + 2, "lamp flux")
        cct = num(idx + 3, "CCT") or cct
        cri = num(idx + 4, "CRI") or cri
        watts = num(idx + 5, "lamp watts")
        lamp_lumens += n_lamps * flux
        input_watts += watts
        idx += 6
    idx += 10  # direct ratios DR0..DR9
    tail = _floats("\n".join(lines[idx:]))
    need = n_planes + n_gammas + n_planes * n_gammas
    if len(tail) < need:
        raise ValidationError("ldt_text", "file truncated in angle/candela data")
    phis = tail[:n_planes]
    gammas = tail[n_planes : n_planes + n_gammas]
    candela_flat = tail[n_planes + n_gammas : need]
    scale = conversion * (lamp_lumens / 1000.0 if lamp_lumens > 0 else 1.0)
    candela = [
        [v * scale for v in candela_flat[h * n_gammas : (h + 1) * n_gammas]]
        for h in range(n_planes)
    ]
    symmetry = _LDT_SYMMETRY.get(symmetry_indicator, "full")
    if n_planes == 1:
        symmetry = "axial"

    photometry: dict[str, Any] = {
        "format": "ldt",
        "source_file": source_file,
        "manufacturer": manufacturer,
        "name": name,
        "symmetry": symmetry,
        "vertical_angles_deg": gammas,
        "horizontal_angles_deg": phis,
        "candela_cd": candela,
        "lamp_lumens": lamp_lumens,
        "input_watts": input_watts,
        "cct_k": cct,
        "cri": cri,
        "absolute_photometry": False,
        "conversion_factor": conversion,
        "luminous_length_m": lum_length_mm / 1000.0,
        "luminous_width_m": lum_width_mm / 1000.0,
        "luminaire_length_m": length_mm / 1000.0,
        "luminaire_width_m": width_mm / 1000.0,
        "luminaire_height_m": height_mm / 1000.0,
        "lorl_pct": lorl_pct,
    }
    down, up, total = photometry_flux(photometry)
    photometry["downward_flux_lm"] = down
    photometry["upward_flux_lm"] = up
    photometry["total_flux_lm"] = total
    return photometry


def parse_photometry(text: str, *, filename: str = "") -> dict[str, Any]:
    """Parse IES or LDT text (detected by extension, else by content)."""
    lower = filename.lower()
    if lower.endswith(".ldt"):
        return parse_ldt(text, source_file=filename)
    if lower.endswith(".ies"):
        return parse_ies(text, source_file=filename)
    if "TILT=" in text.upper():
        return parse_ies(text, source_file=filename)
    return parse_ldt(text, source_file=filename)


def photometry_to_luminaire(
    photometry: dict[str, Any], *, luminaire_id: str | None = None
) -> Luminaire:
    """Build a library luminaire from parsed photometry."""
    total = float(photometry.get("total_flux_lm") or 0.0)
    if total <= 0:
        _d, _u, total = photometry_flux(photometry)
    watts = float(photometry.get("input_watts") or 0.0)
    if watts <= 0:
        raise ValidationError(
            "photometry.input_watts", "file carries no input watts; supply watts on import"
        )
    name = str(photometry.get("name") or "Imported luminaire")
    manufacturer = str(photometry.get("manufacturer") or "")
    display = f"{manufacturer} {name}".strip()
    lid = luminaire_id or f"custom-imported-{_slug(display)}"
    fmt = str(photometry.get("format", "ies")).upper()
    source = str(photometry.get("source_file") or f"{fmt} file")
    return Luminaire(
        id=lid,
        name_en=display,
        name_ar=display,
        luminaire_type="custom",
        lumens=total,
        watts=watts,
        cct_k=float(photometry.get("cct_k") or 4000.0),
        cri=float(photometry.get("cri") or 80.0),
        distribution="manufacturer_file",
        intensity_table=photometry_average_table(photometry, total),
        length_mm=float(photometry.get("luminaire_length_m") or 0.0) * 1000.0,
        width_mm=float(photometry.get("luminaire_width_m") or 0.0) * 1000.0,
        height_mm=float(photometry.get("luminaire_height_m") or 0.0) * 1000.0,
        mounting="surface",
        shr_max=1.5,
        verification_status="manufacturer_file",
        custom=True,
        note_en=f"Photometry imported from {source} ({fmt}); verify against the installed product.",
        note_ar=f"بيانات ضوئية مستوردة من {source} ({fmt})؛ تحقق من مطابقتها للمنتج المركّب.",
        photometry=photometry,
    )


def import_photometry(
    *,
    text: str | None = None,
    filename: str = "",
    luminaire_id: str | None = None,
    watts_override: float | None = None,
) -> CalculationResult:
    """Parse an IES/LDT file and return the library luminaire + checks."""
    if not text:
        raise ValidationError("text", "photometry file text is required")
    photometry = parse_photometry(text, filename=filename or "")
    if watts_override is not None:
        photometry["input_watts"] = require_positive("watts_override", watts_override)
    lum = photometry_to_luminaire(photometry, luminaire_id=luminaire_id)
    total = float(photometry["total_flux_lm"])
    down = float(photometry["downward_flux_lm"])
    up = float(photometry["upward_flux_lm"])
    gammas = photometry["vertical_angles_deg"]
    phis = photometry["horizontal_angles_deg"]
    i0 = photometry_intensity_cd(photometry, 0.0, 0.0)
    i_max = max(
        photometry_intensity_cd(photometry, g, p)
        for g in gammas
        for p in (phis if len(phis) <= 37 else phis[::4])
    )
    warnings = [PHOTOMETRY_IMPORT_NOTE]
    if photometry.get("lorl_pct") is not None and photometry["format"] == "ldt":
        stated = float(photometry["lorl_pct"])
        integrated = total / photometry["lamp_lumens"] * 100.0 if photometry["lamp_lumens"] else 0.0
        if abs(stated - integrated) > 5.0:
            warnings.append(
                f"File LORL {stated:g}% vs integrated {integrated:.1f}% differ by "
                "more than 5 points — check the file's lamp flux/conversion data."
            )
    if gammas[-1] < 90.0:
        warnings.append(
            "Photometry grid stops before 90 deg — upward flux assumed zero beyond the grid."
        )
    steps = [
        f"Parsed {str(photometry['format']).upper()} file: {len(phis)} C-plane(s) x "
        f"{len(gammas)} gamma angle(s), symmetry '{photometry['symmetry']}'.",
        f"Integrated flux: total {total:.1f} lm (down {down:.1f} lm, up {up:.1f} lm); "
        f"lamp lumens {float(photometry['lamp_lumens']):.0f} lm; input {lum.watts:g} W "
        f"-> efficacy {lum.efficacy_lm_per_w:.1f} lm/W.",
        f"I(0 deg) = {i0:.1f} cd; peak intensity on grid = {i_max:.1f} cd.",
        "Point-by-point calculations now use interpolated I(theta, phi) from this "
        "file; the photometric UF uses the file's zonal (down/up) flux split.",
    ]
    return CalculationResult(
        calculator="photometry_import",
        inputs={"filename": filename, "luminaire_id": lum.id},
        values={
            "luminaire": lum.to_dict(),
            "photometry": photometry,
            "total_flux_lm": total,
            "downward_flux_lm": down,
            "upward_flux_lm": up,
            "downward_fraction": down / total if total else 0.0,
            "lamp_lumens": float(photometry["lamp_lumens"]),
            "input_watts": lum.watts,
            "efficacy_lm_per_w": lum.efficacy_lm_per_w,
            "i0_cd": i0,
            "i_max_cd": i_max,
            "n_c_planes": len(phis),
            "n_gamma_angles": len(gammas),
            "symmetry": photometry["symmetry"],
            "format": photometry["format"],
            "lorl_pct": photometry.get("lorl_pct"),
        },
        steps=steps,
        assumptions=[
            "IES: relative photometry scaled by multiplier x ballast x lamp lumens/1000; absolute photometry (lumens = -1, or detected when unscaled flux exceeds 1000 lm per 1000 lamp lumens) taken as absolute candela; TILT=INCLUDE factor applied at 0 deg tilt.",
            "LDT: candela in cd/klm scaled by conversion factor x lamp flux/1000; symmetry per EULUMDAT indicator.",
            "Flux integration: trapezoidal 2*pi*Iavg(gamma)*sin(gamma) over stored gamma nodes with phi-averaged intensity.",
        ],
        warnings=warnings,
        references=[
            "IES LM-63 photometric file format",
            "EULUMDAT photometric file format",
            "CIE 121 photometry of luminaires (measurement basis)",
        ],
        clause_refs=clause_refs_for("photometry_import"),
        ok=True,
    )


# ---------------------------------------------------------------------------
# UGR (CIE 117)
# ---------------------------------------------------------------------------


def _guth_position_index(sigma_deg: float, tau_deg: float) -> float:
    """CIE 117 Guth position index p(sigma, tau), clamped to >= 1."""
    tau = max(0.0, min(90.0, tau_deg))
    sigma = max(0.0, sigma_deg)
    a = (35.2 - 0.31889 * tau - 1.22 * math.exp(-2.0 * tau / 9.0)) * 1e-3
    b = (21.0 + 0.26667 * tau - 0.002963 * tau * tau) * 1e-5
    p = math.exp(a * sigma + b * sigma * sigma)
    return max(1.0, p)


def ugr_calculation(
    *,
    length_m: float | None = None,
    width_m: float | None = None,
    ceiling_height_m: float | None = None,
    working_plane_height_m: float = 0.75,
    luminaire: Any = None,
    luminaire_id: Any = None,
    rows: Any = None,
    cols: Any = None,
    positions: Any = None,
    observer_eye_height_m: float = 1.2,
    observers: Any = None,
    space_type: str | None = None,
    ugr_limit: float | None = None,
    maintenance_factor: float = 0.8,
    reflectance_set: str | None = "70/50/20",
    rho_ceiling: float | None = None,
    rho_wall: float | None = None,
    rho_floor: float | None = None,
    luminous_area_m2: float | None = None,
) -> CalculationResult:
    """UGR glare rating for a luminaire layout (CIE 117 tabular method)."""
    length = require_positive("length_m", length_m)
    width = require_positive("width_m", width_m)
    ceiling = require_positive("ceiling_height_m", ceiling_height_m)
    workplane = require_non_negative("working_plane_height_m", working_plane_height_m)
    if workplane >= ceiling:
        raise ValidationError("working_plane_height_m", "must be below the ceiling height")
    hm = ceiling - workplane
    lum = resolve_luminaire(luminaire, luminaire_id)
    mf = require_range("maintenance_factor", maintenance_factor, 0, 1, min_inclusive=False)
    eye = require_positive("observer_eye_height_m", observer_eye_height_m)
    if eye >= ceiling:
        raise ValidationError("observer_eye_height_m", "must be below the ceiling height")
    rc, rw, rf, refl_label = parse_reflectances(
        reflectance_set, rho_ceiling, rho_wall, rho_floor
    )

    if positions is not None:
        pos = []
        for i, entry in enumerate(positions):
            if isinstance(entry, dict):
                x, y = entry.get("x_m", entry.get("x")), entry.get("y_m", entry.get("y"))
            else:
                x, y = entry
            pos.append((
                require_range(f"positions[{i}].x_m", x, 0, length),
                require_range(f"positions[{i}].y_m", y, 0, width),
            ))
        if not pos:
            raise ValidationError("positions", "must be non-empty")
    else:
        r = int(rows) if rows is not None else 1
        c = int(cols) if cols is not None else 1
        if r < 1 or c < 1:
            raise ValidationError("rows", "rows/cols must be >= 1")
        pos = layout_positions(length, width, r, c)

    area_lum = (
        require_positive("luminous_area_m2", luminous_area_m2)
        if luminous_area_m2 is not None
        else lum.luminous_area_m2
    )
    if area_lum <= 0:
        raise ValidationError(
            "luminous_area_m2",
            "luminaire carries no luminous dimensions; supply luminous_area_m2",
        )

    limit: float | None = None
    if ugr_limit is not None:
        limit = require_positive("ugr_limit", ugr_limit)
    elif space_type is not None:
        if space_type not in SPACE_TYPES:
            raise ValidationError("space_type", f"unknown space type {space_type!r}")
        limit = float(SPACE_TYPES[space_type]["ugr_limit"])

    obs_list: list[tuple[float, float, float]] = []
    if observers is not None:
        for i, entry in enumerate(observers):
            if isinstance(entry, dict):
                x = entry.get("x_m", entry.get("x"))
                y = entry.get("y_m", entry.get("y"))
                view = entry.get("view_deg", 0.0)
            else:
                x, y, view = entry[0], entry[1], (entry[2] if len(entry) > 2 else 0.0)
            obs_list.append((
                require_range(f"observers[{i}].x_m", x, 0, length),
                require_range(f"observers[{i}].y_m", y, 0, width),
                require_number(f"observers[{i}].view_deg", view),
            ))
    else:
        obs_list = [
            (length / 2.0, width / 2.0, 0.0),
            (length / 2.0, width / 2.0, 90.0),
        ]

    # Background luminance from the flux balance (photometric UF).
    uf_info = photometric_uf(
        lum, length_m=length, width_m=width, mounting_height_m=hm,
        rho_ceiling=rc, rho_wall=rw, rho_floor=rf,
    )
    area = length * width
    e_avg = len(pos) * lum.lumens * uf_info["uf"] * mf / area
    lb = uf_info["rho_avg"] * e_avg / math.pi
    if lb <= 0:
        raise ValidationError("reflectances", "background luminance is zero; check reflectances")

    dz = ceiling - eye
    observer_results = []
    steps = [
        f"Luminaire {lum.name_en}: luminous area A = {area_lum:.4f} m2; "
        f"{len(pos)} luminaire(s) at ceiling {ceiling:g} m; eye height {eye:g} m.",
        f"Background luminance: Eavg = N*Phi*UF*MF/A = {e_avg:.1f} lx "
        f"(UF {uf_info['uf']:.3f}, reflectances {refl_label}); "
        f"Lb = rho_avg*Eavg/pi = {lb:.2f} cd/m2.",
    ]
    ugr_max = 0.0
    for oi, (ox, oy, view_deg) in enumerate(obs_list):
        view = math.radians(view_deg)
        total = 0.0
        contributing = 0
        for lx, ly in pos:
            dx, dy = lx - ox, ly - oy
            forward = dx * math.cos(view) + dy * math.sin(view)
            lateral = -dx * math.sin(view) + dy * math.cos(view)
            if forward <= 0.05:
                continue
            d = math.sqrt(forward * forward + lateral * lateral + dz * dz)
            horiz = math.hypot(dx, dy)
            gamma = math.degrees(math.atan2(horiz, dz))
            phi = math.degrees(math.atan2(oy - ly, ox - lx)) % 360.0
            intensity = lum.intensity_cd_phi(gamma, phi) * mf
            a_proj = area_lum * math.cos(math.radians(gamma))
            if a_proj <= _EPS or intensity <= 0:
                continue
            luminance = intensity / a_proj
            omega = a_proj / (d * d)
            sigma = math.degrees(math.acos(max(-1.0, min(1.0, forward / d))))
            tau = math.degrees(math.atan2(abs(lateral), dz))
            p_index = _guth_position_index(sigma, tau)
            total += luminance * luminance * omega / (p_index * p_index)
            contributing += 1
        ugr = 8.0 * math.log10(0.25 / lb * total) if total > 0 else 0.0
        ugr_max = max(ugr_max, ugr)
        observer_results.append({
            "x_m": ox, "y_m": oy, "view_deg": view_deg,
            "ugr": ugr, "sum_term": total, "contributing_luminaires": contributing,
        })
        steps.append(
            f"Observer {oi + 1} at ({ox:g}, {oy:g}) looking {view_deg:g} deg: "
            f"{contributing} luminaire(s) in field; sum L^2*omega/p^2 = {total:.1f}; "
            f"UGR = 8*log10(0.25/{lb:.2f} * {total:.1f}) = {ugr:.2f}."
        )

    warnings: list[str] = []
    ok = True
    if limit is not None:
        if ugr_max > limit + _EPS:
            ok = False
            warnings.append(
                f"UGR {ugr_max:.1f} exceeds the {limit:g} limit for this task — "
                "choose a lower-luminance optic, add shielding/louvres, or "
                "reposition luminaires out of the main field of view."
            )
        else:
            steps.append(f"Limit check: UGRmax {ugr_max:.2f} <= {limit:g} ✓")
    else:
        warnings.append("No UGR limit supplied (pass space_type or ugr_limit to check).")
    warnings.append(UGR_DISCLAIMER)
    if lum.photometry is None:
        warnings.append(
            "Luminance derived from typical (analytic) photometry and the "
            "overall luminaire aperture — use manufacturer photometry and "
            "the true luminous area for detailed UGR verification."
        )

    return CalculationResult(
        calculator="lighting_ugr",
        inputs={
            "length_m": length, "width_m": width,
            "ceiling_height_m": ceiling, "working_plane_height_m": workplane,
            "luminaire_id": lum.id, "luminaire": lum.to_dict(),
            "positions": [[x, y] for x, y in pos],
            "observer_eye_height_m": eye,
            "observers": [[x, y, v] for x, y, v in obs_list],
            "space_type": space_type, "ugr_limit": limit,
            "maintenance_factor": mf, "reflectance_set": refl_label,
            "luminous_area_m2": area_lum,
        },
        values={
            "ugr_max": ugr_max,
            "ugr_limit": limit,
            "background_luminance_cd_m2": lb,
            "e_avg_lux": e_avg,
            "uf_photometric": uf_info["uf"],
            "observers": observer_results,
            "observer_count": len(observer_results),
            "n_luminaires": len(pos),
            "luminous_area_m2": area_lum,
        },
        steps=steps,
        assumptions=[
            "CIE 117 tabular UGR: sources in the forward field only; luminaire luminance from I(gamma, phi) over the projected luminous area A*cos(gamma).",
            "Position index from the CIE 117 Guth formula p(sigma, tau); background luminance from the room flux balance Lb = rho_avg*Eavg/pi.",
            "Maintenance factor applied to luminaire luminance; luminaires ceiling-mounted, observer eye at the stated height looking horizontally.",
            "UGR is assessed at the listed observer positions/directions only — check all occupied positions in detailed design.",
        ],
        warnings=warnings,
        references=[
            "CIE 117 discomfort glare (UGR tabular method)",
            "EN 12464-1 UGR limits per task/area — verify current edition",
        ],
        clause_refs=clause_refs_for("lighting_ugr"),
        ok=ok,
    )


# ---------------------------------------------------------------------------
# Daylight + LENI (BRE / EN 15193 simplified)
# ---------------------------------------------------------------------------


def _leni_fd(df_avg_pct: float) -> float:
    for bound, factor in _LENI_FD_BINS:
        if df_avg_pct < bound:
            return factor
    return 0.6  # pragma: no cover


def daylight_calculation(
    *,
    length_m: float | None = None,
    width_m: float | None = None,
    ceiling_height_m: float | None = None,
    window_area_m2: float | None = None,
    window_wall: str = "length",
    window_height_m: float = 1.5,
    glazing_transmittance: float = 0.7,
    visible_sky_angle_deg: float = 65.0,
    maintenance_factor: float = 0.9,
    reflectance_set: str | None = "70/50/20",
    rho_ceiling: float | None = None,
    rho_wall: float | None = None,
    rho_floor: float | None = None,
    obstruction_reflectance: float = 0.2,
    target_df_pct: float = 2.0,
    installed_power_w: float | None = None,
    annual_hours: float = 2500.0,
    occupancy_factor: float = 0.9,
) -> CalculationResult:
    """Average daylight factor (BRE/Lynes) + simplified LENI estimate."""
    length = require_positive("length_m", length_m)
    width = require_positive("width_m", width_m)
    height = require_positive("ceiling_height_m", ceiling_height_m)
    aw = require_positive("window_area_m2", window_area_m2)
    wall = str(window_wall).strip().lower()
    if wall not in ("length", "width"):
        raise ValidationError("window_wall", "must be 'length' or 'width'")
    win_h = require_positive("window_height_m", window_height_m)
    transmittance = require_range("glazing_transmittance", glazing_transmittance, 0, 1, min_inclusive=False)
    theta = require_range("visible_sky_angle_deg", visible_sky_angle_deg, 0, 90, min_inclusive=False)
    mf = require_range("maintenance_factor", maintenance_factor, 0, 1, min_inclusive=False)
    rho_obs = require_range("obstruction_reflectance", obstruction_reflectance, 0, 1)
    target_df = require_positive("target_df_pct", target_df_pct)
    hours = require_positive("annual_hours", annual_hours)
    occ = require_range("occupancy_factor", occupancy_factor, 0, 1, min_inclusive=False)
    rc, rw, rf, refl_label = parse_reflectances(
        reflectance_set, rho_ceiling, rho_wall, rho_floor
    )

    a_floor = length * width
    a_walls = 2.0 * (length + width) * height
    a_total = 2.0 * a_floor + a_walls
    rho_avg = (rc * a_floor + rw * a_walls + rf * a_floor) / a_total

    df_avg = transmittance * aw * theta * mf / (a_total * (1.0 - rho_avg * rho_avg))
    # Split-flux components (documented flux fractions, scaled to the
    # BRE/Lynes DF total): entering flux (relative to horizontal sky
    # illuminance) carries the vertical-window factor 0.5 and the
    # visible-sky fraction theta/90; 45% of direct entering flux is
    # taken to reach the workplane; the obstructed sky portion returns
    # via the obstruction reflectance; the interreflected part follows
    # the room flux balance rho/(1-rho) over the total surface area.
    phi_in = transmittance * aw * mf * 0.5 * (theta / 90.0)
    sc0 = phi_in * 0.45 / a_floor * 100.0
    erc0 = phi_in * ((90.0 - theta) / theta) * rho_obs * 0.45 / a_floor * 100.0 if theta > 0 else 0.0
    irc0 = phi_in * rho_avg / ((1.0 - rho_avg) * a_total) * 100.0 if rho_avg < 1.0 else 0.0
    comp_total = sc0 + erc0 + irc0
    comp_scale = df_avg / comp_total if comp_total > 0 else 0.0
    sc, erc, irc = sc0 * comp_scale, erc0 * comp_scale, irc0 * comp_scale

    depth = width if wall == "length" else length
    depth_ratio = depth / win_h
    uniformity_est = 0.4 if depth_ratio <= 2.5 else 0.2
    df_min_est = df_avg * uniformity_est

    warnings: list[str] = []
    ok = df_avg + _EPS >= target_df
    steps = [
        f"Room {length:g} x {width:g} x {height:g} m: A_floor = {a_floor:g} m2, "
        f"A_total = {a_total:.1f} m2, rho_avg = {rho_avg:.3f} ({refl_label}).",
        f"BRE average daylight factor: DF = T*Aw*theta*M/(A*(1-rho^2)) = "
        f"{transmittance:g}*{aw:g}*{theta:g}*{mf:g}/({a_total:.1f}*(1-{rho_avg:.3f}^2)) "
        f"= {df_avg:.2f} %.",
        f"Components: sky {sc:.2f} %, externally reflected {erc:.2f} %, "
        f"internally reflected {irc:.2f} %.",
        f"Depth from window wall {depth:g} m = {depth_ratio:.2f} x window height; "
        f"estimated DFmin/DFavg ~ {uniformity_est:g} -> DFmin ~ {df_min_est:.2f} %.",
    ]
    if not ok:
        warnings.append(
            f"Average DF {df_avg:.2f}% is below the {target_df:g}% target — "
            "increase window area/transmittance or reduce obstructions/depth."
        )
    if depth_ratio > 2.5:
        warnings.append(
            "Room depth exceeds 2.5 x window height: daylight uniformity "
            "will be poor at the back of the room; supplementary electric "
            "lighting zoning is recommended."
        )

    f_d = _leni_fd(df_avg)
    leni = None
    annual_kwh = None
    if installed_power_w is not None:
        power = require_positive("installed_power_w", installed_power_w)
        annual_kwh = power * hours * f_d * occ / 1000.0
        leni = annual_kwh / a_floor
        steps.append(
            f"LENI (EN 15193 simplified): F_D = {f_d:g} (DF {df_avg:.2f}%), "
            f"F_O = {occ:g}; energy = {power:g} W x {hours:g} h x {f_d:g} x {occ:g} "
            f"= {annual_kwh:.0f} kWh/yr -> LENI = {leni:.2f} kWh/m2/yr."
        )
    else:
        warnings.append(
            "LENI not computed: supply installed_power_w for the energy estimate."
        )
    warnings.append(DAYLIGHT_DISCLAIMER)

    return CalculationResult(
        calculator="lighting_daylight",
        inputs={
            "length_m": length, "width_m": width, "ceiling_height_m": height,
            "window_area_m2": aw, "window_wall": wall,
            "window_height_m": win_h, "glazing_transmittance": transmittance,
            "visible_sky_angle_deg": theta, "maintenance_factor": mf,
            "reflectance_set": refl_label,
            "obstruction_reflectance": rho_obs, "target_df_pct": target_df,
            "installed_power_w": installed_power_w, "annual_hours": hours,
            "occupancy_factor": occ,
        },
        values={
            "df_avg_pct": df_avg,
            "df_sky_pct": sc,
            "df_external_pct": erc,
            "df_internal_pct": irc,
            "df_min_est_pct": df_min_est,
            "uniformity_est": uniformity_est,
            "depth_ratio": depth_ratio,
            "rho_avg": rho_avg,
            "area_total_m2": a_total,
            "area_floor_m2": a_floor,
            "daylight_factor_fd": f_d,
            "leni_kwh_m2_yr": leni,
            "annual_kwh": annual_kwh,
        },
        steps=steps,
        assumptions=[
            "BRE/Lynes average daylight factor for a side-lit room under a uniform sky; theta is the visible-sky angle from the window centre.",
            "Component split by flux fractions (vertical-window factor 0.5, 45% of direct entering flux to the workplane, obstruction reflectance externally, rho/(1-rho) flux balance internally), scaled to the BRE/Lynes DF total.",
            "DFmin estimated from the depth/window-height ratio (0.4 up to 2.5, else 0.2) — guidance only.",
            "LENI: EN 15193 simplified with DF-binned daylight dependency F_D and a single occupancy factor; parasitic/standby energy excluded.",
        ],
        warnings=warnings,
        references=[
            "BRE daylight factor method (Lynes average DF formula)",
            "EN 15193 energy performance of lighting (LENI) — simplified factors",
            "EN 17037 daylight in buildings — verify criteria for the task",
        ],
        clause_refs=clause_refs_for("lighting_daylight"),
        ok=ok,
    )


# ---------------------------------------------------------------------------
# Isolux contours + wall illuminance (3D false-colour support)
# ---------------------------------------------------------------------------


def isolux_segments(
    grid: list[list[float]],
    xs: list[float],
    ys: list[float],
    levels: list[float],
) -> list[dict[str, Any]]:
    """Marching-squares isolux segments for each level.

    Returns [{level, segments: [[x1, y1, x2, y2], ...]}, ...] in plan
    metres. Ambiguous saddle cells use the centre-average decider.
    """
    out: list[dict[str, Any]] = []
    ny = len(grid)
    nx = len(grid[0]) if ny else 0
    for level in levels:
        segments: list[list[float]] = []
        for j in range(ny - 1):
            for i in range(nx - 1):
                v00, v10 = grid[j][i], grid[j][i + 1]
                v01, v11 = grid[j + 1][i], grid[j + 1][i + 1]
                case = (
                    (1 if v00 >= level else 0)
                    | (2 if v10 >= level else 0)
                    | (4 if v11 >= level else 0)
                    | (8 if v01 >= level else 0)
                )
                if case in (0, 15):
                    continue
                x0, x1 = xs[i], xs[i + 1]
                y0, y1 = ys[j], ys[j + 1]

                def interp(va: float, vb: float) -> float:
                    return 0.5 if abs(vb - va) < _EPS else (level - va) / (vb - va)

                bottom = (x0 + (x1 - x0) * interp(v00, v10), y0)
                right = (x1, y0 + (y1 - y0) * interp(v10, v11))
                top = (x0 + (x1 - x0) * interp(v01, v11), y1)
                left = (x0, y0 + (y1 - y0) * interp(v00, v01))
                table = {
                    1: [(left, bottom)], 2: [(bottom, right)],
                    3: [(left, right)], 4: [(right, top)],
                    6: [(bottom, top)], 7: [(left, top)],
                    8: [(top, left)], 9: [(bottom, top)],
                    11: [(right, top)], 12: [(left, right)],
                    13: [(bottom, right)], 14: [(left, bottom)],
                }
                if case == 5:
                    centre = (v00 + v10 + v01 + v11) / 4.0
                    pairs = [(left, top), (bottom, right)] if centre >= level else [(left, bottom), (right, top)]
                elif case == 10:
                    centre = (v00 + v10 + v01 + v11) / 4.0
                    pairs = [(left, bottom), (right, top)] if centre >= level else [(left, top), (bottom, right)]
                else:
                    pairs = table[case]
                for (ax, ay), (bx, by) in pairs:
                    segments.append([ax, ay, bx, by])
        out.append({"level": level, "segments": segments, "segment_count": len(segments)})
    return out


def lighting_isolux(
    *,
    grid_lux: Any = None,
    grid_x_m: Any = None,
    grid_y_m: Any = None,
    levels: Any = None,
) -> CalculationResult:
    """Isolux contour segments for a lux grid (e.g. from point-grid)."""
    if not isinstance(grid_lux, (list, tuple)) or not grid_lux:
        raise ValidationError("grid_lux", "must be a non-empty 2D grid")
    grid = [[require_non_negative("grid_lux", v) for v in row] for row in grid_lux]
    xs = [require_number("grid_x_m", v) for v in (grid_x_m or [])]
    ys = [require_number("grid_y_m", v) for v in (grid_y_m or [])]
    if len(xs) != len(grid[0]) or len(ys) != len(grid):
        raise ValidationError("grid_x_m", "grid axes must match grid_lux dimensions")
    flat = [v for row in grid for v in row]
    e_min, e_max = min(flat), max(flat)
    if levels is None:
        levels = [round(e_min + (e_max - e_min) * k / 5.0, 1) for k in range(1, 5)]
    level_values = [require_positive("levels", v) for v in levels]
    contours = isolux_segments(grid, xs, ys, level_values)
    total_segments = sum(c["segment_count"] for c in contours)
    return CalculationResult(
        calculator="lighting_isolux",
        inputs={"levels": level_values, "grid_nx": len(xs), "grid_ny": len(ys)},
        values={
            "contours": contours,
            "total_segments": total_segments,
            "e_min_lux": e_min,
            "e_max_lux": e_max,
        },
        steps=[
            f"Marching-squares isolux contours at {len(level_values)} level(s) "
            f"over a {len(xs)}x{len(ys)} grid ({e_min:.1f}-{e_max:.1f} lx): "
            f"{total_segments} segment(s)."
        ],
        assumptions=["Linear interpolation along cell edges; saddle cells resolved by centre average."],
        warnings=[],
        references=["Marching squares contouring on the point-by-point lux grid"],
        clause_refs=clause_refs_for("lighting_isolux"),
        ok=True,
    )


def wall_illuminance_direct(
    luminaire: Luminaire,
    positions: list[tuple[float, float]],
    *,
    wall: str,
    along_m: float,
    height_m: float,
    room_length_m: float,
    room_width_m: float,
    ceiling_height_m: float,
    maintenance_factor: float = 1.0,
) -> float:
    """Direct vertical illuminance (lux) at a wall point.

    ``wall`` is north (y=width), south (y=0), east (x=length) or west
    (x=0); ``along_m`` is the coordinate along the wall, ``height_m``
    the height above floor. E_v = sum I(gamma, phi)*cos(incidence)/d^2.
    """
    if wall == "south":
        px, py, nx_, ny_ = along_m, 0.0, 0.0, 1.0
    elif wall == "north":
        px, py, nx_, ny_ = along_m, room_width_m, 0.0, -1.0
    elif wall == "west":
        px, py, nx_, ny_ = 0.0, along_m, 1.0, 0.0
    elif wall == "east":
        px, py, nx_, ny_ = room_length_m, along_m, -1.0, 0.0
    else:
        raise ValidationError("wall", "must be north/south/east/west")
    total = 0.0
    for lx, ly in positions:
        dx, dy = px - lx, py - ly
        dz = ceiling_height_m - height_m
        d = math.sqrt(dx * dx + dy * dy + dz * dz)
        if d <= _EPS:
            continue
        gamma = math.degrees(math.atan2(math.hypot(dx, dy), dz))
        phi = math.degrees(math.atan2(dy, dx)) % 360.0
        cos_inc = -(dx * nx_ + dy * ny_) / d
        if cos_inc <= 0:
            continue
        total += luminaire.intensity_cd_phi(gamma, phi) * cos_inc / (d * d)
    return total * maintenance_factor


# ---------------------------------------------------------------------------
# Synthetic sample files (clearly labelled; for tests + UI demo import)
# ---------------------------------------------------------------------------

SAMPLE_IES = """IESNA:LM-63-2002
[TEST] SYNTHETIC sample generated by Electro Engineer tests - not manufacturer data
[MANUFAC] Electro Engineer (synthetic)
[LUMINAIRE] Synthetic panel 600x600
[LAMP] LED module
TILT=NONE
1 3600 1.0 5 1 1 2 0.595 0.595 0.01
1.0 1.0 36
0 30 45 60 90
0
318.3 275.6 225.1 159.2 0.0
"""

SAMPLE_LDT = """Electro Engineer (synthetic)
1
1
1
15
5
15
SYNTHETIC-001
Synthetic downlight
1
synthetic_downlight.ldt
2026-12-04 Electro Engineer tests
170
170
90
150
150
0
0
0
0
100
98
1.0
0
1
1
LED module
1800
4000
80
18
0
0
0
0
0
0
0
0
0
0
0
0
15
30
45
60
500.0
450.0
375.0
270.0
85.0
"""
