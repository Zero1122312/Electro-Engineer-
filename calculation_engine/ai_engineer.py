"""AI Engineer (Phase 10): design assistant strictly over the engine.

Blueprint module 7. Hard rule (Phase 9 proposal §6): **no free-form
engineering numbers** — every number this module reports is produced
by an existing Electro Engineer calculator (Phases 1–9) or copied
from a stored calculation result / Codes Library entry, and carries
the ``result_id`` of the calculator run that produced it plus that
run's clause references.

Layers (all deterministic and offline; the optional LLM lives in the
backend and may only rephrase tool outputs — see
:func:`guard_llm_answer`):

1. :func:`parse_brief_text` — rule-based AR/EN brief parser: extracts
   dimensions, space type, loads, supply and fault data from free
   text (Arabic-Indic digits supported) and lists the missing
   fields as questions instead of guessing them.
2. :func:`design_package` — pipeline orchestrator: fault level →
   lighting layout → detector layout → load schedule → panel design
   (two passes: estimated lengths, then Drawing Studio routed
   lengths) → Elsewedy cable sizing per circuit + feeder → plan
   routing/validation → BOQ takeoff + pricing + cable schedule.
   Returns one auditable design package.
3. :func:`codes_qa` — Q&A over the Codes Library: synonym-expanded
   keyword search; answers are assembled from library summaries
   only, always citing standard + clause.
4. :func:`project_qa` — Q&A over a saved project: deterministic
   lookups into stored results (incomer size, failed circuits,
   cable sizes, BOQ total, ...).
5. :func:`guard_llm_answer` — number guard for LLM output: any
   number in the text that does not appear in the tool outputs
   (values, list lengths, or numbers inside tool strings) is
   disallowed; offending sentences are stripped and flagged.
"""

from __future__ import annotations

import math
import re
from typing import Any

from .boq import cable_schedule, price_boq, quantity_takeoff
from .cables import size_cable
from .clause_links import clause_refs_for
from .drawing import (
    DEFAULT_PANEL_HEIGHT_M,
    DEFAULT_PANEL_IK_KA,
    DEFAULT_SOCKET_LOAD_W,
    TRUNKING_DROP_M,
    drawing_route_cables,
    drawing_suggest_layout,
    drawing_validate_plan,
    snap_to_grid,
)
from .fire_elv import detector_layout
from .lighting_design import SPACE_TYPES, lighting_layout
from .loads import load_schedule
from .luminaires import get_seed_luminaire
from .panels import design_panel, fault_level
from .result import CalculationResult
from .units import available_cable_sizes
from .voltage_drop import voltage_drop
from .validation import (
    ValidationError,
    require_choice,
    require_int_at_least,
    require_non_negative,
    require_number,
    require_pf,
    require_phases,
    require_positive,
    require_range,
)

_EPS = 1e-9

AI_DISCLAIMER = (
    "AI Engineer proposals are design assistance assembled exclusively "
    "from Electro Engineer calculator results (each number traces to a "
    "result_id and its clause references) — they are not an approved "
    "design. Verify inputs, guidance values and licensed-code "
    "compliance before construction or ordering; Mohamed's sign-off "
    "gate (docs/TABLE_VERIFICATION.md) is unchanged."
)

# ---------------------------------------------------------------------------
# Text normalisation (mirrors knowledge_core.textnorm + digit folding)
# ---------------------------------------------------------------------------

_DIACRITICS = re.compile(r"[ً-ٰٟـ]")
_FOLD = {
    "آ": "ا", "أ": "ا", "إ": "ا", "ى": "ي", "ة": "ه", "ؤ": "و", "ئ": "ي",
}
_DIGITS = {}
for _i in range(10):
    _DIGITS[chr(0x660 + _i)] = str(_i)  # Arabic-Indic ٠١٢٣٤٥٦٧٨٩
    _DIGITS[chr(0x6F0 + _i)] = str(_i)  # Eastern Arabic ۰۱۲۳۴۵۶۷۸۹
_DIGITS["٫"] = "."   # Arabic decimal separator
_DIGITS["٬"] = ""    # Arabic thousands separator
_TOKEN_SPLIT = re.compile(r"[^\w؀-ۿ]+", re.UNICODE)


def _fold_digits(text: str) -> str:
    return "".join(_DIGITS.get(ch, ch) for ch in text or "")


def normalize_ai_text(text: str) -> str:
    """Digit-folded, search-normalised text (same rules both engines)."""
    cleaned = _DIACRITICS.sub("", _fold_digits(text or ""))
    for source, target in _FOLD.items():
        cleaned = cleaned.replace(source, target)
    return cleaned.lower()


def _tokens(text: str) -> list[str]:
    return [t for t in _TOKEN_SPLIT.split(normalize_ai_text(text)) if t]


def detect_language(text: str) -> str:
    """'ar' when Arabic letters dominate, else 'en'."""
    arabic = sum(1 for ch in text or "" if "؀" <= ch <= "ۿ")
    latin = sum(1 for ch in text or "" if ch.isascii() and ch.isalpha())
    return "ar" if arabic > latin else "en"


# ---------------------------------------------------------------------------
# Brief parser (rule-based AR/EN)
# ---------------------------------------------------------------------------

# Space-type keywords (normalised forms; SPACE_TYPES keys + apartment).
_SPACE_KEYWORDS: list[tuple[str, tuple[str, ...]]] = [
    ("lecture_hall", ("قاعه محاضرات", "قاعة محاضرات", "lecture hall", "lecture")),
    ("office", ("مكتب", "مكاتب", "office")),
    ("classroom", ("فصل دراسي", "فصل", "قاعه درس", "classroom", "class room")),
    ("corridor", ("ممر", "كوريدور", "corridor", "hallway")),
    ("stairs", ("سلالم", "سلم", "درج", "stairs", "staircase")),
    ("warehouse", ("مخزن", "مستودع", "warehouse", "store room", "storeroom")),
    ("retail", ("محل", "منطقه بيع", "تجاري", "retail", "shop", "store")),
    ("workshop", ("ورشه", "workshop")),
    ("parking_indoor", ("جراج", "موقف سيارات", "parking", "garage")),
    ("hospital_ward", ("عنبر", "مستشفي", "hospital", "ward")),
    ("apartment", ("شقه", "سكني", "apartment", "flat", "residential")),
]

# Load-type table: (key, keywords, name_en, name_ar, pf, demand_factor,
# default unit W when no power is stated — None means power is required).
_LOAD_TYPES: list[dict[str, Any]] = [
    {"key": "ac", "keywords": ("تكييف", "مكيف", "air conditioner", "air conditioning", "ac unit", "split"),
     "name_en": "Air conditioner", "name_ar": "تكييف", "pf": 0.85, "demand_factor": 0.9},
    {"key": "heater", "keywords": ("سخان", "heater", "water heater"),
     "name_en": "Heater", "name_ar": "سخان", "pf": 1.0, "demand_factor": 1.0},
    {"key": "motor", "keywords": ("موتور", "محرك", "motor"),
     "name_en": "Motor", "name_ar": "موتور", "pf": 0.85, "demand_factor": 0.8},
    {"key": "pump", "keywords": ("طلمبه", "مضخه", "pump"),
     "name_en": "Pump", "name_ar": "طلمبة", "pf": 0.85, "demand_factor": 0.8},
    {"key": "fridge", "keywords": ("ثلاجه", "تلاجه", "fridge", "refrigerator"),
     "name_en": "Refrigerator", "name_ar": "ثلاجة", "pf": 0.8, "demand_factor": 0.8},
    {"key": "washer", "keywords": ("غساله", "washing machine", "washer"),
     "name_en": "Washing machine", "name_ar": "غسالة", "pf": 0.8, "demand_factor": 0.7},
    {"key": "oven", "keywords": ("فرن", "بوتاجاز", "oven", "cooker"),
     "name_en": "Oven/cooker", "name_ar": "فرن", "pf": 1.0, "demand_factor": 0.8},
    {"key": "computer", "keywords": ("كمبيوتر", "حاسب", "computer", "pc", "workstation"),
     "name_en": "Computer", "name_ar": "كمبيوتر", "pf": 0.9, "demand_factor": 0.8,
     "default_unit_w": 300.0},
    {"key": "printer", "keywords": ("طابعه", "printer"),
     "name_en": "Printer", "name_ar": "طابعة", "pf": 0.9, "demand_factor": 0.5,
     "default_unit_w": 500.0},
    {"key": "tv", "keywords": ("تلفزيون", "شاشه", "tv", "television"),
     "name_en": "TV/screen", "name_ar": "شاشة", "pf": 0.9, "demand_factor": 0.8,
     "default_unit_w": 150.0},
]

_SOCKET_KEYWORDS = ("بريزه", "بريزات", "برايز", "مقبس", "مقابس", "فيشه", "فيش", "socket", "outlet")
_HP_W = 746.0  # 1 hp = 746 W (documented conversion; verify nameplate)

_MISSING_QUESTIONS: dict[str, dict[str, str]] = {
    "length_m": {
        "en": "What is the room length (m)?",
        "ar": "طول الغرفة كام متر؟",
    },
    "width_m": {
        "en": "What is the room width (m)?",
        "ar": "عرض الغرفة كام متر؟",
    },
    "dimensions": {
        "en": "What are the room dimensions (length x width, m)?",
        "ar": "أبعاد الغرفة كام (الطول × العرض بالمتر)؟",
    },
    "space_type_or_target_lux": {
        "en": "What is the space used for (office, classroom, warehouse...), or what target lux do you need?",
        "ar": "المكان ده هيستخدم في إيه (مكتب، فصل، مخزن...)؟ أو محتاج كام لوكس؟",
    },
    "target_lux": {
        "en": "What target illuminance (lux) should the lighting achieve?",
        "ar": "محتاج إضاءة كام لوكس؟",
    },
    "loads": {
        "en": "Which loads will the panel feed (e.g. 2 AC units 1.5 hp, 6 sockets, a 2 kW heater)?",
        "ar": "إيه الأحمال اللي اللوحة هتغذيها (مثلًا: 2 تكييف 1.5 حصان، 6 برايز، سخان 2 كيلو واط)؟",
    },
    "load_power": {
        "en": "What is the power (W or kW) of each stated load?",
        "ar": "قدرة كل حمل كام (واط أو كيلو واط)؟",
    },
}

_NUM = r"(\d+(?:\.\d+)?)"


def _first_number(patterns: list[str], text: str) -> tuple[float, str] | None:
    for pattern in patterns:
        m = re.search(pattern, text)
        if m:
            return float(m.group(1)), m.group(0)
    return None


def parse_brief_text(text: str) -> CalculationResult:
    """Parse a free-text design brief (AR/EN) into a structured brief.

    Returns calculator ``ai_parse_brief`` whose ``values["brief"]``
    holds the recognised fields, ``values["missing_fields"]`` the
    essentials still needed (with AR/EN questions), and
    ``values["recognized"]`` the matched phrases for traceability.
    ``ok`` is True only when the brief is complete enough to design.
    """
    if not isinstance(text, str) or not text.strip():
        raise ValidationError("text", "must be a non-empty brief text")
    norm = normalize_ai_text(text)
    lang = detect_language(text)
    brief: dict[str, Any] = {}
    recognized: list[dict[str, Any]] = []

    def note(field: str, matched: str, value: Any) -> None:
        recognized.append({"field": field, "matched": matched, "value": value})

    # --- dimensions -----------------------------------------------------
    dims = re.search(
        _NUM + r"\s*(?:m|متر|م)?\s*(?:x|×|\*|في|by)\s*" + _NUM, norm)
    if dims:
        brief["length_m"] = float(dims.group(1))
        brief["width_m"] = float(dims.group(2))
        note("dimensions", dims.group(0), [brief["length_m"], brief["width_m"]])
    else:
        length = _first_number(
            [r"(?:طول|length|long)\D{0,12}?" + _NUM,
             _NUM + r"\s*(?:m|متر|م)\s*(?:طول|length|long)"], norm)
        width = _first_number(
            [r"(?:عرض|width|wide)\D{0,12}?" + _NUM,
             _NUM + r"\s*(?:m|متر|م)\s*(?:عرض|width|wide)"], norm)
        if length:
            brief["length_m"] = length[0]
            note("length_m", length[1], length[0])
        if width:
            brief["width_m"] = width[0]
            note("width_m", width[1], width[0])
    area = _first_number(
        [r"(?:مساحه|area)\D{0,12}?" + _NUM,
         _NUM + r"\s*(?:م2|م٢|m2|sqm|متر مربع|square)"], norm)
    if area:
        brief["area_m2"] = area[0]
        note("area_m2", area[1], area[0])
    ceiling = _first_number(
        [r"(?:ارتفاع السقف|ارتفاع|سقف|ceiling height|ceiling|height)\D{0,12}?" + _NUM,
         _NUM + r"\s*(?:m|متر|م)\s*(?:ارتفاع|سقف|ceiling|height)"], norm)
    if ceiling:
        brief["ceiling_height_m"] = ceiling[0]
        note("ceiling_height_m", ceiling[1], ceiling[0])

    # --- space type / target lux ----------------------------------------
    for space_id, keywords in _SPACE_KEYWORDS:
        hit = next((k for k in keywords if k in norm), None)
        if hit:
            brief["space_type"] = space_id
            note("space_type", hit, space_id)
            break
    lux = _first_number(
        [_NUM + r"\s*(?:لوكس|lux|lx)", r"(?:اضاءه|illuminance)\D{0,12}?" + _NUM], norm)
    if lux:
        brief["target_lux"] = lux[0]
        note("target_lux", lux[1], lux[0])

    # --- supply ----------------------------------------------------------
    if re.search(r"(ثلاثي|3\s*فاز|three[ -]?phase|3[ -]?phase|400|380)\b", norm):
        brief["supply_phases"] = 3
        brief["voltage_v"] = 400.0
        note("supply_phases", "three-phase", 3)
    elif re.search(r"(احادي|1\s*فاز|single[ -]?phase|1[ -]?phase|230|220)\b", norm):
        brief["supply_phases"] = 1
        brief["voltage_v"] = 230.0
        note("supply_phases", "single-phase", 1)
    transformer = re.search(
        r"(?:محول|transformer)\D{0,20}?" + _NUM + r"\s*(?:kva|كيلو فولت امبير|كفا)", norm)
    if transformer:
        brief["transformer_kva"] = float(transformer.group(1))
        note("transformer_kva", transformer.group(0), brief["transformer_kva"])
        uk = re.search(r"uk\D{0,6}?" + _NUM, norm)
        if uk:
            brief["transformer_uk_pct"] = float(uk.group(1))
            note("transformer_uk_pct", uk.group(0), brief["transformer_uk_pct"])
    ik = _first_number(
        [r"(?:تيار القصر|تيار قصر|fault current|ik)\D{0,16}?" + _NUM + r"\s*(?:ka|كيلو امبير)",
         _NUM + r"\s*(?:ka|كيلو امبير)\s*(?:قصر|fault)"], norm)
    if ik:
        brief["ik_ka"] = ik[0]
        note("ik_ka", ik[1], ik[0])
    feeder = _first_number(
        [r"(?:طول الكابل الرئيسي|الكابل الرئيسي|feeder|main cable)\D{0,16}?" + _NUM,
         _NUM + r"\s*(?:m|متر|م)\s*(?:كابل رئيسي|feeder)"], norm)
    if feeder:
        brief["feeder_length_m"] = feeder[0]
        note("feeder_length_m", feeder[1], feeder[0])

    # --- detectors -------------------------------------------------------
    if re.search(r"(بدون|لا)\s*(كواشف|حريق|دخان)|no (detectors|fire)", norm):
        brief["include_detectors"] = False
        note("include_detectors", "no detectors", False)
    elif re.search(r"(كاشف|كواشف|حريق|دخان|detector|fire alarm)", norm):
        brief["include_detectors"] = True
        note("include_detectors", "detectors", True)
    if re.search(r"(حراري|heat detector)", norm):
        brief["detector_type"] = "heat"
        note("detector_type", "heat", "heat")

    # --- sockets ---------------------------------------------------------
    socket_count = 0
    for kw in _SOCKET_KEYWORDS:
        m = re.search(_NUM + r"\s*(?:عدد\s*)?" + re.escape(kw), norm)
        if not m:
            m = re.search(re.escape(kw) + r"\D{0,10}?" + _NUM, norm)
        if m:
            socket_count = int(float(m.group(1)))
            note("socket_count", m.group(0), socket_count)
            break
    if socket_count:
        brief["socket_count"] = socket_count

    # --- loads ------------------------------------------------------------
    loads: list[dict[str, Any]] = []
    power_missing = False
    # Segment boundaries: every load/socket keyword position, so one
    # load's power/phases never bleed into the next load's segment.
    boundaries: list[int] = []
    for spec in _LOAD_TYPES:
        for kw in spec["keywords"]:
            pos = norm.find(kw)
            if pos >= 0:
                boundaries.append(pos)
    for kw in _SOCKET_KEYWORDS:
        pos = norm.find(kw)
        if pos >= 0:
            boundaries.append(pos)
    boundaries.sort()

    def _segment(pos: int) -> str:
        end = next((b for b in boundaries if b > pos), min(len(norm), pos + 80))
        return norm[pos:end]

    def _power_in(segment: str) -> float | None:
        hp = re.search(_NUM + r"\s*(?:حصان|hp)", segment)
        if hp:
            return float(hp.group(1)) * _HP_W
        kw_m = re.search(_NUM + r"\s*(?:كيلو واط|كيلووات|kw)\b", segment)
        if kw_m:
            return float(kw_m.group(1)) * 1000.0
        w_m = re.search(_NUM + r"\s*(?:واط|watt|w)\b", segment)
        if w_m:
            return float(w_m.group(1))
        return None

    for spec in _LOAD_TYPES:
        for kw in spec["keywords"]:
            pos = norm.find(kw)
            if pos < 0:
                continue
            qty = 1
            m_qty = re.search(_NUM + r"\s*(?:عدد\s*)?" + re.escape(kw), norm)
            if m_qty:
                qty = max(1, int(float(m_qty.group(1))))
            else:
                # "سخان عدد 2" form — but never a power value ("سخان 2000 واط").
                m_after = re.search(
                    re.escape(kw) + r"\s*عدد\s*" + _NUM, norm)
                if m_after:
                    qty = max(1, int(float(m_after.group(1))))
            segment = _segment(pos)
            unit_w = _power_in(segment)
            if unit_w is None:
                unit_w = _power_in(norm[max(0, pos - 25):pos])
            if unit_w is None and spec.get("default_unit_w"):
                unit_w = float(spec["default_unit_w"])
            if unit_w is None:
                power_missing = True
                note("load_power_missing", kw, spec["key"])
                break
            # A load is 3-phase only when the phase phrase sits between
            # the load keyword and its power value ("موتور ثلاثي 5 كيلو");
            # a trailing supply phrase ("... ثلاثي الفاز") is the supply.
            power_match = re.search(
                _NUM + r"\s*(?:حصان|hp|كيلو واط|كيلووات|kw|واط|watt|w)\b", segment)
            phase_region = segment[:power_match.start()] if power_match else segment[:25]
            phases = 3 if re.search(
                r"(ثلاثي|3\s*فاز|three[ -]?phase)", phase_region) else 1
            loads.append({
                "name": spec["name_en"], "name_ar": spec["name_ar"],
                "quantity": qty, "unit_power_w": round(unit_w, 2),
                "pf": spec["pf"], "demand_factor": spec["demand_factor"],
                "phases": phases, "load_type": spec["key"],
            })
            note("load", kw, f"{qty} x {unit_w:g} W {spec['key']}")
            break
    if loads:
        brief["loads"] = loads

    # --- missing essentials ----------------------------------------------
    missing: list[str] = []
    if "length_m" not in brief and "width_m" not in brief:
        missing.append("dimensions")
    else:
        if "length_m" not in brief:
            missing.append("length_m")
        if "width_m" not in brief:
            missing.append("width_m")
    if "space_type" not in brief and "target_lux" not in brief:
        missing.append("space_type_or_target_lux")
    elif brief.get("space_type") == "apartment" and "target_lux" not in brief:
        missing.append("target_lux")
    if power_missing:
        missing.append("load_power")
    if not loads and not socket_count:
        missing.append("loads")

    questions = {
        "en": [_MISSING_QUESTIONS[m]["en"] for m in missing],
        "ar": [_MISSING_QUESTIONS[m]["ar"] for m in missing],
    }
    complete = not missing
    steps = [
        f"Parsed brief ({lang}): {len(recognized)} recognised item(s), "
        f"{len(loads)} load type(s), {socket_count} socket(s).",
        "Complete: ready for the design pipeline." if complete
        else f"Missing essentials: {', '.join(missing)} — questions returned instead of guesses.",
    ]
    return CalculationResult(
        calculator="ai_parse_brief",
        inputs={"text": text, "language": lang},
        values={
            "brief": brief,
            "language": lang,
            "missing_fields": missing,
            "questions": questions,
            "recognized": recognized,
            "length_m": brief.get("length_m"),
            "width_m": brief.get("width_m"),
            "ceiling_height_m": brief.get("ceiling_height_m"),
            "target_lux": brief.get("target_lux"),
            "socket_count": socket_count,
            "load_count": len(loads),
            "supply_phases": brief.get("supply_phases"),
            "ik_ka": brief.get("ik_ka"),
            "missing_count": len(missing),
            "complete": complete,
        },
        steps=steps,
        assumptions=[
            "Rule-based parsing: numbers are taken from the text only; pf/demand defaults per load type are documented pipeline assumptions the user can override in the structured brief.",
            f"Motor/AC horsepower converts at {_HP_W:g} W/hp — verify against nameplate data.",
            f"Socket connected load uses the Phase 9 guidance default ({DEFAULT_SOCKET_LOAD_W:g} W each) in the pipeline.",
        ],
        warnings=[] if complete else [
            "Brief is incomplete — the design pipeline will ask the returned questions rather than invent the missing values."
        ],
        references=["Phase 10 rule-based AR/EN parser (no LLM in this layer)"],
        clause_refs=clause_refs_for("ai_parse_brief"),
        ok=complete,
    )


# ---------------------------------------------------------------------------
# Design pipeline orchestrator
# ---------------------------------------------------------------------------

# Pipeline guidance defaults (documented assumptions; brief-overridable).
DEFAULT_LIGHTING_PF = 0.95
DEFAULT_SOCKET_PF = 0.9
DEFAULT_SOCKET_DEMAND = 0.5
MAX_LUMINAIRES_PER_CIRCUIT = 12
MAX_SOCKETS_PER_CIRCUIT = 8
DEVICE_DROP_TARGET_M = 1.5     # generic-load drop target height (assumption)


def _result_entry(result_id: str, result: CalculationResult) -> dict[str, Any]:
    entry = result.to_dict()
    entry["result_id"] = result_id
    return entry


def _boq_source(result_id: str, result: CalculationResult) -> dict[str, Any]:
    """Adapt a CalculationResult to the Phase 8 takeoff dict shape."""
    return {
        "calculator": result.calculator,
        "title": f"{result_id} {result.calculator}",
        "inputs": result.inputs,
        "values": result.values,
        "ok": result.ok,
    }


def _validate_brief(raw: Any) -> tuple[dict[str, Any], list[str]]:
    """Validate/normalise a structured brief; return (brief, missing)."""
    if raw is None:
        return {}, ["dimensions", "space_type_or_target_lux", "loads"]
    if not isinstance(raw, dict):
        raise ValidationError("brief", f"must be a dict, got {raw!r}")
    b: dict[str, Any] = {}
    missing: list[str] = []

    space_raw = str(raw.get("space_type") or "").strip().lower()
    b["name"] = str(
        raw.get("name") or raw.get("project_name")
        or (SPACE_TYPES[space_raw]["name_en"] if space_raw in SPACE_TYPES else "AI design"))
    for field in ("length_m", "width_m"):
        if raw.get(field) is not None:
            b[field] = require_positive(f"brief.{field}", raw.get(field))
    if "length_m" not in b and "width_m" not in b:
        missing.append("dimensions")
    elif "length_m" not in b:
        missing.append("length_m")
    elif "width_m" not in b:
        missing.append("width_m")
    b["ceiling_height_m"] = require_positive(
        "brief.ceiling_height_m", raw.get("ceiling_height_m", 3.0))
    b["working_plane_height_m"] = require_non_negative(
        "brief.working_plane_height_m", raw.get("working_plane_height_m", 0.75))
    if b["working_plane_height_m"] >= b["ceiling_height_m"]:
        raise ValidationError(
            "brief.working_plane_height_m", "must be below the ceiling height")

    space = raw.get("space_type")
    if space is not None:
        space = str(space).strip().lower()
        if space not in SPACE_TYPES and space != "apartment":
            raise ValidationError(
                "brief.space_type",
                f"must be one of {', '.join(sorted(SPACE_TYPES))} or 'apartment', got {space!r}")
        b["space_type"] = space
    if raw.get("target_lux") is not None:
        b["target_lux"] = require_positive("brief.target_lux", raw.get("target_lux"))
    if "space_type" not in b and "target_lux" not in b:
        missing.append("space_type_or_target_lux")
    elif b.get("space_type") == "apartment" and "target_lux" not in b:
        missing.append("target_lux")
    if raw.get("u0_target") is not None:
        b["u0_target"] = require_range(
            "brief.u0_target", raw.get("u0_target"), 0, 1, min_inclusive=False)

    b["luminaire_id"] = str(raw.get("luminaire_id") or "led_panel_600x600_36w")
    get_seed_luminaire(b["luminaire_id"])  # raises for unknown ids
    b["maintenance_factor"] = require_pf(
        "brief.maintenance_factor", raw.get("maintenance_factor", 0.8))
    b["reflectance_set"] = str(raw.get("reflectance_set") or "70/50/20")

    b["supply_phases"] = require_phases(
        "brief.supply_phases", raw.get("supply_phases", 3))
    b["voltage_v"] = require_positive(
        "brief.voltage_v",
        raw.get("voltage_v", 400.0 if b["supply_phases"] == 3 else 230.0))
    b["earthing_system"] = require_choice(
        "brief.earthing_system",
        str(raw.get("earthing_system") or "TN").strip().upper(),
        ("TN", "TT", "IT"))
    if raw.get("ik_ka") is not None:
        b["ik_ka"] = require_positive("brief.ik_ka", raw.get("ik_ka"))
    if raw.get("transformer_kva") is not None:
        b["transformer_kva"] = require_positive(
            "brief.transformer_kva", raw.get("transformer_kva"))
        b["transformer_uk_pct"] = require_range(
            "brief.transformer_uk_pct", raw.get("transformer_uk_pct", 4.0),
            0, 30, min_inclusive=False)
    if raw.get("utility_fault_mva") is not None:
        b["utility_fault_mva"] = require_positive(
            "brief.utility_fault_mva", raw.get("utility_fault_mva"))
    b["feeder_length_m"] = require_positive(
        "brief.feeder_length_m", raw.get("feeder_length_m", 20.0))
    b["feeder_min_size_mm2"] = require_positive(
        "brief.feeder_min_size_mm2", raw.get("feeder_min_size_mm2", 4.0))
    b["incoming_spare_factor"] = require_range(
        "brief.incoming_spare_factor", raw.get("incoming_spare_factor", 1.25), 1.0, 2.0)
    b["feeder_material"] = str(raw.get("feeder_material") or "Cu")
    b["feeder_insulation"] = str(raw.get("feeder_insulation") or "PVC")
    b["ambient_temp_c"] = require_range(
        "brief.ambient_temp_c", raw.get("ambient_temp_c", 30.0), -10, 60)
    b["grouped_circuits"] = require_int_at_least(
        "brief.grouped_circuits", raw.get("grouped_circuits", 1), 1)
    b["cable_reference"] = require_choice(
        "brief.cable_reference",
        str(raw.get("cable_reference") or "elsewedy_eg").strip().lower(),
        ("elsewedy_eg", "iec_typical"))
    b["cable_installation"] = require_choice(
        "brief.cable_installation",
        str(raw.get("cable_installation") or "free_air").strip().lower(),
        ("free_air", "ground", "duct"))
    b["vd_limit_pct"] = require_positive(
        "brief.vd_limit_pct", raw.get("vd_limit_pct", 5.0))

    loads: list[dict[str, Any]] = []
    for i, item in enumerate(raw.get("loads") or []):
        prefix = f"brief.loads[{i}]"
        if not isinstance(item, dict):
            raise ValidationError(prefix, "must be a load dict")
        name = str(item.get("name") or "").strip()
        if not name:
            raise ValidationError(f"{prefix}.name", "is required")
        qty = require_int_at_least(f"{prefix}.quantity", item.get("quantity", 1), 1)
        if item.get("unit_power_w") is not None:
            unit_w = require_positive(f"{prefix}.unit_power_w", item.get("unit_power_w"))
        elif item.get("power_kw") is not None:
            unit_w = require_positive(f"{prefix}.power_kw", item.get("power_kw")) * 1000.0 / qty
        else:
            raise ValidationError(
                f"{prefix}.unit_power_w", "unit_power_w (or power_kw) is required")
        phases = require_phases(f"{prefix}.phases", item.get("phases", 1))
        if b["supply_phases"] == 1 and phases == 3:
            raise ValidationError(
                f"{prefix}.phases", "3-phase load on a single-phase supply")
        load: dict[str, Any] = {
            "name": name,
            "name_ar": str(item.get("name_ar") or name),
            "quantity": qty,
            "unit_power_w": unit_w,
            "pf": require_pf(f"{prefix}.pf", item.get("pf", 0.9)),
            "demand_factor": require_range(
                f"{prefix}.demand_factor", item.get("demand_factor", 1.0), 0, 1),
            "phases": phases,
            "circuit_type": require_choice(
                f"{prefix}.circuit_type",
                str(item.get("circuit_type") or "final").strip().lower(),
                ("final", "distribution")),
            "breaker_curve": require_choice(
                f"{prefix}.breaker_curve",
                str(item.get("breaker_curve") or "C").strip().upper(), ("B", "C", "D")),
        }
        if item.get("length_m") is not None:
            load["length_m"] = require_positive(f"{prefix}.length_m", item.get("length_m"))
        if item.get("rcd_ma") is not None:
            load["rcd_ma"] = require_positive(f"{prefix}.rcd_ma", item.get("rcd_ma"))
        loads.append(load)
    b["loads"] = loads
    b["socket_count"] = require_int_at_least(
        "brief.socket_count", raw.get("socket_count", 0), 0)
    if not loads and b["socket_count"] == 0:
        missing.append("loads")

    b["include_detectors"] = bool(raw.get("include_detectors", True))
    b["detector_type"] = require_choice(
        "brief.detector_type",
        str(raw.get("detector_type") or "smoke").strip().lower(), ("smoke", "heat"))
    b["lighting_pf"] = require_pf("brief.lighting_pf", raw.get("lighting_pf", DEFAULT_LIGHTING_PF))
    b["max_luminaires_per_circuit"] = require_int_at_least(
        "brief.max_luminaires_per_circuit",
        raw.get("max_luminaires_per_circuit", MAX_LUMINAIRES_PER_CIRCUIT), 1)
    b["max_sockets_per_circuit"] = require_int_at_least(
        "brief.max_sockets_per_circuit",
        raw.get("max_sockets_per_circuit", MAX_SOCKETS_PER_CIRCUIT), 1)
    b["panel_name"] = str(raw.get("panel_name") or "DB-1")
    b["panel_x"] = require_non_negative("brief.panel_x", raw.get("panel_x", 0.5))
    b["panel_y"] = require_non_negative("brief.panel_y", raw.get("panel_y", 0.5))
    b["waste_pct"] = require_range("brief.waste_pct", raw.get("waste_pct", 10.0), 0, 50)
    b["contingency_pct"] = require_range(
        "brief.contingency_pct", raw.get("contingency_pct", 5.0), 0, 100)
    b["vat_pct"] = require_range("brief.vat_pct", raw.get("vat_pct", 0.0), 0, 100)
    return b, missing


def _chunks(items: list[Any], size: int) -> list[list[Any]]:
    return [items[i:i + size] for i in range(0, len(items), size)]


def _next_size_up(material: str, insulation: str, size: float) -> float | None:
    sizes = available_cable_sizes(material, insulation)
    for candidate in sizes:
        if candidate > size + _EPS:
            return candidate
    return None


def design_package(
    *,
    brief: dict[str, Any] | None = None,
    text: str | None = None,
) -> CalculationResult:
    """Run the full design pipeline for one space.

    Exactly one of ``brief`` (structured dict) / ``text`` (free text,
    parsed first) must be given. When essentials are missing the
    package returns ``ok=False`` with ``missing_fields`` + questions
    and no invented design. Otherwise every headline number in
    ``values`` traces to an entry of ``values["results"]`` (each with
    ``result_id``, calculator inputs/values/steps and clause refs).
    """
    if (brief is None) == (text is None):
        raise ValidationError("brief", "exactly one of brief and text must be given")
    parse_result: CalculationResult | None = None
    if text is not None:
        parse_result = parse_brief_text(text)
        raw_brief = dict(parse_result.values["brief"])
    else:
        raw_brief = brief
    b, missing = _validate_brief(raw_brief)
    lang = detect_language(text) if text else "en"

    if missing:
        questions = {
            "en": [_MISSING_QUESTIONS[m]["en"] for m in missing],
            "ar": [_MISSING_QUESTIONS[m]["ar"] for m in missing],
        }
        return CalculationResult(
            calculator="ai_design_package",
            inputs={"brief": b, "text": text},
            values={
                "complete": False,
                "missing_fields": missing,
                "questions": questions,
                "brief": b,
                "results": [],
                "result_count": 0,
                "missing_count": len(missing),
            },
            steps=[f"Brief incomplete — missing: {', '.join(missing)}. "
                   "Questions returned; no design numbers invented."],
            assumptions=[AI_DISCLAIMER],
            warnings=["Design not produced: essential brief fields are missing."],
            references=["Phase 10 AI Engineer pipeline (engine-only numbers)"],
            clause_refs=clause_refs_for("ai_design_package"),
            ok=False,
        )

    results: list[dict[str, Any]] = []
    steps: list[str] = []
    warnings: list[str] = []
    assumptions: list[str] = [
        AI_DISCLAIMER,
        f"Panel {b['panel_name']} placed at ({b['panel_x']:g}, {b['panel_y']:g}) m; "
        f"lighting circuits group at most {b['max_luminaires_per_circuit']} luminaires, "
        f"socket circuits at most {b['max_sockets_per_circuit']} sockets "
        f"({DEFAULT_SOCKET_LOAD_W:g} W each, pf {DEFAULT_SOCKET_PF:g}, "
        f"demand {DEFAULT_SOCKET_DEMAND:g}) — pipeline grouping assumptions, "
        "editable in the brief.",
        "Generic (non-plan) load circuit lengths are estimated to the room "
        "centre with route-height riser/drop allowances unless the brief "
        "states length_m; lighting/socket lengths come from Drawing "
        "Studio Manhattan routing.",
        "Detectors are assigned to the first lighting circuit on the plan "
        "for routing/validation completeness; the fire loop itself is "
        "designed with the Phase 6 module.",
    ]
    if "ceiling_height_m" not in (raw_brief or {}):
        assumptions.append("Ceiling height not stated — 3.0 m assumed.")
    if "ik_ka" not in b and "transformer_kva" not in b and "utility_fault_mva" not in b:
        assumptions.append(
            f"Fault level not stated — Ik = {DEFAULT_PANEL_IK_KA:g} kA assumed "
            "(Phase 9 panel default); confirm with the supply study.")

    room = {
        "id": "R1", "name": b["name"], "x": 0.0, "y": 0.0,
        "length_m": b["length_m"], "width_m": b["width_m"],
        "ceiling_height_m": b["ceiling_height_m"],
        "working_plane_height_m": b["working_plane_height_m"],
        "use_type": b["space_type"] if b.get("space_type") in SPACE_TYPES else "custom",
    }
    if b.get("target_lux") is not None:
        room["target_lux"] = b["target_lux"]
    if b.get("u0_target") is not None:
        room["u0_target"] = b["u0_target"]
    space_arg = b["space_type"] if b.get("space_type") in SPACE_TYPES else None

    # --- R1 fault level ---------------------------------------------------
    ik_ka: float
    if "transformer_kva" in b or "utility_fault_mva" in b:
        fault_inputs: dict[str, Any] = {
            "voltage_v": b["voltage_v"], "phases": b["supply_phases"],
        }
        if "transformer_kva" in b:
            fault_inputs.update({
                "source_type": "transformer",
                "transformer_kva": b["transformer_kva"],
                "uk_pct": b["transformer_uk_pct"],
            })
        else:
            fault_inputs.update({
                "source_type": "utility",
                "utility_fault_mva": b["utility_fault_mva"],
            })
        fault = fault_level(**fault_inputs)
        results.append(_result_entry("R1_fault_level", fault))
        ik_ka = float(fault.values["ik_ka"])
        steps.append(f"R1 fault_level: Ik = {ik_ka:.3f} kA at the panel.")
    else:
        ik_ka = float(b.get("ik_ka", DEFAULT_PANEL_IK_KA))
        steps.append(f"Fault level: Ik = {ik_ka:g} kA (brief/assumed).")

    # --- R2 lighting layout + R3 detector layout + plan devices -----------
    layout = lighting_layout(
        length_m=b["length_m"], width_m=b["width_m"],
        ceiling_height_m=b["ceiling_height_m"],
        working_plane_height_m=b["working_plane_height_m"],
        luminaire_id=b["luminaire_id"], space_type=space_arg,
        target_lux=b.get("target_lux"), u0_target=b.get("u0_target"),
        maintenance_factor=b["maintenance_factor"],
        reflectance_set=b["reflectance_set"],
    )
    results.append(_result_entry("R2_lighting_layout", layout))
    lv = layout.values
    luminaire = get_seed_luminaire(b["luminaire_id"])
    n_lum = int(lv["n_installed"])
    steps.append(
        f"R2 lighting_layout: {n_lum} x {b['luminaire_id']} -> "
        f"Eavg {lv['e_avg_lux']:.1f} lx, U0 {lv['u0']:.3f}, "
        f"{lv['total_power_w']:g} W.")

    suggest = drawing_suggest_layout(
        room=room, luminaire_id=b["luminaire_id"],
        target_lux=b.get("target_lux"), space_type=space_arg,
        include_detectors=b["include_detectors"],
        detector_type=b["detector_type"],
        maintenance_factor=b["maintenance_factor"],
        reflectance_set=b["reflectance_set"],
    )
    results.append(_result_entry("R3_plan_devices", suggest))
    devices = [dict(d) for d in suggest.values["devices"]]
    lum_devices = [d for d in devices if d["kind"] == "luminaire"]
    det_devices = [d for d in devices if d["kind"] == "detector"]

    detector_result: CalculationResult | None = None
    if b["include_detectors"]:
        detector_result = detector_layout(
            length_m=b["length_m"], width_m=b["width_m"],
            ceiling_height_m=b["ceiling_height_m"],
            detector_type=b["detector_type"])
        results.append(_result_entry("R4_detector_layout", detector_result))
        steps.append(
            f"R4 detector_layout: {int(detector_result.values['n_detectors'])} "
            f"{b['detector_type']} detector(s).")

    # --- circuits ---------------------------------------------------------
    route_h = b["ceiling_height_m"] - TRUNKING_DROP_M
    centre = (b["length_m"] / 2.0, b["width_m"] / 2.0)

    def _estimate_length(target: tuple[float, float]) -> float:
        manhattan = abs(target[0] - b["panel_x"]) + abs(target[1] - b["panel_y"])
        vertical = abs(route_h - DEFAULT_PANEL_HEIGHT_M) + abs(route_h - DEVICE_DROP_TARGET_M)
        return round(manhattan + vertical, 3)

    circuit_specs: list[dict[str, Any]] = []  # panel-design circuit dicts
    plan_circuits: list[dict[str, Any]] = []
    device_circuit: dict[str, str] = {}

    def _add_circuit(name: str, load_kw: float, pf: float, phases: int,
                     length_m: float, circuit_type: str = "final",
                     breaker_curve: str = "C", rcd_ma: float | None = None,
                     demand_factor: float = 1.0,
                     breaker_in_a: float | None = None) -> str:
        cid = f"C{len(circuit_specs) + 1}"
        spec: dict[str, Any] = {
            "name": name, "load_kw": load_kw, "pf": pf, "phases": phases,
            "length_m": length_m, "demand_factor": demand_factor,
            "circuit_type": circuit_type, "breaker_curve": breaker_curve,
            "ambient_temp_c": b["ambient_temp_c"],
            "grouped_circuits": b["grouped_circuits"],
            "vd_limit_pct": b["vd_limit_pct"],
        }
        if rcd_ma is not None:
            spec["rcd_ma"] = rcd_ma
        if breaker_in_a is not None:
            spec["breaker_in_a"] = breaker_in_a
        circuit_specs.append(spec)
        plan_circuits.append({
            "id": cid, "panel_id": "P1", "name": name,
            "breaker_in_a": 16.0, "breaker_curve": breaker_curve,
            "phases": phases, "pf": pf,
            "voltage_v": b["voltage_v"] if phases == 3 else 230.0,
        })
        return cid

    lighting_groups = _chunks(lum_devices, b["max_luminaires_per_circuit"])
    for gi, group in enumerate(lighting_groups, start=1):
        farthest = max(group, key=lambda d: abs(d["x"] - b["panel_x"]) + abs(d["y"] - b["panel_y"]))
        cid = _add_circuit(
            f"Lighting R1-{gi}", len(group) * float(luminaire.watts) / 1000.0,
            b["lighting_pf"], 1, _estimate_length((farthest["x"], farthest["y"])),
            breaker_in_a=10.0)
        for d in group:
            device_circuit[d["id"]] = cid
    if det_devices and lighting_groups:
        for d in det_devices:
            device_circuit[d["id"]] = "C1"

    socket_devices: list[dict[str, Any]] = []
    for i in range(b["socket_count"]):
        x = snap_to_grid(b["length_m"] * (i + 1) / (b["socket_count"] + 1), 0.25)
        socket_devices.append({
            "id": f"S{i + 1}", "kind": "socket", "room_id": "R1",
            "x": round(x, 3), "y": 0.3,
        })
    for gi, group in enumerate(_chunks(socket_devices, b["max_sockets_per_circuit"]), start=1):
        farthest = max(group, key=lambda d: abs(d["x"] - b["panel_x"]) + abs(d["y"] - b["panel_y"]))
        cid = _add_circuit(
            f"Sockets R1-{gi}", len(group) * DEFAULT_SOCKET_LOAD_W / 1000.0,
            DEFAULT_SOCKET_PF, 1, _estimate_length((farthest["x"], farthest["y"])),
            rcd_ma=30.0, demand_factor=DEFAULT_SOCKET_DEMAND, breaker_in_a=16.0)
        for d in group:
            device_circuit[d["id"]] = cid
    devices.extend(socket_devices)

    for gi in range(len(lighting_groups)):
        devices.append({
            "id": f"SW{gi + 1}", "kind": "switch", "room_id": "R1",
            "x": 0.3, "y": round(1.0 + 0.3 * gi, 3),
        })
        device_circuit[f"SW{gi + 1}"] = f"C{gi + 1}"

    def _expanded_units(load: dict[str, Any]) -> list[tuple[str, float, int]]:
        """(circuit name, load kW, schedule qty) per circuit for a load.

        Loads of 1 kW+ per unit get one circuit per unit (phase
        balancing + good practice); smaller loads aggregate into one
        circuit whose schedule item keeps the full quantity.
        """
        if load["quantity"] > 1 and load["unit_power_w"] >= 1000.0:
            return [(f"{load['name']} {i + 1}", load["unit_power_w"] / 1000.0, 1)
                    for i in range(load["quantity"])]
        return [(load["name"],
                 load["quantity"] * load["unit_power_w"] / 1000.0,
                 load["quantity"])]

    for load in b["loads"]:
        length = load.get("length_m") or _estimate_length(centre)
        for circuit_name, load_kw, _qty in _expanded_units(load):
            _add_circuit(
                circuit_name, load_kw,
                load["pf"], load["phases"], length,
                circuit_type=load["circuit_type"],
                breaker_curve=load["breaker_curve"],
                rcd_ma=load.get("rcd_ma"), demand_factor=load["demand_factor"])

    # --- R5 load schedule ---------------------------------------------------
    schedule_items: list[dict[str, Any]] = [{
        "name": "Lighting", "quantity": n_lum,
        "unit_power_w": float(luminaire.watts), "pf": b["lighting_pf"],
        "demand_factor": 1.0, "phases": 1,
    }]
    if b["socket_count"]:
        schedule_items.append({
            "name": "Sockets", "quantity": b["socket_count"],
            "unit_power_w": DEFAULT_SOCKET_LOAD_W, "pf": DEFAULT_SOCKET_PF,
            "demand_factor": DEFAULT_SOCKET_DEMAND, "phases": 1,
        })
    for load in b["loads"]:
        for unit_name, _kw, unit_qty in _expanded_units(load):
            schedule_items.append({
                "name": unit_name, "quantity": unit_qty,
                "unit_power_w": load["unit_power_w"], "pf": load["pf"],
                "demand_factor": load["demand_factor"], "phases": load["phases"],
            })
    schedule = load_schedule(
        schedule_items,
        voltage_v=b["voltage_v"] if b["supply_phases"] == 3 else b["voltage_v"] * math.sqrt(3),
    )
    results.append(_result_entry("R5_load_schedule", schedule))
    sv = schedule.values
    steps.append(
        f"R5 load_schedule: demand {sv['demand_kw']:.3f} kW / "
        f"{sv['demand_kva']:.3f} kVA, {sv['demand_current_a']:.2f} A.")

    # --- panel pass 1 (estimated lengths) -----------------------------------
    panel_dict = {
        "name": b["panel_name"], "phases": b["supply_phases"],
        "voltage_v": b["voltage_v"], "earthing_system": b["earthing_system"],
        "ambient_temp_c": b["ambient_temp_c"],
        "grouped_circuits": b["grouped_circuits"],
        "incoming_spare_factor": b["incoming_spare_factor"],
    }
    assumptions.append(
        f"Incoming device sized with spare factor {b['incoming_spare_factor']:g} "
        f"on the demand current; feeder minimum size "
        f"{b['feeder_min_size_mm2']:g} mm² (pipeline practice rules, "
        "brief-overridable).")
    panel_pass1 = design_panel(panel=panel_dict, circuits=circuit_specs, ik_ka=ik_ka)
    pass1_circuits = {c["name"]: c for c in panel_pass1.values["circuits"]}

    # --- plan + routing -------------------------------------------------------
    for pc in plan_circuits:
        outcome = pass1_circuits[pc["name"]]
        if outcome.get("breaker_in_a"):
            pc["breaker_in_a"] = float(outcome["breaker_in_a"])
        if outcome.get("cable_size_mm2"):
            pc["cable_size_mm2"] = float(outcome["cable_size_mm2"])
            pc["pe_size_mm2"] = float(outcome.get("pe_size_mm2") or outcome["cable_size_mm2"])
    for d in devices:
        d["circuit_id"] = device_circuit.get(d["id"])
    plan = {
        "name": f"{b['name']} plan",
        "rooms": [room],
        "panels": [{
            "id": "P1", "name": b["panel_name"], "x": b["panel_x"], "y": b["panel_y"],
            "mounting_height_m": DEFAULT_PANEL_HEIGHT_M, "ik_ka": ik_ka,
            "phases": b["supply_phases"],
        }],
        "circuits": plan_circuits,
        "devices": devices,
    }
    route = drawing_route_cables(plan=plan, waste_pct=b["waste_pct"])
    results.append(_result_entry("R6_plan_routing", route))
    routed_lengths = {
        c["circuit_name"]: float(c["length_m"])
        for c in route.values["circuits"] if float(c["length_m"]) > 0
    }
    steps.append(
        f"R6 drawing_route: {route.values['total_length_m']:.2f} m routed "
        f"over {int(route.values['circuit_count'])} circuit(s).")

    # --- Elsewedy cable sizing per circuit (routed lengths) -------------------
    cable_results: list[CalculationResult] = []
    final_sizes: dict[str, float] = {}
    assumptions.append(
        "Elsewedy circuit sizing (R7) covers ampacity + voltage drop; "
        "short-circuit thermal withstand and disconnection are verified "
        "by the R8 panel design on its far-end-fault basis (Phase 4), "
        "so the source-fault adiabatic check is not double-applied here.")
    for idx, spec in enumerate(circuit_specs):
        outcome = pass1_circuits[spec["name"]]
        length = routed_lengths.get(spec["name"], spec["length_m"])
        cable = size_cable(
            design_current_a=float(outcome["ib_a"]), phases=spec["phases"],
            voltage_v=b["voltage_v"] if spec["phases"] == 3 else 230.0,
            pf=spec["pf"], length_m=length,
            ambient_temp_c=b["ambient_temp_c"],
            grouped_circuits=b["grouped_circuits"],
            voltage_drop_limit_pct=b["vd_limit_pct"],
            reference=b["cable_reference"], installation=b["cable_installation"],
        )
        cable_results.append(cable)
        results.append(_result_entry(f"R7.{idx + 1}_cable_{spec['name']}", cable))
        elsewedy_size = cable.values.get("selected_size_mm2")
        panel_size = outcome.get("cable_size_mm2")
        candidates = [s for s in (elsewedy_size, panel_size) if s]
        if candidates:
            final_sizes[spec["name"]] = float(max(candidates))
        steps.append(
            f"R7.{idx + 1} size_cable ({spec['name']}): "
            f"{elsewedy_size:g} mm² ({b['cable_reference']}) vs panel "
            f"{panel_size:g} mm² -> {final_sizes.get(spec['name'], 0):g} mm²."
            if candidates else
            f"R7.{idx + 1} size_cable ({spec['name']}): no size selected — see warnings.")

    # --- final panel design (routed lengths + final sizes) ---------------------
    # Apply the panel engine's own phase-balance suggestion (R8 pass 1).
    balance_changes = (
        (panel_pass1.values.get("balance_suggestion") or {}).get("changes") or {})
    if balance_changes:
        steps.append(
            f"Phase-balance suggestion from panel pass 1 applied: {balance_changes}.")
    final_specs: list[dict[str, Any]] = []
    for spec in circuit_specs:
        final = dict(spec)
        final["length_m"] = routed_lengths.get(spec["name"], spec["length_m"])
        if spec["name"] in final_sizes:
            final["cable_size_mm2"] = final_sizes[spec["name"]]
            final["pe_size_mm2"] = final_sizes[spec["name"]]
        if spec["name"] in balance_changes and spec["phases"] == 1:
            final["phase"] = balance_changes[spec["name"]]
            final["fixed_phase"] = True
        final_specs.append(final)
    panel = design_panel(panel=panel_dict, circuits=final_specs, ik_ka=ik_ka)
    # Upsize loop: if a fixed size fails panel checks, step up and re-verify.
    for _ in range(3):
        failed = [c for c in panel.values["circuits"] if not c["ok"]]
        if not failed:
            break
        changed = False
        for outcome in failed:
            current = final_sizes.get(outcome["name"])
            if current is None:
                continue
            nxt = _next_size_up("Cu", "PVC", current)
            if nxt is not None:
                final_sizes[outcome["name"]] = nxt
                changed = True
        if not changed:
            break
        for spec in final_specs:
            if spec["name"] in final_sizes:
                spec["cable_size_mm2"] = final_sizes[spec["name"]]
                spec["pe_size_mm2"] = final_sizes[spec["name"]]
        panel = design_panel(panel=panel_dict, circuits=final_specs, ik_ka=ik_ka)
        steps.append("Panel re-verified after cable upsize for failed circuit(s).")
    results.append(_result_entry("R8_panel_design", panel))
    pv = panel.values
    steps.append(
        f"R8 panel_design: incoming {pv['incoming_in_a']} A, demand "
        f"{pv['demand_current_a']:.2f} A, circuits "
        f"{int(pv['circuits_passed'])}/{len(pv['circuits'])} passed.")

    # Sync plan circuits with the final panel outcome, then validate.
    final_outcomes = {c["name"]: c for c in pv["circuits"]}
    for pc in plan_circuits:
        outcome = final_outcomes[pc["name"]]
        if outcome.get("breaker_in_a"):
            pc["breaker_in_a"] = float(outcome["breaker_in_a"])
        if outcome.get("cable_size_mm2"):
            pc["cable_size_mm2"] = float(outcome["cable_size_mm2"])
            pc["pe_size_mm2"] = float(outcome.get("pe_size_mm2") or outcome["cable_size_mm2"])
    validate = drawing_validate_plan(
        plan=plan, maintenance_factor=b["maintenance_factor"],
        reflectance_set=b["reflectance_set"])
    results.append(_result_entry("R9_plan_validation", validate))
    vv = validate.values
    steps.append(
        f"R9 drawing_validate: {int(vv['error_count'])} error(s), "
        f"{int(vv['warning_count'])} warning(s).")

    # --- feeder cable -----------------------------------------------------------
    assumptions.append(
        "Feeder cable (R10) is sized on ampacity + voltage drop at the "
        "panel demand current; its short-circuit thermal withstand "
        "must be verified against the upstream protective device's "
        "let-through I²t data (not in the brief), while device "
        "breaking capacities are verified in R8.")
    feeder_current = float(pv["incoming_in_a"] or pv["demand_current_a"])
    feeder_pf = float(sv["demand_kw"] / sv["demand_kva"]) if sv["demand_kva"] else 1.0
    feeder = size_cable(
        design_current_a=feeder_current,
        phases=b["supply_phases"], voltage_v=b["voltage_v"],
        pf=feeder_pf,
        material=b["feeder_material"], insulation=b["feeder_insulation"],
        length_m=b["feeder_length_m"], ambient_temp_c=b["ambient_temp_c"],
        grouped_circuits=1, voltage_drop_limit_pct=b["vd_limit_pct"],
        reference=b["cable_reference"], installation=b["cable_installation"],
    )
    feeder_size_calc = feeder.values.get("selected_size_mm2")
    if feeder_size_calc is not None and feeder_size_calc < b["feeder_min_size_mm2"]:
        vd_check = voltage_drop(
            current_a=feeder_current, length_m=b["feeder_length_m"],
            size_mm2=b["feeder_min_size_mm2"], material=b["feeder_material"],
            phases=b["supply_phases"], voltage_v=b["voltage_v"], pf=feeder_pf,
            insulation=b["feeder_insulation"], limit_pct=b["vd_limit_pct"])
        feeder.values["selected_size_mm2"] = b["feeder_min_size_mm2"]
        feeder.values["voltage_drop_v"] = vd_check.values["drop_v"]
        feeder.values["voltage_drop_pct"] = vd_check.values["drop_pct"]
        feeder.values["min_size_applied_mm2"] = b["feeder_min_size_mm2"]
        feeder.steps.append(
            f"Feeder minimum size rule: {feeder_size_calc:g} mm² raised to "
            f"{b['feeder_min_size_mm2']:g} mm²; voltage drop at the raised "
            f"size = {vd_check.values['drop_pct']:.3f} % (voltage_drop calculator).")
        feeder.ok = bool(feeder.ok and vd_check.ok)
    results.append(_result_entry("R10_feeder_cable", feeder))
    steps.append(
        f"R10 size_cable (feeder): {feeder.values.get('selected_size_mm2')} mm² "
        f"for incoming {feeder_current:g} A over {b['feeder_length_m']:g} m.")

    # --- BOQ ----------------------------------------------------------------------
    boq_sources = [
        _boq_source("R8", panel),
        _boq_source("R2", layout),
        _boq_source("R6", route),
        _boq_source("R10", feeder),
    ]
    if detector_result is not None:
        boq_sources.append(_boq_source("R4", detector_result))
    takeoff = quantity_takeoff(calculations=boq_sources, waste_pct=b["waste_pct"])
    results.append(_result_entry("R11_quantity_takeoff", takeoff))
    priced = price_boq(
        items=takeoff.values["items"],
        contingency_pct=b["contingency_pct"], vat_pct=b["vat_pct"])
    results.append(_result_entry("R12_boq_pricing", priced))
    schedule_result = cable_schedule(
        calculations=[_boq_source("R8", panel), _boq_source("R6", route)],
        waste_pct=b["waste_pct"])
    results.append(_result_entry("R13_cable_schedule", schedule_result))
    steps.append(
        f"R11–R13 BOQ: {int(takeoff.values['item_count'])} item(s), grand total "
        f"{priced.values['grand_total_egp']:,.2f} EGP (seed estimates).")

    # --- fixes from validation issues ----------------------------------------------
    fixes: list[dict[str, Any]] = []
    fix_texts = {
        "detector_coverage": ("Add a detector near the uncovered worst point, then re-validate.",
                              "زوّد كاشف قرب أبعد نقطة غير مغطاة وأعد التحقق."),
        "detector_area": ("Add detectors so the area per detector meets the guidance band.",
                          "زوّد كواشف عشان المساحة لكل كاشف تبقى ضمن الحد الإرشادي."),
        "detector_spacing": ("Reduce detector spacing to the guidance limit.",
                             "قلّل المسافة بين الكواشف لحد الإرشاد."),
        "lux_below_target": ("Add luminaires or choose a higher-output luminaire, then re-run the layout.",
                             "زوّد كشافات أو اختر كشاف أعلى خرجًا وأعد التوزيع."),
        "circuit_overload": ("Split the circuit or increase its breaker/cable after re-checking protection.",
                             "قسّم الدايرة أو كبّر القاطع والكابل بعد إعادة فحص الحماية."),
        "panel_check_failed": ("Open the panel result (R8) for the failing circuit checks and apply its warnings.",
                               "افتح نتيجة اللوحة (R8) لفحوصات الدايرة الفاشلة وطبّق تحذيراتها."),
        "device_no_circuit": ("Assign every device to a circuit before routing.",
                              "خصّص كل جهاز لدايرة قبل التوجيه."),
    }
    for issue in vv.get("issues") or []:
        code = str(issue.get("code") or "")
        if code in fix_texts:
            fixes.append({
                "code": code, "severity": issue.get("severity"),
                "message": issue.get("message"),
                "fix_en": fix_texts[code][0], "fix_ar": fix_texts[code][1],
                "source_result_id": "R9_plan_validation",
            })

    for entry in results:
        for warning in entry["warnings"]:
            warnings.append(f"[{entry['result_id']}] {warning}")

    feeder_size = feeder.values.get("selected_size_mm2") or 0.0
    summary_en = (
        f"Design for {b['name']} ({b['length_m']:g} x {b['width_m']:g} m): "
        f"{n_lum} luminaires at {lv['e_avg_lux']:.1f} lx average (R2), "
        f"demand {sv['demand_kw']:.2f} kW (R5), panel demand current "
        f"{pv['demand_current_a']:.1f} A, panel {b['panel_name']} incoming "
        f"{pv['incoming_in_a']} A with "
        f"{int(pv['circuits_passed'])}/{len(pv['circuits'])} circuits passing (R8), "
        f"feeder {feeder_size:g} mm² (R10), "
        f"{route.values['total_length_m']:.1f} m routed cable (R6), "
        f"BOQ {priced.values['grand_total_egp']:,.2f} EGP seed estimate (R12). "
        f"Plan validation: {int(vv['error_count'])} error(s) (R9)."
    )
    summary_ar = (
        f"تصميم {b['name']} ({b['length_m']:g} × {b['width_m']:g} م): "
        f"{n_lum} كشاف بمتوسط {lv['e_avg_lux']:.1f} لوكس (R2)، "
        f"حمل {sv['demand_kw']:.2f} كيلو واط (R5)، تيار طلب اللوحة "
        f"{pv['demand_current_a']:.1f} أمبير، لوحة {b['panel_name']} قاطع رئيسي "
        f"{pv['incoming_in_a']} أمبير و"
        f"{int(pv['circuits_passed'])}/{len(pv['circuits'])} دايرة ناجحة (R8)، "
        f"كابل رئيسي {feeder_size:g} مم² (R10)، "
        f"{route.values['total_length_m']:.1f} م كابلات موجّهة (R6)، "
        f"مقايسة {priced.values['grand_total_egp']:,.2f} جنيه تقديري (R12). "
        f"تحقق المخطط: {int(vv['error_count'])} خطأ (R9)."
    )
    follow_ups = {
        "en": [
            "What is the incomer size?",
            "Which circuits failed checks?",
            "What is the BOQ total?",
            "Show the cable schedule.",
        ],
        "ar": [
            "القاطع الرئيسي كام أمبير؟",
            "إيه الدواير اللي فشلت في الفحوصات؟",
            "إجمالي المقايسة كام؟",
            "وريني جدول الكابلات.",
        ],
    }
    package_ok = bool(panel.ok and validate.ok and feeder.ok and layout.ok)
    values: dict[str, Any] = {
        "complete": True,
        "brief": b,
        "results": results,
        "result_count": len(results),
        "plan": plan,
        "boq_items": priced.values["items"],
        "cable_schedule": schedule_result.values.get("cables") or [],
        "fixes": fixes,
        "summary_en": summary_en,
        "summary_ar": summary_ar,
        "follow_up_questions": follow_ups,
        "language": lang,
        "ik_ka": ik_ka,
        "luminaire_count": n_lum,
        "detector_count": len(det_devices),
        "e_avg_lux": lv["e_avg_lux"],
        "u0": lv["u0"],
        "circuit_count": len(pv["circuits"]),
        "circuits_passed": int(pv["circuits_passed"]),
        "circuits_failed": int(pv["circuits_failed"]),
        "demand_kw": sv["demand_kw"],
        "demand_kva": sv["demand_kva"],
        "schedule_demand_current_a": sv["demand_current_a"],
        "demand_current_a": pv["demand_current_a"],
        "incoming_in_a": pv["incoming_in_a"],
        "feeder_size_mm2": feeder_size,
        "total_routed_length_m": route.values["total_length_m"],
        "plan_error_count": int(vv["error_count"]),
        "plan_warning_count": int(vv["warning_count"]),
        "boq_item_count": int(takeoff.values["item_count"]),
        "boq_grand_total_egp": priced.values["grand_total_egp"],
    }
    if parse_result is not None:
        values["parse"] = parse_result.to_dict()
    return CalculationResult(
        calculator="ai_design_package",
        inputs={"brief": b, "text": text},
        values=values,
        steps=steps,
        assumptions=assumptions,
        warnings=warnings,
        references=[
            "Phase 10 pipeline over Phases 1–9 calculators; every number traces to a result_id in values.results",
            "Elsewedy Power Cables Catalogue (PDF 2024) — approved Egyptian reference (Mohamed, 2026-12-04) for cable sizing",
        ],
        clause_refs=clause_refs_for("ai_design_package"),
        ok=package_ok,
    )


# ---------------------------------------------------------------------------
# Codes Library Q&A
# ---------------------------------------------------------------------------

_SYNONYMS: dict[str, tuple[str, ...]] = {
    "cable": ("كابل", "conductor"), "كابل": ("cable", "conductor"),
    "breaker": ("قاطع", "mcb"), "قاطع": ("breaker", "mcb"),
    "rcd": ("تسرب", "residual"), "تسرب": ("rcd", "residual"),
    "lux": ("لوكس", "اضاءه"), "لوكس": ("lux", "illuminance"),
    "اضاءه": ("lighting", "illuminance", "lux"),
    "lighting": ("اضاءه", "illuminance"),
    "detector": ("كاشف", "smoke"), "كاشف": ("detector", "smoke"),
    "earthing": ("تاريض", "ارضي"), "earth": ("تاريض", "earthing"),
    "تاريض": ("earthing", "earth"), "ارضي": ("earthing", "earth"),
    "panel": ("لوحه", "distribution"), "لوحه": ("panel", "distribution"),
    "transformer": ("محول",), "محول": ("transformer",),
    "generator": ("مولد",), "مولد": ("generator",),
    "battery": ("بطاريه",), "بطاريه": ("battery",),
    "fire": ("حريق", "detector"), "حريق": ("fire", "detector"),
    "camera": ("كاميرا", "cctv"), "كاميرا": ("camera", "cctv"),
    "voltage": ("جهد",), "جهد": ("voltage",),
    "drop": ("هبوط", "voltage"), "هبوط": ("drop", "voltage"),
    "disconnection": ("فصل",), "فصل": ("disconnection",),
    "insulation": ("عزل",), "عزل": ("insulation",),
    "socket": ("بريزه", "outlet"), "بريزه": ("socket", "outlet"),
    "busbar": ("بار", "قضيب"), "بار": ("busbar",),
    "selectivity": ("انتقائيه",), "انتقائيه": ("selectivity",),
    "short": ("قصر", "fault"), "قصر": ("short", "circuit", "fault"),
    "fault": ("قصر", "عطل"), "عطل": ("fault",),
    "ups": ("بطاريه", "battery"),
    "pf": ("معامل", "قدره"), "قدره": ("power", "factor"),
    "emergency": ("طوارئ",), "طوارئ": ("emergency",),
    "test": ("اختبار", "testing"), "اختبار": ("test", "testing"),
    "loop": ("حلقه", "impedance"), "حلقه": ("loop", "impedance"),
    "impedance": ("معاوقه", "zs"), "معاوقه": ("impedance", "zs"),
    "sounder": ("سارينه", "alarm"), "سارينه": ("sounder", "alarm"),
    "motor": ("موتور", "محرك"), "موتور": ("motor",),
    "protection": ("حمايه",), "حمايه": ("protection",),
    "current": ("تيار",), "تيار": ("current",),
    "size": ("مقاس", "sizing"), "مقاس": ("size", "sizing"),
    "ampacity": ("تحمل", "تيار"), "تحمل": ("ampacity", "current"),
}


_SYNONYMS_NORM: dict[str, tuple[str, ...]] = {
    normalize_ai_text(key): tuple(normalize_ai_text(s) for s in values)
    for key, values in _SYNONYMS.items()
}


def _expanded_query(question: str) -> str:
    tokens = _tokens(question)
    expanded: list[str] = []
    for token in tokens:
        if token not in expanded:
            expanded.append(token)
        for synonym in _SYNONYMS_NORM.get(token, ()):
            if synonym not in expanded:
                expanded.append(synonym)
    return " ".join(expanded)


def codes_qa(*, question: str, limit: int = 5) -> CalculationResult:
    """Answer a question from Codes Library summaries only, with citations.

    Uses the Phase 2 keyword search with AR/EN synonym expansion.
    Every answer line cites the standard code + clause ref_label and
    quotes the library's own (originally written) summary — no
    external or invented code text.
    """
    if not isinstance(question, str) or not question.strip():
        raise ValidationError("question", "must be a non-empty question")
    limit = require_int_at_least("limit", limit, 1)
    from knowledge_core import load_dataset, search as codes_search

    dataset = load_dataset()
    expanded = _expanded_query(question)
    hits = codes_search(dataset, expanded, limit=max(limit * 3, limit))
    answers: list[dict[str, Any]] = []
    for hit in hits:
        if hit.kind != "clause" or hit.clause is None:
            continue
        clause = hit.clause
        standard = hit.standard
        answers.append({
            "clause_id": clause.id,
            "standard_id": clause.standard_id,
            "standard_code": standard.code if standard else clause.standard_id,
            "ref_label": clause.ref_label,
            "section": clause.section,
            "title_en": clause.title_en,
            "title_ar": clause.title_ar,
            "topic": clause.topic,
            "summary_en": clause.summary_en,
            "summary_ar": clause.summary_ar,
            "applicability_en": clause.applicability_en,
            "applicability_ar": clause.applicability_ar,
            "verification_status": clause.verification_status.value,
            "calculator_ids": list(clause.calculator_ids),
            "score": hit.score,
            "citation": f"{clause.ref_label} ({standard.code if standard else clause.standard_id})",
        })
        if len(answers) >= limit:
            break

    if answers:
        lines_en = ["From the Codes Library:"]
        lines_ar = ["من مكتبة الأكواد:"]
        for a in answers:
            lines_en.append(
                f"- {a['citation']} — {a['title_en']}: {a['summary_en']} "
                f"[verification: {a['verification_status']}]")
            lines_ar.append(
                f"- {a['citation']} — {a['title_ar']}: {a['summary_ar']} "
                f"[حالة التحقق: {a['verification_status']}]")
        answer_en = "\n".join(lines_en)
        answer_ar = "\n".join(lines_ar)
        warnings: list[str] = []
        if any(a["verification_status"] != "verified" for a in answers):
            warnings.append(
                "Library summaries are metadata-level guidance flagged for "
                "licensed verification — confirm against the licensed "
                "standard/code edition before professional use.")
    else:
        answer_en = (
            "No Codes Library entry matches this question. Try keywords "
            "such as: cable sizing, breaker, RCD, voltage drop, detector, "
            "earthing, disconnection.")
        answer_ar = (
            "مفيش بند في مكتبة الأكواد مطابق للسؤال ده. جرّب كلمات زي: "
            "مقاس كابل، قاطع، تسرب، هبوط جهد، كاشف، تأريض، فصل.")
        warnings = ["No library match — the assistant does not invent code text."]

    return CalculationResult(
        calculator="ai_codes_qa",
        inputs={"question": question, "expanded_query": expanded, "limit": limit},
        values={
            "answers": answers,
            "language": detect_language(question),
            "answer_en": answer_en,
            "answer_ar": answer_ar,
            "answer_count": len(answers),
            "top_score": answers[0]["score"] if answers else 0,
            "citations": [a["citation"] for a in answers],
        },
        steps=[
            f"Synonym-expanded query: {expanded}",
            f"{len(answers)} cited clause answer(s) assembled from library summaries only.",
        ],
        assumptions=[
            "Answers quote the Codes Library's originally written summaries; "
            "no licensed code text is reproduced.",
        ],
        warnings=warnings,
        references=["Electro Engineer Codes Library (knowledge_core seed dataset)"],
        clause_refs=[{
            "clause_id": a["clause_id"], "standard_id": a["standard_id"],
            "ref_label": a["ref_label"], "topic": a["topic"],
        } for a in answers],
        ok=bool(answers),
    )


# ---------------------------------------------------------------------------
# Project Q&A (deterministic lookups over stored results)
# ---------------------------------------------------------------------------

_CALC_ALIASES = {
    "cable_sizing": "size_cable", "lighting": "lumen_method",
    "transformer_sizing": "size_transformer",
    "generator_sizing": "size_generator", "ups_sizing": "size_ups",
    "earthing": "earthing_resistance", "fire_loop": "fire_loop_design",
    "fire_battery": "fire_alarm_battery", "access_control": "access_control_budget",
}


def _project_calculations(project: Any) -> list[dict[str, Any]]:
    """Normalise backend/mobile/package project shapes to calc dicts."""
    if not isinstance(project, dict):
        raise ValidationError("project", "must be a project dict")
    calcs: list[dict[str, Any]] = []
    raw_list = project.get("calculations")
    if isinstance(raw_list, list):
        for entry in raw_list:
            if not isinstance(entry, dict):
                continue
            result = entry.get("result") if isinstance(entry.get("result"), dict) else entry
            calcs.append({
                "title": str(entry.get("title") or result.get("calculator") or "calculation"),
                "result": result,
            })
    results_list = project.get("results")
    if isinstance(results_list, list):
        for entry in results_list:
            if isinstance(entry, dict) and entry.get("calculator"):
                calcs.append({
                    "title": str(entry.get("result_id") or entry.get("calculator")),
                    "result": entry,
                })
    if not calcs:
        raise ValidationError(
            "project.calculations", "project carries no stored calculations")
    return calcs


def _calc_id(calc: dict[str, Any]) -> str:
    raw = str(calc["result"].get("calculator") or "")
    return _CALC_ALIASES.get(raw, raw)


def _calc_get(calc: dict[str, Any], key: str) -> Any:
    result = calc["result"]
    values = result.get("values") or {}
    if isinstance(values, dict) and values.get(key) is not None:
        return values.get(key)
    details = result.get("details") or {}
    if isinstance(details, dict):
        return details.get(key)
    return None


def _calc_circuits(calc: dict[str, Any]) -> list[dict[str, Any]]:
    circuits = _calc_get(calc, "circuits")
    return [c for c in circuits if isinstance(c, dict)] if isinstance(circuits, list) else []


def _calc_clause_refs(calc: dict[str, Any]) -> list[dict[str, Any]]:
    refs = calc["result"].get("clause_refs") or calc["result"].get("clauseRefs") or []
    out = []
    for ref in refs:
        if isinstance(ref, dict):
            out.append({
                "clause_id": ref.get("clause_id") or ref.get("clauseId") or "",
                "standard_id": ref.get("standard_id") or ref.get("standardId") or "",
                "ref_label": ref.get("ref_label") or ref.get("refLabel") or "",
                "topic": ref.get("topic") or "",
            })
    return out


def _latest(calcs: list[dict[str, Any]], calculator: str) -> dict[str, Any] | None:
    matches = [c for c in calcs if _calc_id(c) == calculator]
    return matches[-1] if matches else None


def _fmt_num(value: Any) -> str:
    if value is None:
        return "—"
    if isinstance(value, bool):
        return "yes" if value else "no"
    if isinstance(value, float):
        return f"{value:g}" if abs(value) < 10000 else f"{value:,.2f}"
    return str(value)


_PROJECT_INTENTS: list[tuple[str, tuple[str, ...]]] = [
    ("incomer", ("incomer", "incoming", "main breaker", "رئيسي", "الدخول", "دخول")),
    ("failed_circuits", ("failed", "failing", "fail", "فشل", "فاشل", "مشاكل", "فحوصات", "اخطاء", "errors")),
    ("cable_schedule", ("cable schedule", "جدول الكابلات", "جدول كابلات")),
    ("cable_size", ("cable", "كابل", "كابلات", "مقاس", "why", "ليه", "لماذا")),
    ("boq_total", ("boq", "cost", "price", "مقايسه", "تكلفه", "سعر", "اجمالي", "total")),
    ("demand", ("demand", "load", "current", "حمل", "تيار", "طلب")),
    ("lighting", ("lighting", "lux", "luminaire", "اضاءه", "كشاف", "لوكس", "كشافات")),
    ("transformer", ("transformer", "محول")),
    ("generator", ("generator", "مولد")),
    ("ups", ("ups", "بطاريه")),
    ("pf", ("power factor", "pf", "معامل القدره", "قدره")),
    ("earthing", ("earthing", "earth", "تاريض", "ارضي")),
    ("summary", ("summary", "overview", "ملخص", "نظره", "مشروع", "project")),
]


def _project_intent(question: str) -> str:
    norm = normalize_ai_text(question)
    for intent, keywords in _PROJECT_INTENTS:
        if any(normalize_ai_text(k) in norm for k in keywords):
            return intent
    return "unknown"


def project_qa(*, question: str, project: dict[str, Any]) -> CalculationResult:
    """Answer a question about a saved project from its stored results.

    Deterministic lookups only: every number in the answer is copied
    from a stored calculation value (or a count of stored items) and
    the source calculation + its clause refs are reported.
    """
    if not isinstance(question, str) or not question.strip():
        raise ValidationError("question", "must be a non-empty question")
    calcs = _project_calculations(project)
    intent = _project_intent(question)
    lang = detect_language(question)
    sources: list[dict[str, Any]] = []
    answer_en = ""
    answer_ar = ""
    found = True
    extra: dict[str, Any] = {}

    def source(calc: dict[str, Any], used: dict[str, Any]) -> None:
        sources.append({
            "title": calc["title"], "calculator": _calc_id(calc),
            "values_used": used, "clause_refs": _calc_clause_refs(calc),
        })

    panel = _latest(calcs, "panel_design")

    if intent == "incomer" and panel is not None:
        incoming = _calc_get(panel, "incoming_in_a")
        demand_a = _calc_get(panel, "demand_current_a")
        device = _calc_get(panel, "incoming_device_type")
        used = {"incoming_in_a": incoming, "demand_current_a": demand_a,
                "incoming_device_type": device}
        source(panel, used)
        answer_en = (f"The incomer is {_fmt_num(incoming)} A"
                     f"{f' ({device})' if device else ''} for a demand current of "
                     f"{_fmt_num(demand_a)} A (source: {panel['title']}).")
        answer_ar = (f"القاطع الرئيسي {_fmt_num(incoming)} أمبير"
                     f"{f' ({device})' if device else ''} لتيار طلب "
                     f"{_fmt_num(demand_a)} أمبير (المصدر: {panel['title']}).")
        extra["incoming_in_a"] = incoming
    elif intent == "failed_circuits":
        failed: list[dict[str, Any]] = []
        if panel is not None:
            for circuit in _calc_circuits(panel):
                if circuit.get("ok") is False:
                    failed.append(circuit)
            source(panel, {"circuits_failed": _calc_get(panel, "circuits_failed"),
                           "circuits_passed": _calc_get(panel, "circuits_passed")})
        failed_calcs = [c for c in calcs if c["result"].get("ok") is False]
        extra["failed_circuit_count"] = len(failed)
        extra["failed_calculation_count"] = len(failed_calcs)
        if failed:
            names_en = "; ".join(
                f"{c.get('name')}: Ib {_fmt_num(c.get('ib_a'))} A, "
                f"{c.get('breaker_curve')}{_fmt_num(c.get('breaker_in_a'))}, "
                f"cable {_fmt_num(c.get('cable_size_mm2'))} mm², "
                f"VD {_fmt_num(c.get('vd_pct'))}%"
                for c in failed)
            answer_en = f"{len(failed)} circuit(s) failed checks: {names_en} (source: {panel['title']})."
            answer_ar = f"{len(failed)} دايرة فشلت في الفحوصات: {names_en} (المصدر: {panel['title']})."
        elif panel is not None:
            answer_en = (f"No circuits failed: {_fmt_num(_calc_get(panel, 'circuits_passed'))} "
                         f"circuit(s) passed all checks (source: {panel['title']}).")
            answer_ar = (f"مفيش دواير فاشلة: {_fmt_num(_calc_get(panel, 'circuits_passed'))} "
                         f"دايرة عدّت كل الفحوصات (المصدر: {panel['title']}).")
        else:
            found = False
    elif intent == "cable_schedule":
        sched = _latest(calcs, "cable_schedule")
        if sched is not None:
            cables = _calc_get(sched, "cables") or []
            total = _calc_get(sched, "total_length_m")
            source(sched, {"cable_count": len(cables), "total_length_m": total})
            lines = "; ".join(
                f"{c.get('from')} -> {c.get('to')}: {_fmt_num(c.get('size_mm2'))} mm², "
                f"{_fmt_num(c.get('length_with_waste_m') or c.get('length_m'))} m"
                for c in cables[:12] if isinstance(c, dict))
            answer_en = f"Cable schedule ({len(cables)} cable(s), total {_fmt_num(total)} m): {lines}."
            answer_ar = f"جدول الكابلات ({len(cables)} كابل، الإجمالي {_fmt_num(total)} م): {lines}."
            extra["cable_count"] = len(cables)
        else:
            found = False
    elif intent == "cable_size" and panel is not None:
        circuits = _calc_circuits(panel)
        norm_q = normalize_ai_text(question)
        matched = [c for c in circuits
                   if any(tok in norm_q for tok in _tokens(str(c.get("name") or "")) if len(tok) > 2)]
        chosen = matched or circuits
        used = {}
        lines = []
        for c in chosen:
            used[str(c.get("name"))] = {
                "cable_size_mm2": c.get("cable_size_mm2"), "ib_a": c.get("ib_a"),
                "breaker_in_a": c.get("breaker_in_a"), "iz_a": c.get("iz_a"),
                "vd_pct": c.get("vd_pct"),
            }
            lines.append(
                f"{c.get('name')}: {_fmt_num(c.get('cable_size_mm2'))} mm² "
                f"(Ib {_fmt_num(c.get('ib_a'))} A, In {_fmt_num(c.get('breaker_in_a'))} A, "
                f"Iz {_fmt_num(c.get('iz_a'))} A, VD {_fmt_num(c.get('vd_pct'))}%)")
        source(panel, used)
        joined = "; ".join(lines)
        answer_en = (f"Cable sizes from the panel design (Ib ≤ In ≤ Iz, VD and "
                     f"protection checks in {panel['title']}): {joined}.")
        answer_ar = (f"مقاسات الكابلات من تصميم اللوحة (Ib ≤ In ≤ Iz وفحوصات "
                     f"هبوط الجهد والحماية في {panel['title']}): {joined}.")
        extra["circuit_count"] = len(chosen)
    elif intent == "boq_total":
        priced = _latest(calcs, "boq_pricing")
        if priced is not None:
            total = _calc_get(priced, "grand_total_egp")
            subtotal = _calc_get(priced, "subtotal_egp")
            source(priced, {"grand_total_egp": total, "subtotal_egp": subtotal})
            answer_en = (f"BOQ grand total is {_fmt_num(total)} EGP "
                         f"(subtotal {_fmt_num(subtotal)} EGP, seed-rate estimate; "
                         f"source: {priced['title']}).")
            answer_ar = (f"إجمالي المقايسة {_fmt_num(total)} جنيه "
                         f"(قبل الإضافات {_fmt_num(subtotal)} جنيه، تقدير بأسعار "
                         f"مبدئية؛ المصدر: {priced['title']}).")
            extra["boq_grand_total_egp"] = total
        else:
            found = False
    elif intent == "demand":
        sched = _latest(calcs, "load_schedule") or panel
        if sched is not None:
            used = {
                "demand_kw": _calc_get(sched, "demand_kw"),
                "demand_kva": _calc_get(sched, "demand_kva"),
                "demand_current_a": _calc_get(sched, "demand_current_a"),
            }
            source(sched, used)
            answer_en = (f"Demand load: {_fmt_num(used['demand_kw'])} kW / "
                         f"{_fmt_num(used['demand_kva'])} kVA / "
                         f"{_fmt_num(used['demand_current_a'])} A (source: {sched['title']}).")
            answer_ar = (f"حمل الطلب: {_fmt_num(used['demand_kw'])} كيلو واط / "
                         f"{_fmt_num(used['demand_kva'])} كيلو فولت أمبير / "
                         f"{_fmt_num(used['demand_current_a'])} أمبير (المصدر: {sched['title']}).")
            extra.update({k: v for k, v in used.items() if v is not None})
        else:
            found = False
    elif intent == "lighting":
        light = (_latest(calcs, "lighting_layout") or _latest(calcs, "lumen_method")
                 or _latest(calcs, "drawing_suggest_layout"))
        if light is not None:
            count = (_calc_get(light, "n_installed") or _calc_get(light, "luminaire_count"))
            eavg = _calc_get(light, "e_avg_lux") or _calc_get(light, "achieved_lux")
            used = {"luminaire_count": count, "e_avg_lux": eavg,
                    "total_power_w": _calc_get(light, "total_power_w")}
            source(light, used)
            answer_en = (f"Lighting: {_fmt_num(count)} luminaire(s), average "
                         f"{_fmt_num(eavg)} lx, {_fmt_num(used['total_power_w'])} W "
                         f"(source: {light['title']}).")
            answer_ar = (f"الإضاءة: {_fmt_num(count)} كشاف، متوسط "
                         f"{_fmt_num(eavg)} لوكس، {_fmt_num(used['total_power_w'])} واط "
                         f"(المصدر: {light['title']}).")
            extra.update({k: v for k, v in used.items() if v is not None})
        else:
            found = False
    elif intent in ("transformer", "generator", "ups", "pf", "earthing"):
        calc_id = {"transformer": "size_transformer", "generator": "size_generator",
                   "ups": "size_ups", "pf": "pf_correction",
                   "earthing": "earthing_resistance"}[intent]
        calc = _latest(calcs, calc_id)
        if calc is not None:
            headline_keys = {
                "size_transformer": ("selected_kva", "loading_pct"),
                "size_generator": ("selected_kva", "voltage_dip_pct"),
                "size_ups": ("selected_kva", "total_blocks"),
                "pf_correction": ("bank_kvar", "steps_count", "pf_after"),
                "earthing_resistance": ("resistance_ohm", "required_rods"),
            }[calc_id]
            used = {k: _calc_get(calc, k) for k in headline_keys}
            source(calc, used)
            detail = ", ".join(f"{k} = {_fmt_num(v)}" for k, v in used.items())
            answer_en = f"{calc['title']}: {detail}."
            answer_ar = f"{calc['title']}: {detail}."
            extra.update({k: v for k, v in used.items() if v is not None})
        else:
            found = False
    elif intent == "summary":
        by_calc: dict[str, int] = {}
        for c in calcs:
            by_calc[_calc_id(c)] = by_calc.get(_calc_id(c), 0) + 1
        failed_n = sum(1 for c in calcs if c["result"].get("ok") is False)
        listing = ", ".join(f"{k} x{v}" for k, v in sorted(by_calc.items()))
        answer_en = (f"The project stores {len(calcs)} calculation(s) ({listing}); "
                     f"{failed_n} with failed checks.")
        answer_ar = (f"المشروع فيه {len(calcs)} حساب محفوظ ({listing})؛ "
                     f"{failed_n} منها فيها فحوصات فاشلة.")
        extra["calculation_count"] = len(calcs)
        extra["failed_calculation_count"] = failed_n
        for c in calcs:
            source(c, {})
    else:
        found = False

    if not found or not answer_en:
        found = False
        available = ", ".join(sorted({_calc_id(c) for c in calcs}))
        answer_en = (f"I could not answer that from the stored project results. "
                     f"Available calculations: {available}. Ask about the incomer, "
                     "failed circuits, cable sizes, demand load, lighting or the BOQ total.")
        answer_ar = (f"مش قادر أجاوب على ده من نتائج المشروع المحفوظة. "
                     f"الحسابات المتاحة: {available}. اسأل عن القاطع الرئيسي، "
                     "الدواير الفاشلة، مقاسات الكابلات، الحمل، الإضاءة أو إجمالي المقايسة.")
        warnings = ["No stored result answers this question — nothing was invented."]
    else:
        warnings = []

    return CalculationResult(
        calculator="ai_project_qa",
        inputs={"question": question, "intent": intent, "language": lang},
        values={
            "intent": intent,
            "answer_en": answer_en,
            "answer_ar": answer_ar,
            "answer": answer_ar if lang == "ar" else answer_en,
            "sources": sources,
            "found": found,
            "source_count": len(sources),
            **extra,
        },
        steps=[f"Intent: {intent}; answered from {len(sources)} stored calculation(s)."],
        assumptions=["Answers copy stored result values only; counts are counts of stored items."],
        warnings=warnings,
        references=["Stored Electro Engineer project calculations (Phases 1–9 results)"],
        clause_refs=[ref for s in sources for ref in s["clause_refs"]],
        ok=found,
    )


# ---------------------------------------------------------------------------
# Number guard (LLM post-check)
# ---------------------------------------------------------------------------

_NUMBER_RE = re.compile(r"-?\d+(?:\.\d+)?")


# String fields whose embedded numbers count as tool-output numbers
# (worked steps, summaries, answers, messages). Identifiers and
# citations (result ids, clause labels, dates) are excluded so their
# incidental digits cannot legitimise invented engineering values.
_GUARD_STRING_KEYS = {
    "steps", "summary_en", "summary_ar", "answer_en", "answer_ar",
    "answer", "message", "warnings", "assumptions", "summary",
}


def _collect_allowed_numbers(node: Any, out: list[float], key: str = "") -> None:
    if isinstance(node, bool):
        return
    if isinstance(node, (int, float)):
        out.append(float(node))
    elif isinstance(node, str):
        if key in _GUARD_STRING_KEYS:
            for m in _NUMBER_RE.finditer(_fold_digits(node)):
                try:
                    out.append(float(m.group(0)))
                except ValueError:
                    pass
    elif isinstance(node, dict):
        for child_key, value in node.items():
            _collect_allowed_numbers(value, out, str(child_key))
    elif isinstance(node, (list, tuple)):
        out.append(float(len(node)))
        for value in node:
            _collect_allowed_numbers(value, out, key)


def _number_allowed(value: float, decimals: int, allowed: list[float]) -> bool:
    tol = 0.5 * (10 ** -decimals) + 1e-9
    return any(abs(value - candidate) <= tol for candidate in allowed)


def guard_llm_answer(text: str, tool_outputs: Any) -> dict[str, Any]:
    """Strip/flag LLM sentences whose numbers are absent from tool outputs.

    Allowed numbers are every numeric value inside ``tool_outputs``,
    every number appearing in its strings (steps carry the worked
    numbers), and every list length (counts). A number in ``text``
    is allowed when it matches an allowed value within rounding
    tolerance for its displayed decimals (or 0.1% relative).
    """
    allowed: list[float] = []
    _collect_allowed_numbers(tool_outputs, allowed)
    sentences = [s for s in re.split(r"(?<=[.!؟?])\s+|\n+", text or "") if s.strip()]
    kept: list[str] = []
    disallowed: list[float] = []
    checked = 0
    stripped = 0
    for sentence in sentences:
        bad = False
        for m in _NUMBER_RE.finditer(_fold_digits(sentence)):
            raw = m.group(0)
            checked += 1
            value = float(raw)
            decimals = len(raw.split(".")[1]) if "." in raw else 0
            if not _number_allowed(value, decimals, allowed):
                disallowed.append(value)
                bad = True
        if bad:
            stripped += 1
        else:
            kept.append(sentence.strip())
    cleaned = " ".join(kept).strip()
    return {
        "ok": stripped == 0,
        "checked_numbers": checked,
        "disallowed_numbers": disallowed,
        "stripped_sentences": stripped,
        "cleaned_text": cleaned,
        "usable": bool(cleaned),
    }


def guard_numbers(*, text: str, tool_outputs: Any = None) -> CalculationResult:
    """Calculator wrapper around :func:`guard_llm_answer` (parity vector)."""
    report = guard_llm_answer(text, tool_outputs)
    return CalculationResult(
        calculator="ai_number_guard",
        inputs={"text": text},
        values={
            "checked_numbers": report["checked_numbers"],
            "disallowed_count": len(report["disallowed_numbers"]),
            "disallowed_numbers": report["disallowed_numbers"],
            "stripped_sentences": report["stripped_sentences"],
            "cleaned_text": report["cleaned_text"],
            "usable": report["usable"],
        },
        steps=[
            f"Checked {report['checked_numbers']} number(s); "
            f"{len(report['disallowed_numbers'])} disallowed; "
            f"{report['stripped_sentences']} sentence(s) stripped."
        ],
        assumptions=[
            "Allowed numbers = tool-output values, numbers inside tool "
            "strings, and list lengths; matching allows display rounding."
        ],
        warnings=[] if report["ok"] else [
            "LLM text contained numbers absent from tool outputs — offending sentences were stripped."],
        references=["Phase 10 number guard: LLM output may only rephrase tool results"],
        clause_refs=clause_refs_for("ai_number_guard"),
        # ok means every number was allowed; `usable` separately says a
        # cleaned text remains after stripping.
        ok=report["ok"],
    )


# ---------------------------------------------------------------------------
# Deterministic chat routing (backend LLM wraps this)
# ---------------------------------------------------------------------------

_DESIGN_HINTS = ("صمم", "تصميم", "design", "احسب", "عايز", "محتاج", "اريد", "أريد")


def ai_answer(
    *,
    question: str,
    project: dict[str, Any] | None = None,
) -> CalculationResult:
    """Route a chat question to the deterministic tools.

    Project questions (when a project is supplied) go to
    :func:`project_qa`; brief-like text goes to :func:`design_package`;
    everything else goes to :func:`codes_qa`. The returned result
    embeds the tool result so the backend LLM layer can rephrase it
    under the number guard.
    """
    if not isinstance(question, str) or not question.strip():
        raise ValidationError("question", "must be a non-empty question")
    lang = detect_language(question)
    tool: CalculationResult
    intent: str
    if project is not None and _project_intent(question) != "unknown":
        tool = project_qa(question=question, project=project)
        intent = f"project:{tool.values['intent']}"
        answer_en = tool.values["answer_en"]
        answer_ar = tool.values["answer_ar"]
    else:
        parsed = parse_brief_text(question)
        brief_like = bool(
            parsed.values["brief"].get("length_m") is not None
            or parsed.values["load_count"]
            or parsed.values["socket_count"]
            or any(h in normalize_ai_text(question) for h in _DESIGN_HINTS)
            and parsed.values["brief"].get("space_type") is not None
        )
        if brief_like:
            tool = design_package(text=question)
            intent = "design"
            if tool.values.get("complete"):
                answer_en = tool.values["summary_en"]
                answer_ar = tool.values["summary_ar"]
            else:
                answer_en = "I need a bit more before designing:\n- " + "\n- ".join(
                    tool.values["questions"]["en"])
                answer_ar = "محتاج شوية تفاصيل قبل التصميم:\n- " + "\n- ".join(
                    tool.values["questions"]["ar"])
        else:
            tool = codes_qa(question=question)
            intent = "codes"
            answer_en = tool.values["answer_en"]
            answer_ar = tool.values["answer_ar"]
    return CalculationResult(
        calculator="ai_answer",
        inputs={"question": question, "language": lang,
                "has_project": project is not None},
        values={
            "intent": intent,
            "language": lang,
            "answer": answer_ar if lang == "ar" else answer_en,
            "answer_en": answer_en,
            "answer_ar": answer_ar,
            "tool_calculator": tool.calculator,
            "tool": tool.to_dict(),
            "follow_up_questions": tool.values.get("follow_up_questions") or {
                "en": ["Design an office 6x4 with 2 AC units and 6 sockets.",
                       "What does the code say about RCD protection?",
                       "Which circuits failed checks?"],
                "ar": ["صمم مكتب 6×4 فيه 2 تكييف و6 برايز.",
                       "الكود بيقول إيه عن حماية التسرب؟",
                       "إيه الدواير اللي فشلت في الفحوصات؟"],
            },
        },
        steps=[f"Routed to {tool.calculator} (intent {intent})."],
        assumptions=["Deterministic routing; numbers come from the tool result only."],
        warnings=list(tool.warnings),
        references=["Phase 10 AI Engineer (engine-grounded assistant)"],
        clause_refs=list(tool.clause_refs),
        ok=tool.ok,
    )
