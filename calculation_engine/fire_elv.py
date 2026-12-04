"""Fire alarm & ELV calculators (Phase 6): detector layout, addressable
loop design, fire-alarm battery sizing, sounder coverage, CCTV power /
storage budgets, access-control power budgets and structured-cabling /
PoE checks.

Method summary
--------------
Detector layout (EN 54-14 style guidance): point smoke/heat detectors
are laid out on a regular grid (rows x columns, centred cells) so that
the area per detector, the detector spacing and the distance to walls
all stay within the guidance table for the detector type and ceiling
height band. The grid starts from the area estimate and grows on the
axis with the larger spacing ratio — the same iteration pattern as the
Phase 3 lighting layout assistant. Narrow corridors (width <= 2 m) use
the extended corridor spacing in a single row; deep beams (> 10 % of
the ceiling height) force at least one detector column per beam bay.

Loop design: addressable devices are split over loops of a stated
device capacity. The loop voltage drop uses the full go-and-return
resistance of the loop cable with the alarm current lumped at the far
end (single-break worst case — the governing "end-of-line" check); the
normal-operation value (loop intact, worst device at the electrical
midpoint, fed from both ends) is one quarter of that. Short-circuit
isolators are counted on a devices-per-isolator guidance basis.

Fire-alarm battery (EN 54-4 style): required capacity
Ah = (I_standby x t_standby + I_alarm x t_alarm) x aging factor
(default 24 h standby + 30 min alarm, aging 1.25 — the reciprocal of
the Phase 5 UPS end-of-life aging factor 0.8). Standard 12 V SLA
blocks are selected in series strings to the panel voltage; the
charger must supply the quiescent load plus recharge 80 % of the
battery capacity within 24 h.

Sounder coverage: required sound level is max(65 dB(A), ambient + 5),
or 75 dB(A) for sleeping areas. The coverage radius follows the
inverse-square law from the sounder's 1 m rating less a room-loss
allowance; sounders are counted on a square pattern (worst point at a
cell corner) and increased until the minimum level is met. Enclosed
rooms each need their own sounder. Ambient noise >= 85 dB(A) flags
visual alarm devices (EN 54-23).

CCTV: camera PoE demand (explicit watts or IEEE 802.3 class PSE
watts) against the switch PoE budget; storage from bitrate x recorded
hours x motion factor x retention days (decimal TB); NVR/switch loads
feed a UPS recommendation using the Phase 5 battery factors.

Access control: controller/reader/lock current budget (maglocks draw
continuously; strikes draw on a duty factor for standby and in full
for the peak), PSU loading check and battery backup with the same
standby + alarm formula as the fire battery.

Structured cabling: TIA channel rules (horizontal <= 90 m, patch cords
<= 10 m, channel <= 100 m) plus a PoE voltage-drop solve: the PD
voltage satisfies Vpd = Vpse - (Ppd / Vpd) x R_eff, with R_eff the
pair-loop resistance divided by the number of powered pairs (2 for
802.3af/at, 4 for 802.3bt).

All tabulated guidance values (detector areas/spacings, loop device
currents and capacities, battery block series, sounder criteria, PoE
class powers, cable resistances) are typical values — verify against
manufacturer data and licensed current EN 54-3/-4/-14/-23, EN 60839-11,
EN 62676, ANSI/TIA-568, IEEE 802.3 and the Egyptian fire/electrical
codes before professional release (see docs/TABLE_VERIFICATION.md).
"""

from __future__ import annotations

import math
from typing import Any

from .clause_links import clause_refs_for
from .result import CalculationResult
from .units import resistivity_at_temp
from .validation import (
    ValidationError,
    require_choice,
    require_int_at_least,
    require_non_negative,
    require_positive,
    require_range,
)

_EPS = 1e-9

FIRE_ELV_GUIDANCE_DISCLAIMER = (
    "Detector areas/spacings, loop device currents and capacities, "
    "battery block series, sounder criteria, PoE class powers and "
    "cable resistances are typical guidance values — verify against "
    "manufacturer data and licensed current EN 54-3/-4/-14/-23, "
    "EN 60839-11, EN 62676, ANSI/TIA-568, IEEE 802.3 and the Egyptian "
    "fire/electrical codes before professional release."
)

# ---------------------------------------------------------------------------
# Typical data tables (flagged — see docs/TABLE_VERIFICATION.md §2.20-2.25)
# ---------------------------------------------------------------------------

# Point-detector guidance by type: (max ceiling height m, max area per
# detector m2, max spacing m). Wall distance limit = spacing / 2.
DETECTOR_GUIDANCE: dict[str, list[tuple[float, float, float]]] = {
    "smoke": [(6.0, 60.0, 7.5), (12.0, 80.0, 8.5)],
    "heat": [(6.0, 30.0, 5.0), (7.5, 40.0, 5.5)],
}
CORRIDOR_MAX_WIDTH_M = 2.0
CORRIDOR_SPACING_M = {"smoke": 15.0, "heat": 10.0}
MIN_WALL_DISTANCE_M = 0.5  # detectors not closer than 0.5 m to a wall
BEAM_DEPTH_RATIO = 0.10    # beams deeper than 10 % of ceiling height

# Typical 12 V SLA battery block capacities (Ah) for fire/ELV panels.
FIRE_BATTERY_AH: list[float] = [7, 12, 17, 24, 38, 65, 100, 150, 200]
BATTERY_BLOCK_V = 12.0
MAX_BATTERY_STRINGS = 4

# Sounder criteria (guidance).
SOUNDER_MIN_DBA = 65.0
SOUNDER_SLEEPING_DBA = 75.0
SOUNDER_ABOVE_AMBIENT_DB = 5.0
VAD_AMBIENT_DBA = 85.0
SOUNDER_MAX_DBA = 120.0

# IEEE 802.3 PoE: class -> PSE watts (budget basis).
POE_CLASS_PSE_W: dict[int, float] = {
    0: 15.4, 1: 4.0, 2: 7.0, 3: 15.4, 4: 30.0,
    5: 45.0, 6: 60.0, 7: 75.0, 8: 90.0,
}
POE_CLASS_ALIASES = {"af": 3, "at": 4, "bt3": 6, "bt4": 8}
# PoE standard -> (PSE max W, PD max W, PD min V, powered pairs).
POE_STANDARDS: dict[str, tuple[float, float, float, int]] = {
    "af": (15.4, 12.95, 37.0, 2),
    "at": (30.0, 25.5, 42.5, 2),
    "bt3": (60.0, 51.0, 42.5, 4),
    "bt4": (90.0, 71.3, 41.1, 4),
}
# Conductor DC resistance at 20 °C (ohm per 100 m, per conductor).
CATEGORY_R_OHM_PER_100M: dict[str, float] = {
    "cat5e": 9.4, "cat6": 9.4, "cat6a": 8.2,
}
COPPER_ALPHA_PER_C = 0.00393

# Typical access-control device currents (mA) and lock duty (%).
LOCK_DEFAULTS_MA = {"maglock": 500.0, "strike": 300.0}
LOCK_DUTY_DEFAULTS_PCT = {"maglock": 100.0, "strike": 10.0}
PSU_STANDARD_A: list[float] = [2, 3, 5, 7, 10, 15, 20, 25, 30]
UPS_STANDARD_VA: list[float] = [
    500, 750, 1000, 1500, 2000, 3000, 5000, 6000, 10000,
]
# Phase 5 UPS battery factors reused for ELV backup estimates.
UPS_INVERTER_EFFICIENCY = 0.92
UPS_DISCHARGE_FACTOR = 0.85
UPS_AGING_FACTOR = 0.8
UPS_TEMPERATURE_FACTOR = 1.0

_LOOP_CABLE_TYPICAL_MM2 = (1.0, 1.5, 2.5, 4.0, 6.0)


def _smallest_at_least(series: list, value: float):
    for item in series:
        if item >= value - _EPS:
            return item
    return None


def _select_battery(
    required_ah: float, voltage_v: float
) -> tuple[float | None, int, int, float]:
    """Select 12 V SLA blocks for ``required_ah`` at ``voltage_v``.

    Returns ``(block_ah, blocks_per_string, strings, selected_total_ah)``;
    ``block_ah`` is ``None`` when more than MAX_BATTERY_STRINGS parallel
    strings would be needed.
    """
    blocks_per_string = int(round(voltage_v / BATTERY_BLOCK_V))
    strings = max(1, math.ceil(required_ah / FIRE_BATTERY_AH[-1] - _EPS))
    if strings > MAX_BATTERY_STRINGS:
        return None, blocks_per_string, strings, 0.0
    block_ah = _smallest_at_least(FIRE_BATTERY_AH, required_ah / strings)
    return block_ah, blocks_per_string, strings, block_ah * strings


# ---------------------------------------------------------------------------
# Fire-alarm detector layout
# ---------------------------------------------------------------------------

def _detector_band(detector_type: str, ceiling_height_m: float):
    """Guidance band for a ceiling height: (max_area, max_spacing, in_range)."""
    bands = DETECTOR_GUIDANCE[detector_type]
    for max_h, area, spacing in bands:
        if ceiling_height_m <= max_h + _EPS:
            return area, spacing, True
    _max_h, area, spacing = bands[-1]
    return area, spacing, False


def detector_layout(
    *,
    length_m: float,
    width_m: float,
    ceiling_height_m: float,
    detector_type: str = "smoke",
    space_kind: str = "room",
    beam_depth_m: float = 0.0,
    beam_bays: int | None = None,
    max_area_per_detector_m2: float | None = None,
    max_spacing_m: float | None = None,
    wall_distance_max_m: float | None = None,
    max_detectors: int = 400,
) -> CalculationResult:
    """Lay out point smoke/heat detectors on a regular grid.

    Room mode: centred rows x columns grid satisfying the guidance
    area-per-detector, spacing and wall-distance limits for the
    detector type and ceiling-height band (overridable for
    manufacturer-specific data). Corridor mode (width <= 2 m): a single
    row at the extended corridor spacing. Beams deeper than 10 % of
    the ceiling height with ``beam_bays`` given force at least one
    detector column per bay.
    """
    length = require_positive("length_m", length_m)
    width = require_positive("width_m", width_m)
    height = require_positive("ceiling_height_m", ceiling_height_m)
    dtype = require_choice(
        "detector_type", str(detector_type).strip().lower(),
        tuple(DETECTOR_GUIDANCE))
    kind = require_choice(
        "space_kind", str(space_kind).strip().lower(), ("room", "corridor"))
    beam_depth = require_non_negative("beam_depth_m", beam_depth_m)
    bays = None
    if beam_bays is not None:
        bays = require_int_at_least("beam_bays", beam_bays, 1)
    cap = require_int_at_least("max_detectors", max_detectors, 1)

    area_guidance, spacing_guidance, height_ok = _detector_band(dtype, height)
    area_limit = (
        require_positive("max_area_per_detector_m2", max_area_per_detector_m2)
        if max_area_per_detector_m2 is not None else area_guidance)
    spacing_limit = (
        require_positive("max_spacing_m", max_spacing_m)
        if max_spacing_m is not None else spacing_guidance)
    wall_limit = spacing_limit / 2.0
    if wall_distance_max_m is not None:
        wall_limit = require_positive("wall_distance_max_m", wall_distance_max_m)
        # Centred grid: wall distance = spacing / 2, so the wall limit
        # caps the usable spacing.
        spacing_limit = min(spacing_limit, 2.0 * wall_limit)

    area = length * width
    warnings: list[str] = []
    steps: list[str] = [
        f"Room {length:g} x {width:g} m = {area:.1f} m², ceiling {height:g} m, "
        f"{dtype} detectors ({kind})",
        f"Guidance: max area {area_limit:g} m²/detector, max spacing "
        f"{spacing_limit:g} m, max wall distance {wall_limit:g} m",
    ]
    if not height_ok:
        top = DETECTOR_GUIDANCE[dtype][-1][0]
        warnings.append(
            f"Ceiling height {height:g} m exceeds the {top:g} m guidance "
            f"limit for point {dtype} detectors — consider beam or "
            "aspirating detection; layout below uses the top band and "
            "must not be relied on without a specialist design.")

    deep_beams = beam_depth > BEAM_DEPTH_RATIO * height + _EPS
    if beam_depth > 0 and deep_beams:
        warnings.append(
            f"Beam depth {beam_depth:g} m exceeds 10 % of the ceiling "
            "height — beam pockets can delay smoke/heat reaching "
            "detectors; provide detectors in each bay (beam_bays) and "
            "verify against the licensed EN 54-14 beam rules.")
    elif beam_depth > 0:
        steps.append(
            f"Beam depth {beam_depth:g} m is within 10 % of the ceiling "
            "height — no bay constraint applied.")

    corridor_applied = False
    if kind == "corridor" and min(length, width) <= CORRIDOR_MAX_WIDTH_M + _EPS:
        corridor_applied = True
        along = max(length, width)
        across = min(length, width)
        corridor_spacing = CORRIDOR_SPACING_M[dtype]
        n = max(1, math.ceil(along / corridor_spacing - _EPS))
        while area / n > area_limit + _EPS and n < cap:
            n += 1
        spacing_along = along / n
        if length >= width:
            cols, rows = n, 1
            spacing_x, spacing_y = spacing_along, width
            positions = [[(i + 0.5) * spacing_along, width / 2.0]
                         for i in range(n)]
        else:
            cols, rows = 1, n
            spacing_x, spacing_y = length, spacing_along
            positions = [[length / 2.0, (i + 0.5) * spacing_along]
                         for i in range(n)]
        wall_x, wall_y = spacing_x / 2.0, spacing_y / 2.0
        max_point = 0.5 * math.hypot(spacing_along, across)
        iterations = 0
        # Corridor wall limits: end walls follow the corridor spacing
        # (half spacing), side walls the room wall limit.
        spacing_ok = spacing_along <= corridor_spacing + _EPS
        wall_ok = (
            spacing_along / 2.0 <= corridor_spacing / 2.0 + _EPS
            and across / 2.0 <= wall_limit + _EPS)
        steps.append(
            f"Corridor width {across:g} m <= {CORRIDOR_MAX_WIDTH_M:g} m: "
            f"single row at <= {corridor_spacing:g} m spacing → {n} "
            f"detector(s), spacing {spacing_along:.2f} m")
    else:
        if kind == "corridor":
            warnings.append(
                f"Corridor width {min(length, width):g} m exceeds "
                f"{CORRIDOR_MAX_WIDTH_M:g} m — extended corridor spacing "
                "does not apply; room spacing rules used.")
        min_cols = bays if (deep_beams and bays) else 1
        n_area = max(1, math.ceil(area / area_limit - _EPS))
        cols = max(min_cols, int(math.ceil(math.sqrt(n_area * length / width))))
        rows = max(1, int(math.ceil(n_area / cols)))
        while rows * cols > cap:
            if cols >= rows and cols > min_cols:
                cols -= 1
            elif rows > 1:
                rows -= 1
            else:
                break
        iterations = 0
        while True:
            spacing_x = length / cols
            spacing_y = width / rows
            area_per = area / (rows * cols)
            passed = (
                spacing_x <= spacing_limit + _EPS
                and spacing_y <= spacing_limit + _EPS
                and area_per <= area_limit + _EPS
                and cols >= min_cols)
            if passed or iterations >= 100:
                break
            iterations += 1
            # Grow the axis with the larger spacing ratio (ties -> cols),
            # respecting the detector cap (Phase 3 layout pattern).
            if spacing_x / spacing_limit >= spacing_y / spacing_limit:
                if rows * (cols + 1) <= cap:
                    cols += 1
                elif (rows + 1) * cols <= cap:
                    rows += 1
                else:
                    break
            else:
                if (rows + 1) * cols <= cap:
                    rows += 1
                elif rows * (cols + 1) <= cap:
                    cols += 1
                else:
                    break
        spacing_x = length / cols
        spacing_y = width / rows
        wall_x, wall_y = spacing_x / 2.0, spacing_y / 2.0
        max_point = 0.5 * math.hypot(spacing_x, spacing_y)
        spacing_ok = (
            spacing_x <= spacing_limit + _EPS
            and spacing_y <= spacing_limit + _EPS)
        wall_ok = (
            wall_x <= wall_limit + _EPS and wall_y <= wall_limit + _EPS)
        positions = [[(i + 0.5) * spacing_x, (j + 0.5) * spacing_y]
                     for j in range(rows) for i in range(cols)]
        steps.append(
            f"Area estimate: {area:.1f} / {area_limit:g} = {n_area} "
            f"detector(s) minimum → grid {rows} row(s) x {cols} column(s) "
            f"after spacing checks ({iterations} adjustment(s))")

    n_detectors = rows * cols
    area_per = area / n_detectors
    coverage_ok = (
        area_per <= area_limit + _EPS and spacing_ok and wall_ok)
    steps.append(
        f"Layout: {n_detectors} detector(s), spacing {spacing_x:.2f} x "
        f"{spacing_y:.2f} m, area/detector {area_per:.1f} m², wall "
        f"distances {wall_x:.2f} / {wall_y:.2f} m, farthest ceiling "
        f"point {max_point:.2f} m from a detector")
    if not coverage_ok:
        warnings.append(
            "Guidance limits could not all be met within the detector "
            "cap — increase max_detectors or review the room geometry.")
    if wall_x < MIN_WALL_DISTANCE_M - _EPS or wall_y < MIN_WALL_DISTANCE_M - _EPS:
        warnings.append(
            f"A detector sits closer than {MIN_WALL_DISTANCE_M:g} m to a "
            "wall — reposition on site to keep the minimum wall "
            "clearance (dead-air corner guidance).")
    ok = coverage_ok and height_ok

    return CalculationResult(
        calculator="detector_layout",
        inputs={
            "length_m": length, "width_m": width,
            "ceiling_height_m": height, "detector_type": dtype,
            "space_kind": kind, "beam_depth_m": beam_depth,
            "beam_bays": bays,
            "max_area_per_detector_m2": max_area_per_detector_m2,
            "max_spacing_m": max_spacing_m,
            "wall_distance_max_m": wall_distance_max_m,
            "max_detectors": cap,
        },
        values={
            "area_m2": area,
            "max_area_per_detector_m2": area_limit,
            "max_spacing_m": spacing_limit,
            "wall_distance_max_m": wall_limit,
            "rows": rows, "cols": cols, "n_detectors": n_detectors,
            "spacing_x_m": spacing_x, "spacing_y_m": spacing_y,
            "area_per_detector_m2": area_per,
            "wall_distance_x_m": wall_x, "wall_distance_y_m": wall_y,
            "max_point_distance_m": max_point,
            "coverage_ok": coverage_ok,
            "height_ok": height_ok,
            "corridor_applied": corridor_applied,
            "iterations": iterations,
            "positions": positions,
        },
        steps=steps,
        assumptions=[
            FIRE_ELV_GUIDANCE_DISCLAIMER,
            "Guidance bands (EN 54-14 style): smoke 60 m² / 7.5 m up to "
            "6 m ceiling, 80 m² / 8.5 m up to 12 m; heat 30 m² / 5.0 m "
            "up to 6 m, 40 m² / 5.5 m up to 7.5 m; wall distance limit "
            "= half the spacing. Verify against the licensed standard "
            "and the governing fire code.",
            "Detectors are centred in equal cells; on site keep the "
            "sensing element 25-600 mm below the ceiling (smoke) and "
            "at least 0.5 m from walls, lights and air diffusers — "
            "final positions need a site survey (obstructions, "
            "airflow, stratification).",
            "Corridor spacing (15 m smoke / 10 m heat) applies only "
            "to corridors up to 2 m wide; wider circulation spaces "
            "use the room rules.",
            "This layout covers detection spacing only — zoning, "
            "cause-and-effect, manual call points and sounder "
            "coverage are separate design steps.",
        ],
        warnings=warnings,
        references=[
            "EN 54-14 (fire detection and fire alarm systems — planning and design guidelines) — verify licensed current edition",
            "Egyptian Code for Fire Protection of Buildings — verify current edition before professional release",
        ],
        clause_refs=clause_refs_for("detector_layout"),
        ok=ok,
    )


# ---------------------------------------------------------------------------
# Addressable loop design
# ---------------------------------------------------------------------------

def fire_loop_design(
    *,
    detectors: int = 0,
    call_points: int = 0,
    sounders: int = 0,
    io_modules: int = 0,
    devices_per_loop: int = 126,
    isolator_every: int = 32,
    loop_length_m: float,
    cable_size_mm2: float = 1.5,
    conductor_temp_c: float = 20.0,
    supply_voltage_v: float = 24.0,
    min_device_voltage_v: float = 17.0,
    quiescent_ma_per_device: float = 0.5,
    detector_alarm_ma: float = 15.0,
    sounder_alarm_ma: float = 20.0,
    alarm_detectors: int = 1,
    loop_max_current_ma: float = 500.0,
) -> CalculationResult:
    """Design addressable fire-alarm loops: count, isolators, currents
    and the loop voltage-drop check.

    Devices are split evenly over ``ceil(total / devices_per_loop)``
    loops. The governing voltage check puts the full alarm current at
    the far end of the longest loop through the whole go-and-return
    cable resistance (single-break worst case); the intact-loop value
    (worst device at the midpoint, fed from both ends) is one quarter
    of that drop. End-of-line voltage must stay at or above
    ``min_device_voltage_v``.
    """
    counts = {
        "detectors": require_int_at_least("detectors", detectors, 0),
        "call_points": require_int_at_least("call_points", call_points, 0),
        "sounders": require_int_at_least("sounders", sounders, 0),
        "io_modules": require_int_at_least("io_modules", io_modules, 0),
    }
    total = sum(counts.values())
    if total < 1:
        raise ValidationError(
            "detectors", "at least one loop device is required")
    capacity = require_int_at_least("devices_per_loop", devices_per_loop, 1)
    isolator_every_v = require_int_at_least("isolator_every", isolator_every, 1)
    length = require_positive("loop_length_m", loop_length_m)
    size = require_positive("cable_size_mm2", cable_size_mm2)
    temp = require_range("conductor_temp_c", conductor_temp_c, -10.0, 70.0)
    supply = require_positive("supply_voltage_v", supply_voltage_v)
    min_v = require_positive("min_device_voltage_v", min_device_voltage_v)
    if min_v >= supply:
        raise ValidationError(
            "min_device_voltage_v", "must be below the supply voltage")
    q_ma = require_non_negative(
        "quiescent_ma_per_device", quiescent_ma_per_device)
    det_alarm_ma = require_non_negative("detector_alarm_ma", detector_alarm_ma)
    snd_alarm_ma = require_non_negative("sounder_alarm_ma", sounder_alarm_ma)
    alarm_det = require_int_at_least("alarm_detectors", alarm_detectors, 0)
    max_current_ma = require_positive("loop_max_current_ma", loop_max_current_ma)

    loops = math.ceil(total / capacity)
    devices_on_loop = math.ceil(total / loops)
    sounders_on_loop = math.ceil(counts["sounders"] / loops) if counts["sounders"] else 0
    isolators_per_loop = math.ceil(devices_on_loop / isolator_every_v)
    isolators_total = isolators_per_loop * loops

    quiescent_ma = devices_on_loop * q_ma
    alarm_ma = (
        quiescent_ma
        + min(alarm_det, counts["detectors"]) * det_alarm_ma
        + sounders_on_loop * snd_alarm_ma)
    rho = resistivity_at_temp("Cu", temp)
    r_loop = 2.0 * rho * length / size
    vd_break = alarm_ma / 1000.0 * r_loop
    vd_normal = vd_break / 4.0
    end_break = supply - vd_break
    end_normal = supply - vd_normal
    voltage_ok = end_break >= min_v - _EPS
    current_ok = alarm_ma <= max_current_ma + _EPS

    recommended_size = None
    if not voltage_ok:
        allowed_drop = supply - min_v
        required_size = 2.0 * rho * length * (alarm_ma / 1000.0) / allowed_drop
        recommended_size = _smallest_at_least(
            list(_LOOP_CABLE_TYPICAL_MM2), required_size)

    steps = [
        f"Devices: {counts['detectors']} detectors + {counts['call_points']} "
        f"call points + {counts['sounders']} sounders + {counts['io_modules']} "
        f"I/O modules = {total}",
        f"Loops = ceil({total} / {capacity}) = {loops}; busiest loop "
        f"{devices_on_loop} devices; isolators "
        f"ceil({devices_on_loop} / {isolator_every_v}) = {isolators_per_loop} "
        f"per loop ({isolators_total} total)",
        f"Loop currents: quiescent {devices_on_loop} x {q_ma:g} mA = "
        f"{quiescent_ma:.1f} mA; alarm = {alarm_ma:.1f} mA "
        f"(+ {min(alarm_det, counts['detectors'])} detector(s) in alarm, "
        f"{sounders_on_loop} sounder(s))",
        f"Loop resistance = 2 x {rho:.4f} x {length:g} / {size:g} "
        f"= {r_loop:.2f} Ω (Cu, {temp:g} °C)",
        f"Voltage drop (break case) = {alarm_ma / 1000:.3f} A x {r_loop:.2f} Ω "
        f"= {vd_break:.2f} V → end voltage {end_break:.2f} V "
        f"(minimum {min_v:g} V); intact loop drop {vd_normal:.2f} V → "
        f"{end_normal:.2f} V",
    ]
    warnings: list[str] = []
    if not voltage_ok:
        warnings.append(
            f"End-of-line voltage {end_break:.2f} V is below the "
            f"{min_v:g} V device minimum in the single-break case"
            + (f" — increase the loop cable to {recommended_size:g} mm² "
               "or split the loop."
               if recommended_size else
               " — even 6 mm² is insufficient; split the loop or "
               "relocate the panel."))
    if not current_ok:
        warnings.append(
            f"Alarm current {alarm_ma:.0f} mA exceeds the loop limit "
            f"{max_current_ma:g} mA — move sounders to a separate "
            "sounder circuit or split the loop.")
    if devices_on_loop > 0.9 * capacity:
        warnings.append(
            f"Busiest loop uses {devices_on_loop} of {capacity} device "
            "addresses (> 90 %) — leave spare capacity for future "
            "devices (design guidance).")
    if length > 1000:
        warnings.append(
            f"Loop cable length {length:g} m exceeds 1000 m — verify "
            "cable capacitance and protocol limits with the panel "
            "manufacturer.")
    if size not in _LOOP_CABLE_TYPICAL_MM2:
        warnings.append(
            f"Cable size {size:g} mm² is not a typical fire-loop size "
            "(1.0 / 1.5 / 2.5 / 4 / 6 mm²) — confirm availability and "
            "device terminal limits.")

    return CalculationResult(
        calculator="fire_loop",
        inputs={
            **counts,
            "devices_per_loop": capacity,
            "isolator_every": isolator_every_v,
            "loop_length_m": length, "cable_size_mm2": size,
            "conductor_temp_c": temp, "supply_voltage_v": supply,
            "min_device_voltage_v": min_v,
            "quiescent_ma_per_device": q_ma,
            "detector_alarm_ma": det_alarm_ma,
            "sounder_alarm_ma": sounder_alarm_ma,
            "alarm_detectors": alarm_det,
            "loop_max_current_ma": max_current_ma,
        },
        values={
            "total_devices": total,
            "loops_required": loops,
            "devices_per_loop_used": devices_on_loop,
            "sounders_per_loop": sounders_on_loop,
            "isolators_per_loop": isolators_per_loop,
            "isolators_total": isolators_total,
            "quiescent_current_ma": quiescent_ma,
            "alarm_current_ma": alarm_ma,
            "loop_resistance_ohm": r_loop,
            "voltage_drop_break_v": vd_break,
            "voltage_drop_normal_v": vd_normal,
            "end_voltage_break_v": end_break,
            "end_voltage_normal_v": end_normal,
            "voltage_ok": voltage_ok,
            "current_ok": current_ok,
            "recommended_cable_mm2": recommended_size,
        },
        steps=steps,
        assumptions=[
            FIRE_ELV_GUIDANCE_DISCLAIMER,
            "Typical device currents (quiescent 0.5 mA, detector in "
            "alarm 15 mA, loop sounder 20 mA) and the 126-device loop "
            "capacity are manufacturer-dependent — use the selected "
            "panel's loop calculator/data for final design.",
            "Voltage drop is checked with the alarm current lumped at "
            "the far end through the full loop resistance (single "
            "open-circuit case); the intact-loop midpoint value is "
            "one quarter of that drop. Distributed-load calculations "
            "give lower drops.",
            "Isolators: guidance count of one per "
            f"{isolator_every_v} devices so a single short circuit "
            "cannot disable a whole loop; zone-boundary isolators "
            "may add to this count.",
            "Loop cable must be fire-resistant (e.g. FP200/MICC type "
            "per the governing fire code) — cable type selection is "
            "outside this calculation.",
        ],
        warnings=warnings,
        references=[
            "EN 54-14 (fire detection and fire alarm systems — planning and design guidelines) — verify licensed current edition",
            "EN 54-17 (short-circuit isolators) — verify licensed current edition",
            "Egyptian Code for Fire Protection of Buildings — verify current edition before professional release",
        ],
        clause_refs=clause_refs_for("fire_loop"),
        ok=voltage_ok and current_ok,
    )


# ---------------------------------------------------------------------------
# Fire-alarm battery sizing (EN 54-4 style)
# ---------------------------------------------------------------------------

def fire_alarm_battery(
    *,
    quiescent_current_ma: float,
    alarm_current_ma: float,
    standby_hours: float = 24.0,
    alarm_minutes: float = 30.0,
    aging_factor: float = 1.25,
    battery_voltage_v: float = 24.0,
    charger_current_a: float | None = None,
) -> CalculationResult:
    """Size the fire-alarm standby battery and charger (EN 54-4 style).

    Required capacity Ah = (I_standby x t_standby + I_alarm x t_alarm)
    x aging factor. Standard 12 V SLA blocks are selected in series
    strings to the panel voltage. The charger must supply the
    quiescent load and recharge 80 % of the selected capacity within
    24 h.
    """
    i_q_ma = require_positive("quiescent_current_ma", quiescent_current_ma)
    i_a_ma = require_positive("alarm_current_ma", alarm_current_ma)
    if i_a_ma < i_q_ma - _EPS:
        raise ValidationError(
            "alarm_current_ma",
            "cannot be below the quiescent (standby) current")
    standby_h = require_positive("standby_hours", standby_hours)
    alarm_min = require_positive("alarm_minutes", alarm_minutes)
    aging = require_range("aging_factor", aging_factor, 1.0, 2.0)
    voltage = require_positive("battery_voltage_v", battery_voltage_v)
    blocks_exact = voltage / BATTERY_BLOCK_V
    if abs(blocks_exact - round(blocks_exact)) > 1e-6 or blocks_exact < 1:
        raise ValidationError(
            "battery_voltage_v",
            f"must be a multiple of {BATTERY_BLOCK_V:g} V (12 V blocks)")
    charger_given = None
    if charger_current_a is not None:
        charger_given = require_positive("charger_current_a", charger_current_a)

    i_q = i_q_ma / 1000.0
    i_a = i_a_ma / 1000.0
    alarm_h = alarm_min / 60.0
    standby_ah = i_q * standby_h
    alarm_ah = i_a * alarm_h
    required_ah = (standby_ah + alarm_ah) * aging
    block_ah, blocks_per_string, strings, selected_ah = _select_battery(
        required_ah, voltage)

    steps = [
        f"Standby: {i_q:.3f} A x {standby_h:g} h = {standby_ah:.2f} Ah; "
        f"alarm: {i_a:.3f} A x {alarm_min:g} min = {alarm_ah:.2f} Ah",
        f"Required = ({standby_ah:.2f} + {alarm_ah:.2f}) x {aging:g} "
        f"(aging) = {required_ah:.2f} Ah",
    ]
    warnings: list[str] = []
    ok = block_ah is not None
    if block_ah is None:
        warnings.append(
            f"Required capacity {required_ah:.1f} Ah needs more than "
            f"{MAX_BATTERY_STRINGS} parallel strings — split the system "
            "across panels or reduce the standby load.")
        achieved_h = None
        charger_required = None
        steps.append("No practical standard battery selection.")
    else:
        achieved_h = (selected_ah / aging - alarm_ah) / i_q
        charger_required = i_q + 0.8 * selected_ah / 24.0
        steps.append(
            f"Selected: {blocks_per_string} x 12 V blocks"
            + (f", {strings} parallel strings" if strings > 1 else "")
            + f" of {block_ah:g} Ah = {selected_ah:g} Ah at {voltage:g} V "
            f"→ achieved standby {achieved_h:.1f} h")
        steps.append(
            f"Charger: quiescent {i_q:.3f} A + recharge 80 % of "
            f"{selected_ah:g} Ah in 24 h = {charger_required:.2f} A minimum")
    charger_ok = None
    if charger_given is not None and charger_required is not None:
        charger_ok = charger_given >= charger_required - _EPS
        if not charger_ok:
            ok = False
            warnings.append(
                f"Charger {charger_given:g} A is below the required "
                f"{charger_required:.2f} A (quiescent load + 80 % "
                "recharge in 24 h) — increase the charger rating.")
    if standby_h < 24:
        warnings.append(
            f"Standby time {standby_h:g} h is below the usual 24 h "
            "EN 54-4 basis — confirm the governing fire code permits "
            "the shorter standby (e.g. with generator backup).")

    return CalculationResult(
        calculator="fire_battery",
        inputs={
            "quiescent_current_ma": i_q_ma, "alarm_current_ma": i_a_ma,
            "standby_hours": standby_h, "alarm_minutes": alarm_min,
            "aging_factor": aging, "battery_voltage_v": voltage,
            "charger_current_a": charger_given,
        },
        values={
            "standby_ah": standby_ah, "alarm_ah": alarm_ah,
            "required_ah": required_ah, "selected_ah": selected_ah,
            "block_ah": block_ah,
            "blocks_per_string": blocks_per_string,
            "strings": strings,
            "total_blocks": blocks_per_string * strings if block_ah else None,
            "achieved_standby_h": achieved_h,
            "charger_required_a": charger_required,
            "charger_ok": charger_ok,
        },
        steps=steps,
        assumptions=[
            FIRE_ELV_GUIDANCE_DISCLAIMER,
            "EN 54-4 style sizing: 24 h standby + 30 min alarm with a "
            "1.25 aging factor (end-of-life capacity; the reciprocal "
            "of the Phase 5 UPS aging factor 0.8). Confirm standby/"
            "alarm durations against the governing fire code and the "
            "cause-and-effect (sounder load in alarm).",
            "Quiescent current must include the panel, all loops, "
            "sounders in standby, ancillary relays and any powered "
            "interfaces; alarm current adds devices in alarm and all "
            "sounders operating.",
            "Battery blocks are 12 V SLA typical sizes; low-"
            "temperature derating and discharge-rate effects follow "
            "the battery manufacturer's data.",
        ],
        warnings=warnings,
        references=[
            "EN 54-4 (fire detection and fire alarm systems — power supply equipment) — verify licensed current edition",
            "EN 54-14 (planning and design guidelines) — verify licensed current edition",
            "Egyptian Code for Fire Protection of Buildings — verify current edition before professional release",
        ],
        clause_refs=clause_refs_for("fire_battery"),
        ok=ok,
    )


# ---------------------------------------------------------------------------
# Sounder coverage
# ---------------------------------------------------------------------------

def sounder_coverage(
    *,
    area_m2: float,
    ambient_noise_dba: float = 55.0,
    sleeping_area: bool = False,
    sounder_output_dba: float = 100.0,
    room_loss_db: float = 6.0,
    enclosed_rooms: int = 0,
    required_dba: float | None = None,
    max_sounders: int = 500,
) -> CalculationResult:
    """Estimate fire-alarm sounder count for an open area.

    Required level = max(65 dB(A) — 75 dB(A) in sleeping areas —,
    ambient + 5 dB). The coverage radius follows the inverse-square
    law from the sounder's 1 m output less a room-loss allowance;
    sounders sit on a square pattern whose worst point is a cell
    corner, and the count grows until the minimum level is met. Each
    enclosed room needs its own sounder regardless of area.
    """
    area = require_positive("area_m2", area_m2)
    ambient = require_range("ambient_noise_dba", ambient_noise_dba, 0.0, 140.0)
    output = require_positive("sounder_output_dba", sounder_output_dba)
    loss = require_non_negative("room_loss_db", room_loss_db)
    rooms = require_int_at_least("enclosed_rooms", enclosed_rooms, 0)
    cap = require_int_at_least("max_sounders", max_sounders, 1)
    if required_dba is not None:
        required = require_positive("required_dba", required_dba)
    else:
        base = SOUNDER_SLEEPING_DBA if sleeping_area else SOUNDER_MIN_DBA
        required = max(base, ambient + SOUNDER_ABOVE_AMBIENT_DB)

    radius = 10.0 ** ((output - loss - required) / 20.0)
    spacing_max = radius * math.sqrt(2.0)
    area_per = spacing_max * spacing_max

    def min_spl(count: int) -> float:
        spacing = math.sqrt(area / count)
        worst_d = spacing / math.sqrt(2.0)
        return output - loss - 20.0 * math.log10(max(worst_d, 1.0))

    count = max(1, rooms, math.ceil(area / area_per - _EPS))
    while count <= cap and min_spl(count) < required - _EPS:
        count += 1
    converged = count <= cap and min_spl(count) >= required - _EPS
    if not converged:
        count = cap
    spacing = math.sqrt(area / count)
    spl_min = min_spl(count)
    beacons = ambient >= VAD_AMBIENT_DBA

    steps = [
        f"Required level = max({'75' if sleeping_area else '65'} dB(A), "
        f"{ambient:g} + 5) = {required:g} dB(A)",
        f"Coverage radius = 10^(({output:g} - {loss:g} - {required:g}) / 20) "
        f"= {radius:.2f} m → square-pattern spacing <= {spacing_max:.2f} m, "
        f"{area_per:.1f} m² per sounder",
        f"Sounders = {count} (area-based"
        + (f", min {rooms} for enclosed rooms" if rooms else "")
        + f") → spacing {spacing:.2f} m, minimum level {spl_min:.1f} dB(A)",
    ]
    warnings: list[str] = []
    ok = converged
    if not converged:
        warnings.append(
            f"Required level {required:g} dB(A) could not be met with "
            f"{cap} sounders — select higher-output sounders, add "
            "sounder circuits, or reduce the ambient noise.")
    if radius < 1.0:
        ok = False
        warnings.append(
            "Required level exceeds the sounder output at 1 m after "
            "room losses — a higher-output sounder type is needed.")
    if output > SOUNDER_MAX_DBA:
        warnings.append(
            f"Sounder output {output:g} dB(A) at 1 m exceeds the "
            f"{SOUNDER_MAX_DBA:g} dB(A) guidance maximum — check "
            "hearing-damage limits near the device.")
    if beacons:
        warnings.append(
            f"Ambient noise {ambient:g} dB(A) >= {VAD_AMBIENT_DBA:g} "
            "dB(A): audible alarm may not be perceived — provide "
            "visual alarm devices (EN 54-23) in addition to sounders.")
    if sleeping_area:
        warnings.append(
            "Sleeping area: 75 dB(A) is required at the bedhead; "
            "consider visual alarm devices for hearing-impaired "
            "occupants and sounder/beacon units in each bedroom.")
    if rooms:
        steps.append(
            f"Enclosed rooms: {rooms} room(s) each need a sounder "
            "inside (doors attenuate ~10-15 dB) — the count above "
            "is the larger of the area and room requirements.")

    return CalculationResult(
        calculator="sounder_coverage",
        inputs={
            "area_m2": area, "ambient_noise_dba": ambient,
            "sleeping_area": bool(sleeping_area),
            "sounder_output_dba": output, "room_loss_db": loss,
            "enclosed_rooms": rooms, "required_dba": required_dba,
            "max_sounders": cap,
        },
        values={
            "required_dba": required,
            "coverage_radius_m": radius,
            "max_spacing_m": spacing_max,
            "area_per_sounder_m2": area_per,
            "sounder_count": count,
            "spacing_m": spacing,
            "min_spl_dba": spl_min,
            "beacons_recommended": beacons,
        },
        steps=steps,
        assumptions=[
            FIRE_ELV_GUIDANCE_DISCLAIMER,
            "Criteria (guidance): 65 dB(A) minimum, at least 5 dB "
            "above ambient, 75 dB(A) at bedheads in sleeping areas; "
            "visual alarm devices where ambient noise reaches "
            "85 dB(A). Verify against the licensed EN 54-14 / "
            "national guidance and the fire strategy.",
            "Inverse-square falloff from the 1 m rating with a flat "
            "room-loss allowance for furnishings/partitions; closed "
            "doors attenuate roughly 10-15 dB, so every enclosed "
            "room needs its own sounder — this estimate is for open "
            "areas and preliminary counts.",
            "Sounder current draw feeds the loop/battery "
            "calculations (fire_loop / fire_battery); verify the "
            "selected sounder's output and current at the chosen "
            "tone/volume setting.",
        ],
        warnings=warnings,
        references=[
            "EN 54-3 (fire alarm devices — sounders) — verify licensed current edition",
            "EN 54-23 (fire alarm devices — visual alarm devices) — verify licensed current edition",
            "EN 54-14 (planning and design guidelines) — verify licensed current edition",
            "Egyptian Code for Fire Protection of Buildings — verify current edition before professional release",
        ],
        clause_refs=clause_refs_for("sounder_coverage"),
        ok=ok,
    )


# ---------------------------------------------------------------------------
# CCTV power & storage budget
# ---------------------------------------------------------------------------

def _poe_class_pse_w(field: str, value: Any) -> float:
    """Resolve a PoE class (0-8 or af/at/bt3/bt4) to PSE watts."""
    if isinstance(value, str):
        key = value.strip().lower()
        if key in POE_CLASS_ALIASES:
            return POE_CLASS_PSE_W[POE_CLASS_ALIASES[key]]
        if key.isdigit() and int(key) in POE_CLASS_PSE_W:
            return POE_CLASS_PSE_W[int(key)]
    elif isinstance(value, (int, float)) and not isinstance(value, bool):
        if float(value).is_integer() and int(value) in POE_CLASS_PSE_W:
            return POE_CLASS_PSE_W[int(value)]
    raise ValidationError(
        field, f"must be a PoE class 0-8 or af/at/bt3/bt4, got {value!r}")


def _validate_camera(index: int, item: Any) -> dict[str, Any]:
    prefix = f"cameras[{index}]"
    if not isinstance(item, dict):
        raise ValidationError(prefix, f"must be a dict, got {item!r}")
    count = require_int_at_least(f"{prefix}.count", item.get("count"), 1)
    watts = None
    if item.get("watts_each") is not None:
        watts = require_positive(f"{prefix}.watts_each", item.get("watts_each"))
    elif item.get("poe_class") is not None:
        watts = _poe_class_pse_w(f"{prefix}.poe_class", item.get("poe_class"))
    else:
        raise ValidationError(
            f"{prefix}.watts_each",
            "give watts_each or poe_class for each camera group")
    bitrate = require_non_negative(
        f"{prefix}.bitrate_mbps_each", item.get("bitrate_mbps_each", 4.0))
    hours = require_range(
        f"{prefix}.record_hours_per_day",
        item.get("record_hours_per_day", 24.0), 0.0, 24.0, min_inclusive=False)
    motion = require_range(
        f"{prefix}.motion_pct", item.get("motion_pct", 100.0), 0.0, 100.0)
    return {
        "count": count, "watts_each": watts, "bitrate_mbps_each": bitrate,
        "record_hours_per_day": hours, "motion_pct": motion,
    }


def cctv_budget(
    cameras: list[dict[str, Any]] | None = None,
    *,
    switch_poe_budget_w: float | None = None,
    nvr_channels: int | None = None,
    recording_days: float = 30.0,
    storage_overhead_pct: float = 10.0,
    disk_size_tb: float | None = None,
    nvr_watts: float = 50.0,
    switch_watts: float = 30.0,
    ups_autonomy_min: float = 30.0,
    load_pf: float = 0.9,
    ups_max_loading: float = 0.8,
) -> CalculationResult:
    """CCTV budget: PoE power, NVR channels, storage and UPS backup.

    Each camera group gives ``count`` plus ``watts_each`` or a
    ``poe_class`` (IEEE 802.3 class PSE watts), ``bitrate_mbps_each``,
    ``record_hours_per_day`` and ``motion_pct``. Storage uses decimal
    TB (1 TB = 10^12 bytes) plus a filesystem/RAID overhead allowance.
    The UPS recommendation reuses the Phase 5 battery factors.
    """
    if cameras is None or (isinstance(cameras, list) and len(cameras) == 0):
        raise ValidationError("cameras", "must contain at least one camera group")
    if not isinstance(cameras, list):
        raise ValidationError("cameras", f"must be a list of dicts, got {cameras!r}")
    budget = None
    if switch_poe_budget_w is not None:
        budget = require_positive("switch_poe_budget_w", switch_poe_budget_w)
    channels = None
    if nvr_channels is not None:
        channels = require_int_at_least("nvr_channels", nvr_channels, 1)
    days = require_positive("recording_days", recording_days)
    overhead = require_range("storage_overhead_pct", storage_overhead_pct, 0.0, 100.0)
    disk_tb = None
    if disk_size_tb is not None:
        disk_tb = require_positive("disk_size_tb", disk_size_tb)
    nvr_w = require_non_negative("nvr_watts", nvr_watts)
    switch_w = require_non_negative("switch_watts", switch_watts)
    autonomy = require_positive("ups_autonomy_min", ups_autonomy_min)
    pf = require_range("load_pf", load_pf, 0.0, 1.0, min_inclusive=False)
    max_loading = require_range(
        "ups_max_loading", ups_max_loading, 0.0, 1.0, min_inclusive=False)

    groups = [_validate_camera(i, item) for i, item in enumerate(cameras)]
    total_cameras = sum(g["count"] for g in groups)
    poe_total_w = sum(g["count"] * g["watts_each"] for g in groups)
    gb_per_day = sum(
        g["count"] * g["bitrate_mbps_each"] * 3600.0
        * g["record_hours_per_day"] * g["motion_pct"] / 100.0 / 8.0 / 1000.0
        for g in groups)
    storage_tb = gb_per_day * days / 1000.0
    required_tb = storage_tb * (1.0 + overhead / 100.0)
    disks = math.ceil(required_tb / disk_tb - _EPS) if disk_tb else None

    utilization = poe_total_w / budget * 100.0 if budget else None
    poe_ok = (poe_total_w <= budget + _EPS) if budget else None
    recommended_budget = poe_total_w * 1.25
    nvr_ok = (total_cameras <= channels) if channels else None

    total_load_w = poe_total_w + nvr_w + switch_w
    ups_required_va = total_load_w / pf / max_loading
    ups_selected = _smallest_at_least(UPS_STANDARD_VA, ups_required_va)
    battery_wh = (
        total_load_w * (autonomy / 60.0)
        / (UPS_INVERTER_EFFICIENCY * UPS_DISCHARGE_FACTOR
           * UPS_AGING_FACTOR * UPS_TEMPERATURE_FACTOR))

    steps = [
        f"Cameras: {total_cameras} in {len(groups)} group(s); PoE demand "
        f"= {poe_total_w:.1f} W"
        + (f" of {budget:g} W budget ({utilization:.1f} %)"
           if budget else f"; recommended switch budget >= "
           f"{recommended_budget:.0f} W (25 % spare)"),
        f"Storage: {gb_per_day:.1f} GB/day x {days:g} days = "
        f"{storage_tb:.2f} TB; with {overhead:g} % overhead "
        f"{required_tb:.2f} TB"
        + (f" → {disks} disk(s) of {disk_tb:g} TB" if disk_tb else ""),
        f"Load: PoE {poe_total_w:.1f} W + NVR {nvr_w:g} W + switch "
        f"{switch_w:g} W = {total_load_w:.1f} W → UPS "
        f"{ups_required_va:.0f} VA required"
        + (f", select {ups_selected:g} VA" if ups_selected else "")
        + f"; battery {battery_wh:.0f} Wh for {autonomy:g} min",
    ]
    warnings: list[str] = []
    ok = True
    if poe_ok is False:
        ok = False
        warnings.append(
            f"PoE demand {poe_total_w:.1f} W exceeds the switch budget "
            f"{budget:g} W — select a higher-budget switch or split "
            "cameras across switches.")
    elif utilization is not None and utilization > 80.0:
        warnings.append(
            f"PoE utilisation {utilization:.1f} % leaves little spare "
            "capacity — allow 25 % spare for future cameras.")
    if nvr_ok is False:
        ok = False
        warnings.append(
            f"{total_cameras} cameras exceed the NVR's {channels} "
            "channels — select a larger NVR or add a second recorder.")
    if ups_selected is None:
        ok = False
        warnings.append(
            f"UPS requirement {ups_required_va:.0f} VA exceeds the "
            "standard series — use the Phase 5 UPS calculator for "
            "modular/parallel selection.")
    for g in groups:
        if 0 < g["bitrate_mbps_each"] < 1.0:
            warnings.append(
                f"Bitrate {g['bitrate_mbps_each']:g} Mbps is low — "
                "verify the recorded image quality meets the "
                "operational requirement (identification/recognition).")
            break

    return CalculationResult(
        calculator="cctv_budget",
        inputs={
            "cameras": groups,
            "switch_poe_budget_w": budget, "nvr_channels": channels,
            "recording_days": days, "storage_overhead_pct": overhead,
            "disk_size_tb": disk_tb, "nvr_watts": nvr_w,
            "switch_watts": switch_w, "ups_autonomy_min": autonomy,
            "load_pf": pf, "ups_max_loading": max_loading,
        },
        values={
            "total_cameras": total_cameras,
            "poe_total_w": poe_total_w,
            "poe_utilization_pct": utilization,
            "poe_ok": poe_ok,
            "recommended_budget_w": recommended_budget,
            "nvr_channels_ok": nvr_ok,
            "storage_gb_per_day": gb_per_day,
            "storage_tb": storage_tb,
            "required_storage_tb": required_tb,
            "disks_required": disks,
            "total_load_w": total_load_w,
            "ups_required_va": ups_required_va,
            "ups_selected_va": ups_selected,
            "battery_wh": battery_wh,
        },
        steps=steps,
        assumptions=[
            FIRE_ELV_GUIDANCE_DISCLAIMER,
            "PoE class powers are IEEE 802.3 PSE (switch-side) "
            "values: class 0/3 (af) 15.4 W, class 4 (at) 30 W, "
            "class 6 (bt type 3) 60 W, class 8 (bt type 4) 90 W. "
            "Camera watts_each should be the maximum draw including "
            "IR illuminators/heaters and PTZ motors.",
            "Storage uses decimal TB and the stated average bitrate "
            "with motion factor; actual bitrates vary with scene "
            "activity and codec settings — confirm with the camera "
            "manufacturer's storage calculator for final disk "
            "selection. RAID redundancy is additional to the "
            "overhead allowance.",
            "UPS battery energy reuses the Phase 5 factors "
            "(inverter 0.92, discharge 0.85, aging 0.8); use the "
            "Phase 5 UPS calculator for block/string selection.",
        ],
        warnings=warnings,
        references=[
            "IEEE 802.3 (Ethernet, incl. PoE clauses 802.3af/at/bt) — verify licensed current edition",
            "EN 62676 (video surveillance systems for use in security applications) — verify licensed current edition",
            "ANSI/TIA-568 (structured cabling) — verify licensed current edition",
        ],
        clause_refs=clause_refs_for("cctv_budget"),
        ok=ok,
    )


# ---------------------------------------------------------------------------
# Access-control power budget
# ---------------------------------------------------------------------------

def access_control_budget(
    *,
    doors: int,
    readers_per_door: int = 1,
    reader_current_ma: float = 100.0,
    lock_type: str = "maglock",
    lock_current_ma: float | None = None,
    lock_duty_pct: float | None = None,
    doors_per_controller: int = 2,
    controller_current_ma: float = 300.0,
    ancillary_current_ma: float = 0.0,
    psu_voltage_v: float = 12.0,
    psu_current_a: float | None = None,
    standby_hours: float = 4.0,
    alarm_minutes: float = 30.0,
    aging_factor: float = 1.25,
) -> CalculationResult:
    """Access-control power budget: PSU loading and battery backup.

    Standby (quiescent) current covers controllers, readers and locks
    at their duty factor (maglocks draw continuously; strikes only
    while energised). The peak current energises every lock and sizes
    the PSU. Battery backup uses the fire-alarm formula: standby
    current for ``standby_hours`` plus peak current for
    ``alarm_minutes``, times the aging factor.
    """
    door_count = require_int_at_least("doors", doors, 1)
    readers_per = require_int_at_least("readers_per_door", readers_per_door, 1)
    if readers_per > 2:
        raise ValidationError("readers_per_door", "must be 1 or 2")
    reader_ma = require_non_negative("reader_current_ma", reader_current_ma)
    ltype = require_choice(
        "lock_type", str(lock_type).strip().lower(), tuple(LOCK_DEFAULTS_MA))
    lock_ma = (
        require_positive("lock_current_ma", lock_current_ma)
        if lock_current_ma is not None else LOCK_DEFAULTS_MA[ltype])
    duty = (
        require_range("lock_duty_pct", lock_duty_pct, 0.0, 100.0)
        if lock_duty_pct is not None else LOCK_DUTY_DEFAULTS_PCT[ltype])
    per_controller = require_int_at_least(
        "doors_per_controller", doors_per_controller, 1)
    controller_ma = require_non_negative(
        "controller_current_ma", controller_current_ma)
    ancillary_ma = require_non_negative(
        "ancillary_current_ma", ancillary_current_ma)
    voltage = require_positive("psu_voltage_v", psu_voltage_v)
    blocks_exact = voltage / BATTERY_BLOCK_V
    if abs(blocks_exact - round(blocks_exact)) > 1e-6 or blocks_exact < 1:
        raise ValidationError(
            "psu_voltage_v",
            f"must be a multiple of {BATTERY_BLOCK_V:g} V (12 V blocks)")
    psu_given = None
    if psu_current_a is not None:
        psu_given = require_positive("psu_current_a", psu_current_a)
    standby_h = require_positive("standby_hours", standby_hours)
    alarm_min = require_positive("alarm_minutes", alarm_minutes)
    aging = require_range("aging_factor", aging_factor, 1.0, 2.0)

    controllers = math.ceil(door_count / per_controller)
    readers = door_count * readers_per
    locks = door_count
    base_ma = controllers * controller_ma + readers * reader_ma + ancillary_ma
    quiescent_a = (base_ma + locks * lock_ma * duty / 100.0) / 1000.0
    peak_a = (base_ma + locks * lock_ma) / 1000.0

    recommended_psu = _smallest_at_least(PSU_STANDARD_A, peak_a * 1.25)
    psu_loading = peak_a / psu_given * 100.0 if psu_given else None
    psu_ok = (peak_a <= psu_given + _EPS) if psu_given else None

    alarm_h = alarm_min / 60.0
    required_ah = (quiescent_a * standby_h + peak_a * alarm_h) * aging
    block_ah, blocks_per_string, strings, selected_ah = _select_battery(
        required_ah, voltage)
    achieved_h = (
        (selected_ah / aging - peak_a * alarm_h) / quiescent_a
        if block_ah and quiescent_a > 0 else None)

    steps = [
        f"Doors {door_count}: controllers ceil({door_count} / "
        f"{per_controller}) = {controllers}, readers {readers}, "
        f"{ltype} locks {locks}",
        f"Standby current = controllers {controllers} x "
        f"{controller_ma:g} mA + readers {readers} x {reader_ma:g} mA + "
        f"locks at {duty:g} % duty = {quiescent_a:.2f} A; peak (all "
        f"locks energised) = {peak_a:.2f} A",
        (f"PSU {psu_given:g} A loading = {psu_loading:.1f} %"
         if psu_given else
         f"Recommended PSU >= {peak_a * 1.25:.2f} A → "
         f"{recommended_psu:g} A standard" if recommended_psu else
         "PSU requirement exceeds the standard series"),
        f"Battery = ({quiescent_a:.2f} x {standby_h:g} h + {peak_a:.2f} x "
        f"{alarm_min:g} min) x {aging:g} = {required_ah:.2f} Ah"
        + (f" → {blocks_per_string} x 12 V blocks of {block_ah:g} Ah"
           f" ({selected_ah:g} Ah), achieved standby {achieved_h:.1f} h"
           if block_ah else " — no practical standard selection"),
    ]
    warnings: list[str] = []
    ok = block_ah is not None
    if psu_ok is False:
        ok = False
        warnings.append(
            f"Peak current {peak_a:.2f} A exceeds the PSU rating "
            f"{psu_given:g} A — select a larger PSU"
            + (f" ({recommended_psu:g} A recommended)."
               if recommended_psu else "."))
    elif psu_loading is not None and psu_loading > 80.0:
        warnings.append(
            f"PSU loading {psu_loading:.1f} % leaves little margin — "
            "allow 25 % spare capacity for inrush and future doors.")
    if block_ah is None:
        warnings.append(
            f"Battery requirement {required_ah:.1f} Ah needs more "
            f"than {MAX_BATTERY_STRINGS} parallel strings — split "
            "the system across PSUs/panels.")
    warnings.append(
        "Fire interface: fail-safe locks (maglocks, fail-safe "
        "strikes) must release on fire alarm and on loss of power "
        "unless the fire strategy states otherwise — battery "
        "backup keeps doors locked during a mains failure, so "
        "coordinate the release logic with the fire-alarm "
        "cause-and-effect and escape-route requirements.")

    return CalculationResult(
        calculator="access_control",
        inputs={
            "doors": door_count, "readers_per_door": readers_per,
            "reader_current_ma": reader_ma, "lock_type": ltype,
            "lock_current_ma": lock_ma, "lock_duty_pct": duty,
            "doors_per_controller": per_controller,
            "controller_current_ma": controller_ma,
            "ancillary_current_ma": ancillary_ma,
            "psu_voltage_v": voltage, "psu_current_a": psu_given,
            "standby_hours": standby_h, "alarm_minutes": alarm_min,
            "aging_factor": aging,
        },
        values={
            "controllers_required": controllers,
            "readers_total": readers,
            "locks_total": locks,
            "quiescent_current_a": quiescent_a,
            "peak_current_a": peak_a,
            "recommended_psu_a": recommended_psu,
            "psu_loading_pct": psu_loading,
            "psu_ok": psu_ok,
            "battery_ah_required": required_ah,
            "battery_selected_ah": selected_ah,
            "block_ah": block_ah,
            "total_blocks": blocks_per_string * strings if block_ah else None,
            "achieved_standby_h": achieved_h,
        },
        steps=steps,
        assumptions=[
            FIRE_ELV_GUIDANCE_DISCLAIMER,
            "Typical device currents (reader 100 mA, maglock 500 mA "
            "continuous, strike 300 mA at 10 % standby duty, "
            "2-door controller 300 mA) are manufacturer-dependent — "
            "use the selected hardware's data, including lock "
            "inrush and REX/exit-device loads (ancillary_current_ma).",
            "Battery formula mirrors the fire-alarm basis (standby "
            "+ alarm periods x 1.25 aging); access-control standby "
            "durations (commonly 4 h) come from the project "
            "specification / EN 60839-11 grading — confirm before "
            "release.",
            "Cable voltage drop to remote locks/readers is not "
            "modelled — verify with the voltage-drop calculator on "
            "the longest run (locks are voltage-sensitive).",
        ],
        warnings=warnings,
        references=[
            "EN 60839-11 (electronic access control systems) — verify licensed current edition",
            "EN 54-4 (power supply equipment; battery basis) — verify licensed current edition",
            "Egyptian Code for Fire Protection of Buildings (escape-route locking) — verify current edition before professional release",
        ],
        clause_refs=clause_refs_for("access_control"),
        ok=ok,
    )


# ---------------------------------------------------------------------------
# Structured cabling & PoE channel check
# ---------------------------------------------------------------------------

def structured_cabling(
    *,
    horizontal_length_m: float,
    patch_cord_m: float = 10.0,
    category: str = "cat6",
    poe_standard: str = "at",
    pse_voltage_v: float = 48.0,
    pd_power_w: float,
    conductor_temp_c: float = 20.0,
) -> CalculationResult:
    """Check a structured-cabling channel and its PoE power delivery.

    Channel rules: horizontal (permanent link) <= 90 m, patch cords
    <= 10 m in total, channel <= 100 m. PoE: the PD voltage solves
    Vpd = Vpse - (Ppd / Vpd) x R_eff with R_eff the pair-loop
    resistance over the powered pairs (2 for 802.3af/at, 4 for
    802.3bt); the PD voltage must stay at or above the standard's
    minimum and both PD and PSE powers within their class limits.
    """
    horizontal = require_positive("horizontal_length_m", horizontal_length_m)
    patch = require_non_negative("patch_cord_m", patch_cord_m)
    cat = require_choice(
        "category", str(category).strip().lower(),
        tuple(CATEGORY_R_OHM_PER_100M))
    std = require_choice(
        "poe_standard", str(poe_standard).strip().lower(),
        tuple(POE_STANDARDS))
    pse_v = require_positive("pse_voltage_v", pse_voltage_v)
    pd_w = require_positive("pd_power_w", pd_power_w)
    temp = require_range("conductor_temp_c", conductor_temp_c, -10.0, 70.0)
    pse_max_w, pd_max_w, pd_min_v, pairs = POE_STANDARDS[std]
    if pse_v <= pd_min_v:
        raise ValidationError(
            "pse_voltage_v", "must exceed the PD minimum voltage")

    channel = horizontal + patch
    channel_ok = (
        horizontal <= 90.0 + _EPS and patch <= 10.0 + _EPS
        and channel <= 100.0 + _EPS)
    r100 = CATEGORY_R_OHM_PER_100M[cat]
    temp_factor = 1.0 + COPPER_ALPHA_PER_C * (temp - 20.0)
    r_loop = 2.0 * (r100 / 100.0) * channel * temp_factor
    r_eff = r_loop / pairs

    disc = pse_v * pse_v - 4.0 * pd_w * r_eff
    pd_voltage = None
    pd_current = None
    cable_loss = None
    pse_power = None
    if disc >= 0:
        pd_voltage = (pse_v + math.sqrt(disc)) / 2.0
        pd_current = pd_w / pd_voltage
        cable_loss = pd_current * pd_current * r_eff
        pse_power = pd_w + cable_loss
    voltage_limited_w = pd_min_v * (pse_v - pd_min_v) / r_eff
    max_pd_w = min(pd_max_w, voltage_limited_w)
    voltage_ok = (
        pd_voltage is not None
        and pd_voltage >= pd_min_v - _EPS
        and pd_w <= pd_max_w + _EPS
        and pse_power is not None and pse_power <= pse_max_w + _EPS)

    steps = [
        f"Channel = {horizontal:g} m horizontal + {patch:g} m patch = "
        f"{channel:g} m (limits 90 / 10 / 100 m)",
        f"Loop resistance ({cat}) = 2 x {r100:g}/100 x {channel:g} x "
        f"{temp_factor:.3f} = {r_loop:.2f} Ω; {pairs}-pair powering → "
        f"R_eff = {r_eff:.2f} Ω",
    ]
    if pd_voltage is not None:
        steps.append(
            f"PD voltage: solve V = {pse_v:g} - ({pd_w:g} / V) x "
            f"{r_eff:.2f} → V = {pd_voltage:.2f} V at "
            f"{pd_current:.3f} A (minimum {pd_min_v:g} V); cable loss "
            f"{cable_loss:.2f} W, PSE power {pse_power:.2f} W "
            f"(max {pse_max_w:g} W)")
    else:
        steps.append(
            f"PD power {pd_w:g} W cannot be delivered over "
            f"{r_eff:.2f} Ω from {pse_v:g} V (maximum transferable "
            f"{pse_v * pse_v / (4.0 * r_eff):.1f} W at Vpse/2)")
    steps.append(
        f"Maximum PD power on this channel = {max_pd_w:.1f} W "
        f"(class limit {pd_max_w:g} W, voltage-limited "
        f"{voltage_limited_w:.1f} W)")

    warnings: list[str] = []
    if horizontal > 90.0 + _EPS:
        warnings.append(
            f"Horizontal link {horizontal:g} m exceeds 90 m — add an "
            "intermediate distributor or relocate the outlet.")
    if patch > 10.0 + _EPS:
        warnings.append(
            f"Patch cords total {patch:g} m exceed 10 m — shorten "
            "patch cords or reduce the horizontal length so the "
            "channel stays within 100 m.")
    if channel > 100.0 + _EPS:
        warnings.append(
            f"Channel length {channel:g} m exceeds 100 m — "
            "transmission performance is not guaranteed.")
    if pd_voltage is not None and pd_voltage < pd_min_v - _EPS:
        warnings.append(
            f"PD voltage {pd_voltage:.2f} V is below the {std} "
            f"minimum {pd_min_v:g} V — shorten the channel, use a "
            "higher category (lower resistance), raise the PSE "
            "voltage, or move to 4-pair powering (802.3bt).")
    if pd_w > pd_max_w + _EPS:
        warnings.append(
            f"PD power {pd_w:g} W exceeds the 802.3{std} PD limit "
            f"{pd_max_w:g} W — select a higher PoE class.")
    if pairs == 4 and channel > 60.0:
        warnings.append(
            "4-pair PoE (802.3bt) over long channels: bundle "
            "temperature rise can force length derating — verify "
            "bundle size and ambient temperature against TIA "
            "TSB-184 / ISO 11801 guidance.")

    return CalculationResult(
        calculator="structured_cabling",
        inputs={
            "horizontal_length_m": horizontal, "patch_cord_m": patch,
            "category": cat, "poe_standard": std,
            "pse_voltage_v": pse_v, "pd_power_w": pd_w,
            "conductor_temp_c": temp,
        },
        values={
            "channel_length_m": channel,
            "channel_ok": channel_ok,
            "loop_resistance_ohm": r_loop,
            "effective_resistance_ohm": r_eff,
            "pd_voltage_v": pd_voltage,
            "pd_current_a": pd_current,
            "cable_power_loss_w": cable_loss,
            "pse_power_w": pse_power,
            "voltage_limited_power_w": voltage_limited_w,
            "max_pd_power_w": max_pd_w,
            "voltage_ok": voltage_ok,
        },
        steps=steps,
        assumptions=[
            FIRE_ELV_GUIDANCE_DISCLAIMER,
            "Channel rules (90 m horizontal + 10 m patch = 100 m "
            "channel) and conductor resistances (Cat5e/Cat6 "
            "9.4 Ω/100 m, Cat6A 8.2 Ω/100 m per conductor at 20 °C) "
            "are TIA-568 guidance values — verify against the "
            "licensed standard and the cable manufacturer's data.",
            "PoE limits per IEEE 802.3: af 15.4/12.95 W, 37 V min; "
            "at 30/25.5 W, 42.5 V; bt type 3 60/51 W, 42.5 V; bt "
            "type 4 90/71.3 W, 41.1 V (PSE/PD watts). PSE voltage "
            "48 V nominal — use the switch's actual output range "
            "for final checks.",
            "Resistance uses the full channel length at the stated "
            "conductor temperature; connector/contact resistance "
            "and bundle heating are covered only by the warnings.",
        ],
        warnings=warnings,
        references=[
            "ANSI/TIA-568 (structured cabling systems) — verify licensed current edition",
            "IEEE 802.3 (Ethernet, incl. PoE clauses 802.3af/at/bt) — verify licensed current edition",
            "ISO/IEC 11801 (generic cabling) — verify licensed current edition",
        ],
        clause_refs=clause_refs_for("structured_cabling"),
        ok=channel_ok and voltage_ok,
    )
