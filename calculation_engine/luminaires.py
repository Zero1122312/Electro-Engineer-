"""Luminaire database and photometry helpers (Phase 3 — Lighting depth).

A luminaire carries a luminous-intensity distribution ``I(theta)`` in
candela per 1000 lm (cd/klm), tabulated against the angle theta from the
downward vertical (0 deg = straight down). Absolute intensity at an angle
is ``I = I_table(theta) * lumens / 1000``.

SEED PHOTOMETRY DISCLAIMER
--------------------------
The seed luminaires below carry *typical* photometry generated from
documented analytic distributions (cosine-power shapes, normalised so the
integrated flux equals 1000 lm per 1000 lm). They are suitable for
preliminary design and software verification only — manufacturer
photometry (IES/LDT files from the actual product) is required for
detailed design. Every seed entry is flagged
``verification_status="typical_photometry"`` and this is repeated in
every lighting result that uses one (see docs/TABLE_VERIFICATION.md).

Distributions are rotationally symmetric (a single C-plane). Asymmetric
distributions (e.g. road-lighting optics) are approximated by their
average symmetric equivalent and flagged as such; road lighting design
needs full photometric files and is out of scope for this phase.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field
from typing import Any

from .validation import (
    ValidationError,
    require_choice,
    require_non_empty_str,
    require_non_negative,
    require_number,
    require_positive,
    require_range,
)

PHOTOMETRY_DISCLAIMER = (
    "Seed luminaire photometry is typical (analytic distributions, not "
    "manufacturer data) — use manufacturer IES/LDT photometry for "
    "detailed design."
)

#: Angles (deg from downward vertical) at which seed tables are sampled.
TABLE_ANGLES_DEG: tuple[float, ...] = tuple(float(a) for a in range(0, 91, 5))


def _integrate_flux_per_klm(shape, step_deg: float = 0.25) -> float:
    """Integrate 2*pi*I(theta)*sin(theta) dtheta for a shape callable.

    ``shape`` maps theta in radians to a relative intensity. Simpson's
    rule on a fine grid; used only to normalise seed tables.
    """
    n = int(round(90.0 / step_deg))
    if n % 2:
        n += 1
    h = (math.pi / 2.0) / n
    total = 0.0
    for i in range(n + 1):
        theta = i * h
        coeff = 1.0 if i in (0, n) else (4.0 if i % 2 else 2.0)
        total += coeff * shape(theta) * math.sin(theta)
    return 2.0 * math.pi * total * h / 3.0


def _table_from_shape(shape) -> tuple[tuple[float, float], ...]:
    """Sample a relative shape into a cd/klm table normalised to 1000 lm."""
    scale = 1000.0 / _integrate_flux_per_klm(shape)
    return tuple(
        (angle, round(shape(math.radians(angle)) * scale, 2))
        for angle in TABLE_ANGLES_DEG
    )


def _cosine_power(exponent: float):
    return lambda theta: math.cos(theta) ** exponent


def _batwing(theta: float) -> float:
    """Wide distribution with a mild off-axis peak (batten/panel style)."""
    return (math.cos(theta) ** 0.8) * (1.0 + 0.55 * math.sin(theta) ** 2)


#: Named analytic distributions available for seed + custom luminaires.
DISTRIBUTION_SHAPES: dict[str, Any] = {
    "cosine": _cosine_power(1.0),
    "wide": _cosine_power(0.6),
    "medium": _cosine_power(1.6),
    "narrow": _cosine_power(3.0),
    "spot": _cosine_power(4.5),
    "batwing": _batwing,
    "highbay": _cosine_power(1.4),
}

DISTRIBUTION_LABELS: dict[str, tuple[str, str]] = {
    "cosine": ("Cosine (Lambertian)", "جيب تمام (لامبرتي)"),
    "wide": ("Wide", "واسع"),
    "medium": ("Medium", "متوسط"),
    "narrow": ("Narrow", "ضيق"),
    "spot": ("Spot", "مركّز"),
    "batwing": ("Batwing (wide)", "جناحي واسع"),
    "highbay": ("Highbay", "أسقف عالية"),
    "custom_table": ("Custom table", "جدول مخصص"),
    "manufacturer_file": ("Manufacturer photometry file", "ملف قياس ضوئي من المصنع"),
}

MANUFACTURER_FILE_NOTE = (
    "Photometry comes from a manufacturer IES/LDT file — verify the file "
    "matches the exact installed product, optic and lamp/LED package "
    "before professional release."
)

# ---------------------------------------------------------------------------
# Manufacturer photometry (Phase 13): I(theta, phi) from IES/LDT files.
#
# A photometry dict (produced by calculation_engine.photometry parsers)
# carries absolute candela values on a (phi, gamma) grid:
#
#   {
#     "format": "ies" | "ldt",
#     "symmetry": "axial" | "quadrant" | "half" | "full"
#                 | "plane_c0_c180" | "plane_c90_c270",
#     "vertical_angles_deg": [gamma...],      # 0 = nadir, 180 = zenith
#     "horizontal_angles_deg": [phi...],      # C-planes as stored
#     "candela_cd": [[cd...], ...],           # [phi_index][gamma_index]
#     ... metadata (manufacturer, name, watts, flux, dimensions)
#   }
#
# Phi convention: phi = 0 along plan +x (east), increasing towards +y
# (north), i.e. phi = atan2(dy, dx) of the luminaire->point direction.
# Symmetry expansion mirrors phi into the stored range before bilinear
# interpolation. The Dart mirror implements the identical rules.
# ---------------------------------------------------------------------------

PHOTOMETRY_SYMMETRIES = (
    "axial", "quadrant", "half", "full", "plane_c0_c180", "plane_c90_c270",
)


def _reduce_phi(symmetry: str, phi_deg: float) -> float:
    """Mirror ``phi_deg`` into the stored C-plane range for ``symmetry``."""
    p = phi_deg % 360.0
    if symmetry == "axial":
        return 0.0
    if symmetry == "quadrant":
        if p > 180.0:
            p = 360.0 - p
        if p > 90.0:
            p = 180.0 - p
        return p
    if symmetry in ("half", "plane_c0_c180"):
        return p if p <= 180.0 else 360.0 - p
    if symmetry == "plane_c90_c270":
        return p if 90.0 <= p <= 270.0 else (180.0 - p) % 360.0
    return p  # full


def _interp_axis(values: list[float], x: float) -> tuple[int, int, float]:
    """(i0, i1, frac) bracketing ``x`` in sorted ``values`` (clamped)."""
    if x <= values[0]:
        return 0, 0, 0.0
    if x >= values[-1]:
        return len(values) - 1, len(values) - 1, 0.0
    for i in range(len(values) - 1):
        if values[i] <= x <= values[i + 1]:
            span = values[i + 1] - values[i]
            return i, i + 1, (x - values[i]) / span if span > 0 else 0.0
    return len(values) - 1, len(values) - 1, 0.0  # pragma: no cover


def photometry_intensity_cd(
    photometry: dict[str, Any], gamma_deg: float, phi_deg: float = 0.0
) -> float:
    """Absolute luminous intensity (cd) at (gamma, phi) from file data.

    Bilinear interpolation on the stored grid after symmetry expansion.
    Gamma below the first stored angle returns the first row; gamma
    beyond the last stored angle returns 0 unless the grid reaches
    180 deg (then the last row).
    """
    gammas = [float(g) for g in photometry["vertical_angles_deg"]]
    phis = [float(p) for p in photometry["horizontal_angles_deg"]]
    candela = photometry["candela_cd"]
    symmetry = str(photometry.get("symmetry", "full"))

    if gamma_deg > gammas[-1]:
        if gammas[-1] < 180.0:
            return 0.0
        gamma_deg = gammas[-1]
    g0, g1, gf = _interp_axis(gammas, max(gamma_deg, gammas[0]))

    if symmetry == "axial" or len(phis) == 1:
        row = candela[0]
        return row[g0] + (row[g1] - row[g0]) * gf

    phi = _reduce_phi(symmetry, phi_deg)
    if symmetry == "full":
        # Wrap between the last stored plane and first plane + 360.
        if phi < phis[0]:
            phi += 360.0
        ext_phis = phis + [phis[0] + 360.0]
        ext_rows = list(candela) + [candela[0]]
        p0, p1, pf = _interp_axis(ext_phis, phi)
        rows = ext_rows
    else:
        p0, p1, pf = _interp_axis(phis, phi)
        rows = candela

    def at(pi: int) -> float:
        row = rows[pi]
        return row[g0] + (row[g1] - row[g0]) * gf

    return at(p0) + (at(p1) - at(p0)) * pf


def photometry_mean_intensity_cd(
    photometry: dict[str, Any], gamma_deg: float
) -> float:
    """Phi-averaged intensity (cd) at ``gamma_deg`` (5 deg phi samples)."""
    total = 0.0
    for k in range(72):
        total += photometry_intensity_cd(photometry, gamma_deg, k * 5.0)
    return total / 72.0


def photometry_flux(photometry: dict[str, Any]) -> tuple[float, float, float]:
    """Return ``(downward_lm, upward_lm, total_lm)`` from file data.

    Trapezoidal integration of 2*pi*Iavg(gamma)*sin(gamma) over the
    stored gamma nodes (with 0/90/180 inserted), Iavg being the
    phi-averaged intensity. Identical rule in the Dart mirror.
    """
    gammas = sorted(
        {float(g) for g in photometry["vertical_angles_deg"]}
        | {0.0, 90.0, 180.0}
    )
    gammas = [g for g in gammas if 0.0 <= g <= 180.0]
    down = 0.0
    up = 0.0
    for g0, g1 in zip(gammas, gammas[1:]):
        f0 = photometry_mean_intensity_cd(photometry, g0) * math.sin(
            math.radians(g0)
        )
        f1 = photometry_mean_intensity_cd(photometry, g1) * math.sin(
            math.radians(g1)
        )
        seg = 2.0 * math.pi * 0.5 * (f0 + f1) * math.radians(g1 - g0)
        if g1 <= 90.0:
            down += seg
        else:
            up += seg
    return down, up, down + up


def photometry_average_table(
    photometry: dict[str, Any], total_flux_lm: float
) -> tuple[tuple[float, float], ...]:
    """Rotationally averaged cd/klm table derived from file data."""
    gammas = [float(g) for g in photometry["vertical_angles_deg"]]
    points: list[tuple[float, float]] = []
    if gammas[0] > 0.0:
        gammas = [0.0] + gammas
    for g in gammas:
        mean_cd = photometry_mean_intensity_cd(photometry, g)
        points.append((g, mean_cd / total_flux_lm * 1000.0))
    return tuple(points)


def table_for_distribution(name: str) -> tuple[tuple[float, float], ...]:
    """Return the normalised cd/klm table for a named analytic shape."""
    if name not in DISTRIBUTION_SHAPES:
        raise ValidationError(
            "distribution",
            f"must be one of {sorted(DISTRIBUTION_SHAPES)}, got {name!r}",
        )
    return _table_from_shape(DISTRIBUTION_SHAPES[name])


@dataclass(frozen=True)
class Luminaire:
    """A luminaire with photometry.

    Attributes:
        id: Stable identifier (seed id or ``custom-<slug>``).
        name_en / name_ar: Display names.
        luminaire_type: Category id (``panel``, ``downlight``, ...).
        lumens: Total luminous flux (lm).
        watts: Input power (W).
        cct_k: Correlated colour temperature (K).
        cri: Colour rendering index Ra (0-100).
        distribution: Distribution id (see DISTRIBUTION_SHAPES or
            ``"custom_table"``).
        intensity_table: ``((angle_deg, cd_per_klm), ...)`` from the
            downward vertical; angles strictly increasing.
        length_mm / width_mm / height_mm: Overall dimensions (mm);
            for round luminaires length=width=diameter.
        mounting: ``recessed`` / ``surface`` / ``suspended`` /
            ``highbay`` / ``wall`` / ``pole``.
        shr_max: Maximum spacing-to-height ratio guidance for uniformity.
        verification_status: ``typical_photometry`` for seed data,
            ``user_defined`` for custom entries, ``published_specs``
            for manufacturer models whose photometry is an analytic
            distribution fitted to published lumens/beam angle, and
            ``manufacturer_file`` when a real IES/LDT file is attached.
        custom: True for user-added luminaires.
        note_en / note_ar: Free-text notes (e.g. asymmetry caveat).
        brand: Catalog brand id (``generic``, ``philips``, ...).
        source_url: Published datasheet/product source for the specs
            (required for manufacturer catalog entries).
        beam_angle_deg: Published beam angle (0 = not published).
        ip_rating: Published ingress-protection rating ("" unknown).
        cct_options_k: Published CCT options (empty = single cct_k).
        ugr_rating: Manufacturer UGR rating/limit (0 = not rated).
    """

    id: str
    name_en: str
    name_ar: str
    luminaire_type: str
    lumens: float
    watts: float
    cct_k: float
    cri: float
    distribution: str
    intensity_table: tuple[tuple[float, float], ...]
    length_mm: float = 0.0
    width_mm: float = 0.0
    height_mm: float = 0.0
    mounting: str = "surface"
    shr_max: float = 1.5
    verification_status: str = "typical_photometry"
    custom: bool = False
    note_en: str = ""
    note_ar: str = ""
    photometry: dict[str, Any] | None = None
    brand: str = "generic"
    source_url: str = ""
    beam_angle_deg: float = 0.0
    ip_rating: str = ""
    cct_options_k: tuple[float, ...] = ()
    ugr_rating: float = 0.0

    @property
    def efficacy_lm_per_w(self) -> float:
        return self.lumens / self.watts

    @property
    def luminous_area_m2(self) -> float:
        """Luminous aperture area (m2) for luminance/UGR work.

        Prefers the photometry file's luminous dimensions, then the
        overall luminaire dimensions; 0 when neither is known.
        """
        if self.photometry:
            length = float(self.photometry.get("luminous_length_m") or 0.0)
            width = float(self.photometry.get("luminous_width_m") or 0.0)
            if length > 0 and width > 0:
                return length * width
        if self.length_mm > 0 and self.width_mm > 0:
            return self.length_mm * self.width_mm / 1e6
        return 0.0

    def intensity_cd_phi(self, theta_deg: float, phi_deg: float = 0.0) -> float:
        """Absolute intensity (cd) towards (theta, phi).

        Uses manufacturer I(theta, phi) file data when attached,
        otherwise the rotationally symmetric table.
        """
        if self.photometry:
            return photometry_intensity_cd(self.photometry, theta_deg, phi_deg)
        return self.intensity_cd(theta_deg)

    def intensity_cd_per_klm(self, theta_deg: float) -> float:
        """Interpolated table intensity (cd/klm) at ``theta_deg``.

        Linear interpolation between table points. Angles beyond the
        last tabulated angle return 0 (no light assumed beyond the
        tabulated range); angles below the first point return the first
        value.
        """
        table = self.intensity_table
        if theta_deg <= table[0][0]:
            return table[0][1]
        if theta_deg >= table[-1][0]:
            return table[-1][1] if theta_deg == table[-1][0] else 0.0
        for (a0, i0), (a1, i1) in zip(table, table[1:]):
            if a0 <= theta_deg <= a1:
                if a1 == a0:
                    return i0
                return i0 + (i1 - i0) * (theta_deg - a0) / (a1 - a0)
        return 0.0  # pragma: no cover - defensive

    def intensity_cd(self, theta_deg: float) -> float:
        """Absolute luminous intensity (cd) at ``theta_deg``."""
        return self.intensity_cd_per_klm(theta_deg) * self.lumens / 1000.0

    def flux_fractions(self) -> tuple[float, float, float]:
        """Return ``(downward, upward, total)`` flux fractions.

        Integrates the tabulated distribution (trapezoidal rule on
        ``I(theta)*sin(theta)``): downward = flux into the lower
        hemisphere (theta <= 90 deg), upward = theta > 90 deg. Fractions
        are relative to the integrated total (which is ~1000 lm per
        1000 lm for normalised tables).
        """
        if self.photometry:
            down_lm, up_lm, total_lm = photometry_flux(self.photometry)
            if total_lm <= 0:
                return 0.0, 0.0, 0.0
            return down_lm / total_lm, up_lm / total_lm, total_lm
        down = 0.0
        up = 0.0
        table = self.intensity_table
        for (a0, i0), (a1, i1) in zip(table, table[1:]):
            # Split segments straddling 90 deg at the hemisphere boundary.
            points = [(a0, i0)]
            if a0 < 90.0 < a1:
                i90 = i0 + (i1 - i0) * (90.0 - a0) / (a1 - a0)
                points.append((90.0, i90))
            points.append((a1, i1))
            for (p0, v0), (p1, v1) in zip(points, points[1:]):
                seg = (
                    2.0
                    * math.pi
                    * 0.5
                    * (v0 * math.sin(math.radians(p0)) + v1 * math.sin(math.radians(p1)))
                    * math.radians(p1 - p0)
                )
                if p1 <= 90.0:
                    down += seg
                else:
                    up += seg
        total = down + up
        if total <= 0:
            return 0.0, 0.0, 0.0
        return down / total, up / total, total

    def to_dict(self) -> dict[str, Any]:
        return {
            "id": self.id,
            "name_en": self.name_en,
            "name_ar": self.name_ar,
            "luminaire_type": self.luminaire_type,
            "lumens": self.lumens,
            "watts": self.watts,
            "efficacy_lm_per_w": round(self.efficacy_lm_per_w, 2),
            "cct_k": self.cct_k,
            "cri": self.cri,
            "distribution": self.distribution,
            "intensity_table": [
                {"angle_deg": a, "cd_per_klm": i} for a, i in self.intensity_table
            ],
            "length_mm": self.length_mm,
            "width_mm": self.width_mm,
            "height_mm": self.height_mm,
            "mounting": self.mounting,
            "shr_max": self.shr_max,
            "verification_status": self.verification_status,
            "custom": self.custom,
            "note_en": self.note_en,
            "note_ar": self.note_ar,
            "photometry": self.photometry,
            "brand": self.brand,
            "source_url": self.source_url,
            "beam_angle_deg": self.beam_angle_deg,
            "ip_rating": self.ip_rating,
            "cct_options_k": list(self.cct_options_k),
            "ugr_rating": self.ugr_rating,
        }

    @classmethod
    def from_dict(cls, data: Any, *, field_prefix: str = "luminaire") -> "Luminaire":
        """Validate and build a luminaire from a plain dict (API/UI input)."""
        if not isinstance(data, dict):
            raise ValidationError(field_prefix, f"must be an object, got {data!r}")

        def f(name: str) -> str:
            return f"{field_prefix}.{name}"

        luminaire_id = require_non_empty_str(f("id"), data.get("id"))
        name_en = require_non_empty_str(f("name_en"), data.get("name_en"))
        name_ar = data.get("name_ar") or name_en
        if not isinstance(name_ar, str):
            raise ValidationError(f("name_ar"), f"must be a string, got {name_ar!r}")
        lumens = require_positive(f("lumens"), data.get("lumens"))
        watts = require_positive(f("watts"), data.get("watts"))
        cct = require_range(f("cct_k"), data.get("cct_k", 4000), 1000, 12000)
        cri = require_range(f("cri"), data.get("cri", 80), 0, 100)
        shr_max = require_positive(f("shr_max"), data.get("shr_max", 1.5))
        beam_angle = require_range(
            f("beam_angle_deg"), data.get("beam_angle_deg", 0), 0, 360
        )
        ugr_rating = require_range(
            f("ugr_rating"), data.get("ugr_rating", 0), 0, 40
        )
        raw_cct_options = data.get("cct_options_k") or []
        if not isinstance(raw_cct_options, (list, tuple)):
            raise ValidationError(f("cct_options_k"), "must be a list of CCT values")
        cct_options = tuple(
            require_range(f("cct_options_k[{i}]"), v, 1000, 12000)
            for i, v in enumerate(raw_cct_options)
        )

        distribution = data.get("distribution", "custom_table")
        raw_table = data.get("intensity_table")
        photometry = data.get("photometry")
        if photometry is not None:
            photometry = _parse_photometry(f("photometry"), photometry)
        if raw_table is None and distribution in DISTRIBUTION_SHAPES:
            table = table_for_distribution(str(distribution))
        elif raw_table is None and photometry is not None:
            _d, _u, total_lm = photometry_flux(photometry)
            table = photometry_average_table(photometry, total_lm)
            distribution = "manufacturer_file"
        else:
            table = _parse_intensity_table(f("intensity_table"), raw_table)
            if distribution not in DISTRIBUTION_SHAPES and distribution != "manufacturer_file":
                distribution = "custom_table"

        return cls(
            id=luminaire_id,
            name_en=name_en,
            name_ar=name_ar,
            luminaire_type=str(data.get("luminaire_type", "custom")),
            lumens=lumens,
            watts=watts,
            cct_k=cct,
            cri=cri,
            distribution=str(distribution),
            intensity_table=table,
            length_mm=require_non_negative(
                f("length_mm"), data.get("length_mm", 0)
            ),
            width_mm=require_non_negative(f("width_mm"), data.get("width_mm", 0)),
            height_mm=require_non_negative(
                f("height_mm"), data.get("height_mm", 0)
            ),
            mounting=str(data.get("mounting", "surface")),
            shr_max=shr_max,
            verification_status=str(
                data.get("verification_status", "user_defined")
            ),
            custom=bool(data.get("custom", True)),
            note_en=str(data.get("note_en", "")),
            note_ar=str(data.get("note_ar", "")),
            photometry=photometry,
            brand=str(data.get("brand", "generic")),
            source_url=str(data.get("source_url", "")),
            beam_angle_deg=beam_angle,
            ip_rating=str(data.get("ip_rating", "")),
            cct_options_k=cct_options,
            ugr_rating=ugr_rating,
        )


def _parse_intensity_table(
    field_name: str, raw: Any
) -> tuple[tuple[float, float], ...]:
    if not isinstance(raw, (list, tuple)) or not raw:
        raise ValidationError(
            field_name, "must be a non-empty list of angle/intensity points"
        )
    points: list[tuple[float, float]] = []
    for idx, entry in enumerate(raw):
        if isinstance(entry, dict):
            angle = entry.get("angle_deg")
            value = entry.get("cd_per_klm")
        elif isinstance(entry, (list, tuple)) and len(entry) == 2:
            angle, value = entry
        else:
            raise ValidationError(
                f"{field_name}[{idx}]",
                "must be {angle_deg, cd_per_klm} or [angle_deg, cd_per_klm]",
            )
        angle_f = require_range(
            f"{field_name}[{idx}].angle_deg", angle, 0, 180
        )
        value_f = require_non_negative(
            f"{field_name}[{idx}].cd_per_klm", value
        )
        points.append((angle_f, value_f))
    angles = [a for a, _ in points]
    if angles != sorted(angles) or len(set(angles)) != len(angles):
        raise ValidationError(field_name, "angles must be strictly increasing")
    if all(v == 0 for _, v in points):
        raise ValidationError(field_name, "at least one intensity must be > 0")
    return tuple(points)


def _parse_photometry(field_name: str, raw: Any) -> dict[str, Any]:
    """Validate a photometry dict (IES/LDT import payload)."""
    if not isinstance(raw, dict):
        raise ValidationError(field_name, "must be an object")
    gammas_raw = raw.get("vertical_angles_deg")
    phis_raw = raw.get("horizontal_angles_deg")
    candela_raw = raw.get("candela_cd")
    if not isinstance(gammas_raw, (list, tuple)) or not gammas_raw:
        raise ValidationError(f"{field_name}.vertical_angles_deg", "must be a non-empty list")
    if not isinstance(phis_raw, (list, tuple)) or not phis_raw:
        raise ValidationError(f"{field_name}.horizontal_angles_deg", "must be a non-empty list")
    gammas = [
        require_range(f"{field_name}.vertical_angles_deg[{i}]", g, 0, 180)
        for i, g in enumerate(gammas_raw)
    ]
    phis = [
        require_range(f"{field_name}.horizontal_angles_deg[{i}]", p, 0, 360)
        for i, p in enumerate(phis_raw)
    ]
    if gammas != sorted(gammas) or len(set(gammas)) != len(gammas):
        raise ValidationError(f"{field_name}.vertical_angles_deg", "must be strictly increasing")
    if phis != sorted(phis) or len(set(phis)) != len(phis):
        raise ValidationError(f"{field_name}.horizontal_angles_deg", "must be strictly increasing")
    if not isinstance(candela_raw, (list, tuple)) or len(candela_raw) != len(phis):
        raise ValidationError(
            f"{field_name}.candela_cd", "must hold one row per horizontal angle"
        )
    candela: list[list[float]] = []
    for i, row in enumerate(candela_raw):
        if not isinstance(row, (list, tuple)) or len(row) != len(gammas):
            raise ValidationError(
                f"{field_name}.candela_cd[{i}]",
                "must hold one value per vertical angle",
            )
        candela.append(
            [
                require_non_negative(f"{field_name}.candela_cd[{i}][{j}]", v)
                for j, v in enumerate(row)
            ]
        )
    if all(v == 0 for row in candela for v in row):
        raise ValidationError(f"{field_name}.candela_cd", "at least one value must be > 0")
    symmetry = require_choice(
        f"{field_name}.symmetry", str(raw.get("symmetry", "full")), PHOTOMETRY_SYMMETRIES
    )
    out = dict(raw)
    out["vertical_angles_deg"] = gammas
    out["horizontal_angles_deg"] = phis
    out["candela_cd"] = candela
    out["symmetry"] = symmetry
    return out


# ---------------------------------------------------------------------------
# Seed luminaires (typical photometry — see module disclaimer)
# ---------------------------------------------------------------------------


def _seed(
    luminaire_id: str,
    name_en: str,
    name_ar: str,
    luminaire_type: str,
    lumens: float,
    watts: float,
    distribution: str,
    *,
    cct_k: float = 4000,
    cri: float = 80,
    length_mm: float = 0,
    width_mm: float = 0,
    height_mm: float = 0,
    mounting: str = "surface",
    shr_max: float = 1.5,
    note_en: str = "",
    note_ar: str = "",
    brand: str = "generic",
    source_url: str = "",
    beam_angle_deg: float = 0.0,
    ip_rating: str = "",
    cct_options_k: tuple[float, ...] = (),
    ugr_rating: float = 0.0,
    verification_status: str = "typical_photometry",
    photometry: dict | None = None,
) -> Luminaire:
    return Luminaire(
        id=luminaire_id,
        name_en=name_en,
        name_ar=name_ar,
        luminaire_type=luminaire_type,
        lumens=lumens,
        watts=watts,
        cct_k=cct_k,
        cri=cri,
        distribution=distribution,
        intensity_table=table_for_distribution(distribution),
        length_mm=length_mm,
        width_mm=width_mm,
        height_mm=height_mm,
        mounting=mounting,
        shr_max=shr_max,
        verification_status=verification_status,
        custom=False,
        note_en=note_en,
        note_ar=note_ar,
        brand=brand,
        source_url=source_url,
        beam_angle_deg=beam_angle_deg,
        ip_rating=ip_rating,
        cct_options_k=cct_options_k,
        ugr_rating=ugr_rating,
        photometry=photometry,
    )


SEED_LUMINAIRES: dict[str, Luminaire] = {
    lum.id: lum
    for lum in [
        _seed(
            "led_panel_600x600_36w",
            "LED panel 600x600, 36 W",
            "لوح LED ٦٠٠×٦٠٠، ٣٦ واط",
            "panel", 3600, 36, "cosine",
            length_mm=595, width_mm=595, height_mm=10, mounting="recessed",
        ),
        _seed(
            "led_panel_1200x300_36w",
            "LED panel 1200x300, 36 W",
            "لوح LED ١٢٠٠×٣٠٠، ٣٦ واط",
            "panel", 3600, 36, "cosine",
            length_mm=1195, width_mm=295, height_mm=10, mounting="recessed",
        ),
        _seed(
            "led_downlight_18w",
            "LED downlight 18 W",
            "داون لايت LED ١٨ واط",
            "downlight", 1800, 18, "medium",
            length_mm=170, width_mm=170, height_mm=90, mounting="recessed",
        ),
        _seed(
            "led_downlight_12w",
            "LED downlight 12 W",
            "داون لايت LED ١٢ واط",
            "downlight", 1100, 12, "narrow",
            length_mm=145, width_mm=145, height_mm=80, mounting="recessed",
        ),
        _seed(
            "led_batten_1200_40w",
            "LED batten 1200 mm, 40 W",
            "وحدة خطية LED ١٢٠٠ مم، ٤٠ واط",
            "batten", 4400, 40, "batwing",
            length_mm=1200, width_mm=75, height_mm=65, mounting="surface",
        ),
        _seed(
            "led_tube_batten_18w",
            "LED tube batten 1200 mm, 18 W",
            "وحدة أنبوب LED ١٢٠٠ مم، ١٨ واط",
            "batten", 1800, 18, "wide",
            length_mm=1200, width_mm=55, height_mm=45, mounting="surface",
        ),
        _seed(
            "led_highbay_150w",
            "LED highbay 150 W",
            "هاي باي LED ١٥٠ واط",
            "highbay", 21000, 150, "highbay",
            cct_k=5000, length_mm=320, width_mm=320, height_mm=180,
            mounting="highbay", shr_max=1.2,
        ),
        _seed(
            "led_highbay_100w",
            "LED highbay 100 W",
            "هاي باي LED ١٠٠ واط",
            "highbay", 14000, 100, "medium",
            cct_k=5000, length_mm=280, width_mm=280, height_mm=160,
            mounting="highbay", shr_max=1.2,
        ),
        _seed(
            "led_street_80w",
            "LED street light 80 W",
            "كشاف شارع LED ٨٠ واط",
            "street", 10400, 80, "wide",
            cct_k=4000, length_mm=550, width_mm=220, height_mm=90,
            mounting="pole", shr_max=1.5,
            note_en=(
                "Real street optics are asymmetric; this symmetric "
                "approximation is for area-lighting estimates only. Road "
                "lighting design needs full manufacturer photometry."
            ),
            note_ar=(
                "بصريات كشافات الشوارع الحقيقية غير متماثلة؛ هذا التقريب "
                "المتماثل لتقديرات إضاءة المساحات فقط. تصميم إضاءة الطرق "
                "يحتاج بيانات ضوئية كاملة من المصنع."
            ),
        ),
        _seed(
            "led_flood_50w",
            "LED floodlight 50 W",
            "كشاف غامر LED ٥٠ واط",
            "flood", 5500, 50, "medium",
            cct_k=5000, length_mm=220, width_mm=180, height_mm=60,
            mounting="surface", shr_max=1.2,
        ),
        _seed(
            "led_bulkhead_15w",
            "LED bulkhead 15 W",
            "وحدة حائط LED ١٥ واط",
            "bulkhead", 1500, 15, "wide",
            length_mm=300, width_mm=120, height_mm=90, mounting="wall",
        ),
        _seed(
            "led_emergency_3w",
            "Emergency luminaire 3 W (escape route)",
            "وحدة إضاءة طوارئ ٣ واط (ممرات الهروب)",
            "emergency", 300, 3, "wide",
            cct_k=4000, cri=70, length_mm=280, width_mm=110, height_mm=55,
            mounting="surface", shr_max=2.0,
            note_en=(
                "Lumens are the emergency-mode output; verify the "
                "maintained output at end of rated duration from the "
                "manufacturer datasheet."
            ),
            note_ar=(
                "الفيض الضوئي هو خرج وضع الطوارئ؛ تحقق من الخرج المحافظ "
                "عليه في نهاية المدة المقننة من بيانات المصنع."
            ),
        ),
        _seed(
            "led_spot_7w",
            "LED spot 7 W",
            "سبوت LED ٧ واط",
            "spot", 600, 7, "spot",
            cct_k=3000, cri=90, length_mm=85, width_mm=85, height_mm=70,
            mounting="recessed", shr_max=1.0,
        ),
    ]
}


def get_seed_luminaire(luminaire_id: str) -> Luminaire:
    """Return a seed luminaire by id, raising ValidationError if unknown."""
    luminaire = SEED_LUMINAIRES.get(luminaire_id)
    if luminaire is None:
        known = ", ".join(sorted(SEED_LUMINAIRES))
        raise ValidationError(
            "luminaire_id", f"unknown luminaire {luminaire_id!r}; known: {known}"
        )
    return luminaire


def resolve_luminaire(
    luminaire: Any = None, luminaire_id: Any = None
) -> Luminaire:
    """Resolve calculator luminaire input to a :class:`Luminaire`.

    Accepts an inline ``luminaire`` dict (custom / API-supplied) or a
    ``luminaire_id`` referencing the seed database. Exactly one must be
    given.
    """
    if luminaire is not None and luminaire_id is not None:
        raise ValidationError(
            "luminaire", "give either luminaire or luminaire_id, not both"
        )
    if luminaire is not None:
        if isinstance(luminaire, Luminaire):
            return luminaire
        return Luminaire.from_dict(luminaire)
    if luminaire_id is not None:
        return get_seed_luminaire(
            require_non_empty_str("luminaire_id", luminaire_id)
        )
    raise ValidationError(
        "luminaire_id", "is required (or pass an inline luminaire object)"
    )
