/// AI Engineer (Phase 10): design assistant strictly over the engine.
///
/// Dart mirror of calculation_engine/ai_engineer.py. Hard rule: no
/// free-form engineering numbers — every number reported here is
/// produced by an existing Electro Engineer calculator (Phases 1–9)
/// or copied from a stored calculation result / Codes Library entry,
/// and carries the result_id of the calculator run that produced it
/// plus that run's clause references.
///
/// Layers (all deterministic and offline; the optional LLM lives in
/// the backend and may only rephrase tool outputs — see
/// [guardLlmAnswer]):
/// 1. [parseBriefText] — rule-based AR/EN brief parser.
/// 2. [designPackage] — pipeline orchestrator returning one
///    auditable design package (fault → lighting → detectors →
///    schedule → panel → Elsewedy cables → routing/validation → BOQ).
/// 3. [codesQa] — Codes Library Q&A with citations.
/// 4. [aiProjectQa] — deterministic Q&A over stored project results.
/// 5. [guardLlmAnswer] / [guardNumbers] — number guard for LLM text.
library;

import "dart:math";

import "../codes/codes_search.dart";
import "../codes/standard_models.dart";
import "../lighting/lighting_design.dart";
import "../lighting/luminaire_models.dart";
import "../lighting/luminaire_seed.dart";
import "../projects/project_models.dart";
import "boq.dart";
import "cable_sizing.dart";
import "calc_result.dart";
import "clause_links.dart";
import "constants.dart";
import "drawing.dart";
import "fire_elv.dart";
import "load_schedule.dart";
import "panel_design.dart";
import "voltage_drop.dart";

const String aiDisclaimer =
    "AI Engineer proposals are design assistance assembled exclusively "
    "from Electro Engineer calculator results (each number traces to a "
    "result_id and its clause references) — they are not an approved "
    "design. Verify inputs, guidance values and licensed-code "
    "compliance before construction or ordering; Mohamed's sign-off "
    "gate (docs/TABLE_VERIFICATION.md) is unchanged.";

// ---------------------------------------------------------------------------
// Text normalisation (mirrors knowledge_core.textnorm + digit folding)
// ---------------------------------------------------------------------------

String foldDigits(String text) {
  final out = StringBuffer();
  for (final rune in text.runes) {
    if (rune >= 0x660 && rune <= 0x669) {
      out.writeCharCode(0x30 + rune - 0x660); // Arabic-Indic
    } else if (rune >= 0x6F0 && rune <= 0x6F9) {
      out.writeCharCode(0x30 + rune - 0x6F0); // Eastern Arabic
    } else if (rune == 0x66B) {
      out.write("."); // Arabic decimal separator
    } else if (rune == 0x66C) {
      // Arabic thousands separator: dropped
    } else {
      out.writeCharCode(rune);
    }
  }
  return out.toString();
}

/// Digit-folded, search-normalised text (same rules both engines).
String normalizeAiText(String text) => normalizeText(foldDigits(text));

/// 'ar' when Arabic letters dominate, else 'en'.
String detectLanguage(String text) {
  var arabic = 0;
  var latin = 0;
  for (final rune in text.runes) {
    if (rune >= 0x600 && rune <= 0x6FF) {
      arabic++;
    } else if ((rune >= 0x41 && rune <= 0x5A) ||
        (rune >= 0x61 && rune <= 0x7A)) {
      latin++;
    }
  }
  return arabic > latin ? "ar" : "en";
}

/// Python `%g` formatting (6 significant digits, trimmed).
String fmtG(double v) {
  if (v == 0) return "0";
  var s = v.toStringAsPrecision(6);
  if (s.contains("e")) {
    final parts = s.split("e");
    var mantissa = parts[0];
    if (mantissa.contains(".")) {
      mantissa = mantissa.replaceAll(RegExp(r"0+$"), "").replaceAll(RegExp(r"\.$"), "");
    }
    return "${mantissa}e${parts[1]}";
  }
  if (s.contains(".")) {
    s = s.replaceAll(RegExp(r"0+$"), "").replaceAll(RegExp(r"\.$"), "");
  }
  return s;
}

/// Thousands-grouped 2-decimal formatting (Python `{:,.2f}`).
String fmtMoney(double v) {
  final fixed = v.abs().toStringAsFixed(2);
  final dot = fixed.indexOf(".");
  final intPart = dot < 0 ? fixed : fixed.substring(0, dot);
  final frac = dot < 0 ? "" : fixed.substring(dot);
  final buf = StringBuffer();
  for (var i = 0; i < intPart.length; i++) {
    if (i > 0 && (intPart.length - i) % 3 == 0) buf.write(",");
    buf.write(intPart[i]);
  }
  return "${v < 0 ? "-" : ""}$buf$frac";
}

double _round2(double x) => (x * 100).round() / 100;
double _round3(double x) => (x * 1000).round() / 1000;

// ---------------------------------------------------------------------------
// Brief parser (rule-based AR/EN)
// ---------------------------------------------------------------------------

const List<(String, List<String>)> _spaceKeywords = [
  ("lecture_hall", ["قاعه محاضرات", "قاعة محاضرات", "lecture hall", "lecture"]),
  ("office", ["مكتب", "مكاتب", "office"]),
  ("classroom", ["فصل دراسي", "فصل", "قاعه درس", "classroom", "class room"]),
  ("corridor", ["ممر", "كوريدور", "corridor", "hallway"]),
  ("stairs", ["سلالم", "سلم", "درج", "stairs", "staircase"]),
  ("warehouse", ["مخزن", "مستودع", "warehouse", "store room", "storeroom"]),
  ("retail", ["محل", "منطقه بيع", "تجاري", "retail", "shop", "store"]),
  ("workshop", ["ورشه", "workshop"]),
  ("parking_indoor", ["جراج", "موقف سيارات", "parking", "garage"]),
  ("hospital_ward", ["عنبر", "مستشفي", "hospital", "ward"]),
  ("apartment", ["شقه", "سكني", "apartment", "flat", "residential"]),
];

class _LoadType {
  final String key;
  final List<String> keywords;
  final String nameEn;
  final String nameAr;
  final double pf;
  final double demandFactor;
  final double? defaultUnitW;
  const _LoadType(this.key, this.keywords, this.nameEn, this.nameAr, this.pf,
      this.demandFactor,
      [this.defaultUnitW]);
}

const List<_LoadType> _loadTypes = [
  _LoadType("ac", ["تكييف", "مكيف", "air conditioner", "air conditioning", "ac unit", "split"],
      "Air conditioner", "تكييف", 0.85, 0.9),
  _LoadType("heater", ["سخان", "heater", "water heater"], "Heater", "سخان", 1.0, 1.0),
  _LoadType("motor", ["موتور", "محرك", "motor"], "Motor", "موتور", 0.85, 0.8),
  _LoadType("pump", ["طلمبه", "مضخه", "pump"], "Pump", "طلمبة", 0.85, 0.8),
  _LoadType("fridge", ["ثلاجه", "تلاجه", "fridge", "refrigerator"],
      "Refrigerator", "ثلاجة", 0.8, 0.8),
  _LoadType("washer", ["غساله", "washing machine", "washer"],
      "Washing machine", "غسالة", 0.8, 0.7),
  _LoadType("oven", ["فرن", "بوتاجاز", "oven", "cooker"], "Oven/cooker", "فرن", 1.0, 0.8),
  _LoadType("computer", ["كمبيوتر", "حاسب", "computer", "pc", "workstation"],
      "Computer", "كمبيوتر", 0.9, 0.8, 300),
  _LoadType("printer", ["طابعه", "printer"], "Printer", "طابعة", 0.9, 0.5, 500),
  _LoadType("tv", ["تلفزيون", "شاشه", "tv", "television"], "TV/screen", "شاشة", 0.9, 0.8, 150),
];

const List<String> _socketKeywords = [
  "بريزه", "بريزات", "برايز", "مقبس", "مقابس", "فيشه", "فيش", "socket", "outlet",
];

const double _hpW = 746.0; // 1 hp = 746 W (documented conversion)

const Map<String, Map<String, String>> _missingQuestions = {
  "length_m": {"en": "What is the room length (m)?", "ar": "طول الغرفة كام متر؟"},
  "width_m": {"en": "What is the room width (m)?", "ar": "عرض الغرفة كام متر؟"},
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
};

const String _num = r"(\d+(?:\.\d+)?)";

// Python's unicode \b after Arabic words has no Dart equivalent
// (Dart \b is ASCII-only); this lookahead is the faithful substitute.
const String _bnd = r"(?![A-Za-z0-9_؀-ۿ])";

(double, String)? _firstNumber(List<String> patterns, String text) {
  for (final pattern in patterns) {
    final m = RegExp(pattern).firstMatch(text);
    if (m != null) return (double.parse(m.group(1)!), m.group(0)!);
  }
  return null;
}

/// Parse a free-text design brief (AR/EN) into a structured brief.
///
/// Calculator ``ai_parse_brief``: details["brief"] holds the
/// recognised fields, details["missing_fields"] the essentials still
/// needed (with AR/EN questions), details["recognized"] the matched
/// phrases. ``ok`` is true only when the brief is complete enough
/// to design.
CalcResult parseBriefText(String text) {
  if (text.trim().isEmpty) {
    throw const CalcValidationException(
        "text", "err_required", "must be a non-empty brief text");
  }
  final norm = normalizeAiText(text);
  final lang = detectLanguage(text);
  final brief = <String, dynamic>{};
  final recognized = <Map<String, dynamic>>[];

  void note(String field, String matched, dynamic value) {
    recognized.add({"field": field, "matched": matched, "value": value});
  }

  // --- dimensions -----------------------------------------------------
  final dims = RegExp("$_num\\s*(?:m|متر|م)?\\s*(?:x|×|\\*|في|by)\\s*$_num")
      .firstMatch(norm);
  if (dims != null) {
    brief["length_m"] = double.parse(dims.group(1)!);
    brief["width_m"] = double.parse(dims.group(2)!);
    note("dimensions", dims.group(0)!, [brief["length_m"], brief["width_m"]]);
  } else {
    final length = _firstNumber([
      "(?:طول|length|long)\\D{0,12}?$_num",
      "$_num\\s*(?:m|متر|م)\\s*(?:طول|length|long)",
    ], norm);
    final width = _firstNumber([
      "(?:عرض|width|wide)\\D{0,12}?$_num",
      "$_num\\s*(?:m|متر|م)\\s*(?:عرض|width|wide)",
    ], norm);
    if (length != null) {
      brief["length_m"] = length.$1;
      note("length_m", length.$2, length.$1);
    }
    if (width != null) {
      brief["width_m"] = width.$1;
      note("width_m", width.$2, width.$1);
    }
  }
  final area = _firstNumber([
    "(?:مساحه|area)\\D{0,12}?$_num",
    "$_num\\s*(?:م2|م٢|m2|sqm|متر مربع|square)",
  ], norm);
  if (area != null) {
    brief["area_m2"] = area.$1;
    note("area_m2", area.$2, area.$1);
  }
  final ceiling = _firstNumber([
    "(?:ارتفاع السقف|ارتفاع|سقف|ceiling height|ceiling|height)\\D{0,12}?$_num",
    "$_num\\s*(?:m|متر|م)\\s*(?:ارتفاع|سقف|ceiling|height)",
  ], norm);
  if (ceiling != null) {
    brief["ceiling_height_m"] = ceiling.$1;
    note("ceiling_height_m", ceiling.$2, ceiling.$1);
  }

  // --- space type / target lux ----------------------------------------
  for (final (spaceId, keywords) in _spaceKeywords) {
    String? hit;
    for (final k in keywords) {
      if (norm.contains(k)) {
        hit = k;
        break;
      }
    }
    if (hit != null) {
      brief["space_type"] = spaceId;
      note("space_type", hit, spaceId);
      break;
    }
  }
  final lux = _firstNumber([
    "$_num\\s*(?:لوكس|lux|lx)",
    "(?:اضاءه|illuminance)\\D{0,12}?$_num",
  ], norm);
  if (lux != null) {
    brief["target_lux"] = lux.$1;
    note("target_lux", lux.$2, lux.$1);
  }

  // --- supply ----------------------------------------------------------
  if (RegExp("(?:ثلاثي|3\\s*فاز|three[ -]?phase|3[ -]?phase|400|380)$_bnd")
      .hasMatch(norm)) {
    brief["supply_phases"] = 3;
    brief["voltage_v"] = 400.0;
    note("supply_phases", "three-phase", 3);
  } else if (RegExp("(?:احادي|1\\s*فاز|single[ -]?phase|1[ -]?phase|230|220)$_bnd")
      .hasMatch(norm)) {
    brief["supply_phases"] = 1;
    brief["voltage_v"] = 230.0;
    note("supply_phases", "single-phase", 1);
  }
  final transformer = RegExp(
          "(?:محول|transformer)\\D{0,20}?$_num\\s*(?:kva|كيلو فولت امبير|كفا)")
      .firstMatch(norm);
  if (transformer != null) {
    brief["transformer_kva"] = double.parse(transformer.group(1)!);
    note("transformer_kva", transformer.group(0)!, brief["transformer_kva"]);
    final uk = RegExp("uk\\D{0,6}?$_num").firstMatch(norm);
    if (uk != null) {
      brief["transformer_uk_pct"] = double.parse(uk.group(1)!);
      note("transformer_uk_pct", uk.group(0)!, brief["transformer_uk_pct"]);
    }
  }
  final ik = _firstNumber([
    "(?:تيار القصر|تيار قصر|fault current|ik)\\D{0,16}?$_num\\s*(?:ka|كيلو امبير)",
    "$_num\\s*(?:ka|كيلو امبير)\\s*(?:قصر|fault)",
  ], norm);
  if (ik != null) {
    brief["ik_ka"] = ik.$1;
    note("ik_ka", ik.$2, ik.$1);
  }
  final feeder = _firstNumber([
    "(?:طول الكابل الرئيسي|الكابل الرئيسي|feeder|main cable)\\D{0,16}?$_num",
    "$_num\\s*(?:m|متر|م)\\s*(?:كابل رئيسي|feeder)",
  ], norm);
  if (feeder != null) {
    brief["feeder_length_m"] = feeder.$1;
    note("feeder_length_m", feeder.$2, feeder.$1);
  }

  // --- detectors -------------------------------------------------------
  if (RegExp(r"(?:بدون|لا)\s*(?:كواشف|حريق|دخان)|no (?:detectors|fire)")
      .hasMatch(norm)) {
    brief["include_detectors"] = false;
    note("include_detectors", "no detectors", false);
  } else if (RegExp(r"(?:كاشف|كواشف|حريق|دخان|detector|fire alarm)")
      .hasMatch(norm)) {
    brief["include_detectors"] = true;
    note("include_detectors", "detectors", true);
  }
  if (RegExp(r"(?:حراري|heat detector)").hasMatch(norm)) {
    brief["detector_type"] = "heat";
    note("detector_type", "heat", "heat");
  }

  // --- sockets ---------------------------------------------------------
  var socketCount = 0;
  for (final kw in _socketKeywords) {
    var m = RegExp("$_num\\s*(?:عدد\\s*)?${RegExp.escape(kw)}").firstMatch(norm);
    m ??= RegExp("${RegExp.escape(kw)}\\D{0,10}?$_num").firstMatch(norm);
    if (m != null) {
      socketCount = double.parse(m.group(1)!).toInt();
      note("socket_count", m.group(0)!, socketCount);
      break;
    }
  }
  if (socketCount > 0) brief["socket_count"] = socketCount;

  // --- loads ------------------------------------------------------------
  final loads = <Map<String, dynamic>>[];
  var powerMissing = false;
  final boundaries = <int>[];
  for (final spec in _loadTypes) {
    for (final kw in spec.keywords) {
      final pos = norm.indexOf(kw);
      if (pos >= 0) boundaries.add(pos);
    }
  }
  for (final kw in _socketKeywords) {
    final pos = norm.indexOf(kw);
    if (pos >= 0) boundaries.add(pos);
  }
  boundaries.sort();

  String segment(int pos) {
    var end = min(norm.length, pos + 80);
    for (final b in boundaries) {
      if (b > pos) {
        end = b;
        break;
      }
    }
    return norm.substring(pos, end);
  }

  double? powerIn(String seg) {
    final hp = RegExp("$_num\\s*(?:حصان|hp)").firstMatch(seg);
    if (hp != null) return double.parse(hp.group(1)!) * _hpW;
    final kwM = RegExp("$_num\\s*(?:كيلو واط|كيلووات|kw)$_bnd").firstMatch(seg);
    if (kwM != null) return double.parse(kwM.group(1)!) * 1000.0;
    final wM = RegExp("$_num\\s*(?:واط|watt|w)$_bnd").firstMatch(seg);
    if (wM != null) return double.parse(wM.group(1)!);
    return null;
  }

  for (final spec in _loadTypes) {
    for (final kw in spec.keywords) {
      final pos = norm.indexOf(kw);
      if (pos < 0) continue;
      var qty = 1;
      final mQty =
          RegExp("$_num\\s*(?:عدد\\s*)?${RegExp.escape(kw)}").firstMatch(norm);
      if (mQty != null) {
        qty = max(1, double.parse(mQty.group(1)!).toInt());
      } else {
        // "سخان عدد 2" form — but never a power value ("سخان 2000 واط").
        final mAfter =
            RegExp("${RegExp.escape(kw)}\\s*عدد\\s*$_num").firstMatch(norm);
        if (mAfter != null) {
          qty = max(1, double.parse(mAfter.group(1)!).toInt());
        }
      }
      final seg = segment(pos);
      var unitW = powerIn(seg);
      unitW ??= powerIn(norm.substring(max(0, pos - 25), pos));
      unitW ??= spec.defaultUnitW;
      if (unitW == null) {
        powerMissing = true;
        note("load_power_missing", kw, spec.key);
        break;
      }
      // A load is 3-phase only when the phase phrase sits between
      // the load keyword and its power value ("موتور ثلاثي 5 كيلو");
      // a trailing supply phrase ("... ثلاثي الفاز") is the supply.
      final powerMatch = RegExp(
              "$_num\\s*(?:حصان|hp|كيلو واط|كيلووات|kw|واط|watt|w)$_bnd")
          .firstMatch(seg);
      final phaseRegion = powerMatch != null
          ? seg.substring(0, powerMatch.start)
          : seg.substring(0, min(25, seg.length));
      final phases =
          RegExp(r"(?:ثلاثي|3\s*فاز|three[ -]?phase)").hasMatch(phaseRegion)
              ? 3
              : 1;
      loads.add({
        "name": spec.nameEn,
        "name_ar": spec.nameAr,
        "quantity": qty,
        "unit_power_w": _round2(unitW),
        "pf": spec.pf,
        "demand_factor": spec.demandFactor,
        "phases": phases,
        "load_type": spec.key,
      });
      note("load", kw, "$qty x ${fmtG(unitW)} W ${spec.key}");
      break;
    }
  }
  if (loads.isNotEmpty) brief["loads"] = loads;

  // --- missing essentials ----------------------------------------------
  final missing = <String>[];
  if (!brief.containsKey("length_m") && !brief.containsKey("width_m")) {
    missing.add("dimensions");
  } else {
    if (!brief.containsKey("length_m")) missing.add("length_m");
    if (!brief.containsKey("width_m")) missing.add("width_m");
  }
  if (!brief.containsKey("space_type") && !brief.containsKey("target_lux")) {
    missing.add("space_type_or_target_lux");
  } else if (brief["space_type"] == "apartment" &&
      !brief.containsKey("target_lux")) {
    missing.add("target_lux");
  }
  if (powerMissing) missing.add("load_power");
  if (loads.isEmpty && socketCount == 0) missing.add("loads");

  final questions = {
    "en": [for (final m in missing) _missingQuestions[m]!["en"]!],
    "ar": [for (final m in missing) _missingQuestions[m]!["ar"]!],
  };
  final complete = missing.isEmpty;
  return CalcResult(
    calculator: "ai_parse_brief",
    inputs: {"Text": text, "Language": lang},
    values: {
      if (brief["length_m"] is num)
        "length_m": (brief["length_m"] as num).toDouble(),
      if (brief["width_m"] is num)
        "width_m": (brief["width_m"] as num).toDouble(),
      if (brief["ceiling_height_m"] is num)
        "ceiling_height_m": (brief["ceiling_height_m"] as num).toDouble(),
      if (brief["target_lux"] is num)
        "target_lux": (brief["target_lux"] as num).toDouble(),
      "socket_count": socketCount.toDouble(),
      "load_count": loads.length.toDouble(),
      if (brief["supply_phases"] is num)
        "supply_phases": (brief["supply_phases"] as num).toDouble(),
      if (brief["ik_ka"] is num) "ik_ka": (brief["ik_ka"] as num).toDouble(),
      "missing_count": missing.length.toDouble(),
    },
    steps: [
      "Parsed brief ($lang): ${recognized.length} recognised item(s), "
          "${loads.length} load type(s), $socketCount socket(s).",
      complete
          ? "Complete: ready for the design pipeline."
          : "Missing essentials: ${missing.join(', ')} — questions returned instead of guesses.",
    ],
    assumptions: const [
      "Rule-based parsing: numbers are taken from the text only; pf/demand defaults per load type are documented pipeline assumptions the user can override in the structured brief.",
      "Motor/AC horsepower converts at 746 W/hp — verify against nameplate data.",
      "Socket connected load uses the Phase 9 guidance default (200 W each) in the pipeline.",
    ],
    warningKeys: complete ? const [] : const ["warn_ai_brief_incomplete"],
    references: const ["Phase 10 rule-based AR/EN parser (no LLM in this layer)"],
    clauseRefs: clauseRefsFor("ai_parse_brief"),
    ok: complete,
    details: {
      "brief": brief,
      "language": lang,
      "missing_fields": missing,
      "questions": questions,
      "recognized": recognized,
      "complete": complete,
    },
  );
}

// ---------------------------------------------------------------------------
// Design pipeline orchestrator
// ---------------------------------------------------------------------------

// Pipeline guidance defaults (documented assumptions; brief-overridable).
const double aiDefaultLightingPf = 0.95;
const double aiDefaultSocketPf = 0.9;
const double aiDefaultSocketDemand = 0.5;
const int aiMaxLuminairesPerCircuit = 12;
const int aiMaxSocketsPerCircuit = 8;
const double aiDeviceDropTargetM = 1.5;

Never _fail(String field, String key, String message) =>
    throw CalcValidationException(field, key, message);

double _numOf(String field, dynamic value) {
  if (value is num && value.isFinite) return value.toDouble();
  _fail(field, "err_required", "$field must be a number");
}

double _reqPositive(String field, dynamic value) {
  final v = _numOf(field, value);
  if (v <= 0) _fail(field, "err_positive", "$field must be > 0");
  return v;
}

double _reqNonNegative(String field, dynamic value) {
  final v = _numOf(field, value);
  if (v < 0) _fail(field, "err_range", "$field must be >= 0");
  return v;
}

double _reqRange(String field, dynamic value, double lo, double hi,
    {bool minInclusive = true}) {
  final v = _numOf(field, value);
  if (v > hi || (minInclusive ? v < lo : v <= lo)) {
    _fail(field, "err_range", "$field must be in ${minInclusive ? '[' : '('}$lo, $hi]");
  }
  return v;
}

double _reqPf(String field, dynamic value) {
  final v = _numOf(field, value);
  if (v <= 0 || v > 1) _fail(field, "err_pf", "$field must be in (0,1]");
  return v;
}

int _reqPhases(String field, dynamic value) {
  final v = _numOf(field, value);
  if (v != 1 && v != 3) _fail(field, "err_range", "$field must be 1 or 3");
  return v.toInt();
}

int _reqIntAtLeast(String field, dynamic value, int minimum) {
  final v = _numOf(field, value);
  if (v != v.roundToDouble() || v < minimum) {
    _fail(field, "err_range", "$field must be an integer >= $minimum");
  }
  return v.toInt();
}

String _reqChoice(String field, String value, List<String> choices) {
  if (!choices.contains(value)) {
    _fail(field, "err_choice", "$field must be one of ${choices.join(', ')}");
  }
  return value;
}

class _BriefLoad {
  final String name;
  final String nameAr;
  final int quantity;
  final double unitPowerW;
  final double pf;
  final double demandFactor;
  final int phases;
  final String circuitType;
  final String breakerCurve;
  final double? lengthM;
  final double? rcdMa;
  const _BriefLoad({
    required this.name,
    required this.nameAr,
    required this.quantity,
    required this.unitPowerW,
    required this.pf,
    required this.demandFactor,
    required this.phases,
    required this.circuitType,
    required this.breakerCurve,
    this.lengthM,
    this.rcdMa,
  });
}

class _Brief {
  String name = "AI design";
  double? lengthM;
  double? widthM;
  double ceilingHeightM = 3.0;
  double workingPlaneHeightM = 0.75;
  String? spaceType;
  double? targetLux;
  double? u0Target;
  String luminaireId = "led_panel_600x600_36w";
  double maintenanceFactor = 0.8;
  String reflectanceSet = "70/50/20";
  int supplyPhases = 3;
  double voltageV = 400;
  String earthingSystem = "TN";
  double? ikKa;
  double? transformerKva;
  double transformerUkPct = 4.0;
  double? utilityFaultMva;
  double feederLengthM = 20;
  double feederMinSizeMm2 = 4;
  double incomingSpareFactor = 1.25;
  String feederMaterial = "Cu";
  String feederInsulation = "PVC";
  double ambientTempC = 30;
  int groupedCircuits = 1;
  String cableReference = "elsewedy_eg";
  String cableInstallation = "free_air";
  double vdLimitPct = 5;
  List<_BriefLoad> loads = [];
  int socketCount = 0;
  bool includeDetectors = true;
  String detectorType = "smoke";
  double lightingPf = aiDefaultLightingPf;
  int maxLuminairesPerCircuit = aiMaxLuminairesPerCircuit;
  int maxSocketsPerCircuit = aiMaxSocketsPerCircuit;
  String panelName = "DB-1";
  double panelX = 0.5;
  double panelY = 0.5;
  double wastePct = 10;
  double contingencyPct = 5;
  double vatPct = 0;

  Map<String, dynamic> toMap() => {
        "name": name,
        if (lengthM != null) "length_m": lengthM,
        if (widthM != null) "width_m": widthM,
        "ceiling_height_m": ceilingHeightM,
        "working_plane_height_m": workingPlaneHeightM,
        if (spaceType != null) "space_type": spaceType,
        if (targetLux != null) "target_lux": targetLux,
        if (u0Target != null) "u0_target": u0Target,
        "luminaire_id": luminaireId,
        "maintenance_factor": maintenanceFactor,
        "reflectance_set": reflectanceSet,
        "supply_phases": supplyPhases,
        "voltage_v": voltageV,
        "earthing_system": earthingSystem,
        if (ikKa != null) "ik_ka": ikKa,
        if (transformerKva != null) "transformer_kva": transformerKva,
        if (transformerKva != null) "transformer_uk_pct": transformerUkPct,
        if (utilityFaultMva != null) "utility_fault_mva": utilityFaultMva,
        "feeder_length_m": feederLengthM,
        "feeder_min_size_mm2": feederMinSizeMm2,
        "incoming_spare_factor": incomingSpareFactor,
        "feeder_material": feederMaterial,
        "feeder_insulation": feederInsulation,
        "ambient_temp_c": ambientTempC,
        "grouped_circuits": groupedCircuits,
        "cable_reference": cableReference,
        "cable_installation": cableInstallation,
        "vd_limit_pct": vdLimitPct,
        "loads": [
          for (final l in loads)
            {
              "name": l.name,
              "name_ar": l.nameAr,
              "quantity": l.quantity,
              "unit_power_w": l.unitPowerW,
              "pf": l.pf,
              "demand_factor": l.demandFactor,
              "phases": l.phases,
              "circuit_type": l.circuitType,
              "breaker_curve": l.breakerCurve,
              if (l.lengthM != null) "length_m": l.lengthM,
              if (l.rcdMa != null) "rcd_ma": l.rcdMa,
            }
        ],
        "socket_count": socketCount,
        "include_detectors": includeDetectors,
        "detector_type": detectorType,
        "lighting_pf": lightingPf,
        "max_luminaires_per_circuit": maxLuminairesPerCircuit,
        "max_sockets_per_circuit": maxSocketsPerCircuit,
        "panel_name": panelName,
        "panel_x": panelX,
        "panel_y": panelY,
        "waste_pct": wastePct,
        "contingency_pct": contingencyPct,
        "vat_pct": vatPct,
      };
}

SpaceType? _spaceById(String? id) {
  for (final s in spaceTypes) {
    if (s.id == id) return s;
  }
  return null;
}

(_Brief, List<String>) _validateBrief(Map<String, dynamic>? raw) {
  final b = _Brief();
  final missing = <String>[];
  if (raw == null) {
    return (b, ["dimensions", "space_type_or_target_lux", "loads"]);
  }
  final spaceRaw = "${raw["space_type"] ?? ""}".trim().toLowerCase();
  b.name = "${raw["name"] ?? raw["project_name"] ?? _spaceById(spaceRaw)?.nameEn ?? "AI design"}";
  if (raw["length_m"] != null) {
    b.lengthM = _reqPositive("brief.length_m", raw["length_m"]);
  }
  if (raw["width_m"] != null) {
    b.widthM = _reqPositive("brief.width_m", raw["width_m"]);
  }
  if (b.lengthM == null && b.widthM == null) {
    missing.add("dimensions");
  } else if (b.lengthM == null) {
    missing.add("length_m");
  } else if (b.widthM == null) {
    missing.add("width_m");
  }
  b.ceilingHeightM =
      _reqPositive("brief.ceiling_height_m", raw["ceiling_height_m"] ?? 3.0);
  b.workingPlaneHeightM = _reqNonNegative(
      "brief.working_plane_height_m", raw["working_plane_height_m"] ?? 0.75);
  if (b.workingPlaneHeightM >= b.ceilingHeightM) {
    _fail("brief.working_plane_height_m", "err_range",
        "must be below the ceiling height");
  }

  if (raw["space_type"] != null) {
    final space = "${raw["space_type"]}".trim().toLowerCase();
    if (_spaceById(space) == null && space != "apartment") {
      _fail("brief.space_type", "err_choice",
          "must be one of ${spaceTypes.map((s) => s.id).join(', ')} or 'apartment'");
    }
    b.spaceType = space;
  }
  if (raw["target_lux"] != null) {
    b.targetLux = _reqPositive("brief.target_lux", raw["target_lux"]);
  }
  if (b.spaceType == null && b.targetLux == null) {
    missing.add("space_type_or_target_lux");
  } else if (b.spaceType == "apartment" && b.targetLux == null) {
    missing.add("target_lux");
  }
  if (raw["u0_target"] != null) {
    b.u0Target =
        _reqRange("brief.u0_target", raw["u0_target"], 0, 1, minInclusive: false);
  }

  b.luminaireId = "${raw["luminaire_id"] ?? "led_panel_600x600_36w"}";
  if (!seedLuminaireById.containsKey(b.luminaireId)) {
    _fail("brief.luminaire_id", "err_choice", "unknown luminaire ${b.luminaireId}");
  }
  b.maintenanceFactor =
      _reqPf("brief.maintenance_factor", raw["maintenance_factor"] ?? 0.8);
  b.reflectanceSet = "${raw["reflectance_set"] ?? "70/50/20"}";

  b.supplyPhases = _reqPhases("brief.supply_phases", raw["supply_phases"] ?? 3);
  b.voltageV = _reqPositive("brief.voltage_v",
      raw["voltage_v"] ?? (b.supplyPhases == 3 ? 400.0 : 230.0));
  b.earthingSystem = _reqChoice(
      "brief.earthing_system",
      "${raw["earthing_system"] ?? "TN"}".trim().toUpperCase(),
      const ["TN", "TT", "IT"]);
  if (raw["ik_ka"] != null) b.ikKa = _reqPositive("brief.ik_ka", raw["ik_ka"]);
  if (raw["transformer_kva"] != null) {
    b.transformerKva =
        _reqPositive("brief.transformer_kva", raw["transformer_kva"]);
    b.transformerUkPct = _reqRange("brief.transformer_uk_pct",
        raw["transformer_uk_pct"] ?? 4.0, 0, 30,
        minInclusive: false);
  }
  if (raw["utility_fault_mva"] != null) {
    b.utilityFaultMva =
        _reqPositive("brief.utility_fault_mva", raw["utility_fault_mva"]);
  }
  b.feederLengthM =
      _reqPositive("brief.feeder_length_m", raw["feeder_length_m"] ?? 20.0);
  b.feederMinSizeMm2 = _reqPositive(
      "brief.feeder_min_size_mm2", raw["feeder_min_size_mm2"] ?? 4.0);
  b.incomingSpareFactor = _reqRange(
      "brief.incoming_spare_factor", raw["incoming_spare_factor"] ?? 1.25, 1.0, 2.0);
  b.feederMaterial = "${raw["feeder_material"] ?? "Cu"}";
  b.feederInsulation = "${raw["feeder_insulation"] ?? "PVC"}";
  b.ambientTempC =
      _reqRange("brief.ambient_temp_c", raw["ambient_temp_c"] ?? 30.0, -10, 60);
  b.groupedCircuits =
      _reqIntAtLeast("brief.grouped_circuits", raw["grouped_circuits"] ?? 1, 1);
  b.cableReference = _reqChoice(
      "brief.cable_reference",
      "${raw["cable_reference"] ?? "elsewedy_eg"}".trim().toLowerCase(),
      const ["elsewedy_eg", "iec_typical"]);
  b.cableInstallation = _reqChoice(
      "brief.cable_installation",
      "${raw["cable_installation"] ?? "free_air"}".trim().toLowerCase(),
      const ["free_air", "ground", "duct"]);
  b.vdLimitPct = _reqPositive("brief.vd_limit_pct", raw["vd_limit_pct"] ?? 5.0);

  final loads = <_BriefLoad>[];
  final rawLoads = raw["loads"];
  if (rawLoads is List) {
    for (var i = 0; i < rawLoads.length; i++) {
      final prefix = "brief.loads[$i]";
      final item = rawLoads[i];
      if (item is! Map) _fail(prefix, "err_required", "must be a load dict");
      final m = Map<String, dynamic>.from(item);
      final name = "${m["name"] ?? ""}".trim();
      if (name.isEmpty) _fail("$prefix.name", "err_required", "is required");
      final qty = _reqIntAtLeast("$prefix.quantity", m["quantity"] ?? 1, 1);
      final double unitW;
      if (m["unit_power_w"] != null) {
        unitW = _reqPositive("$prefix.unit_power_w", m["unit_power_w"]);
      } else if (m["power_kw"] != null) {
        unitW = _reqPositive("$prefix.power_kw", m["power_kw"]) * 1000.0 / qty;
      } else {
        _fail("$prefix.unit_power_w", "err_required",
            "unit_power_w (or power_kw) is required");
      }
      final phases = _reqPhases("$prefix.phases", m["phases"] ?? 1);
      if (b.supplyPhases == 1 && phases == 3) {
        _fail("$prefix.phases", "err_range",
            "3-phase load on a single-phase supply");
      }
      loads.add(_BriefLoad(
        name: name,
        nameAr: "${m["name_ar"] ?? name}",
        quantity: qty,
        unitPowerW: unitW,
        pf: _reqPf("$prefix.pf", m["pf"] ?? 0.9),
        demandFactor:
            _reqRange("$prefix.demand_factor", m["demand_factor"] ?? 1.0, 0, 1),
        phases: phases,
        circuitType: _reqChoice("$prefix.circuit_type",
            "${m["circuit_type"] ?? "final"}".trim().toLowerCase(),
            const ["final", "distribution"]),
        breakerCurve: _reqChoice("$prefix.breaker_curve",
            "${m["breaker_curve"] ?? "C"}".trim().toUpperCase(),
            const ["B", "C", "D"]),
        lengthM: m["length_m"] != null
            ? _reqPositive("$prefix.length_m", m["length_m"])
            : null,
        rcdMa: m["rcd_ma"] != null
            ? _reqPositive("$prefix.rcd_ma", m["rcd_ma"])
            : null,
      ));
    }
  }
  b.loads = loads;
  b.socketCount = _reqIntAtLeast("brief.socket_count", raw["socket_count"] ?? 0, 0);
  if (loads.isEmpty && b.socketCount == 0) missing.add("loads");

  b.includeDetectors = raw["include_detectors"] != false;
  b.detectorType = _reqChoice("brief.detector_type",
      "${raw["detector_type"] ?? "smoke"}".trim().toLowerCase(),
      const ["smoke", "heat"]);
  b.lightingPf = _reqPf("brief.lighting_pf", raw["lighting_pf"] ?? aiDefaultLightingPf);
  b.maxLuminairesPerCircuit = _reqIntAtLeast("brief.max_luminaires_per_circuit",
      raw["max_luminaires_per_circuit"] ?? aiMaxLuminairesPerCircuit, 1);
  b.maxSocketsPerCircuit = _reqIntAtLeast("brief.max_sockets_per_circuit",
      raw["max_sockets_per_circuit"] ?? aiMaxSocketsPerCircuit, 1);
  b.panelName = "${raw["panel_name"] ?? "DB-1"}";
  b.panelX = _reqNonNegative("brief.panel_x", raw["panel_x"] ?? 0.5);
  b.panelY = _reqNonNegative("brief.panel_y", raw["panel_y"] ?? 0.5);
  b.wastePct = _reqRange("brief.waste_pct", raw["waste_pct"] ?? 10.0, 0, 50);
  b.contingencyPct =
      _reqRange("brief.contingency_pct", raw["contingency_pct"] ?? 5.0, 0, 100);
  b.vatPct = _reqRange("brief.vat_pct", raw["vat_pct"] ?? 0.0, 0, 100);
  return (b, missing);
}

List<List<T>> _chunks<T>(List<T> items, int size) => [
      for (var i = 0; i < items.length; i += size)
        items.sublist(i, min(i + size, items.length))
    ];

double? _nextSizeUp(double size) {
  final sizes = ampacityTable("Cu", "PVC").keys.toList()..sort();
  for (final candidate in sizes) {
    if (candidate > size + 1e-9) return candidate;
  }
  return null;
}

class _CircuitSpec {
  final String name;
  final double loadKw;
  final double pf;
  final int phases;
  double lengthM;
  final double demandFactor;
  final String circuitType;
  final String breakerCurve;
  final double? rcdMa;
  final double? breakerInA;
  double? cableSizeMm2;
  double? peSizeMm2;
  String? phase;
  bool fixedPhase = false;
  _CircuitSpec({
    required this.name,
    required this.loadKw,
    required this.pf,
    required this.phases,
    required this.lengthM,
    this.demandFactor = 1.0,
    this.circuitType = "final",
    this.breakerCurve = "C",
    this.rcdMa,
    this.breakerInA,
  });

  PanelCircuit toPanelCircuit(_Brief b) => PanelCircuit(
        name: name,
        loadKw: loadKw,
        pf: pf,
        phases: phases,
        phase: phase,
        fixedPhase: fixedPhase,
        demandFactor: demandFactor,
        lengthM: lengthM,
        ambientC: b.ambientTempC,
        groupedCircuits: b.groupedCircuits,
        vdLimitPct: b.vdLimitPct,
        breakerInA: breakerInA,
        breakerCurve: breakerCurve,
        cableSizeMm2: cableSizeMm2,
        peSizeMm2: peSizeMm2,
        circuitType: circuitType,
        rcdMa: rcdMa,
      );
}

Map<String, dynamic> _resultEntry(String resultId, CalcResult result) => {
      ...result.toJson(),
      "result_id": resultId,
    };

CalcResult _withDetails(CalcResult r, Map<String, dynamic> extra,
    {Map<String, double>? values, List<String>? steps, bool? ok}) {
  return CalcResult(
    calculator: r.calculator,
    inputs: r.inputs,
    values: values ?? r.values,
    steps: steps ?? r.steps,
    assumptions: r.assumptions,
    warningKeys: r.warningKeys,
    references: r.references,
    clauseRefs: r.clauseRefs,
    ok: ok ?? r.ok,
    details: {...r.details, ...extra},
  );
}

/// Run the full design pipeline for one space.
///
/// Exactly one of [brief] (structured map) / [text] (free text,
/// parsed first) must be given. When essentials are missing the
/// package returns ``ok == false`` with missing fields + questions
/// in details and no invented design. Otherwise every headline
/// number traces to an entry of details["results"] (each with
/// result_id, calculator inputs/values/steps and clause refs).
CalcResult designPackage({Map<String, dynamic>? brief, String? text}) {
  if ((brief == null) == (text == null)) {
    _fail("brief", "err_required", "exactly one of brief and text must be given");
  }
  CalcResult? parseResult;
  Map<String, dynamic>? rawBrief;
  if (text != null) {
    parseResult = parseBriefText(text);
    rawBrief = Map<String, dynamic>.from(parseResult.details["brief"] as Map);
  } else {
    rawBrief = brief;
  }
  final (b, missing) = _validateBrief(rawBrief);
  final lang = text != null ? detectLanguage(text) : "en";

  if (missing.isNotEmpty) {
    return CalcResult(
      calculator: "ai_design_package",
      inputs: {"Brief": b.name, "Text": text ?? ""},
      values: {
        "result_count": 0,
        "missing_count": missing.length.toDouble(),
      },
      steps: [
        "Brief incomplete — missing: ${missing.join(', ')}. "
            "Questions returned; no design numbers invented."
      ],
      assumptions: const [aiDisclaimer],
      warningKeys: const ["warn_ai_incomplete"],
      references: const ["Phase 10 AI Engineer pipeline (engine-only numbers)"],
      clauseRefs: clauseRefsFor("ai_design_package"),
      ok: false,
      details: {
        "complete": false,
        "missing_fields": missing,
        "questions": {
          "en": [for (final m in missing) _missingQuestions[m]!["en"]!],
          "ar": [for (final m in missing) _missingQuestions[m]!["ar"]!],
        },
        "brief": b.toMap(),
        "results": const [],
        "language": lang,
        if (parseResult != null) "parse": parseResult.toJson(),
      },
    );
  }

  final results = <Map<String, dynamic>>[];
  final steps = <String>[];
  final assumptions = <String>[
    aiDisclaimer,
    "Panel ${b.panelName} placed at (${fmtG(b.panelX)}, ${fmtG(b.panelY)}) m; "
        "lighting circuits group at most ${b.maxLuminairesPerCircuit} luminaires, "
        "socket circuits at most ${b.maxSocketsPerCircuit} sockets "
        "(${fmtG(defaultSocketLoadW)} W each, pf ${fmtG(aiDefaultSocketPf)}, "
        "demand ${fmtG(aiDefaultSocketDemand)}) — pipeline grouping assumptions, "
        "editable in the brief.",
    "Generic (non-plan) load circuit lengths are estimated to the room "
        "centre with route-height riser/drop allowances unless the brief "
        "states length_m; lighting/socket lengths come from Drawing "
        "Studio Manhattan routing.",
    "Detectors are assigned to the first lighting circuit on the plan "
        "for routing/validation completeness; the fire loop itself is "
        "designed with the Phase 6 module.",
  ];
  if (rawBrief == null || !rawBrief.containsKey("ceiling_height_m")) {
    assumptions.add("Ceiling height not stated — 3.0 m assumed.");
  }
  if (b.ikKa == null && b.transformerKva == null && b.utilityFaultMva == null) {
    assumptions.add(
        "Fault level not stated — Ik = ${fmtG(defaultPanelIkKa)} kA assumed "
        "(Phase 9 panel default); confirm with the supply study.");
  }

  final space = _spaceById(b.spaceType);
  final spaceArg = space?.id;
  final room = PlanRoom(
    id: "R1",
    name: b.name,
    lengthM: b.lengthM!,
    widthM: b.widthM!,
    ceilingHeightM: b.ceilingHeightM,
    workingPlaneHeightM: b.workingPlaneHeightM,
    useType: spaceArg ?? "custom",
    targetLux: b.targetLux,
    u0Target: b.u0Target ?? space?.u0Target ?? 0.6,
  );

  // --- R1 fault level ---------------------------------------------------
  final double ikKa;
  if (b.transformerKva != null || b.utilityFaultMva != null) {
    final fault = calculateFaultLevel(
      voltageV: b.voltageV,
      phases: b.supplyPhases,
      sourceType: b.transformerKva != null ? "transformer" : "utility",
      transformerKva: b.transformerKva,
      ukPct: b.transformerKva != null ? b.transformerUkPct : null,
      utilityFaultMva: b.utilityFaultMva,
    );
    results.add(_resultEntry("R1_fault_level", fault));
    ikKa = fault.values["ik_ka"]!;
    steps.add("R1 fault_level: Ik = ${ikKa.toStringAsFixed(3)} kA at the panel.");
  } else {
    ikKa = b.ikKa ?? defaultPanelIkKa;
    steps.add("Fault level: Ik = ${fmtG(ikKa)} kA (brief/assumed).");
  }

  // --- R2 lighting layout + R3 plan devices + R4 detectors --------------
  final luminaire = seedLuminaireById[b.luminaireId]!;
  final layout = calculateLayout(
    lengthM: b.lengthM!,
    widthM: b.widthM!,
    ceilingM: b.ceilingHeightM,
    workplaneM: b.workingPlaneHeightM,
    luminaire: luminaire,
    spaceTypeId: spaceArg,
    targetLux: b.targetLux,
    u0Target: b.u0Target,
    maintenanceFactor: b.maintenanceFactor,
    reflectanceSet: b.reflectanceSet,
  );
  results.add(_resultEntry("R2_lighting_layout", layout.result));
  final lv = layout.result.values;
  final nLum = lv["n_installed"]!.round();
  steps.add("R2 lighting_layout: $nLum x ${b.luminaireId} -> "
      "Eavg ${lv["e_avg_lux"]!.toStringAsFixed(1)} lx, "
      "U0 ${lv["u0"]!.toStringAsFixed(3)}, ${fmtG(lv["total_power_w"]!)} W.");

  final suggest = suggestLayout(
    room: room,
    luminaireId: b.luminaireId,
    targetLux: b.targetLux,
    spaceType: spaceArg,
    includeDetectors: b.includeDetectors,
    detectorType: b.detectorType,
    maintenanceFactor: b.maintenanceFactor,
    reflectanceSet: b.reflectanceSet,
  );
  results.add(_resultEntry("R3_plan_devices", suggest));
  final devices = <PlanDevice>[
    for (final d in (suggest.details["devices"] as List? ?? const []))
      PlanDevice.fromJson(Map<String, dynamic>.from(d as Map))
  ];
  final lumDevices = devices.where((d) => d.kind == "luminaire").toList();
  final detDevices = devices.where((d) => d.kind == "detector").toList();

  CalcResult? detectorResult;
  if (b.includeDetectors) {
    final det = calculateDetectorLayout(
      lengthM: b.lengthM!,
      widthM: b.widthM!,
      ceilingHeightM: b.ceilingHeightM,
      detectorType: b.detectorType,
    );
    detectorResult = _withDetails(det, {"detector_type": b.detectorType});
    results.add(_resultEntry("R4_detector_layout", detectorResult));
    steps.add("R4 detector_layout: ${det.values["n_detectors"]!.round()} "
        "${b.detectorType} detector(s).");
  }

  // --- circuits -----------------------------------------------------------
  final routeH = b.ceilingHeightM - trunkingDropM;
  final centre = (b.lengthM! / 2, b.widthM! / 2);

  double estimateLength((double, double) target) {
    final manhattan = (target.$1 - b.panelX).abs() + (target.$2 - b.panelY).abs();
    final vertical =
        (routeH - defaultPanelHeightM).abs() + (routeH - aiDeviceDropTargetM).abs();
    return _round3(manhattan + vertical);
  }

  final specs = <_CircuitSpec>[];
  final planCircuits = <PlanCircuit>[];
  final deviceCircuit = <String, String>{};

  String addCircuit(
    String name,
    double loadKw,
    double pf,
    int phases,
    double lengthM, {
    String circuitType = "final",
    String breakerCurve = "C",
    double? rcdMa,
    double demandFactor = 1.0,
    double? breakerInA,
  }) {
    final cid = "C${specs.length + 1}";
    specs.add(_CircuitSpec(
      name: name,
      loadKw: loadKw,
      pf: pf,
      phases: phases,
      lengthM: lengthM,
      demandFactor: demandFactor,
      circuitType: circuitType,
      breakerCurve: breakerCurve,
      rcdMa: rcdMa,
      breakerInA: breakerInA,
    ));
    planCircuits.add(PlanCircuit(
      id: cid,
      panelId: "P1",
      name: name,
      breakerInA: 16,
      breakerCurve: breakerCurve,
      phases: phases,
      pf: pf,
      voltageV: phases == 3 ? b.voltageV : 230,
    ));
    return cid;
  }

  PlanDevice farthest(List<PlanDevice> group) {
    var best = group.first;
    var bestDist = -1.0;
    for (final d in group) {
      final dist = (d.x - b.panelX).abs() + (d.y - b.panelY).abs();
      if (dist > bestDist) {
        bestDist = dist;
        best = d;
      }
    }
    return best;
  }

  final lightingGroups = _chunks(lumDevices, b.maxLuminairesPerCircuit);
  for (var gi = 0; gi < lightingGroups.length; gi++) {
    final group = lightingGroups[gi];
    final far = farthest(group);
    final cid = addCircuit(
      "Lighting R1-${gi + 1}",
      group.length * luminaire.watts / 1000.0,
      b.lightingPf,
      1,
      estimateLength((far.x, far.y)),
      breakerInA: 10,
    );
    for (final d in group) {
      deviceCircuit[d.id] = cid;
    }
  }
  if (detDevices.isNotEmpty && lightingGroups.isNotEmpty) {
    for (final d in detDevices) {
      deviceCircuit[d.id] = "C1";
    }
  }

  final socketDevices = <PlanDevice>[];
  for (var i = 0; i < b.socketCount; i++) {
    final x = snapToGrid(b.lengthM! * (i + 1) / (b.socketCount + 1), 0.25);
    socketDevices.add(PlanDevice(
      id: "S${i + 1}",
      kind: "socket",
      roomId: "R1",
      x: _round3(x),
      y: 0.3,
    ));
  }
  final socketGroups = _chunks(socketDevices, b.maxSocketsPerCircuit);
  for (var gi = 0; gi < socketGroups.length; gi++) {
    final group = socketGroups[gi];
    final far = farthest(group);
    final cid = addCircuit(
      "Sockets R1-${gi + 1}",
      group.length * defaultSocketLoadW / 1000.0,
      aiDefaultSocketPf,
      1,
      estimateLength((far.x, far.y)),
      rcdMa: 30,
      demandFactor: aiDefaultSocketDemand,
      breakerInA: 16,
    );
    for (final d in group) {
      deviceCircuit[d.id] = cid;
    }
  }
  devices.addAll(socketDevices);

  for (var gi = 0; gi < lightingGroups.length; gi++) {
    devices.add(PlanDevice(
      id: "SW${gi + 1}",
      kind: "switch",
      roomId: "R1",
      x: 0.3,
      y: _round3(1.0 + 0.3 * gi),
    ));
    deviceCircuit["SW${gi + 1}"] = "C${gi + 1}";
  }

  List<(String, double, int)> expandedUnits(_BriefLoad load) {
    // Loads of 1 kW+ per unit get one circuit per unit (phase
    // balancing + good practice); smaller loads aggregate into one
    // circuit whose schedule item keeps the full quantity.
    if (load.quantity > 1 && load.unitPowerW >= 1000.0) {
      return [
        for (var i = 0; i < load.quantity; i++)
          ("${load.name} ${i + 1}", load.unitPowerW / 1000.0, 1)
      ];
    }
    return [
      (load.name, load.quantity * load.unitPowerW / 1000.0, load.quantity)
    ];
  }

  for (final load in b.loads) {
    final length = load.lengthM ?? estimateLength(centre);
    for (final (circuitName, loadKw, _) in expandedUnits(load)) {
      addCircuit(
        circuitName,
        loadKw,
        load.pf,
        load.phases,
        length,
        circuitType: load.circuitType,
        breakerCurve: load.breakerCurve,
        rcdMa: load.rcdMa,
        demandFactor: load.demandFactor,
      );
    }
  }

  // --- R5 load schedule ---------------------------------------------------
  final scheduleItems = <LoadItem>[
    LoadItem(
      name: "Lighting",
      qty: nLum,
      unitW: luminaire.watts,
      pf: b.lightingPf,
      demandFactor: 1.0,
      phases: 1,
    ),
    if (b.socketCount > 0)
      LoadItem(
        name: "Sockets",
        qty: b.socketCount,
        unitW: defaultSocketLoadW,
        pf: aiDefaultSocketPf,
        demandFactor: aiDefaultSocketDemand,
        phases: 1,
      ),
    for (final load in b.loads)
      for (final (unitName, _, unitQty) in expandedUnits(load))
        LoadItem(
          name: unitName,
          qty: unitQty,
          unitW: load.unitPowerW,
          pf: load.pf,
          demandFactor: load.demandFactor,
          phases: load.phases,
        ),
  ];
  final schedule = calculateLoadSchedule(
    items: scheduleItems,
    voltageV: b.supplyPhases == 3 ? b.voltageV : b.voltageV * sqrt(3),
  );
  results.add(_resultEntry("R5_load_schedule", schedule));
  final sv = schedule.values;
  steps.add("R5 load_schedule: demand ${sv["demand_kw"]!.toStringAsFixed(3)} kW / "
      "${sv["demand_kva"]!.toStringAsFixed(3)} kVA, "
      "${sv["demand_current_a"]!.toStringAsFixed(2)} A.");

  // --- panel pass 1 (estimated lengths) -----------------------------------
  assumptions.add(
      "Incoming device sized with spare factor ${fmtG(b.incomingSpareFactor)} "
      "on the demand current; feeder minimum size "
      "${fmtG(b.feederMinSizeMm2)} mm² (pipeline practice rules, "
      "brief-overridable).");
  final panelConfig = PanelConfig(
    name: b.panelName,
    phases: b.supplyPhases,
    voltageV: b.voltageV,
    earthing: b.earthingSystem,
    incomingSpareFactor: b.incomingSpareFactor,
    ambientC: b.ambientTempC,
    groupedCircuits: b.groupedCircuits,
  );
  final pass1 = designPanel(
    panel: panelConfig,
    circuits: [for (final s in specs) s.toPanelCircuit(b)],
    ikKa: ikKa,
  );
  final pass1ByName = {for (final c in pass1.circuits) c.name: c};

  // --- plan + routing -------------------------------------------------------
  PlanCircuit syncedCircuit(PlanCircuit pc, CircuitOutcome? outcome) {
    if (outcome == null) return pc;
    return PlanCircuit(
      id: pc.id,
      panelId: pc.panelId,
      name: pc.name,
      breakerInA: outcome.breakerInA ?? pc.breakerInA,
      breakerCurve: pc.breakerCurve,
      phases: pc.phases,
      pf: pc.pf,
      voltageV: pc.voltageV,
      cableSizeMm2: outcome.cableSizeMm2 ?? pc.cableSizeMm2,
      peSizeMm2: outcome.peSizeMm2 ?? outcome.cableSizeMm2 ?? pc.peSizeMm2,
    );
  }

  var planCircuitList = [
    for (final pc in planCircuits) syncedCircuit(pc, pass1ByName[pc.name])
  ];
  FloorPlan buildPlan(List<PlanCircuit> circuits) => FloorPlan(
        name: "${b.name} plan",
        rooms: [room],
        panels: [
          PlanPanel(
            id: "P1",
            name: b.panelName,
            x: b.panelX,
            y: b.panelY,
            mountingHeightM: defaultPanelHeightM,
            ikKa: ikKa,
            phases: b.supplyPhases,
          )
        ],
        circuits: circuits,
        devices: [
          for (final d in devices)
            deviceCircuit.containsKey(d.id)
                ? d.copyWith(circuitId: deviceCircuit[d.id])
                : d
        ],
      );
  final route = routeCables(buildPlan(planCircuitList), wastePct: b.wastePct);
  results.add(_resultEntry("R6_plan_routing", route));
  final routedLengths = <String, double>{
    for (final c in (route.details["circuits"] as List? ?? const []))
      if (((c as Map)["length_m"] as num).toDouble() > 0)
        "${c["circuit_name"]}": (c["length_m"] as num).toDouble()
  };
  steps.add("R6 drawing_route: ${route.values["total_length_m"]!.toStringAsFixed(2)} m routed "
      "over ${route.values["circuit_count"]!.round()} circuit(s).");

  // --- Elsewedy cable sizing per circuit (routed lengths) -------------------
  final finalSizes = <String, double>{};
  assumptions.add(
      "Elsewedy circuit sizing (R7) covers ampacity + voltage drop; "
      "short-circuit thermal withstand and disconnection are verified "
      "by the R8 panel design on its far-end-fault basis (Phase 4), "
      "so the source-fault adiabatic check is not double-applied here.");
  for (var idx = 0; idx < specs.length; idx++) {
    final spec = specs[idx];
    final outcome = pass1ByName[spec.name]!;
    final length = routedLengths[spec.name] ?? spec.lengthM;
    final cable = calculateCableSizing(
      currentA: outcome.ibA,
      phases: spec.phases,
      voltageV: spec.phases == 3 ? b.voltageV : 230,
      pf: spec.pf,
      material: "Cu",
      insulation: "PVC",
      ambientC: b.ambientTempC,
      groupedCircuits: b.groupedCircuits,
      lengthM: length,
      vdLimitPercent: b.vdLimitPct,
      reference: b.cableReference,
      installation: b.cableInstallation,
    );
    results.add(_resultEntry("R7.${idx + 1}_cable_${spec.name}",
        _withDetails(cable, {"length_m": length, "phases": spec.phases})));
    final elsewedySize = cable.values["size_mm2"];
    final panelSize = outcome.cableSizeMm2;
    final candidates = <double>[
      if (elsewedySize != null) elsewedySize,
      if (panelSize != null) panelSize,
    ];
    if (candidates.isNotEmpty) {
      finalSizes[spec.name] = candidates.reduce(max);
      steps.add("R7.${idx + 1} size_cable (${spec.name}): "
          "${fmtG(elsewedySize ?? 0)} mm² (${b.cableReference}) vs panel "
          "${fmtG(panelSize ?? 0)} mm² -> ${fmtG(finalSizes[spec.name]!)} mm².");
    } else {
      steps.add("R7.${idx + 1} size_cable (${spec.name}): no size selected — see warnings.");
    }
  }

  // --- final panel design (routed lengths + final sizes) ---------------------
  if (pass1.balanceChanges.isNotEmpty) {
    steps.add(
        "Phase-balance suggestion from panel pass 1 applied: ${pass1.balanceChanges}.");
  }
  for (final spec in specs) {
    spec.lengthM = routedLengths[spec.name] ?? spec.lengthM;
    final size = finalSizes[spec.name];
    if (size != null) {
      spec.cableSizeMm2 = size;
      spec.peSizeMm2 = size;
    }
    final change = pass1.balanceChanges[spec.name];
    if (change != null && spec.phases == 1) {
      spec.phase = change;
      spec.fixedPhase = true;
    }
  }
  var panel = designPanel(
    panel: panelConfig,
    circuits: [for (final s in specs) s.toPanelCircuit(b)],
    ikKa: ikKa,
  );
  // Upsize loop: if a fixed size fails panel checks, step up and re-verify.
  for (var attempt = 0; attempt < 3; attempt++) {
    final failed = panel.circuits.where((c) => !c.ok).toList();
    if (failed.isEmpty) break;
    var changed = false;
    for (final outcome in failed) {
      final current = finalSizes[outcome.name];
      if (current == null) continue;
      final next = _nextSizeUp(current);
      if (next != null) {
        finalSizes[outcome.name] = next;
        changed = true;
      }
    }
    if (!changed) break;
    for (final spec in specs) {
      final size = finalSizes[spec.name];
      if (size != null) {
        spec.cableSizeMm2 = size;
        spec.peSizeMm2 = size;
      }
    }
    panel = designPanel(
      panel: panelConfig,
      circuits: [for (final s in specs) s.toPanelCircuit(b)],
      ikKa: ikKa,
    );
    steps.add("Panel re-verified after cable upsize for failed circuit(s).");
  }
  results.add(_resultEntry("R8_panel_design", panel.result));
  final pv = panel.result.values;
  steps.add("R8 panel_design: incoming ${pv["incoming_in_a"]} A, demand "
      "${pv["demand_current_a"]!.toStringAsFixed(2)} A, circuits "
      "${pv["circuits_passed"]!.round()}/${panel.circuits.length} passed.");

  // Sync plan circuits with the final panel outcome, then validate.
  final finalByName = {for (final c in panel.circuits) c.name: c};
  planCircuitList = [
    for (final pc in planCircuitList) syncedCircuit(pc, finalByName[pc.name])
  ];
  final plan = buildPlan(planCircuitList);
  final validate = validatePlanCalc(
    plan,
    maintenanceFactor: b.maintenanceFactor,
    reflectanceSet: b.reflectanceSet,
  );
  results.add(_resultEntry("R9_plan_validation", validate));
  final vv = validate.values;
  steps.add("R9 drawing_validate: ${vv["error_count"]!.round()} error(s), "
      "${vv["warning_count"]!.round()} warning(s).");

  // --- feeder cable -----------------------------------------------------------
  assumptions.add(
      "Feeder cable (R10) is sized on ampacity + voltage drop at the "
      "panel demand current; its short-circuit thermal withstand "
      "must be verified against the upstream protective device's "
      "let-through I²t data (not in the brief), while device "
      "breaking capacities are verified in R8.");
  final feederCurrent =
      pv["incoming_in_a"]! > 0 ? pv["incoming_in_a"]! : pv["demand_current_a"]!;
  final feederPf =
      sv["demand_kva"]! > 0 ? sv["demand_kw"]! / sv["demand_kva"]! : 1.0;
  var feeder = calculateCableSizing(
    currentA: feederCurrent,
    phases: b.supplyPhases,
    voltageV: b.voltageV,
    pf: feederPf,
    material: b.feederMaterial,
    insulation: b.feederInsulation,
    ambientC: b.ambientTempC,
    groupedCircuits: 1,
    lengthM: b.feederLengthM,
    vdLimitPercent: b.vdLimitPct,
    reference: b.cableReference,
    installation: b.cableInstallation,
  );
  final feederSizeCalc = feeder.values["size_mm2"];
  if (feederSizeCalc != null && feederSizeCalc < b.feederMinSizeMm2) {
    final vdCheck = calculateVoltageDrop(
      currentA: feederCurrent,
      lengthM: b.feederLengthM,
      sizeMm2: b.feederMinSizeMm2,
      material: b.feederMaterial,
      phases: b.supplyPhases,
      voltageV: b.voltageV,
      pf: feederPf,
      conductorTempC: tMaxFor(b.feederInsulation),
      limitPercent: b.vdLimitPct,
    );
    feeder = _withDetails(
      feeder,
      const {},
      values: {
        ...feeder.values,
        "size_mm2": b.feederMinSizeMm2,
        "vd_v": vdCheck.values["vd_v"]!,
        "vd_percent": vdCheck.values["vd_percent"]!,
        "min_size_applied_mm2": b.feederMinSizeMm2,
      },
      steps: [
        ...feeder.steps,
        "Feeder minimum size rule: ${fmtG(feederSizeCalc)} mm² raised to "
            "${fmtG(b.feederMinSizeMm2)} mm²; voltage drop at the raised "
            "size = ${vdCheck.values["vd_percent"]!.toStringAsFixed(3)} % (voltage_drop calculator).",
      ],
      ok: feeder.ok && vdCheck.ok,
    );
  }
  feeder = _withDetails(feeder, {"length_m": b.feederLengthM, "phases": b.supplyPhases});
  results.add(_resultEntry("R10_feeder_cable", feeder));
  steps.add("R10 size_cable (feeder): ${feeder.values["size_mm2"]} mm² "
      "for incoming ${fmtG(feederCurrent)} A over ${fmtG(b.feederLengthM)} m.");

  // --- BOQ ----------------------------------------------------------------------
  final boqSources = <BoqSource>[
    BoqSource("R8 panel_design", panel.result),
    BoqSource("R2 lighting_layout", layout.result),
    BoqSource("R6 drawing_route", route),
    BoqSource("R10 cable_sizing", feeder),
    if (detectorResult != null) BoqSource("R4 detector_layout", detectorResult),
  ];
  final takeoff = quantityTakeoff(boqSources, wastePct: b.wastePct);
  results.add(_resultEntry("R11_quantity_takeoff", takeoff));
  final takeoffItems = <BoqItem>[
    for (final it in (takeoff.details["items"] as List? ?? const []))
      BoqItem.fromJson(Map<String, dynamic>.from(it as Map))
  ];
  final priced = priceBoq(takeoffItems,
      contingencyPct: b.contingencyPct, vatPct: b.vatPct);
  results.add(_resultEntry("R12_boq_pricing", priced));
  final cableSched = cableSchedule(
    [BoqSource("R8 panel_design", panel.result), BoqSource("R6 drawing_route", route)],
    wastePct: b.wastePct,
  );
  results.add(_resultEntry("R13_cable_schedule", cableSched));
  steps.add("R11–R13 BOQ: ${takeoff.values["item_count"]!.round()} item(s), grand total "
      "${fmtMoney(priced.values["grand_total_egp"]!)} EGP (seed estimates).");

  // --- fixes from validation issues ----------------------------------------------
  const fixTexts = <String, (String, String)>{
    "detector_coverage": (
      "Add a detector near the uncovered worst point, then re-validate.",
      "زوّد كاشف قرب أبعد نقطة غير مغطاة وأعد التحقق."
    ),
    "detector_area": (
      "Add detectors so the area per detector meets the guidance band.",
      "زوّد كواشف عشان المساحة لكل كاشف تبقى ضمن الحد الإرشادي."
    ),
    "detector_spacing": (
      "Reduce detector spacing to the guidance limit.",
      "قلّل المسافة بين الكواشف لحد الإرشاد."
    ),
    "lux_below_target": (
      "Add luminaires or choose a higher-output luminaire, then re-run the layout.",
      "زوّد كشافات أو اختر كشاف أعلى خرجًا وأعد التوزيع."
    ),
    "circuit_overload": (
      "Split the circuit or increase its breaker/cable after re-checking protection.",
      "قسّم الدايرة أو كبّر القاطع والكابل بعد إعادة فحص الحماية."
    ),
    "panel_check_failed": (
      "Open the panel result (R8) for the failing circuit checks and apply its warnings.",
      "افتح نتيجة اللوحة (R8) لفحوصات الدايرة الفاشلة وطبّق تحذيراتها."
    ),
    "device_no_circuit": (
      "Assign every device to a circuit before routing.",
      "خصّص كل جهاز لدايرة قبل التوجيه."
    ),
  };
  final fixes = <Map<String, dynamic>>[];
  for (final raw in (validate.details["issues"] as List? ?? const [])) {
    final issue = Map<String, dynamic>.from(raw as Map);
    final code = "${issue["code"] ?? ""}";
    final fix = fixTexts[code];
    if (fix != null) {
      fixes.add({
        "code": code,
        "severity": issue["severity"],
        "message": issue["message"],
        "fix_en": fix.$1,
        "fix_ar": fix.$2,
        "source_result_id": "R9_plan_validation",
      });
    }
  }

  final warningsEn = <String>[
    for (final entry in results)
      for (final key in (entry["warningKeys"] as List? ?? const []))
        "[${entry["result_id"]}] ${warningTextsEn[key] ?? key}"
  ];

  final feederSize = feeder.values["size_mm2"] ?? 0.0;
  final summaryEn = "Design for ${b.name} (${fmtG(b.lengthM!)} x ${fmtG(b.widthM!)} m): "
      "$nLum luminaires at ${lv["e_avg_lux"]!.toStringAsFixed(1)} lx average (R2), "
      "demand ${sv["demand_kw"]!.toStringAsFixed(2)} kW (R5), panel demand current "
      "${pv["demand_current_a"]!.toStringAsFixed(1)} A, panel ${b.panelName} incoming "
      "${pv["incoming_in_a"]} A with "
      "${pv["circuits_passed"]!.round()}/${panel.circuits.length} circuits passing (R8), "
      "feeder ${fmtG(feederSize)} mm² (R10), "
      "${route.values["total_length_m"]!.toStringAsFixed(1)} m routed cable (R6), "
      "BOQ ${fmtMoney(priced.values["grand_total_egp"]!)} EGP seed estimate (R12). "
      "Plan validation: ${vv["error_count"]!.round()} error(s) (R9).";
  final summaryAr = "تصميم ${b.name} (${fmtG(b.lengthM!)} × ${fmtG(b.widthM!)} م): "
      "$nLum كشاف بمتوسط ${lv["e_avg_lux"]!.toStringAsFixed(1)} لوكس (R2)، "
      "حمل ${sv["demand_kw"]!.toStringAsFixed(2)} كيلو واط (R5)، تيار طلب اللوحة "
      "${pv["demand_current_a"]!.toStringAsFixed(1)} أمبير، لوحة ${b.panelName} قاطع رئيسي "
      "${pv["incoming_in_a"]} أمبير و"
      "${pv["circuits_passed"]!.round()}/${panel.circuits.length} دايرة ناجحة (R8)، "
      "كابل رئيسي ${fmtG(feederSize)} مم² (R10)، "
      "${route.values["total_length_m"]!.toStringAsFixed(1)} م كابلات موجّهة (R6)، "
      "مقايسة ${fmtMoney(priced.values["grand_total_egp"]!)} جنيه تقديري (R12). "
      "تحقق المخطط: ${vv["error_count"]!.round()} خطأ (R9).";

  final packageOk = panel.result.ok && validate.ok && feeder.ok && layout.result.ok;
  return CalcResult(
    calculator: "ai_design_package",
    inputs: {"Brief": b.name, "Text": text ?? ""},
    values: {
      "ik_ka": ikKa,
      "luminaire_count": nLum.toDouble(),
      "detector_count": detDevices.length.toDouble(),
      "e_avg_lux": lv["e_avg_lux"]!,
      "u0": lv["u0"]!,
      "circuit_count": panel.circuits.length.toDouble(),
      "circuits_passed": pv["circuits_passed"]!,
      "circuits_failed": pv["circuits_failed"]!,
      "demand_kw": sv["demand_kw"]!,
      "demand_kva": sv["demand_kva"]!,
      "schedule_demand_current_a": sv["demand_current_a"]!,
      "demand_current_a": pv["demand_current_a"]!,
      "incoming_in_a": pv["incoming_in_a"]!,
      "feeder_size_mm2": feederSize,
      "total_routed_length_m": route.values["total_length_m"]!,
      "plan_error_count": vv["error_count"]!,
      "plan_warning_count": vv["warning_count"]!,
      "boq_item_count": takeoff.values["item_count"]!,
      "boq_grand_total_egp": priced.values["grand_total_egp"]!,
      "result_count": results.length.toDouble(),
      "missing_count": 0,
    },
    steps: steps,
    assumptions: assumptions,
    warningKeys: const ["warn_ai_assist"],
    references: const [
      "Phase 10 pipeline over Phases 1–9 calculators; every number traces to a result_id in details.results",
      "Elsewedy Power Cables Catalogue (PDF 2024) — approved Egyptian reference (Mohamed, 2026-12-04) for cable sizing",
    ],
    clauseRefs: clauseRefsFor("ai_design_package"),
    ok: packageOk,
    details: {
      "complete": true,
      "brief": b.toMap(),
      "results": results,
      "plan": plan.toJson(),
      "boq_items": priced.details["items"],
      "cable_schedule": cableSched.details["cables"] ?? const [],
      "fixes": fixes,
      "summary_en": summaryEn,
      "summary_ar": summaryAr,
      "follow_up_questions": const {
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
      },
      "language": lang,
      "warnings_en": warningsEn,
      if (parseResult != null) "parse": parseResult.toJson(),
    },
  );
}

// ---------------------------------------------------------------------------
// Codes Library Q&A
// ---------------------------------------------------------------------------

const Map<String, List<String>> _synonyms = {
  "cable": ["كابل", "conductor"], "كابل": ["cable", "conductor"],
  "breaker": ["قاطع", "mcb"], "قاطع": ["breaker", "mcb"],
  "rcd": ["تسرب", "residual"], "تسرب": ["rcd", "residual"],
  "lux": ["لوكس", "اضاءه"], "لوكس": ["lux", "illuminance"],
  "اضاءه": ["lighting", "illuminance", "lux"],
  "lighting": ["اضاءه", "illuminance"],
  "detector": ["كاشف", "smoke"], "كاشف": ["detector", "smoke"],
  "earthing": ["تاريض", "ارضي"], "earth": ["تاريض", "earthing"],
  "تاريض": ["earthing", "earth"], "ارضي": ["earthing", "earth"],
  "panel": ["لوحه", "distribution"], "لوحه": ["panel", "distribution"],
  "transformer": ["محول"], "محول": ["transformer"],
  "generator": ["مولد"], "مولد": ["generator"],
  "battery": ["بطاريه"], "بطاريه": ["battery"],
  "fire": ["حريق", "detector"], "حريق": ["fire", "detector"],
  "camera": ["كاميرا", "cctv"], "كاميرا": ["camera", "cctv"],
  "voltage": ["جهد"], "جهد": ["voltage"],
  "drop": ["هبوط", "voltage"], "هبوط": ["drop", "voltage"],
  "disconnection": ["فصل"], "فصل": ["disconnection"],
  "insulation": ["عزل"], "عزل": ["insulation"],
  "socket": ["بريزه", "outlet"], "بريزه": ["socket", "outlet"],
  "busbar": ["بار", "قضيب"], "بار": ["busbar"],
  "selectivity": ["انتقائيه"], "انتقائيه": ["selectivity"],
  "short": ["قصر", "fault"], "قصر": ["short", "circuit", "fault"],
  "fault": ["قصر", "عطل"], "عطل": ["fault"],
  "ups": ["بطاريه", "battery"],
  "pf": ["معامل", "قدره"], "قدره": ["power", "factor"],
  "emergency": ["طوارئ"], "طوارئ": ["emergency"],
  "test": ["اختبار", "testing"], "اختبار": ["test", "testing"],
  "loop": ["حلقه", "impedance"], "حلقه": ["loop", "impedance"],
  "impedance": ["معاوقه", "zs"], "معاوقه": ["impedance", "zs"],
  "sounder": ["سارينه", "alarm"], "سارينه": ["sounder", "alarm"],
  "motor": ["موتور", "محرك"], "موتور": ["motor"],
  "protection": ["حمايه"], "حمايه": ["protection"],
  "current": ["تيار"], "تيار": ["current"],
  "size": ["مقاس", "sizing"], "مقاس": ["size", "sizing"],
  "ampacity": ["تحمل", "تيار"], "تحمل": ["ampacity", "current"],
};

final Map<String, List<String>> _synonymsNorm = {
  for (final e in _synonyms.entries)
    normalizeAiText(e.key): [for (final s in e.value) normalizeAiText(s)]
};

String _expandedQuery(String question) {
  final expanded = <String>[];
  for (final token in tokenize(normalizeAiText(question))) {
    if (!expanded.contains(token)) expanded.add(token);
    for (final synonym in _synonymsNorm[token] ?? const <String>[]) {
      if (!expanded.contains(synonym)) expanded.add(synonym);
    }
  }
  return expanded.join(" ");
}

/// Answer a question from Codes Library summaries only, with citations.
///
/// Uses the Phase 2 keyword search with AR/EN synonym expansion.
/// Every answer line cites the standard code + clause ref_label and
/// quotes the library's own (originally written) summary — no
/// external or invented code text.
CalcResult codesQa({
  required String question,
  required CodesDataset dataset,
  int limit = 5,
}) {
  if (question.trim().isEmpty) {
    _fail("question", "err_required", "must be a non-empty question");
  }
  if (limit < 1) _fail("limit", "err_range", "limit must be >= 1");
  final expanded = _expandedQuery(question);
  final hits = searchCodes(dataset, expanded, limit: max(limit * 3, limit));
  final answers = <Map<String, dynamic>>[];
  final refs = <ClauseRef>[];
  for (final hit in hits) {
    if (hit.kind != "clause" || hit.clause == null) continue;
    final clause = hit.clause!;
    final standard = hit.standard;
    final citation =
        "${clause.refLabel} (${standard?.code ?? clause.standardId})";
    answers.add({
      "clause_id": clause.id,
      "standard_id": clause.standardId,
      "standard_code": standard?.code ?? clause.standardId,
      "ref_label": clause.refLabel,
      "section": clause.section,
      "title_en": clause.titleEn,
      "title_ar": clause.titleAr,
      "topic": clause.topic,
      "summary_en": clause.summaryEn,
      "summary_ar": clause.summaryAr,
      "applicability_en": clause.applicabilityEn,
      "applicability_ar": clause.applicabilityAr,
      "verification_status": clause.verificationStatus,
      "calculator_ids": clause.calculatorIds,
      "score": hit.score,
      "citation": citation,
    });
    refs.add(ClauseRef(
      clauseId: clause.id,
      standardId: clause.standardId,
      refLabel: clause.refLabel,
      topic: clause.topic,
    ));
    if (answers.length >= limit) break;
  }

  final String answerEn;
  final String answerAr;
  final warningKeys = <String>[];
  if (answers.isNotEmpty) {
    final linesEn = ["From the Codes Library:"];
    final linesAr = ["من مكتبة الأكواد:"];
    for (final a in answers) {
      linesEn.add("- ${a["citation"]} — ${a["title_en"]}: ${a["summary_en"]} "
          "[verification: ${a["verification_status"]}]");
      linesAr.add("- ${a["citation"]} — ${a["title_ar"]}: ${a["summary_ar"]} "
          "[حالة التحقق: ${a["verification_status"]}]");
    }
    answerEn = linesEn.join("\n");
    answerAr = linesAr.join("\n");
    if (answers.any((a) => a["verification_status"] != "verified")) {
      warningKeys.add("warn_ai_codes_verify");
    }
  } else {
    answerEn = "No Codes Library entry matches this question. Try keywords "
        "such as: cable sizing, breaker, RCD, voltage drop, detector, "
        "earthing, disconnection.";
    answerAr = "مفيش بند في مكتبة الأكواد مطابق للسؤال ده. جرّب كلمات زي: "
        "مقاس كابل، قاطع، تسرب، هبوط جهد، كاشف، تأريض، فصل.";
    warningKeys.add("warn_ai_no_match");
  }

  return CalcResult(
    calculator: "ai_codes_qa",
    inputs: {"Question": question, "Expanded query": expanded, "Limit": "$limit"},
    values: {
      "answer_count": answers.length.toDouble(),
      "top_score": answers.isEmpty ? 0 : (answers.first["score"] as num).toDouble(),
    },
    steps: [
      "Synonym-expanded query: $expanded",
      "${answers.length} cited clause answer(s) assembled from library summaries only.",
    ],
    assumptions: const [
      "Answers quote the Codes Library's originally written summaries; "
          "no licensed code text is reproduced.",
    ],
    warningKeys: warningKeys,
    references: const ["Electro Engineer Codes Library (knowledge_core seed dataset)"],
    clauseRefs: refs,
    ok: answers.isNotEmpty,
    details: {
      "answers": answers,
      "language": detectLanguage(question),
      "answer_en": answerEn,
      "answer_ar": answerAr,
      "citations": [for (final a in answers) a["citation"]],
    },
  );
}

// ---------------------------------------------------------------------------
// Project Q&A (deterministic lookups over stored results)
// ---------------------------------------------------------------------------

/// A stored calculation feeding project Q&A (title + result).
class AiProjectCalc {
  final String title;
  final CalcResult result;
  const AiProjectCalc(this.title, this.result);
}

/// Calculations of a saved [Project] in Q&A shape.
List<AiProjectCalc> aiCalcsFromProject(Project project) => [
      for (final c in project.calculations) AiProjectCalc(c.title, c.result)
    ];

/// Result entries of an AI design package in Q&A shape.
List<AiProjectCalc> aiCalcsFromPackage(CalcResult package) => [
      for (final e in (package.details["results"] as List? ?? const []))
        AiProjectCalc(
          "${(e as Map)["result_id"] ?? e["calculator"]}",
          CalcResult.fromJson(Map<String, dynamic>.from(e)),
        )
    ];

const Map<String, String> _calcAliases = {
  "cable_sizing": "size_cable",
  "lighting": "lumen_method",
  "transformer_sizing": "size_transformer",
  "generator_sizing": "size_generator",
  "ups_sizing": "size_ups",
  "earthing": "earthing_resistance",
  "fire_loop": "fire_loop_design",
  "fire_battery": "fire_alarm_battery",
  "access_control": "access_control_budget",
};

String _calcId(AiProjectCalc calc) =>
    _calcAliases[calc.result.calculator] ?? calc.result.calculator;

dynamic _calcGet(AiProjectCalc calc, String key) =>
    calc.result.values[key] ?? calc.result.details[key];

List<Map<String, dynamic>> _calcCircuits(AiProjectCalc calc) {
  final circuits = _calcGet(calc, "circuits");
  if (circuits is! List) return const [];
  return [
    for (final c in circuits)
      if (c is Map) Map<String, dynamic>.from(c)
  ];
}

AiProjectCalc? _latest(List<AiProjectCalc> calcs, String calculator) {
  AiProjectCalc? found;
  for (final c in calcs) {
    if (_calcId(c) == calculator) found = c;
  }
  return found;
}

String _fmtNum(dynamic value) {
  if (value == null) return "—";
  if (value is bool) return value ? "yes" : "no";
  if (value is num) {
    final v = value.toDouble();
    return v.abs() < 10000 ? fmtG(v) : fmtMoney(v);
  }
  return "$value";
}

const List<(String, List<String>)> _projectIntents = [
  ("incomer", ["incomer", "incoming", "main breaker", "رئيسي", "الدخول", "دخول"]),
  ("failed_circuits", ["failed", "failing", "fail", "فشل", "فاشل", "مشاكل", "فحوصات", "اخطاء", "errors"]),
  ("cable_schedule", ["cable schedule", "جدول الكابلات", "جدول كابلات"]),
  ("cable_size", ["cable", "كابل", "كابلات", "مقاس", "why", "ليه", "لماذا"]),
  ("boq_total", ["boq", "cost", "price", "مقايسه", "تكلفه", "سعر", "اجمالي", "total"]),
  ("demand", ["demand", "load", "current", "حمل", "تيار", "طلب"]),
  ("lighting", ["lighting", "lux", "luminaire", "اضاءه", "كشاف", "لوكس", "كشافات"]),
  ("transformer", ["transformer", "محول"]),
  ("generator", ["generator", "مولد"]),
  ("ups", ["ups", "بطاريه"]),
  ("pf", ["power factor", "pf", "معامل القدره", "قدره"]),
  ("earthing", ["earthing", "earth", "تاريض", "ارضي"]),
  ("summary", ["summary", "overview", "ملخص", "نظره", "مشروع", "project"]),
];

String _projectIntent(String question) {
  final norm = normalizeAiText(question);
  for (final (intent, keywords) in _projectIntents) {
    if (keywords.any((k) => norm.contains(normalizeAiText(k)))) return intent;
  }
  return "unknown";
}

/// Answer a question about a saved project from its stored results.
///
/// Deterministic lookups only: every number in the answer is copied
/// from a stored calculation value (or a count of stored items) and
/// the source calculation + its clause refs are reported.
CalcResult aiProjectQa({
  required String question,
  required List<AiProjectCalc> calcs,
}) {
  if (question.trim().isEmpty) {
    _fail("question", "err_required", "must be a non-empty question");
  }
  if (calcs.isEmpty) {
    _fail("project.calculations", "err_required",
        "project carries no stored calculations");
  }
  final intent = _projectIntent(question);
  final lang = detectLanguage(question);
  final sources = <Map<String, dynamic>>[];
  final refs = <ClauseRef>[];
  var answerEn = "";
  var answerAr = "";
  var found = true;
  final extra = <String, double>{};

  void source(AiProjectCalc calc, Map<String, dynamic> used) {
    sources.add({
      "title": calc.title,
      "calculator": _calcId(calc),
      "values_used": used,
      "clause_refs": calc.result.clauseRefs.map((c) => c.toJson()).toList(),
    });
    refs.addAll(calc.result.clauseRefs);
  }

  final panel = _latest(calcs, "panel_design");

  if (intent == "incomer" && panel != null) {
    final incoming = _calcGet(panel, "incoming_in_a");
    final demandA = _calcGet(panel, "demand_current_a");
    final device = _calcGet(panel, "incoming_device_type");
    source(panel, {
      "incoming_in_a": incoming,
      "demand_current_a": demandA,
      "incoming_device_type": device,
    });
    answerEn = "The incomer is ${_fmtNum(incoming)} A"
        "${device != null ? ' ($device)' : ''} for a demand current of "
        "${_fmtNum(demandA)} A (source: ${panel.title}).";
    answerAr = "القاطع الرئيسي ${_fmtNum(incoming)} أمبير"
        "${device != null ? ' ($device)' : ''} لتيار طلب "
        "${_fmtNum(demandA)} أمبير (المصدر: ${panel.title}).";
    if (incoming is num) extra["incoming_in_a"] = incoming.toDouble();
  } else if (intent == "failed_circuits") {
    final failed = <Map<String, dynamic>>[];
    if (panel != null) {
      for (final circuit in _calcCircuits(panel)) {
        if (circuit["ok"] == false) failed.add(circuit);
      }
      source(panel, {
        "circuits_failed": _calcGet(panel, "circuits_failed"),
        "circuits_passed": _calcGet(panel, "circuits_passed"),
      });
    }
    final failedCalcs = calcs.where((c) => !c.result.ok).length;
    extra["failed_circuit_count"] = failed.length.toDouble();
    extra["failed_calculation_count"] = failedCalcs.toDouble();
    if (failed.isNotEmpty) {
      final names = failed
          .map((c) => "${c["name"]}: Ib ${_fmtNum(c["ib_a"])} A, "
              "${c["breaker_curve"]}${_fmtNum(c["breaker_in_a"])}, "
              "cable ${_fmtNum(c["cable_size_mm2"])} mm², "
              "VD ${_fmtNum(c["vd_pct"])}%")
          .join("; ");
      answerEn = "${failed.length} circuit(s) failed checks: $names (source: ${panel!.title}).";
      answerAr = "${failed.length} دايرة فشلت في الفحوصات: $names (المصدر: ${panel.title}).";
    } else if (panel != null) {
      answerEn = "No circuits failed: ${_fmtNum(_calcGet(panel, "circuits_passed"))} "
          "circuit(s) passed all checks (source: ${panel.title}).";
      answerAr = "مفيش دواير فاشلة: ${_fmtNum(_calcGet(panel, "circuits_passed"))} "
          "دايرة عدّت كل الفحوصات (المصدر: ${panel.title}).";
    } else {
      found = false;
    }
  } else if (intent == "cable_schedule") {
    final sched = _latest(calcs, "cable_schedule");
    if (sched != null) {
      final cables = (_calcGet(sched, "cables") as List? ?? const [])
          .whereType<Map>()
          .map((c) => Map<String, dynamic>.from(c))
          .toList();
      final total = _calcGet(sched, "total_length_m") ??
          _calcGet(sched, "total_length_with_waste_m");
      source(sched, {"cable_count": cables.length, "total_length_m": total});
      final lines = cables
          .take(12)
          .map((c) => "${c["from"]} -> ${c["to"]}: ${_fmtNum(c["size_mm2"])} mm², "
              "${_fmtNum(c["length_with_waste_m"] ?? c["length_m"])} m")
          .join("; ");
      answerEn = "Cable schedule (${cables.length} cable(s), total ${_fmtNum(total)} m): $lines.";
      answerAr = "جدول الكابلات (${cables.length} كابل، الإجمالي ${_fmtNum(total)} م): $lines.";
      extra["cable_count"] = cables.length.toDouble();
    } else {
      found = false;
    }
  } else if (intent == "cable_size" && panel != null) {
    final circuits = _calcCircuits(panel);
    final normQ = normalizeAiText(question);
    final matched = circuits
        .where((c) => tokenize(normalizeAiText("${c["name"] ?? ""}"))
            .where((t) => t.length > 2)
            .any(normQ.contains))
        .toList();
    final chosen = matched.isNotEmpty ? matched : circuits;
    final used = <String, dynamic>{};
    final lines = <String>[];
    for (final c in chosen) {
      used["${c["name"]}"] = {
        "cable_size_mm2": c["cable_size_mm2"],
        "ib_a": c["ib_a"],
        "breaker_in_a": c["breaker_in_a"],
        "iz_a": c["iz_a"],
        "vd_pct": c["vd_pct"],
      };
      lines.add("${c["name"]}: ${_fmtNum(c["cable_size_mm2"])} mm² "
          "(Ib ${_fmtNum(c["ib_a"])} A, In ${_fmtNum(c["breaker_in_a"])} A, "
          "Iz ${_fmtNum(c["iz_a"])} A, VD ${_fmtNum(c["vd_pct"])}%)");
    }
    source(panel, used);
    final joined = lines.join("; ");
    answerEn = "Cable sizes from the panel design (Ib ≤ In ≤ Iz, VD and "
        "protection checks in ${panel.title}): $joined.";
    answerAr = "مقاسات الكابلات من تصميم اللوحة (Ib ≤ In ≤ Iz وفحوصات "
        "هبوط الجهد والحماية في ${panel.title}): $joined.";
    extra["circuit_count"] = chosen.length.toDouble();
  } else if (intent == "boq_total") {
    final priced = _latest(calcs, "boq_pricing");
    if (priced != null) {
      final total = _calcGet(priced, "grand_total_egp");
      final subtotal = _calcGet(priced, "subtotal_egp");
      source(priced, {"grand_total_egp": total, "subtotal_egp": subtotal});
      answerEn = "BOQ grand total is ${_fmtNum(total)} EGP "
          "(subtotal ${_fmtNum(subtotal)} EGP, seed-rate estimate; "
          "source: ${priced.title}).";
      answerAr = "إجمالي المقايسة ${_fmtNum(total)} جنيه "
          "(قبل الإضافات ${_fmtNum(subtotal)} جنيه، تقدير بأسعار "
          "مبدئية؛ المصدر: ${priced.title}).";
      if (total is num) extra["boq_grand_total_egp"] = total.toDouble();
    } else {
      found = false;
    }
  } else if (intent == "demand") {
    final sched = _latest(calcs, "load_schedule") ?? panel;
    if (sched != null) {
      final used = <String, dynamic>{
        "demand_kw": _calcGet(sched, "demand_kw"),
        "demand_kva": _calcGet(sched, "demand_kva"),
        "demand_current_a": _calcGet(sched, "demand_current_a"),
      };
      source(sched, used);
      answerEn = "Demand load: ${_fmtNum(used["demand_kw"])} kW / "
          "${_fmtNum(used["demand_kva"])} kVA / "
          "${_fmtNum(used["demand_current_a"])} A (source: ${sched.title}).";
      answerAr = "حمل الطلب: ${_fmtNum(used["demand_kw"])} كيلو واط / "
          "${_fmtNum(used["demand_kva"])} كيلو فولت أمبير / "
          "${_fmtNum(used["demand_current_a"])} أمبير (المصدر: ${sched.title}).";
      for (final e in used.entries) {
        if (e.value is num) extra[e.key] = (e.value as num).toDouble();
      }
    } else {
      found = false;
    }
  } else if (intent == "lighting") {
    final light = _latest(calcs, "lighting_layout") ??
        _latest(calcs, "lumen_method") ??
        _latest(calcs, "drawing_suggest_layout");
    if (light != null) {
      final count = _calcGet(light, "n_installed") ?? _calcGet(light, "luminaire_count");
      final eavg = _calcGet(light, "e_avg_lux") ?? _calcGet(light, "achieved_lux");
      final watts = _calcGet(light, "total_power_w") ?? _calcGet(light, "total_w");
      source(light, {
        "luminaire_count": count,
        "e_avg_lux": eavg,
        "total_power_w": watts,
      });
      answerEn = "Lighting: ${_fmtNum(count)} luminaire(s), average "
          "${_fmtNum(eavg)} lx, ${_fmtNum(watts)} W "
          "(source: ${light.title}).";
      answerAr = "الإضاءة: ${_fmtNum(count)} كشاف، متوسط "
          "${_fmtNum(eavg)} لوكس، ${_fmtNum(watts)} واط "
          "(المصدر: ${light.title}).";
      if (count is num) extra["luminaire_count"] = count.toDouble();
      if (eavg is num) extra["e_avg_lux"] = eavg.toDouble();
      if (watts is num) extra["total_power_w"] = watts.toDouble();
    } else {
      found = false;
    }
  } else if (const {"transformer", "generator", "ups", "pf", "earthing"}
      .contains(intent)) {
    final calcId = const {
      "transformer": "size_transformer",
      "generator": "size_generator",
      "ups": "size_ups",
      "pf": "pf_correction",
      "earthing": "earthing_resistance",
    }[intent]!;
    final calc = _latest(calcs, calcId);
    if (calc != null) {
      final headlineKeys = const {
        "size_transformer": ["selected_kva", "loading_pct"],
        "size_generator": ["selected_kva", "voltage_dip_pct"],
        "size_ups": ["selected_kva", "total_blocks"],
        "pf_correction": ["bank_kvar", "steps_count", "pf_after"],
        "earthing_resistance": ["resistance_ohm", "required_rods"],
      }[calcId]!;
      final used = <String, dynamic>{};
      for (final k in headlineKeys) {
        var v = _calcGet(calc, k);
        // Dart value-key aliases for the same headline quantities.
        if (v == null && k == "pf_after") v = _calcGet(calc, "achieved_pf");
        if (v == null && k == "resistance_ohm") v = _calcGet(calc, "r_rods_ohm");
        used[k] = v;
      }
      source(calc, used);
      final detail = used.entries.map((e) => "${e.key} = ${_fmtNum(e.value)}").join(", ");
      answerEn = "${calc.title}: $detail.";
      answerAr = "${calc.title}: $detail.";
      for (final e in used.entries) {
        if (e.value is num) extra[e.key] = (e.value as num).toDouble();
      }
    } else {
      found = false;
    }
  } else if (intent == "summary") {
    final byCalc = <String, int>{};
    for (final c in calcs) {
      byCalc[_calcId(c)] = (byCalc[_calcId(c)] ?? 0) + 1;
    }
    final failedN = calcs.where((c) => !c.result.ok).length;
    final keys = byCalc.keys.toList()..sort();
    final listing = keys.map((k) => "$k x${byCalc[k]}").join(", ");
    answerEn = "The project stores ${calcs.length} calculation(s) ($listing); "
        "$failedN with failed checks.";
    answerAr = "المشروع فيه ${calcs.length} حساب محفوظ ($listing)؛ "
        "$failedN منها فيها فحوصات فاشلة.";
    extra["calculation_count"] = calcs.length.toDouble();
    extra["failed_calculation_count"] = failedN.toDouble();
    for (final c in calcs) {
      source(c, const {});
    }
  } else {
    found = false;
  }

  final warningKeys = <String>[];
  if (!found || answerEn.isEmpty) {
    found = false;
    final available = (calcs.map(_calcId).toSet().toList()..sort()).join(", ");
    answerEn = "I could not answer that from the stored project results. "
        "Available calculations: $available. Ask about the incomer, "
        "failed circuits, cable sizes, demand load, lighting or the BOQ total.";
    answerAr = "مش قادر أجاوب على ده من نتائج المشروع المحفوظة. "
        "الحسابات المتاحة: $available. اسأل عن القاطع الرئيسي، "
        "الدواير الفاشلة، مقاسات الكابلات، الحمل، الإضاءة أو إجمالي المقايسة.";
    warningKeys.add("warn_ai_project_no_answer");
  }

  return CalcResult(
    calculator: "ai_project_qa",
    inputs: {"Question": question, "Intent": intent, "Language": lang},
    values: {
      "source_count": sources.length.toDouble(),
      ...extra,
    },
    steps: ["Intent: $intent; answered from ${sources.length} stored calculation(s)."],
    assumptions: const [
      "Answers copy stored result values only; counts are counts of stored items."
    ],
    warningKeys: warningKeys,
    references: const ["Stored Electro Engineer project calculations (Phases 1–9 results)"],
    clauseRefs: refs,
    ok: found,
    details: {
      "intent": intent,
      "answer_en": answerEn,
      "answer_ar": answerAr,
      "answer": lang == "ar" ? answerAr : answerEn,
      "sources": sources,
      "found": found,
    },
  );
}

// ---------------------------------------------------------------------------
// Number guard (LLM post-check)
// ---------------------------------------------------------------------------

final RegExp _numberRe = RegExp(r"-?\d+(?:\.\d+)?");

// String fields whose embedded numbers count as tool-output numbers
// (worked steps, summaries, answers, messages). Identifiers and
// citations (result ids, clause labels, dates) are excluded so their
// incidental digits cannot legitimise invented engineering values.
const Set<String> _guardStringKeys = {
  "steps", "summary_en", "summary_ar", "answer_en", "answer_ar",
  "answer", "message", "warnings", "assumptions", "summary",
};

void _collectAllowedNumbers(dynamic node, List<double> out, [String key = ""]) {
  if (node is bool) return;
  if (node is num) {
    out.add(node.toDouble());
  } else if (node is String) {
    if (_guardStringKeys.contains(key)) {
      for (final m in _numberRe.allMatches(foldDigits(node))) {
        final v = double.tryParse(m.group(0)!);
        if (v != null) out.add(v);
      }
    }
  } else if (node is Map) {
    node.forEach((k, v) => _collectAllowedNumbers(v, out, "$k"));
  } else if (node is List) {
    out.add(node.length.toDouble());
    for (final v in node) {
      _collectAllowedNumbers(v, out, key);
    }
  }
}

bool _numberAllowed(double value, int decimals, List<double> allowed) {
  final tol = 0.5 * pow(10, -decimals) + 1e-9;
  return allowed.any((c) => (value - c).abs() <= tol);
}

class GuardReport {
  final bool ok;
  final int checkedNumbers;
  final List<double> disallowedNumbers;
  final int strippedSentences;
  final String cleanedText;
  final bool usable;
  const GuardReport({
    required this.ok,
    required this.checkedNumbers,
    required this.disallowedNumbers,
    required this.strippedSentences,
    required this.cleanedText,
    required this.usable,
  });
}

List<String> _splitSentences(String text) {
  // Mirrors Python re.split(r"(?<=[.!؟?])\s+|\n+"): split after
  // sentence punctuation followed by whitespace, and on newlines.
  final parts = <String>[];
  final buf = StringBuffer();
  final chars = text.runes.toList();
  var i = 0;
  while (i < chars.length) {
    final ch = chars[i];
    if (ch == 0x0A) {
      parts.add(buf.toString());
      buf.clear();
      while (i < chars.length && chars[i] == 0x0A) {
        i++;
      }
      continue;
    }
    buf.writeCharCode(ch);
    if ((ch == 0x2E || ch == 0x21 || ch == 0x3F || ch == 0x61F) &&
        i + 1 < chars.length &&
        (chars[i + 1] == 0x20 || chars[i + 1] == 0x09)) {
      parts.add(buf.toString());
      buf.clear();
      i++;
      while (i < chars.length && (chars[i] == 0x20 || chars[i] == 0x09)) {
        i++;
      }
      continue;
    }
    i++;
  }
  parts.add(buf.toString());
  return parts.where((s) => s.trim().isNotEmpty).toList();
}

/// Strip/flag LLM sentences whose numbers are absent from tool outputs.
///
/// Allowed numbers are every numeric value inside [toolOutputs],
/// every number inside its step/summary/answer strings, and every
/// list length (counts). A number in [text] is allowed when it
/// matches an allowed value within rounding tolerance for its
/// displayed decimals.
GuardReport guardLlmAnswer(String text, dynamic toolOutputs) {
  final allowed = <double>[];
  _collectAllowedNumbers(toolOutputs, allowed);
  final sentences = _splitSentences(text);
  final kept = <String>[];
  final disallowed = <double>[];
  var checked = 0;
  var stripped = 0;
  for (final sentence in sentences) {
    var bad = false;
    for (final m in _numberRe.allMatches(foldDigits(sentence))) {
      final raw = m.group(0)!;
      checked++;
      final value = double.parse(raw);
      final decimals = raw.contains(".") ? raw.split(".")[1].length : 0;
      if (!_numberAllowed(value, decimals, allowed)) {
        disallowed.add(value);
        bad = true;
      }
    }
    if (bad) {
      stripped++;
    } else {
      kept.add(sentence.trim());
    }
  }
  final cleaned = kept.join(" ").trim();
  return GuardReport(
    ok: stripped == 0,
    checkedNumbers: checked,
    disallowedNumbers: disallowed,
    strippedSentences: stripped,
    cleanedText: cleaned,
    usable: cleaned.isNotEmpty,
  );
}

/// Calculator wrapper around [guardLlmAnswer] (parity vector BA).
CalcResult guardNumbers({required String text, dynamic toolOutputs}) {
  final report = guardLlmAnswer(text, toolOutputs);
  return CalcResult(
    calculator: "ai_number_guard",
    inputs: {"Text": text},
    values: {
      "checked_numbers": report.checkedNumbers.toDouble(),
      "disallowed_count": report.disallowedNumbers.length.toDouble(),
      "stripped_sentences": report.strippedSentences.toDouble(),
    },
    steps: [
      "Checked ${report.checkedNumbers} number(s); "
          "${report.disallowedNumbers.length} disallowed; "
          "${report.strippedSentences} sentence(s) stripped."
    ],
    assumptions: const [
      "Allowed numbers = tool-output values, numbers inside tool "
          "strings, and list lengths; matching allows display rounding."
    ],
    warningKeys: report.ok ? const [] : const ["warn_ai_guard"],
    references: const ["Phase 10 number guard: LLM output may only rephrase tool results"],
    clauseRefs: clauseRefsFor("ai_number_guard"),
    // ok means every number was allowed; details["usable"] separately
    // says a cleaned text remains after stripping.
    ok: report.ok,
    details: {
      "disallowed_numbers": report.disallowedNumbers,
      "cleaned_text": report.cleanedText,
      "usable": report.usable,
    },
  );
}

// ---------------------------------------------------------------------------
// Deterministic chat routing (backend LLM wraps this)
// ---------------------------------------------------------------------------

const List<String> _designHints = [
  "صمم", "تصميم", "design", "احسب", "عايز", "محتاج", "اريد", "أريد",
];

/// Route a chat question to the deterministic tools.
///
/// Project questions (when project calculations are supplied) go to
/// [aiProjectQa]; brief-like text goes to [designPackage];
/// everything else goes to [codesQa] (needs [dataset]). The result
/// embeds the tool result in details["tool"] so the backend LLM
/// layer can rephrase it under the number guard.
CalcResult aiAnswer({
  required String question,
  List<AiProjectCalc>? projectCalcs,
  CodesDataset? dataset,
}) {
  if (question.trim().isEmpty) {
    _fail("question", "err_required", "must be a non-empty question");
  }
  final lang = detectLanguage(question);
  final CalcResult tool;
  final String intent;
  final String answerEn;
  final String answerAr;
  if (projectCalcs != null &&
      projectCalcs.isNotEmpty &&
      _projectIntent(question) != "unknown") {
    tool = aiProjectQa(question: question, calcs: projectCalcs);
    intent = "project:${tool.details["intent"]}";
    answerEn = tool.details["answer_en"] as String;
    answerAr = tool.details["answer_ar"] as String;
  } else {
    final parsed = parseBriefText(question);
    final briefMap = parsed.details["brief"] as Map;
    final normQ = normalizeAiText(question);
    final briefLike = briefMap["length_m"] != null ||
        (parsed.values["load_count"] ?? 0) > 0 ||
        (parsed.values["socket_count"] ?? 0) > 0 ||
        (_designHints.any((h) => normQ.contains(normalizeAiText(h))) &&
            briefMap["space_type"] != null);
    if (briefLike) {
      tool = designPackage(text: question);
      intent = "design";
      if (tool.details["complete"] == true) {
        answerEn = tool.details["summary_en"] as String;
        answerAr = tool.details["summary_ar"] as String;
      } else {
        final questions = tool.details["questions"] as Map;
        answerEn = "I need a bit more before designing:\n- "
            "${(questions["en"] as List).join('\n- ')}";
        answerAr = "محتاج شوية تفاصيل قبل التصميم:\n- "
            "${(questions["ar"] as List).join('\n- ')}";
      }
    } else {
      if (dataset == null) {
        _fail("dataset", "err_required",
            "Codes Library dataset is required for codes questions");
      }
      tool = codesQa(question: question, dataset: dataset);
      intent = "codes";
      answerEn = tool.details["answer_en"] as String;
      answerAr = tool.details["answer_ar"] as String;
    }
  }
  return CalcResult(
    calculator: "ai_answer",
    inputs: {
      "Question": question,
      "Language": lang,
      "Has project": "${projectCalcs != null}",
    },
    values: const {},
    steps: ["Routed to ${tool.calculator} (intent $intent)."],
    assumptions: const ["Deterministic routing; numbers come from the tool result only."],
    warningKeys: tool.warningKeys,
    references: const ["Phase 10 AI Engineer (engine-grounded assistant)"],
    clauseRefs: tool.clauseRefs,
    ok: tool.ok,
    details: {
      "intent": intent,
      "language": lang,
      "answer": lang == "ar" ? answerAr : answerEn,
      "answer_en": answerEn,
      "answer_ar": answerAr,
      "tool_calculator": tool.calculator,
      "tool": tool.toJson(),
      "follow_up_questions": tool.details["follow_up_questions"] ??
          const {
            "en": [
              "Design an office 6x4 with 2 AC units and 6 sockets.",
              "What does the code say about RCD protection?",
              "Which circuits failed checks?",
            ],
            "ar": [
              "صمم مكتب 6×4 فيه 2 تكييف و6 برايز.",
              "الكود بيقول إيه عن حماية التسرب؟",
              "إيه الدواير اللي فشلت في الفحوصات؟",
            ],
          },
    },
  );
}
