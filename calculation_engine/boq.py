"""BOQ & reports depth (Phase 8): quantity takeoff from saved
calculation results, priced bill of quantities with a seed Egyptian
rate library, cable schedules, and a combined project report-pack
manifest.

Method summary
--------------
Takeoff reads *stored calculation results* (the ``CalculationResult``
dict shape: ``calculator`` + ``inputs`` + ``values``) and converts the
engineering selections into purchasable items:

- ``panel_design`` → enclosure (by rows), incoming device, per-circuit
  breakers / RCDs, and cable lengths (circuit length × (1 + waste)).
  Cores: single-phase circuit = 3 cores (L, N, PE); three-phase = 5
  cores (3L, N, PE) with the PE size recorded on the item.
- ``size_cable`` → one cable item (length × (1 + waste)).
- ``lumen_method`` / ``lighting_layout`` / ``lighting_point_grid`` →
  luminaire count by luminaire id (or by lumens/watts when no id).
- ``detector_layout`` → detectors (type from inputs); ``sounder_coverage``
  → sounders; ``fire_loop_design`` → loops + loop cable (loop length ×
  loops × (1 + waste)); ``fire_alarm_battery`` → battery blocks + panel.
- ``size_transformer`` / ``size_generator`` / ``size_ups`` → equipment
  items (selected kVA × units) + battery blocks; ``pf_correction`` →
  capacitor bank steps; ``earthing_resistance`` → rods + conductor.
- ``cctv_budget`` → cameras, disks, NVR; ``access_control_budget`` →
  controllers, readers, locks.

Pricing multiplies quantities by unit rates (EGP). Seed rates are
*typical Egyptian market estimates for budgeting only* — every priced
result carries that warning; rates are editable per item and the BOQ
keeps the rate source (``seed`` / ``user``) on each line. Contingency
and VAT are optional percentage lines on the subtotal.

The report pack is a structured manifest (cover data, table of
contents, ordered sections referencing the included calculations, the
priced BOQ and any test-certificate data) that the app renders to PDF;
the engine also emits a plain-text rendering for the backend/exports.

All money math is plain float arithmetic rounded to 2 dp per line so
the Dart mirror reproduces totals exactly.
"""

from __future__ import annotations

import csv
import io
import math
import zipfile
from typing import Any
from xml.sax.saxutils import escape as _xml_escape

from .clause_links import clause_refs_for
from .result import CalculationResult, add_warning
from .verification import release_gate
from .validation import (
    ValidationError,
    require_non_empty_str,
    require_non_negative,
    require_range,
)

RATES_DISCLAIMER = (
    "Seed unit rates are typical Egyptian market estimates for budgeting "
    "only — update every rate with current supplier/contractor prices "
    "before tender or purchase. Quantities come from the saved "
    "calculation selections; verify against issued-for-construction "
    "drawings before ordering."
)

SECTIONS = ("panels", "cables", "lighting", "fire", "elv", "power", "earthing")

SECTION_LABELS = {
    "panels": ("Distribution panels & protection", "اللوحات والحماية"),
    "cables": ("Cables & wiring", "الكابلات والأسلاك"),
    "lighting": ("Lighting", "الإضاءة"),
    "fire": ("Fire alarm", "إنذار الحريق"),
    "elv": ("ELV (CCTV / access / cabling)", "الأنظمة الخفيفة"),
    "power": ("Power equipment", "معدات القدرة"),
    "earthing": ("Earthing", "التأريض"),
}

# ---------------------------------------------------------------------------
# Seed rate library (EGP). Pattern-generated for cables/breakers so any
# standard size prices deterministically in Python and Dart alike.
# ---------------------------------------------------------------------------

# Base 3-core Cu PVC cable rate (EGP/m) by size mm² — budget estimates.
_CABLE_RATE_3C = {
    1.5: 45.0, 2.5: 70.0, 4: 105.0, 6: 150.0, 10: 240.0, 16: 370.0,
    25: 560.0, 35: 760.0, 50: 1080.0, 70: 1500.0, 95: 2000.0,
    120: 2500.0, 150: 3100.0, 185: 3800.0, 240: 4900.0, 300: 6100.0,
}
_CORE_FACTOR = {1: 0.42, 2: 0.72, 3: 1.0, 4: 1.28, 5: 1.55}

_EQUIPMENT_RATES: dict[str, tuple[str, str, str, float]] = {
    # code: (description_en, description_ar, unit, rate_egp)
    "ENC-1R": ("Panel enclosure 1 row", "علبة لوحة صف واحد", "no", 4500.0),
    "ENC-2R": ("Panel enclosure 2 rows", "علبة لوحة صفان", "no", 6500.0),
    "ENC-3R": ("Panel enclosure 3 rows", "علبة لوحة 3 صفوف", "no", 8500.0),
    "ENC-4R": ("Panel enclosure 4 rows", "علبة لوحة 4 صفوف", "no", 11000.0),
    "ENC-6R": ("Panel enclosure 6 rows", "علبة لوحة 6 صفوف", "no", 15000.0),
    "INC-MCB": ("Incoming MCB", "قاطع رئيسي MCB", "no", 2500.0),
    "INC-MCCB": ("Incoming MCCB", "قاطع رئيسي MCCB", "no", 18000.0),
    "INC-ACB": ("Incoming ACB", "قاطع رئيسي ACB", "no", 95000.0),
    "RCD-30": ("RCD 30 mA", "قاطع تسرب 30 مللي أمبير", "no", 2200.0),
    "RCD-100": ("RCD 100 mA", "قاطع تسرب 100 مللي أمبير", "no", 2400.0),
    "RCD-300": ("RCD 300 mA", "قاطع تسرب 300 مللي أمبير", "no", 2600.0),
    "LUM-PANEL": ("LED panel luminaire", "كشاف بانل LED", "no", 1800.0),
    "LUM-DOWN": ("LED downlight", "داون لايت LED", "no", 650.0),
    "LUM-BATTEN": ("LED batten", "كشاف مسطرة LED", "no", 900.0),
    "LUM-HIGHBAY": ("LED highbay", "هاي باي LED", "no", 4200.0),
    "LUM-STREET": ("LED street light", "كشاف شوارع LED", "no", 6500.0),
    "LUM-FLOOD": ("LED floodlight", "كشاف إغراق LED", "no", 2800.0),
    "LUM-BULK": ("Bulkhead luminaire", "كشاف حائطي", "no", 700.0),
    "LUM-EMG": ("Emergency luminaire", "كشاف طوارئ", "no", 950.0),
    "LUM-SPOT": ("Spotlight", "سبوت لايت", "no", 550.0),
    "LUM-GEN": ("Luminaire (generic)", "كشاف", "no", 1200.0),
    "DET-SMOKE": ("Addressable smoke detector", "كاشف دخان معنون", "no", 1450.0),
    "DET-HEAT": ("Addressable heat detector", "كاشف حرارة معنون", "no", 1350.0),
    "SND": ("Fire sounder", "سرينة إنذار", "no", 1100.0),
    "FACP": ("Fire alarm panel (per loop)", "لوحة إنذار حريق (للوب)", "no", 28000.0),
    "BAT-12V": ("Battery block 12 V", "بطارية 12 فولت", "no", 3200.0),
    "CAM": ("CCTV camera", "كاميرا مراقبة", "no", 3800.0),
    "DISK": ("Surveillance HDD", "هارد ديسك مراقبة", "no", 5200.0),
    "NVR": ("NVR", "مسجل فيديو NVR", "no", 9500.0),
    "ACC-CTRL": ("Access controller", "وحدة تحكم دخول", "no", 7500.0),
    "ACC-RDR": ("Card reader", "قارئ بطاقات", "no", 1600.0),
    "ACC-LOCK": ("Electric lock", "قفل كهربائي", "no", 1900.0),
    "TRF-KVA": ("Transformer (per kVA)", "محول (لكل kVA)", "kVA", 4200.0),
    "GEN-KVA": ("Diesel generator (per kVA)", "مولد ديزل (لكل kVA)", "kVA", 6800.0),
    "UPS-KVA": ("UPS (per kVA)", "UPS (لكل kVA)", "kVA", 9500.0),
    "CAP-KVAR": ("Capacitor bank (per kvar)", "مكثفات تحسين معامل قدرة (لكل kvar)", "kvar", 850.0),
    "ROD": ("Earth rod with clamp", "قضيب تأريض بمشبك", "no", 1400.0),
    "EARTH-COND": ("Earthing conductor", "موصل تأريض", "m", 320.0),
    "LOOP-CAB": ("Fire loop cable", "كابل لوب حريق", "m", 55.0),
    # Phase 9 drawing-plan accessories (routed quantities).
    "CONDUIT-20": ("PVC conduit 20 mm", "ماسورة PVC 20 مم", "m", 35.0),
    "CONDUIT-25": ("PVC conduit 25 mm", "ماسورة PVC 25 مم", "m", 45.0),
    "CONDUIT-32": ("PVC conduit 32 mm", "ماسورة PVC 32 مم", "m", 60.0),
    "TRUNK-50": ("PVC trunking 50 mm", "ترانك PVC 50 مم", "m", 180.0),
    "JBOX": ("Junction box", "علبة توصيل", "no", 60.0),
    "SKT-13A": ("Socket outlet 13 A", "بريزة 13 أمبير", "no", 350.0),
    "SW-1G": ("Switch 1-gang", "مفتاح 1 خط", "no", 250.0),
}


def _fmt_size(size: float) -> str:
    return f"{size:g}"


def seed_rate_for(code: str) -> tuple[str, str, str, float] | None:
    """Resolve a rate code to (desc_en, desc_ar, unit, rate_egp).

    Handles explicit equipment codes plus generated patterns:
    ``CAB-{size}-{cores}C`` and ``BRK-{poles}P-{curve}-{in}``.
    Returns ``None`` when no seed rate exists.
    """
    if code in _EQUIPMENT_RATES:
        return _EQUIPMENT_RATES[code]
    if code.startswith("CAB-"):
        try:
            _, size_s, cores_s = code.split("-")
            size = float(size_s)
            cores = int(cores_s.rstrip("C"))
        except (ValueError, IndexError):
            return None
        base = _CABLE_RATE_3C.get(size)
        if base is None:
            # Interpolate/extrapolate from nearest known size (per-mm²).
            known = sorted(_CABLE_RATE_3C)
            nearest = min(known, key=lambda s: abs(s - size))
            base = _CABLE_RATE_3C[nearest] * size / nearest
        factor = _CORE_FACTOR.get(cores, 1.0)
        rate = round(base * factor, 2)
        return (
            f"Cable {_fmt_size(size)} mm² {cores}-core Cu",
            f"كابل {_fmt_size(size)} مم² {cores} قلب نحاس",
            "m",
            rate,
        )
    if code.startswith("BRK-"):
        try:
            _, poles_s, curve, in_s = code.split("-")
            poles = int(poles_s.rstrip("P"))
            in_a = float(in_s)
        except (ValueError, IndexError):
            return None
        base = 350.0 + 9.0 * in_a
        rate = round(base * (1.0 + 0.55 * (poles - 1)), 2)
        return (
            f"MCB {poles}P curve {curve} {in_a:g} A",
            f"قاطع {poles} قطب منحنى {curve} {in_a:g} أمبير",
            "no",
            rate,
        )
    return None


SEED_RATES: dict[str, dict[str, Any]] = {
    code: {
        "code": code,
        "description_en": desc_en,
        "description_ar": desc_ar,
        "unit": unit,
        "rate_egp": rate,
        "source": "seed",
    }
    for code, (desc_en, desc_ar, unit, rate) in _EQUIPMENT_RATES.items()
}


# ---------------------------------------------------------------------------
# Validation helpers
# ---------------------------------------------------------------------------

def _validate_calculations(calculations: Any) -> list[dict[str, Any]]:
    if not isinstance(calculations, list) or not calculations:
        raise ValidationError("calculations", "must be a non-empty list of result dicts")
    out = []
    for i, c in enumerate(calculations):
        if not isinstance(c, dict) or "calculator" not in c:
            raise ValidationError(f"calculations[{i}]", "must be a result dict with a calculator name")
        out.append({
            "calculator": str(c["calculator"]),
            "inputs": dict(c.get("inputs") or {}),
            "values": dict(c.get("values") or {}),
            "ok": bool(c.get("ok", True)),
            "title": str(c.get("title") or c["calculator"]),
        })
    return out


def _num(v: Any, default: float = 0.0) -> float:
    try:
        return float(v)
    except (TypeError, ValueError):
        return default


def _item(code: str, qty: float, section: str, source: str,
          note: str = "") -> dict[str, Any]:
    seed = seed_rate_for(code)
    desc_en, desc_ar, unit = (seed[0], seed[1], seed[2]) if seed else (code, code, "no")
    return {
        "code": code,
        "description_en": desc_en,
        "description_ar": desc_ar,
        "unit": unit,
        "qty": round(qty, 2),
        "section": section,
        "source": source,
        "note": note,
    }


def _merge(items: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Merge identical codes (same unit) summing quantities."""
    merged: dict[str, dict[str, Any]] = {}
    order: list[str] = []
    for it in items:
        key = it["code"]
        if key in merged:
            merged[key]["qty"] = round(merged[key]["qty"] + it["qty"], 2)
            if it["source"] not in merged[key]["source"]:
                merged[key]["source"] += f"; {it['source']}"
        else:
            merged[key] = dict(it)
            order.append(key)
    return [merged[k] for k in order]


# ---------------------------------------------------------------------------
# Takeoff
# ---------------------------------------------------------------------------

def _takeoff_panel(calc: dict[str, Any], waste: float,
                   items: list[dict[str, Any]], steps: list[str],
                   routed_circuit_names: set[str] | None = None) -> None:
    v = calc["values"]
    panel_in = calc["inputs"].get("panel") or {}
    name = str(panel_in.get("name") or calc["title"])
    rows = int(_num(v.get("enclosure_rows"), 1)) or 1
    enc_code = "ENC-1R" if rows <= 1 else "ENC-2R" if rows == 2 else \
        "ENC-3R" if rows == 3 else "ENC-4R" if rows == 4 else "ENC-6R"
    items.append(_item(enc_code, 1, "panels", name,
                       f"{rows} row(s), ≈{v.get('enclosure_width_mm')}×{v.get('enclosure_height_mm')} mm"))
    dev_type = str(v.get("incoming_device_type") or "MCB")
    inc_code = "INC-ACB" if dev_type == "ACB" else "INC-MCCB" if dev_type == "MCCB" else "INC-MCB"
    items.append(_item(inc_code, 1, "panels", name,
                       f"{v.get('incoming_in_a')} A {dev_type}, Icu {v.get('incoming_icu_ka')} kA"))
    for c in v.get("circuits") or []:
        if not isinstance(c, dict):
            continue
        cname = str(c.get("name") or "circuit")
        in_a = c.get("breaker_in_a")
        if in_a:
            poles = 3 if int(_num(c.get("phases"), 1)) == 3 else 1
            curve = str(c.get("breaker_curve") or "C")
            items.append(_item(f"BRK-{poles}P-{curve}-{_fmt_size(_num(in_a))}",
                               1, "panels", f"{name} / {cname}"))
        rcd = c.get("rcd_ma")
        if rcd:
            rcd_code = "RCD-30" if _num(rcd) <= 30 else "RCD-100" if _num(rcd) <= 100 else "RCD-300"
            items.append(_item(rcd_code, 1, "panels", f"{name} / {cname}",
                               f"{_num(rcd):g} mA"))
        size = c.get("cable_size_mm2")
        length = _num(c.get("length_m"))
        # Phase 9: a drawing-plan routed length replaces the panel
        # length estimate for circuits with matching names.
        if routed_circuit_names and cname.strip().lower() in routed_circuit_names:
            steps.append(
                f"{name} / {cname}: cable length taken from the drawing "
                "plan routing instead of the panel estimate.")
            continue
        if size and length > 0:
            cores = 5 if int(_num(c.get("phases"), 1)) == 3 else 3
            qty = length * (1 + waste / 100.0)
            items.append(_item(f"CAB-{_fmt_size(_num(size))}-{cores}C", qty,
                               "cables", f"{name} / {cname}",
                               f"PE {_fmt_size(_num(c.get('pe_size_mm2')))} mm²; "
                               f"{length:g} m + {waste:g}% waste"))
    steps.append(f"{name}: enclosure + incoming + {len(v.get('circuits') or [])} circuit(s) taken off.")


def _takeoff_lighting(calc: dict[str, Any], items: list[dict[str, Any]],
                      steps: list[str]) -> None:
    v = calc["values"]
    inp = calc["inputs"]
    count = _num(v.get("n_installed") or v.get("n_required") or v.get("luminaire_count"))
    if count <= 0 and isinstance(v.get("positions"), list):
        count = len(v["positions"])
    if count <= 0:
        steps.append(f"{calc['title']}: no luminaire count found — skipped.")
        return
    lum = inp.get("luminaire") or {}
    lum_id = str(inp.get("luminaire_id") or lum.get("id") or "")
    type_map = {
        "panel": "LUM-PANEL", "downlight": "LUM-DOWN", "batten": "LUM-BATTEN",
        "highbay": "LUM-HIGHBAY", "street": "LUM-STREET", "flood": "LUM-FLOOD",
        "bulkhead": "LUM-BULK", "emergency": "LUM-EMG", "spot": "LUM-SPOT",
    }
    code = "LUM-GEN"
    for key, mapped in type_map.items():
        if key in lum_id.lower() or key in str(lum.get("type", "")).lower():
            code = mapped
            break
    note = lum_id or f"{inp.get('luminaire_lumens')} lm / {inp.get('luminaire_watts')} W"
    items.append(_item(code, count, "lighting", calc["title"], note))
    steps.append(f"{calc['title']}: {count:g} luminaire(s) taken off.")


def _takeoff_fire_elv(calc: dict[str, Any], waste: float,
                      items: list[dict[str, Any]], steps: list[str]) -> None:
    v, inp, name = calc["values"], calc["inputs"], calc["calculator"]
    title = calc["title"]
    if name == "detector_layout":
        dtype = str(inp.get("detector_type") or "smoke").lower()
        code = "DET-HEAT" if "heat" in dtype else "DET-SMOKE"
        items.append(_item(code, _num(v.get("n_detectors")), "fire", title))
    elif name == "sounder_coverage":
        items.append(_item("SND", _num(v.get("sounder_count")), "fire", title))
    elif name == "fire_loop_design":
        loops = _num(v.get("loops_required"), 1)
        items.append(_item("FACP", loops, "fire", title, "per-loop allowance"))
        loop_len = _num(inp.get("loop_length_m"))
        if loop_len > 0:
            items.append(_item("LOOP-CAB", loop_len * loops * (1 + waste / 100.0),
                               "fire", title,
                               f"{_fmt_size(_num(v.get('recommended_cable_mm2')))} mm² recommended"))
    elif name == "fire_alarm_battery":
        blocks = _num(v.get("total_blocks"))
        if blocks > 0:
            items.append(_item("BAT-12V", blocks, "fire", title,
                               f"{v.get('selected_ah')} Ah selected"))
    elif name == "cctv_budget":
        items.append(_item("CAM", _num(v.get("total_cameras")), "elv", title))
        items.append(_item("DISK", _num(v.get("disks_required")), "elv", title,
                           f"{inp.get('disk_size_tb')} TB each"))
        items.append(_item("NVR", 1, "elv", title,
                           f"{v.get('total_cameras')} channels"))
    elif name == "access_control_budget":
        items.append(_item("ACC-CTRL", _num(v.get("controllers_required")), "elv", title))
        items.append(_item("ACC-RDR", _num(v.get("readers_total")), "elv", title))
        items.append(_item("ACC-LOCK", _num(v.get("locks_total")), "elv", title))
        blocks = _num(v.get("total_blocks"))
        if blocks > 0:
            items.append(_item("BAT-12V", blocks, "elv", title))
    steps.append(f"{title}: fire/ELV items taken off.")


def _takeoff_power(calc: dict[str, Any], items: list[dict[str, Any]],
                   steps: list[str]) -> None:
    v, inp, name, title = calc["values"], calc["inputs"], calc["calculator"], calc["title"]
    if name == "size_transformer" and v.get("selected_kva"):
        units = int(_num(inp.get("parallel_units"), 1)) or 1
        items.append(_item("TRF-KVA", _num(v["selected_kva"]) * units, "power",
                           title, f"{v['selected_kva']} kVA × {units}"))
    elif name == "size_generator" and v.get("selected_kva"):
        items.append(_item("GEN-KVA", _num(v["selected_kva"]), "power", title,
                           f"{v['selected_kva']} kVA standby"))
    elif name == "size_ups" and v.get("selected_kva"):
        items.append(_item("UPS-KVA", _num(v["selected_kva"]), "power", title,
                           f"{v['selected_kva']} kVA"))
        blocks = _num(v.get("total_blocks"))
        if blocks > 0:
            items.append(_item("BAT-12V", blocks, "power", title,
                               f"{v.get('block_ah')} Ah blocks"))
    elif name == "pf_correction" and v.get("bank_kvar"):
        items.append(_item("CAP-KVAR", _num(v["bank_kvar"]), "power", title,
                           f"{v.get('steps_count')} step(s) × {v.get('step_kvar')} kvar"
                           + ("; detuned reactors recommended" if v.get("detuned_recommended") else "")))
    elif name == "earthing_resistance":
        rods = _num(v.get("required_rods"))
        if rods > 0:
            items.append(_item("ROD", rods, "earthing", title))
            spacing = _num(inp.get("rod_spacing_m"), 3.0)
            cond_len = rods * spacing + 10.0
            items.append(_item("EARTH-COND", cond_len, "earthing", title,
                               "rod interconnect + tail allowance"))
    steps.append(f"{title}: power/earthing items taken off.")


def quantity_takeoff(*, calculations: list[dict[str, Any]],
                     waste_pct: float = 10.0) -> CalculationResult:
    """Take off purchasable quantities from saved calculation results."""
    calcs = _validate_calculations(calculations)
    waste = require_range("waste_pct", waste_pct, 0.0, 50.0)
    items: list[dict[str, Any]] = []
    steps: list[str] = []
    warnings: list[str] = []
    skipped: list[str] = []

    # Phase 9: drawing-plan routed lengths replace panel cable-length
    # estimates for circuits with matching names.
    routed_names: set[str] = set()
    for calc in calcs:
        if calc["calculator"] == "drawing_route":
            for c in calc["values"].get("circuits") or []:
                if isinstance(c, dict) and c.get("circuit_name"):
                    routed_names.add(str(c["circuit_name"]).strip().lower())

    for calc in calcs:
        name = calc["calculator"]
        if not calc["ok"]:
            warnings.append(
                f"{calc['title']}: source calculation has failed checks — "
                "quantities reflect the calculated selection; resolve the "
                "failed checks before ordering.")
        if name == "panel_design":
            _takeoff_panel(calc, waste, items, steps, routed_names)
        elif name == "drawing_route":
            for raw in calc["values"].get("takeoff_items") or []:
                if not isinstance(raw, dict) or not raw.get("code"):
                    continue
                items.append(_item(
                    str(raw["code"]), _num(raw.get("qty")),
                    str(raw.get("section") or "cables"),
                    str(raw.get("source") or calc["title"]),
                    str(raw.get("note") or "")))
            steps.append(
                f"{calc['title']}: routed cable lengths + conduit/trunking "
                "accessories taken off from the drawing plan.")
        elif name == "size_cable":
            v = calc["values"]
            size = v.get("selected_size_mm2") or v.get("size_mm2")
            length = _num(calc["inputs"].get("length_m"))
            if size and length > 0:
                cores = 5 if int(_num(calc["inputs"].get("phases"), 3)) == 3 else 3
                items.append(_item(f"CAB-{_fmt_size(_num(size))}-{cores}C",
                                   length * (1 + waste / 100.0), "cables",
                                   calc["title"], f"{length:g} m + {waste:g}% waste"))
                steps.append(f"{calc['title']}: cable taken off.")
            else:
                skipped.append(calc["title"])
        elif name in ("lumen_method", "lighting_layout", "lighting_point_grid"):
            _takeoff_lighting(calc, items, steps)
        elif name in ("detector_layout", "sounder_coverage", "fire_loop_design",
                      "fire_alarm_battery", "cctv_budget", "access_control_budget"):
            _takeoff_fire_elv(calc, waste, items, steps)
        elif name in ("size_transformer", "size_generator", "size_ups",
                      "pf_correction", "earthing_resistance"):
            _takeoff_power(calc, items, steps)
        else:
            skipped.append(f"{calc['title']} ({name})")

    merged = _merge([it for it in items if it["qty"] > 0])
    for idx, it in enumerate(merged, start=1):
        it["item_no"] = idx
    section_counts: dict[str, int] = {}
    for it in merged:
        section_counts[it["section"]] = section_counts.get(it["section"], 0) + 1
    if skipped:
        warnings.append(
            "No takeoff mapping for: " + ", ".join(skipped) +
            " — add those quantities manually.")
    steps.append(f"Takeoff complete: {len(merged)} merged item line(s) "
                 f"across {len(section_counts)} section(s).")

    return CalculationResult(
        calculator="quantity_takeoff",
        inputs={"calculations": [c["calculator"] for c in calcs],
                "calculation_count": len(calcs), "waste_pct": waste},
        values={
            "items": merged,
            "item_count": len(merged),
            "section_counts": section_counts,
            "skipped": skipped,
        },
        steps=steps,
        assumptions=[
            RATES_DISCLAIMER,
            "Cable lengths are circuit route lengths from the panel "
            "design plus the stated waste allowance; when a drawing-plan "
            "routing result is included, its Manhattan routed lengths "
            "replace the panel estimates for circuits with matching "
            "names and conduit/trunking/junction-box quantities are "
            "taken off from the plan.",
            "Single-phase circuits use 3-core cable (L, N, PE); "
            "three-phase circuits use 5-core (3L, N, PE).",
            "Earthing conductor length = rods × spacing + 10 m tail "
            "allowance.",
        ],
        warnings=warnings,
        references=[
            "Quantities derive from the saved Electro Engineer calculation selections (Phases 1–7)",
        ],
        clause_refs=clause_refs_for("quantity_takeoff"),
        ok=bool(merged),
    )


# ---------------------------------------------------------------------------
# Pricing
# ---------------------------------------------------------------------------

def _round2(x: float) -> float:
    return round(x + 1e-9, 2)


def price_boq(*, items: list[dict[str, Any]],
              rates: dict[str, float] | None = None,
              contingency_pct: float = 5.0,
              vat_pct: float = 0.0) -> CalculationResult:
    """Price BOQ items (EGP) with seed/user rates and % additions."""
    if not isinstance(items, list) or not items:
        raise ValidationError("items", "must be a non-empty list of BOQ items")
    contingency = require_range("contingency_pct", contingency_pct, 0.0, 100.0)
    vat = require_range("vat_pct", vat_pct, 0.0, 100.0)
    user_rates: dict[str, float] = {}
    if rates is not None:
        if not isinstance(rates, dict):
            raise ValidationError("rates", "must be a dict of code → rate_egp")
        for code, rate in rates.items():
            user_rates[str(code)] = require_non_negative(f"rates.{code}", rate)

    priced: list[dict[str, Any]] = []
    warnings: list[str] = []
    section_subtotals: dict[str, float] = {}
    subtotal = 0.0
    for i, raw in enumerate(items):
        if not isinstance(raw, dict):
            raise ValidationError(f"items[{i}]", "must be an item dict")
        code = require_non_empty_str(f"items[{i}].code", raw.get("code"))
        qty = require_non_negative(f"items[{i}].qty", raw.get("qty", 0))
        seed = seed_rate_for(code)
        if code in user_rates:
            rate, source = user_rates[code], "user"
        elif raw.get("rate_egp") is not None:
            rate, source = _num(raw["rate_egp"]), "user"
        elif seed is not None:
            rate, source = seed[3], "seed"
        else:
            rate, source = 0.0, "missing"
            warnings.append(f"{code}: no seed rate — priced at 0 EGP; enter a rate.")
        desc_en = str(raw.get("description_en") or (seed[0] if seed else code))
        desc_ar = str(raw.get("description_ar") or (seed[1] if seed else code))
        unit = str(raw.get("unit") or (seed[2] if seed else "no"))
        section = str(raw.get("section") or "panels")
        if section not in SECTIONS:
            section = "panels"
        total = _round2(qty * rate)
        subtotal += total
        section_subtotals[section] = _round2(section_subtotals.get(section, 0.0) + total)
        priced.append({
            "item_no": i + 1, "code": code,
            "description_en": desc_en, "description_ar": desc_ar,
            "unit": unit, "qty": round(qty, 2), "rate_egp": _round2(rate),
            "rate_source": source, "total_egp": total,
            "section": section, "source": str(raw.get("source") or ""),
            "note": str(raw.get("note") or ""),
        })

    subtotal = _round2(subtotal)
    contingency_amt = _round2(subtotal * contingency / 100.0)
    vat_base = subtotal + contingency_amt
    vat_amt = _round2(vat_base * vat / 100.0)
    grand_total = _round2(vat_base + vat_amt)

    steps = [
        f"Subtotal = Σ(qty × rate) = {subtotal:,.2f} EGP over {len(priced)} line(s).",
        f"Contingency {contingency:g}% = {contingency_amt:,.2f} EGP.",
    ]
    if vat > 0:
        steps.append(f"VAT {vat:g}% on {vat_base:,.2f} = {vat_amt:,.2f} EGP.")
    steps.append(f"Grand total = {grand_total:,.2f} EGP.")

    return CalculationResult(
        calculator="boq_pricing",
        inputs={"item_count": len(priced), "contingency_pct": contingency,
                "vat_pct": vat, "user_rate_count": len(user_rates)},
        values={
            "items": priced,
            "section_subtotals": section_subtotals,
            "subtotal_egp": subtotal,
            "contingency_pct": contingency,
            "contingency_egp": contingency_amt,
            "vat_pct": vat,
            "vat_egp": vat_amt,
            "grand_total_egp": grand_total,
            "currency": "EGP",
        },
        steps=steps,
        assumptions=[RATES_DISCLAIMER],
        warnings=warnings,
        references=["Egyptian market budget estimates (seed library) — update before tender"],
        clause_refs=clause_refs_for("boq_pricing"),
        ok=True,
    )


# ---------------------------------------------------------------------------
# Cable schedule
# ---------------------------------------------------------------------------

def cable_schedule(*, calculations: list[dict[str, Any]],
                   waste_pct: float = 10.0) -> CalculationResult:
    """Build the cable schedule (from/to/type/size/length) from panels."""
    calcs = _validate_calculations(calculations)
    waste = require_range("waste_pct", waste_pct, 0.0, 50.0)
    cables: list[dict[str, Any]] = []
    steps: list[str] = []
    total_length = 0.0

    for calc in calcs:
        if calc["calculator"] == "panel_design":
            panel_in = calc["inputs"].get("panel") or {}
            panel_name = str(panel_in.get("name") or calc["title"])
            for c in calc["values"].get("circuits") or []:
                if not isinstance(c, dict) or not c.get("cable_size_mm2"):
                    continue
                phases = int(_num(c.get("phases"), 1))
                length = _num(c.get("length_m"))
                with_waste = round(length * (1 + waste / 100.0), 2)
                total_length += with_waste
                cables.append({
                    "cable_no": len(cables) + 1,
                    "from": panel_name,
                    "to": str(c.get("name") or "circuit"),
                    "type": f"Cu/PVC {'5' if phases == 3 else '3'}-core",
                    "size_mm2": _num(c["cable_size_mm2"]),
                    "pe_size_mm2": _num(c.get("pe_size_mm2")),
                    "cores": 5 if phases == 3 else 3,
                    "phases": phases,
                    "length_m": length,
                    "length_with_waste_m": with_waste,
                    "breaker": f"{c.get('breaker_curve')}{_fmt_size(_num(c.get('breaker_in_a')))}",
                    "route_note": "",
                })
            steps.append(f"{panel_name}: {len(cables)} cable(s) scheduled so far.")
        elif calc["calculator"] == "size_cable":
            v = calc["values"]
            size = v.get("selected_size_mm2") or v.get("size_mm2")
            length = _num(calc["inputs"].get("length_m"))
            if size and length > 0:
                phases = int(_num(calc["inputs"].get("phases"), 3))
                with_waste = round(length * (1 + waste / 100.0), 2)
                total_length += with_waste
                cables.append({
                    "cable_no": len(cables) + 1,
                    "from": str(calc["inputs"].get("from") or "Source"),
                    "to": calc["title"],
                    "type": f"Cu/PVC {'5' if phases == 3 else '3'}-core",
                    "size_mm2": _num(size), "pe_size_mm2": _num(size),
                    "cores": 5 if phases == 3 else 3, "phases": phases,
                    "length_m": length, "length_with_waste_m": with_waste,
                    "breaker": "", "route_note": "",
                })

    # Phase 9: drawing-plan routed circuits join the schedule with
    # their Manhattan routed lengths (size from the plan circuit when
    # stated, otherwise flagged for the panel design to size).
    routed_names = {
        str(c.get("circuit_name")).strip().lower()
        for calc in calcs if calc["calculator"] == "drawing_route"
        for c in (calc["values"].get("circuits") or [])
        if isinstance(c, dict) and c.get("circuit_name")
    }
    if routed_names:
        cables = [c for c in cables
                  if str(c["to"]).strip().lower() not in routed_names]
        total_length = sum(c["length_with_waste_m"] for c in cables)
        for i, c in enumerate(cables, start=1):
            c["cable_no"] = i
    for calc in calcs:
        if calc["calculator"] != "drawing_route":
            continue
        for c in calc["values"].get("circuits") or []:
            if not isinstance(c, dict):
                continue
            length = _num(c.get("length_m"))
            if length <= 0:
                continue
            phases = int(_num(c.get("phases"), 1))
            size = _num(c.get("cable_size_mm2"))
            with_waste = round(length * (1 + waste / 100.0), 2)
            total_length += with_waste
            cables.append({
                "cable_no": len(cables) + 1,
                "from": str(c.get("panel_name") or "Panel"),
                "to": str(c.get("circuit_name") or "circuit"),
                "type": f"Cu/PVC {'5' if phases == 3 else '3'}-core",
                "size_mm2": size,
                "pe_size_mm2": _num(c.get("pe_size_mm2")) or size,
                "cores": 5 if phases == 3 else 3,
                "phases": phases,
                "length_m": length,
                "length_with_waste_m": with_waste,
                "breaker": "",
                "route_note": ("routed on drawing plan (Manhattan); "
                               + ("size from plan circuit" if size > 0
                                  else "size from panel design")),
            })
        steps.append(f"{calc['title']}: routed circuits scheduled from the drawing plan.")

    steps.append(f"Cable schedule complete: {len(cables)} cable(s), "
                 f"{total_length:,.1f} m incl. {waste:g}% waste.")
    return CalculationResult(
        calculator="cable_schedule",
        inputs={"calculation_count": len(calcs), "waste_pct": waste},
        values={"cables": cables, "cable_count": len(cables),
                "total_length_with_waste_m": round(total_length, 2)},
        steps=steps,
        assumptions=[
            "Lengths are the panel-design route lengths; add vertical "
            "drops and termination allowances on site drawings.",
            "Cable type defaults to Cu/PVC multicore; record the "
            "installed type (armoured/XLPE/Elsewedy reference) in the "
            "route note when it differs.",
        ],
        warnings=[] if cables else ["No panel or cable-sizing results found — schedule is empty."],
        references=["Cable selections from Phase 1/4 calculations"],
        clause_refs=clause_refs_for("cable_schedule"),
        ok=bool(cables),
    )


# ---------------------------------------------------------------------------
# Report pack manifest
# ---------------------------------------------------------------------------

_PACK_SECTIONS = (
    ("cover", "Cover & project data", "الغلاف وبيانات المشروع"),
    ("summary", "Executive summary", "الملخص التنفيذي"),
    ("calculations", "Calculation results", "نتائج الحسابات"),
    ("panels", "Panel schedules", "جداول اللوحات"),
    ("sld", "Single-line diagrams", "المخططات أحادية الخط"),
    ("cables", "Cable schedule", "جدول الكابلات"),
    ("boq", "Bill of quantities", "المقايسة"),
    ("certificates", "Test certificates", "شهادات الاختبار"),
)


def report_pack(*, project_name: str,
                calculations: list[dict[str, Any]],
                sections: list[str] | None = None,
                boq: dict[str, Any] | None = None,
                client: str = "", site: str = "",
                jurisdiction: str = "EG") -> CalculationResult:
    """Assemble the combined project report-pack manifest."""
    name = require_non_empty_str("project_name", project_name)
    calcs = _validate_calculations(calculations)
    valid = [s[0] for s in _PACK_SECTIONS]
    if sections is None:
        chosen = list(valid)
    else:
        if not isinstance(sections, list) or not sections:
            raise ValidationError("sections", "must be a non-empty list")
        chosen = []
        for s in sections:
            s = str(s)
            if s not in valid:
                raise ValidationError("sections", f"unknown section {s!r}; valid: {valid}")
            if s not in chosen:
                chosen.append(s)

    by_calc: dict[str, list[str]] = {}
    for c in calcs:
        by_calc.setdefault(c["calculator"], []).append(c["title"])

    def _section_items(section: str) -> list[str]:
        if section == "calculations":
            return [c["title"] for c in calcs]
        if section == "panels":
            return by_calc.get("panel_design", [])
        if section == "sld":
            return by_calc.get("sld_generation", []) or by_calc.get("panel_design", [])
        if section == "cables":
            return by_calc.get("panel_design", []) + by_calc.get("size_cable", [])
        if section == "certificates":
            return [t for k, ts in by_calc.items()
                    if k.startswith(("insulation", "earth_", "rcd_", "continuity", "test_"))
                    for t in ts]
        return []

    toc: list[dict[str, Any]] = []
    page = 1
    for sid, en, ar in _PACK_SECTIONS:
        if sid not in chosen:
            continue
        items = _section_items(sid)
        if sid == "boq" and boq:
            items = [f"{len(boq.get('items') or [])} BOQ line(s), "
                     f"grand total {boq.get('grand_total_egp')} EGP"]
        est_pages = 1 if sid in ("cover", "summary") else max(1, len(items))
        toc.append({"section": sid, "title_en": en, "title_ar": ar,
                    "items": items, "start_page": page,
                    "estimated_pages": est_pages})
        page += est_pages

    passed = sum(1 for c in calcs if c["ok"])
    gate = release_gate()
    summary_lines = [
        f"Project: {name}",
        f"Issuance status: {gate['status_en']} / {gate['status_ar']}",
        f"Calculations included: {len(calcs)} ({passed} passed, {len(calcs) - passed} with failed checks)",
    ]
    if boq:
        summary_lines.append(
            f"BOQ grand total: {boq.get('grand_total_egp')} EGP "
            f"(subtotal {boq.get('subtotal_egp')} EGP)")
    summary_lines.append(RATES_DISCLAIMER)

    pack_warnings: list[str] = []
    pack_warning_codes: list[str] = []
    if not gate["gate_open"]:
        add_warning(
            pack_warnings, pack_warning_codes, "warn_release_gate_closed",
            f"{gate['status_en']} ({gate['blocking_open']} blocking "
            "sign-off row(s) open) — this pack is preliminary and must "
            "not be issued as approved.")
    if passed != len(calcs):
        add_warning(
            pack_warnings, pack_warning_codes, "warn_failed_checks",
            f"{len(calcs) - passed} included calculation(s) have failed "
            "checks — resolve before issuing the pack for construction.")

    return CalculationResult(
        calculator="report_pack",
        inputs={"project_name": name, "client": client, "site": site,
                "jurisdiction": jurisdiction, "sections": chosen,
                "calculation_count": len(calcs), "has_boq": boq is not None},
        values={
            "project_name": name, "client": client, "site": site,
            "jurisdiction": jurisdiction,
            "toc": toc,
            "total_estimated_pages": page - 1,
            "calculations_passed": passed,
            "calculations_failed": len(calcs) - passed,
            "boq_grand_total_egp": (boq or {}).get("grand_total_egp"),
            "summary_lines": summary_lines,
            "release_gate": gate,
            "issuance_state": gate["issuance_state"],
        },
        steps=[
            f"Report pack for '{name}': {len(toc)} section(s), "
            f"≈{page - 1} page(s), {len(calcs)} calculation(s) referenced.",
        ],
        assumptions=[
            "The pack references the saved calculation results as-is; "
            "re-run calculations after any design change before issuing.",
            RATES_DISCLAIMER,
        ],
        warnings=pack_warnings,
        warning_codes=pack_warning_codes,
        references=["Electro Engineer Phases 1–7 calculation records"],
        clause_refs=clause_refs_for("report_pack"),
        ok=True,
    )


# ---------------------------------------------------------------------------
# Exports (CSV / XLSX / text)
# ---------------------------------------------------------------------------

def boq_to_csv(boq_values: dict[str, Any]) -> str:
    """Render priced BOQ values as CSV text."""
    gate = release_gate()
    buf = io.StringIO()
    w = csv.writer(buf)
    w.writerow(["issuance_status", gate["status_en"], gate["status_ar"],
                f"blocking_open={gate['blocking_open']}"])
    w.writerow(["item_no", "code", "description_en", "description_ar",
                "section", "unit", "qty", "rate_egp", "total_egp", "source"])
    for it in boq_values.get("items") or []:
        w.writerow([it.get("item_no"), it.get("code"), it.get("description_en"),
                    it.get("description_ar"), it.get("section"), it.get("unit"),
                    it.get("qty"), it.get("rate_egp"), it.get("total_egp"),
                    it.get("source")])
    w.writerow([])
    w.writerow(["", "", "Subtotal", "", "", "", "", "", boq_values.get("subtotal_egp")])
    w.writerow(["", "", f"Contingency {boq_values.get('contingency_pct')}%",
                "", "", "", "", "", boq_values.get("contingency_egp")])
    if _num(boq_values.get("vat_pct")) > 0:
        w.writerow(["", "", f"VAT {boq_values.get('vat_pct')}%", "", "", "",
                    "", "", boq_values.get("vat_egp")])
    w.writerow(["", "", "Grand total (EGP)", "", "", "", "", "",
                boq_values.get("grand_total_egp")])
    return buf.getvalue()


def _xlsx_cell(ref: str, value: Any) -> str:
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        return f'<c r="{ref}"><v>{value}</v></c>'
    text = _xml_escape(str(value if value is not None else ""))
    return f'<c r="{ref}" t="inlineStr"><is><t>{text}</t></is></c>'


def boq_to_xlsx_bytes(boq_values: dict[str, Any]) -> bytes:
    """Minimal dependency-free XLSX writer for the priced BOQ."""
    headers = ["Item", "Code", "Description (EN)", "Description (AR)",
               "Section", "Unit", "Qty", "Rate (EGP)", "Total (EGP)", "Source"]
    gate = release_gate()
    rows: list[list[Any]] = [
        ["Issuance status", gate["status_en"], gate["status_ar"],
         f"blocking_open={gate['blocking_open']}"],
        headers,
    ]
    for it in boq_values.get("items") or []:
        rows.append([it.get("item_no"), it.get("code"), it.get("description_en"),
                     it.get("description_ar"), it.get("section"), it.get("unit"),
                     it.get("qty"), it.get("rate_egp"), it.get("total_egp"),
                     it.get("source")])
    rows.append([])
    rows.append(["", "", "Subtotal", "", "", "", "", "", boq_values.get("subtotal_egp")])
    rows.append(["", "", f"Contingency {boq_values.get('contingency_pct')}%",
                 "", "", "", "", "", boq_values.get("contingency_egp")])
    if _num(boq_values.get("vat_pct")) > 0:
        rows.append(["", "", f"VAT {boq_values.get('vat_pct')}%",
                     "", "", "", "", "", boq_values.get("vat_egp")])
    rows.append(["", "", "Grand total (EGP)", "", "", "", "", "",
                 boq_values.get("grand_total_egp")])

    def col_name(idx: int) -> str:
        name = ""
        idx += 1
        while idx:
            idx, rem = divmod(idx - 1, 26)
            name = chr(65 + rem) + name
        return name

    sheet_rows = []
    for r, row in enumerate(rows, start=1):
        cells = "".join(_xlsx_cell(f"{col_name(c)}{r}", val)
                        for c, val in enumerate(row))
        sheet_rows.append(f'<row r="{r}">{cells}</row>')
    sheet = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        f"<sheetData>{''.join(sheet_rows)}</sheetData></worksheet>"
    )
    workbook = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="BOQ" sheetId="1" r:id="rId1"/></sheets></workbook>'
    )
    rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        "</Relationships>"
    )
    wb_rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        "</Relationships>"
    )
    content_types = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        "</Types>"
    )
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", content_types)
        z.writestr("_rels/.rels", rels)
        z.writestr("xl/workbook.xml", workbook)
        z.writestr("xl/_rels/workbook.xml.rels", wb_rels)
        z.writestr("xl/worksheets/sheet1.xml", sheet)
    return buf.getvalue()


def report_pack_text(pack_values: dict[str, Any]) -> str:
    """Plain-text rendering of the report-pack manifest."""
    gate = pack_values.get("release_gate") or release_gate()
    lines = [
        "=" * 60,
        f"ELECTRO ENGINEER — PROJECT REPORT PACK",
        f"Project: {pack_values.get('project_name')}",
        f"Issuance status: {gate['status_en']} / {gate['status_ar']}",
    ]
    if pack_values.get("client"):
        lines.append(f"Client: {pack_values['client']}")
    if pack_values.get("site"):
        lines.append(f"Site: {pack_values['site']}")
    lines += ["", "CONTENTS"]
    for sec in pack_values.get("toc") or []:
        lines.append(f"  p.{sec['start_page']:>3}  {sec['title_en']} / {sec['title_ar']}")
        for item in sec.get("items") or []:
            lines.append(f"          - {item}")
    lines += ["", "SUMMARY"]
    lines += [f"  {s}" for s in pack_values.get("summary_lines") or []]
    return "\n".join(lines)
