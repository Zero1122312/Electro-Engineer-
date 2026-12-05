"""Constants and reference tables for the Electro Engineer calculation engine.

IMPORTANT DATA DISCLAIMER
-------------------------
The tabulated ampacities (Iz0) below are *typical published values* for
reference method C (clipped direct), multicore cables, 30 degC ambient.
They are typical values — verify against licensed current IEC 60364-5-52 /
Egyptian code before professional release. The same disclaimer is attached
to every cable-sizing result produced by this engine.

Utilisation-factor (UF) tables are likewise typical values for a direct
distribution luminaire; manufacturer photometry is required for detailed
lighting design.
"""

from __future__ import annotations

import math
from typing import Any

from .validation import ValidationError

SQRT3 = math.sqrt(3.0)

# ---------------------------------------------------------------------------
# Standard sizes
# ---------------------------------------------------------------------------

STANDARD_CABLE_SIZES_MM2: list[float] = [
    1.5, 2.5, 4, 6, 10, 16, 25, 35, 50, 70, 95, 120, 150, 185, 240, 300,
]

STANDARD_BREAKER_SIZES_A: list[int] = [
    6, 10, 16, 20, 25, 32, 40, 50, 63, 80, 100, 125, 160, 200, 250, 315, 400,
    500, 630,
]

STANDARD_TRANSFORMER_SIZES_KVA: list[int] = [
    25, 50, 75, 100, 125, 160, 200, 250, 315, 400, 500, 630, 800, 1000, 1250,
    1600, 2000, 2500,
]

# ---------------------------------------------------------------------------
# Materials and insulation
# ---------------------------------------------------------------------------

MATERIALS = ("Cu", "Al")
INSULATIONS = ("PVC", "XLPE")

# Maximum conductor operating temperature (degC) per insulation type.
TMAX_C: dict[str, float] = {"PVC": 70.0, "XLPE": 90.0}

# DC resistivity at 20 degC, ohm*mm2/m.
RESISTIVITY_OHM_MM2_PER_M: dict[str, float] = {"Cu": 0.0175, "Al": 0.0282}

# Temperature coefficient of resistance at 20 degC, 1/degC.
ALPHA_PER_C: dict[str, float] = {"Cu": 0.00393, "Al": 0.00403}

# Short-circuit adiabatic k factors (S >= Isc * sqrt(t) / k), per
# IEC 60364-4-43 for the conductor/insulation combinations below.
K_FACTORS: dict[tuple[str, str], float] = {
    ("Cu", "PVC"): 115.0,
    ("Cu", "XLPE"): 143.0,
    ("Al", "PVC"): 76.0,
    ("Al", "XLPE"): 94.0,
}

# ---------------------------------------------------------------------------
# Tabulated ampacity Iz0 (A), reference method C clipped direct, multicore,
# 30 degC ambient. TYPICAL VALUES — verify against licensed current
# IEC 60364-5-52 / Egyptian code before professional release.
# Aluminium sizes below 16 mm2 are not offered.
# ---------------------------------------------------------------------------

AMPACITY_DISCLAIMER = (
    "Tabulated ampacities (Iz0) are typical values for reference method C "
    "(clipped direct), multicore, 30 °C — verify against licensed current "
    "IEC 60364-5-52 / Egyptian code before professional release."
)

AMPACITY_IZ0_A: dict[tuple[str, str], dict[float, float]] = {
    ("Cu", "PVC"): {
        1.5: 15.5, 2.5: 21, 4: 28, 6: 36, 10: 50, 16: 66, 25: 83, 35: 103,
        50: 125, 70: 160, 95: 194, 120: 220, 150: 250, 185: 280, 240: 330,
        300: 380,
    },
    ("Cu", "XLPE"): {
        1.5: 18, 2.5: 24, 4: 32, 6: 41, 10: 57, 16: 76, 25: 96, 35: 119,
        50: 144, 70: 184, 95: 223, 120: 259, 150: 294, 185: 341, 240: 403,
        300: 461,
    },
    ("Al", "PVC"): {
        16: 51, 25: 65, 35: 81, 50: 98, 70: 125, 95: 152, 120: 172,
        150: 196, 185: 219, 240: 258, 300: 297,
    },
    ("Al", "XLPE"): {
        16: 60, 25: 76, 35: 94, 50: 114, 70: 146, 95: 176, 120: 205,
        150: 233, 185: 268, 240: 317, 300: 363,
    },
}

# ---------------------------------------------------------------------------
# Correction factors
# ---------------------------------------------------------------------------

# Grouping factors kg by number of grouped circuits (typical values).
GROUPING_FACTORS: dict[int, float] = {
    1: 1.00, 2: 0.80, 3: 0.70, 4: 0.65, 5: 0.60, 6: 0.57, 7: 0.54, 8: 0.52,
    9: 0.50, 12: 0.45, 16: 0.41, 20: 0.38,
}

MAX_GROUPED_CIRCUITS = 20

# ---------------------------------------------------------------------------
# Lighting utilisation factors (typical, direct-distribution luminaire).
# Manufacturer photometry required for detailed design.
# ---------------------------------------------------------------------------

UF_DISCLAIMER = (
    "Utilisation factors are typical values for a direct-distribution "
    "luminaire — manufacturer photometry (IES/LDT) is required for "
    "detailed lighting design."
)

UF_TABLES: dict[str, dict[float, float]] = {
    "70/50/20": {
        0.6: 0.37, 0.8: 0.46, 1.0: 0.52, 1.25: 0.58, 1.5: 0.63, 2.0: 0.70,
        2.5: 0.75, 3.0: 0.79, 4.0: 0.84, 5.0: 0.87,
    },
    "50/30/20": {
        0.6: 0.33, 0.8: 0.41, 1.0: 0.47, 1.25: 0.53, 1.5: 0.58, 2.0: 0.65,
        2.5: 0.70, 3.0: 0.74, 4.0: 0.79, 5.0: 0.82,
    },
    "30/10/10": {
        0.6: 0.29, 0.8: 0.36, 1.0: 0.41, 1.25: 0.47, 1.5: 0.51, 2.0: 0.58,
        2.5: 0.63, 3.0: 0.67, 4.0: 0.72, 5.0: 0.75,
    },
}

REFLECTANCE_SETS: list[str] = list(UF_TABLES.keys())


# ---------------------------------------------------------------------------
# Normalisation helpers
# ---------------------------------------------------------------------------


def normalize_material(field: str, value: Any) -> str:
    """Normalise a conductor material to ``"Cu"`` or ``"Al"``."""
    if isinstance(value, str):
        cleaned = value.strip().lower()
        if cleaned == "cu":
            return "Cu"
        if cleaned == "al":
            return "Al"
    raise ValidationError(field, f"must be 'Cu' or 'Al', got {value!r}", code="err_choice")


def normalize_insulation(field: str, value: Any) -> str:
    """Normalise an insulation type to ``"PVC"`` or ``"XLPE"``."""
    if isinstance(value, str):
        cleaned = value.strip().upper()
        if cleaned in INSULATIONS:
            return cleaned
    raise ValidationError(field, f"must be 'PVC' or 'XLPE', got {value!r}", code="err_choice")


# ---------------------------------------------------------------------------
# Lookup helpers
# ---------------------------------------------------------------------------


def available_cable_sizes(material: str, insulation: str) -> list[float]:
    """Return the sorted cable sizes offered for a material/insulation pair."""
    return sorted(AMPACITY_IZ0_A[(material, insulation)].keys())


def ampacity_iz0(material: str, insulation: str, size_mm2: float) -> float:
    """Return the tabulated ampacity Iz0 (A) for an offered cable size."""
    return AMPACITY_IZ0_A[(material, insulation)][size_mm2]


def temperature_correction_factor(insulation: str, ambient_temp_c: float) -> float:
    """Air temperature correction factor kt = sqrt((Tmax - Ta) / (Tmax - 30)).

    Assumes ``ambient_temp_c`` has already been validated
    (-10..60 degC and below Tmax).
    """
    tmax = TMAX_C[insulation]
    return math.sqrt((tmax - ambient_temp_c) / (tmax - 30.0))


def grouping_factor(grouped_circuits: int) -> tuple[float, bool]:
    """Return ``(kg, exact)`` for a grouped-circuit count.

    For counts between tabulated keys the next-lower factor (i.e. the factor
    of the next higher tabulated count) is used, which is conservative.
    ``exact`` is ``False`` in that case so callers can note the assumption.
    Assumes the count has been validated (1..20).
    """
    if grouped_circuits in GROUPING_FACTORS:
        return GROUPING_FACTORS[grouped_circuits], True
    for key in sorted(GROUPING_FACTORS):
        if key > grouped_circuits:
            return GROUPING_FACTORS[key], False
    # Unreachable for validated counts (max key is 20).
    return GROUPING_FACTORS[MAX_GROUPED_CIRCUITS], False


def resistivity_at_temp(material: str, temp_c: float) -> float:
    """Conductor resistivity at ``temp_c``: rhoT = rho20 * (1 + alpha*(T-20))."""
    rho20 = RESISTIVITY_OHM_MM2_PER_M[material]
    alpha = ALPHA_PER_C[material]
    return rho20 * (1.0 + alpha * (temp_c - 20.0))


def smallest_breaker_at_least(current_a: float) -> int | None:
    """Smallest standard breaker rating >= ``current_a`` (None above 630 A)."""
    for rating in STANDARD_BREAKER_SIZES_A:
        if rating >= current_a:
            return rating
    return None


def smallest_transformer_at_least(kva: float) -> int | None:
    """Smallest standard transformer rating >= ``kva`` (None above 2500 kVA)."""
    for rating in STANDARD_TRANSFORMER_SIZES_KVA:
        if rating >= kva:
            return rating
    return None


def utilisation_factor(reflectance_set: str, room_index_k: float) -> tuple[float, str | None]:
    """Interpolated utilisation factor for a room index K.

    Returns ``(uf, clamp)`` where ``clamp`` is ``"low"`` when K < 0.6 (the
    0.6 value is used), ``"high"`` when K > 5.0 (the 5.0 value is used) and
    ``None`` when K lies inside the table (linear interpolation).
    """
    table = UF_TABLES[reflectance_set]
    points = sorted(table.keys())
    if room_index_k < points[0]:
        return table[points[0]], "low"
    if room_index_k > points[-1]:
        return table[points[-1]], "high"
    for lower, upper in zip(points, points[1:]):
        if lower <= room_index_k <= upper:
            if upper == lower:
                return table[lower], None
            fraction = (room_index_k - lower) / (upper - lower)
            uf = table[lower] + fraction * (table[upper] - table[lower])
            return uf, None
    return table[points[-1]], None  # pragma: no cover - defensive
