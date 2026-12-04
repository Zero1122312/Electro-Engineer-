"""Elsewedy Cables (Egypt) LV cable data — GENERATED from
knowledge_core/elsewedy_cables.json (dataset elsewedy-eg-1) by the
extraction task of 2026-12-04. Do not hand-edit values; regenerate from
the JSON dataset and re-run tests.

Source: Elsewedy Cables "Power Cables Catalogue" (no printed edition;
PDF created 2024-01-02), 170 pp. Ampacities per IEC 60287 at the
catalog p.18 conditions (air 30 C shaded / ground 20 C, soil
1.0 K.m/W, depth 0.5 m, 50 Hz, unity load factor).

STATUS: APPROVED Egyptian reference — signed off by Mohamed on
2026-12-04 (docs/TABLE_VERIFICATION.md section 2.26, rows 39-46).
The engine default reference is "elsewedy_eg" (installation default
"free_air"); "iec_typical" remains selectable. Anomaly A1 (p.63
single-core Cu/PVC 10 mm2 free-air prints "9") is dispositioned as a
print error for 69 A; results selecting Cu/PVC 10 mm2 in free air
carry an A1 warning. Manufacturer data does not by itself establish
Egyptian Code compliance (separate future sign-off item).
"""
from __future__ import annotations

import math

ELSEWEDY_CITATION = "Elsewedy Power Cables Catalogue (PDF 2024)"

# Multicore unarmoured 0.6/1 kV ratings (A): ground / duct / free_air.
# Pages: Cu/PVC p.70, Al/PVC p.72, Cu/XLPE p.88, Al/XLPE p.90.
ELSEWEDY_MC_RATINGS: dict[tuple[str, str, int], dict[float, dict[str, int]]] = {('Cu', 'PVC', 2): {1.5: {'ground': 34, 'duct': 25, 'free_air': 21}, 2.5: {'ground': 43, 'duct': 33, 'free_air': 29}, 4.0: {'ground': 57, 'duct': 42, 'free_air': 41}, 6.0: {'ground': 72, 'duct': 53, 'free_air': 52}, 10.0: {'ground': 93, 'duct': 73, 'free_air': 69}, 16.0: {'ground': 122, 'duct': 86, 'free_air': 92}, 25.0: {'ground': 156, 'duct': 114, 'free_air': 121}, 35.0: {'ground': 189, 'duct': 137, 'free_air': 149}, 50.0: {'ground': 236, 'duct': 165, 'free_air': 186}, 70.0: {'ground': 287, 'duct': 204, 'free_air': 230}, 95.0: {'ground': 346, 'duct': 249, 'free_air': 287}, 120.0: {'ground': 396, 'duct': 287, 'free_air': 336}, 150.0: {'ground': 443, 'duct': 325, 'free_air': 383}, 185.0: {'ground': 503, 'duct': 373, 'free_air': 446}, 240.0: {'ground': 582, 'duct': 439, 'free_air': 528}, 300.0: {'ground': 653, 'duct': 497, 'free_air': 601}}, ('Cu', 'PVC', 3): {1.5: {'ground': 27, 'duct': 21, 'free_air': 20}, 2.5: {'ground': 35, 'duct': 27, 'free_air': 24}, 4.0: {'ground': 46, 'duct': 36, 'free_air': 34}, 6.0: {'ground': 59, 'duct': 43, 'free_air': 43}, 10.0: {'ground': 78, 'duct': 57, 'free_air': 59}, 16.0: {'ground': 98, 'duct': 71, 'free_air': 80}, 25.0: {'ground': 130, 'duct': 94, 'free_air': 102}, 35.0: {'ground': 156, 'duct': 114, 'free_air': 125}, 50.0: {'ground': 189, 'duct': 136, 'free_air': 151}, 70.0: {'ground': 232, 'duct': 169, 'free_air': 191}, 95.0: {'ground': 278, 'duct': 205, 'free_air': 235}, 120.0: {'ground': 315, 'duct': 234, 'free_air': 270}, 150.0: {'ground': 354, 'duct': 266, 'free_air': 310}, 185.0: {'ground': 399, 'duct': 303, 'free_air': 357}, 240.0: {'ground': 462, 'duct': 357, 'free_air': 423}, 300.0: {'ground': 521, 'duct': 406, 'free_air': 486}}, ('Cu', 'XLPE', 2): {1.5: {'ground': 41, 'duct': 31, 'free_air': 28}, 2.5: {'ground': 50, 'duct': 39, 'free_air': 38}, 4.0: {'ground': 68, 'duct': 49, 'free_air': 52}, 6.0: {'ground': 86, 'duct': 64, 'free_air': 67}, 10.0: {'ground': 112, 'duct': 85, 'free_air': 89}, 16.0: {'ground': 144, 'duct': 102, 'free_air': 118}, 25.0: {'ground': 188, 'duct': 133, 'free_air': 154}, 35.0: {'ground': 227, 'duct': 162, 'free_air': 189}, 50.0: {'ground': 276, 'duct': 193, 'free_air': 230}, 70.0: {'ground': 337, 'duct': 236, 'free_air': 286}, 95.0: {'ground': 405, 'duct': 288, 'free_air': 357}, 120.0: {'ground': 463, 'duct': 336, 'free_air': 419}, 150.0: {'ground': 519, 'duct': 378, 'free_air': 478}, 185.0: {'ground': 590, 'duct': 438, 'free_air': 560}, 240.0: {'ground': 682, 'duct': 513, 'free_air': 663}, 300.0: {'ground': 767, 'duct': 582, 'free_air': 757}}, ('Cu', 'XLPE', 3): {1.5: {'ground': 31, 'duct': 25, 'free_air': 23}, 2.5: {'ground': 42, 'duct': 33, 'free_air': 34}, 4.0: {'ground': 54, 'duct': 39, 'free_air': 44}, 6.0: {'ground': 68, 'duct': 49, 'free_air': 53}, 10.0: {'ground': 89, 'duct': 65, 'free_air': 72}, 16.0: {'ground': 116, 'duct': 82, 'free_air': 95}, 25.0: {'ground': 153, 'duct': 110, 'free_air': 126}, 35.0: {'ground': 184, 'duct': 132, 'free_air': 156}, 50.0: {'ground': 220, 'duct': 157, 'free_air': 186}, 70.0: {'ground': 270, 'duct': 195, 'free_air': 236}, 95.0: {'ground': 324, 'duct': 236, 'free_air': 290}, 120.0: {'ground': 368, 'duct': 272, 'free_air': 337}, 150.0: {'ground': 410, 'duct': 307, 'free_air': 383}, 185.0: {'ground': 464, 'duct': 351, 'free_air': 441}, 240.0: {'ground': 537, 'duct': 414, 'free_air': 524}, 300.0: {'ground': 605, 'duct': 471, 'free_air': 602}}, ('Al', 'PVC', 2): {16.0: {'ground': 94, 'duct': 68, 'free_air': 71}, 25.0: {'ground': 121, 'duct': 88, 'free_air': 94}, 35.0: {'ground': 147, 'duct': 106, 'free_air': 116}, 50.0: {'ground': 174, 'duct': 128, 'free_air': 141}, 70.0: {'ground': 214, 'duct': 158, 'free_air': 178}, 95.0: {'ground': 256, 'duct': 191, 'free_air': 218}, 120.0: {'ground': 292, 'duct': 221, 'free_air': 253}, 150.0: {'ground': 327, 'duct': 249, 'free_air': 288}, 185.0: {'ground': 370, 'duct': 287, 'free_air': 333}, 240.0: {'ground': 429, 'duct': 338, 'free_air': 394}, 300.0: {'ground': 486, 'duct': 386, 'free_air': 455}}, ('Al', 'PVC', 3): {16.0: {'ground': 78, 'duct': 56, 'free_air': 59}, 25.0: {'ground': 101, 'duct': 73, 'free_air': 79}, 35.0: {'ground': 121, 'duct': 89, 'free_air': 97}, 50.0: {'ground': 147, 'duct': 106, 'free_air': 117}, 70.0: {'ground': 180, 'duct': 131, 'free_air': 148}, 95.0: {'ground': 216, 'duct': 159, 'free_air': 182}, 120.0: {'ground': 245, 'duct': 182, 'free_air': 210}, 150.0: {'ground': 275, 'duct': 206, 'free_air': 241}, 185.0: {'ground': 311, 'duct': 236, 'free_air': 278}, 240.0: {'ground': 362, 'duct': 279, 'free_air': 331}, 300.0: {'ground': 409, 'duct': 318, 'free_air': 381}}, ('Al', 'XLPE', 2): {16.0: {'ground': 113, 'duct': 79, 'free_air': 89}, 25.0: {'ground': 146, 'duct': 103, 'free_air': 119}, 35.0: {'ground': 176, 'duct': 126, 'free_air': 147}, 50.0: {'ground': 209, 'duct': 151, 'free_air': 179}, 70.0: {'ground': 257, 'duct': 188, 'free_air': 227}, 95.0: {'ground': 307, 'duct': 227, 'free_air': 278}, 120.0: {'ground': 350, 'duct': 262, 'free_air': 324}, 150.0: {'ground': 392, 'duct': 297, 'free_air': 370}, 185.0: {'ground': 444, 'duct': 340, 'free_air': 428}, 240.0: {'ground': 516, 'duct': 402, 'free_air': 509}, 300.0: {'ground': 585, 'duct': 462, 'free_air': 589}}, ('Al', 'XLPE', 3): {16.0: {'ground': 92, 'duct': 65, 'free_air': 73}, 25.0: {'ground': 118, 'duct': 86, 'free_air': 98}, 35.0: {'ground': 142, 'duct': 103, 'free_air': 121}, 50.0: {'ground': 171, 'duct': 121, 'free_air': 145}, 70.0: {'ground': 209, 'duct': 151, 'free_air': 183}, 95.0: {'ground': 251, 'duct': 183, 'free_air': 225}, 120.0: {'ground': 286, 'duct': 211, 'free_air': 262}, 150.0: {'ground': 319, 'duct': 239, 'free_air': 297}, 185.0: {'ground': 361, 'duct': 274, 'free_air': 344}, 240.0: {'ground': 420, 'duct': 323, 'free_air': 409}, 300.0: {'ground': 474, 'duct': 369, 'free_air': 471}}}
ELSEWEDY_MC_PAGE: dict[tuple[str, str], int] = {('Cu', 'PVC'): 70, ('Al', 'PVC'): 72, ('Cu', 'XLPE'): 88, ('Al', 'XLPE'): 90}
# Max conductor DC resistance at 20 C (ohm/km), multicore tables.
ELSEWEDY_R_DC20: dict[str, dict[float, float]] = {'Cu': {1.5: 12.1, 2.5: 7.41, 4.0: 4.61, 6.0: 3.08, 10.0: 1.83, 16.0: 1.15, 25.0: 0.727, 35.0: 0.524, 50.0: 0.387, 70.0: 0.268, 95.0: 0.193, 120.0: 0.153, 150.0: 0.124, 185.0: 0.0991, 240.0: 0.0754, 300.0: 0.0601}, 'Al': {16.0: 1.91, 25.0: 1.2, 35.0: 0.868, 50.0: 0.641, 70.0: 0.443, 95.0: 0.32, 120.0: 0.253, 150.0: 0.206, 185.0: 0.164, 240.0: 0.125, 300.0: 0.1}}
# Table 19 voltage drop, multicore 0.6/1 kV (mV/A/m, pf 0.8, 50 Hz, Tmax), p.27.
ELSEWEDY_VD19_MV_A_M: dict[tuple[str, str], dict[float, float]] = {('Cu', 'PVC'): {1.5: 20.175, 2.5: 12.392, 4.0: 7.749, 6.0: 5.207, 10.0: 3.13, 16.0: 1.998, 25.0: 1.296, 35.0: 0.957, 50.0: 0.726, 70.0: 0.527, 95.0: 0.402, 120.0: 0.334, 150.0: 0.287, 185.0: 0.246, 240.0: 0.207, 300.0: 0.182}, ('Cu', 'XLPE'): {1.5: 21.489, 2.5: 13.195, 4.0: 8.242, 6.0: 5.534, 10.0: 3.322, 16.0: 2.117, 25.0: 1.37, 35.0: 1.009, 50.0: 0.764, 70.0: 0.553, 95.0: 0.418, 120.0: 0.347, 150.0: 0.297, 185.0: 0.254, 240.0: 0.212, 300.0: 0.185}, ('Al', 'PVC'): {16.0: 3.271, 25.0: 2.089, 35.0: 1.533, 50.0: 1.152, 70.0: 0.82, 95.0: 0.615, 120.0: 0.501, 150.0: 0.423, 185.0: 0.354, 240.0: 0.289, 300.0: 0.247}, ('Al', 'XLPE'): {16.0: 3.478, 25.0: 2.218, 35.0: 1.625, 50.0: 1.218, 70.0: 0.866, 95.0: 0.646, 120.0: 0.526, 150.0: 0.443, 185.0: 0.369, 240.0: 0.3, 300.0: 0.255}}
# Tables 14-17 short-circuit current at 1 s (kA), pp.24-25.
ELSEWEDY_SC_1S_KA: dict[tuple[str, str], dict[float, float]] = {('Cu', 'PVC'): {1.5: 0.2, 2.5: 0.3, 4.0: 0.5, 6.0: 0.7, 10.0: 1.2, 16.0: 1.8, 25.0: 2.9, 35.0: 4.0, 50.0: 5.8, 70.0: 8.1, 95.0: 10.9, 120.0: 13.8, 150.0: 17.3, 185.0: 21.3, 240.0: 27.6, 300.0: 34.5}, ('Cu', 'XLPE'): {1.5: 0.2, 2.5: 0.4, 4.0: 0.6, 6.0: 0.9, 10.0: 1.4, 16.0: 2.3, 25.0: 3.6, 35.0: 5.0, 50.0: 7.2, 70.0: 10.0, 95.0: 13.6, 120.0: 17.2, 150.0: 21.5, 185.0: 26.5, 240.0: 34.3, 300.0: 42.9}, ('Al', 'PVC'): {1.5: 0.1, 2.5: 0.2, 4.0: 0.3, 6.0: 0.5, 10.0: 0.8, 16.0: 1.2, 25.0: 1.9, 35.0: 2.7, 50.0: 3.8, 70.0: 5.3, 95.0: 7.2, 120.0: 9.1, 150.0: 11.4, 185.0: 14.1, 240.0: 18.2, 300.0: 22.8}, ('Al', 'XLPE'): {1.5: 0.1, 2.5: 0.2, 4.0: 0.4, 6.0: 0.6, 10.0: 0.9, 16.0: 1.5, 25.0: 2.4, 35.0: 3.3, 50.0: 4.7, 70.0: 6.6, 95.0: 9.0, 120.0: 11.3, 150.0: 14.2, 185.0: 17.5, 240.0: 22.7, 300.0: 28.3}}
# Table 3 (air, base 30 C) and Table 4 (ground, base 20 C), p.19.
ELSEWEDY_KT_TEMPS = [15.0, 20.0, 25.0, 30.0, 35.0, 40.0, 45.0, 50.0, 55.0]
ELSEWEDY_KT_AIR = {
    "PVC": [1.21, 1.15, 1.07, 1.0, 0.92, 0.84, 0.75, 0.66, 0.55],
    "XLPE": [1.15, 1.10, 1.05, 1.0, 0.95, 0.90, 0.84, 0.78, 0.72],
}
ELSEWEDY_KT_GROUND = {
    "PVC": [1.05, 1.0, 0.95, 0.89, 0.84, 0.77, 0.71, 0.63, 0.55],
    "XLPE": [1.04, 1.0, 0.96, 0.93, 0.89, 0.85, 0.80, 0.76, 0.71],
}
# Table 10 multicore in air, perforated trays touching, 1 tray (p.21).
ELSEWEDY_KG_AIR_CABLES = [1, 2, 3, 4, 6, 9]
ELSEWEDY_KG_AIR = [1.0, 0.88, 0.82, 0.79, 0.76, 0.73]
# Table 9 multicore direct in ground, touching trefoil (p.21).
ELSEWEDY_KG_GROUND = {1: 1.0, 2: 0.81, 3: 0.69, 4: 0.62, 5: 0.58, 6: 0.54}

_ALPHA = {"Cu": 0.00393, "Al": 0.00403}  # Table 1, p.19
_TMAX = {"PVC": 70.0, "XLPE": 90.0}


def elsewedy_sizes(material: str, insulation: str, phases: int) -> list[float]:
    cores = 3 if phases == 3 else 2
    return sorted(ELSEWEDY_MC_RATINGS[(material, insulation, cores)])


def elsewedy_iz0(material: str, insulation: str, phases: int, size: float, installation: str) -> float:
    cores = 3 if phases == 3 else 2
    return float(ELSEWEDY_MC_RATINGS[(material, insulation, cores)][size][installation])


def _interp(x: float, xs: list[float], ys: list[float]) -> tuple[float, bool]:
    if x <= xs[0]:
        return ys[0], x < xs[0]
    if x >= xs[-1]:
        return ys[-1], x > xs[-1]
    for i in range(1, len(xs)):
        if x <= xs[i]:
            t = (x - xs[i - 1]) / (xs[i] - xs[i - 1])
            return ys[i - 1] + t * (ys[i] - ys[i - 1]), False
    return ys[-1], False


def elsewedy_kt(insulation: str, temp_c: float, installation: str) -> tuple[float, bool]:
    """Catalog temperature factor; returns (kt, clamped_outside_table)."""
    table = ELSEWEDY_KT_AIR if installation == "free_air" else ELSEWEDY_KT_GROUND
    return _interp(temp_c, ELSEWEDY_KT_TEMPS, table[insulation])


def elsewedy_kg(grouped: int, installation: str) -> tuple[float | None, bool]:
    """Catalog grouping factor; (None, False) means: no catalog table for
    this installation (duct) — caller falls back to the IEC-typical kg.
    Second value flags clamping beyond the tabulated circuit count."""
    if installation == "duct":
        return None, False
    if installation == "ground":
        if grouped in ELSEWEDY_KG_GROUND:
            return ELSEWEDY_KG_GROUND[grouped], False
        return ELSEWEDY_KG_GROUND[6], grouped > 6
    # free air: conservative next-higher tabulated cable count
    for n, f in zip(ELSEWEDY_KG_AIR_CABLES, ELSEWEDY_KG_AIR):
        if grouped <= n:
            return f, False
    return ELSEWEDY_KG_AIR[-1], True


def elsewedy_rx_ohm_km(material: str, insulation: str, size: float) -> tuple[float, float]:
    """(R at Tmax, X) in ohm/km. R from catalog DC20 corrected with the
    Table 1 alpha (the printed XLPE AC column is inconsistent below
    25 mm2 — dataset anomaly A3). X derived from Table 19 (pf 0.8):
    mV/A/m = sqrt(3) * (R*cos + X*sin) * 1000 with R in ohm/m."""
    r_dc = ELSEWEDY_R_DC20[material][size]
    r_tmax = r_dc * (1 + _ALPHA[material] * (_TMAX[insulation] - 20.0))
    mv = ELSEWEDY_VD19_MV_A_M[(material, insulation)][size]
    x = ((mv / 1000.0) / math.sqrt(3) - (r_tmax / 1000.0) * 0.8) / 0.6 * 1000.0
    return r_tmax, x


def elsewedy_sc_k(material: str, insulation: str) -> float:
    """Adiabatic k implied by the catalog 1 s table at 120 mm2."""
    return ELSEWEDY_SC_1S_KA[(material, insulation)][120.0] * 1000.0 / 120.0


def elsewedy_sc_ok(material: str, insulation: str, size: float, isc_ka: float, t_s: float) -> bool:
    """True when the catalog 1 s rating covers Isc*sqrt(t)."""
    table = ELSEWEDY_SC_1S_KA[(material, insulation)]
    if size not in table:
        return False
    return table[size] >= isc_ka * math.sqrt(t_s) - 1e-9
