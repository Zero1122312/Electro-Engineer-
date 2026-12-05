/// BOQ & reports mirror (Phase 8) — Dart counterpart of
/// calculation_engine/boq.py. Takeoff, pricing, cable-schedule and
/// report-pack formulas (including the seed-rate patterns) are kept
/// identical so the shared reference vectors (cases AP-AR in
/// calculation_engine/reference_vectors.json) reproduce in both
/// engines.
///
/// Seed rates are typical Egyptian market estimates for budgeting
/// only — see docs/TABLE_VERIFICATION.md §2.32.
library;

import "calc_result.dart";
import "verification.dart";
import "clause_links.dart";

const List<String> boqSections = [
  "panels",
  "cables",
  "lighting",
  "fire",
  "elv",
  "power",
  "earthing",
];

final Map<double, double> _cableRate3c = {
  1.5: 45.0,
  2.5: 70.0,
  4: 105.0,
  6: 150.0,
  10: 240.0,
  16: 370.0,
  25: 560.0,
  35: 760.0,
  50: 1080.0,
  70: 1500.0,
  95: 2000.0,
  120: 2500.0,
  150: 3100.0,
  185: 3800.0,
  240: 4900.0,
  300: 6100.0,
};
final Map<int, double> _coreFactor = {1: 0.42, 2: 0.72, 3: 1.0, 4: 1.28, 5: 1.55};

/// code -> (descriptionEn, descriptionAr, unit, rateEgp)
const Map<String, (String, String, String, double)> equipmentRates = {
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
  // Phase 9 drawing-plan accessories (routed quantities).
  "CONDUIT-20": ("PVC conduit 20 mm", "ماسورة PVC 20 مم", "m", 35.0),
  "CONDUIT-25": ("PVC conduit 25 mm", "ماسورة PVC 25 مم", "m", 45.0),
  "CONDUIT-32": ("PVC conduit 32 mm", "ماسورة PVC 32 مم", "m", 60.0),
  "TRUNK-50": ("PVC trunking 50 mm", "ترانك PVC 50 مم", "m", 180.0),
  "JBOX": ("Junction box", "علبة توصيل", "no", 60.0),
  "SKT-13A": ("Socket outlet 13 A", "بريزة 13 أمبير", "no", 350.0),
  "SW-1G": ("Switch 1-gang", "مفتاح 1 خط", "no", 250.0),
};

String _fmtSize(double size) =>
    size == size.roundToDouble() ? "${size.toInt()}" : "$size";

double _round2(double x) => (x * 100 + 1e-7).round() / 100;

/// Resolve a rate code to (descEn, descAr, unit, rateEgp), or null.
(String, String, String, double)? seedRateFor(String code) {
  final eq = equipmentRates[code];
  if (eq != null) return eq;
  if (code.startsWith("CAB-")) {
    final parts = code.split("-");
    if (parts.length != 3) return null;
    final size = double.tryParse(parts[1]);
    final cores = int.tryParse(parts[2].replaceAll("C", ""));
    if (size == null || cores == null) return null;
    var base = _cableRate3c[size];
    if (base == null) {
      final known = _cableRate3c.keys.toList()..sort();
      var nearest = known.first;
      for (final s in known) {
        if ((s - size).abs() < (nearest - size).abs()) nearest = s;
      }
      base = _cableRate3c[nearest]! * size / nearest;
    }
    final rate = _round2(base * (_coreFactor[cores] ?? 1.0));
    return (
      "Cable ${_fmtSize(size)} mm² $cores-core Cu",
      "كابل ${_fmtSize(size)} مم² $cores قلب نحاس",
      "m",
      rate
    );
  }
  if (code.startsWith("BRK-")) {
    final parts = code.split("-");
    if (parts.length != 4) return null;
    final poles = int.tryParse(parts[1].replaceAll("P", ""));
    final inA = double.tryParse(parts[3]);
    if (poles == null || inA == null) return null;
    final rate = _round2((350.0 + 9.0 * inA) * (1.0 + 0.55 * (poles - 1)));
    return (
      "MCB ${poles}P curve ${parts[2]} ${_fmtSize(inA)} A",
      "قاطع $poles قطب منحنى ${parts[2]} ${_fmtSize(inA)} أمبير",
      "no",
      rate
    );
  }
  return null;
}

class BoqItem {
  final String code;
  final String descriptionEn;
  final String descriptionAr;
  final String unit;
  double qty;
  final String section;
  String source;
  final String note;
  double? rateEgp;
  String rateSource;
  double totalEgp;

  BoqItem({
    required this.code,
    required this.descriptionEn,
    required this.descriptionAr,
    required this.unit,
    required this.qty,
    required this.section,
    this.source = "",
    this.note = "",
    this.rateEgp,
    this.rateSource = "seed",
    this.totalEgp = 0,
  });

  Map<String, dynamic> toJson() => {
        "code": code,
        "description_en": descriptionEn,
        "description_ar": descriptionAr,
        "unit": unit,
        "qty": qty,
        "section": section,
        "source": source,
        "note": note,
        "rate_egp": rateEgp,
        "rate_source": rateSource,
        "total_egp": totalEgp,
      };

  factory BoqItem.fromJson(Map<String, dynamic> j) => BoqItem(
        code: j["code"] as String? ?? "",
        descriptionEn: j["description_en"] as String? ?? "",
        descriptionAr: j["description_ar"] as String? ?? "",
        unit: j["unit"] as String? ?? "no",
        qty: (j["qty"] as num?)?.toDouble() ?? 0,
        section: j["section"] as String? ?? "panels",
        source: j["source"] as String? ?? "",
        note: j["note"] as String? ?? "",
        rateEgp: (j["rate_egp"] as num?)?.toDouble(),
        rateSource: j["rate_source"] as String? ?? "seed",
        totalEgp: (j["total_egp"] as num?)?.toDouble() ?? 0,
      );
}

/// A saved calculation feeding the takeoff (title + result).
class BoqSource {
  final String title;
  final CalcResult result;
  const BoqSource(this.title, this.result);
}

BoqItem _item(String code, double qty, String section, String source,
    [String note = ""]) {
  final seed = seedRateFor(code);
  return BoqItem(
    code: code,
    descriptionEn: seed?.$1 ?? code,
    descriptionAr: seed?.$2 ?? code,
    unit: seed?.$3 ?? "no",
    qty: _round2(qty),
    section: section,
    source: source,
    note: note,
  );
}

List<BoqItem> _merge(List<BoqItem> items) {
  final merged = <String, BoqItem>{};
  final order = <String>[];
  for (final it in items) {
    final existing = merged[it.code];
    if (existing != null) {
      existing.qty = _round2(existing.qty + it.qty);
      if (!existing.source.contains(it.source)) {
        existing.source = "${existing.source}; ${it.source}";
      }
    } else {
      merged[it.code] = it;
      order.add(it.code);
    }
  }
  return [for (final k in order) merged[k]!];
}

double _num(Object? v, [double fallback = 0]) =>
    v is num ? v.toDouble() : fallback;

void _requireRange(String field, double v, double lo, double hi) {
  if (v < lo || v > hi) {
    throw CalcValidationException(field, "err_range", "Value must be in [$lo, $hi]");
  }
}

void _takeoffPanel(BoqSource src, double waste, List<BoqItem> items,
    List<String> steps,
    [Set<String> routedCircuitNames = const {}]) {
  final v = src.result.values;
  final rows = (v["enclosure_rows"] ?? 1).round();
  final encCode = rows <= 1
      ? "ENC-1R"
      : rows == 2
          ? "ENC-2R"
          : rows == 3
              ? "ENC-3R"
              : rows == 4
                  ? "ENC-4R"
                  : "ENC-6R";
  items.add(_item(encCode, 1, "panels", src.title, "$rows row(s)"));
  final devType = "${src.result.details["incoming_device_type"] ?? "MCB"}";
  final incCode = devType == "ACB"
      ? "INC-ACB"
      : devType == "MCCB"
          ? "INC-MCCB"
          : "INC-MCB";
  items.add(_item(incCode, 1, "panels", src.title,
      "${v["incoming_in_a"]} A $devType, Icu ${v["incoming_icu_ka"]} kA"));
  final circuits = (src.result.details["circuits"] as List? ?? [])
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
  for (final c in circuits) {
    final cname = "${c["name"] ?? "circuit"}";
    final inA = _num(c["breaker_in_a"]);
    if (inA > 0) {
      final poles = _num(c["phases"], 1).round() == 3 ? 3 : 1;
      final curve = "${c["breaker_curve"] ?? "C"}";
      items.add(_item("BRK-${poles}P-$curve-${_fmtSize(inA)}", 1, "panels",
          "${src.title} / $cname"));
    }
    final rcd = _num(c["rcd_ma"]);
    if (rcd > 0) {
      final code = rcd <= 30 ? "RCD-30" : rcd <= 100 ? "RCD-100" : "RCD-300";
      items.add(_item(code, 1, "panels", "${src.title} / $cname", "${_fmtSize(rcd)} mA"));
    }
    final size = _num(c["cable_size_mm2"]);
    final length = _num(c["length_m"]);
    // Phase 9: a drawing-plan routed length replaces the panel
    // length estimate for circuits with matching names.
    if (routedCircuitNames.contains(cname.trim().toLowerCase())) {
      steps.add(
          "${src.title} / $cname: cable length taken from the drawing plan routing instead of the panel estimate.");
      continue;
    }
    if (size > 0 && length > 0) {
      final cores = _num(c["phases"], 1).round() == 3 ? 5 : 3;
      items.add(_item("CAB-${_fmtSize(size)}-${cores}C",
          length * (1 + waste / 100), "cables", "${src.title} / $cname",
          "PE ${_fmtSize(_num(c["pe_size_mm2"]))} mm²; ${_fmtSize(length)} m + ${_fmtSize(waste)}% waste"));
    }
  }
  steps.add("${src.title}: enclosure + incoming + ${circuits.length} circuit(s) taken off.");
}

void _takeoffLighting(BoqSource src, List<BoqItem> items, List<String> steps) {
  final v = src.result.values;
  var count = v["n_installed"] ?? v["n_required"] ?? v["luminaire_count"] ?? 0;
  if (count <= 0) {
    final positions = src.result.details["positions"];
    if (positions is List) count = positions.length.toDouble();
  }
  if (count <= 0) {
    steps.add("${src.title}: no luminaire count found — skipped.");
    return;
  }
  final lumId = "${src.result.details["luminaire_id"] ?? ""}".toLowerCase();
  const typeMap = {
    "panel": "LUM-PANEL",
    "downlight": "LUM-DOWN",
    "batten": "LUM-BATTEN",
    "highbay": "LUM-HIGHBAY",
    "street": "LUM-STREET",
    "flood": "LUM-FLOOD",
    "bulkhead": "LUM-BULK",
    "emergency": "LUM-EMG",
    "spot": "LUM-SPOT",
  };
  var code = "LUM-GEN";
  for (final e in typeMap.entries) {
    if (lumId.contains(e.key)) {
      code = e.value;
      break;
    }
  }
  items.add(_item(code, count, "lighting", src.title, lumId));
  steps.add("${src.title}: ${_fmtSize(count)} luminaire(s) taken off.");
}

void _takeoffFireElv(BoqSource src, double waste, List<BoqItem> items,
    List<String> steps) {
  final v = src.result.values;
  final name = src.result.calculator;
  final title = src.title;
  if (name == "detector_layout") {
    final dtype = "${src.result.details["detector_type"] ?? "smoke"}".toLowerCase();
    items.add(_item(dtype.contains("heat") ? "DET-HEAT" : "DET-SMOKE",
        v["n_detectors"] ?? 0, "fire", title));
  } else if (name == "sounder_coverage") {
    items.add(_item("SND", v["sounder_count"] ?? 0, "fire", title));
  } else if (name == "fire_loop") {
    final loops = v["loops_required"] ?? 1;
    items.add(_item("FACP", loops, "fire", title, "per-loop allowance"));
    final loopLen = _num(src.result.details["loop_length_m"]);
    if (loopLen > 0) {
      items.add(_item("LOOP-CAB", loopLen * loops * (1 + waste / 100), "fire",
          title, "${_fmtSize(v["recommended_cable_mm2"] ?? 0)} mm² recommended"));
    }
  } else if (name == "fire_battery") {
    final blocks = v["total_blocks"] ?? 0;
    if (blocks > 0) {
      items.add(_item("BAT-12V", blocks, "fire", title, "${v["selected_ah"]} Ah selected"));
    }
  } else if (name == "cctv_budget") {
    items.add(_item("CAM", v["total_cameras"] ?? 0, "elv", title));
    items.add(_item("DISK", v["disks_required"] ?? 0, "elv", title));
    items.add(_item("NVR", 1, "elv", title, "${v["total_cameras"]} channels"));
  } else if (name == "access_control") {
    items.add(_item("ACC-CTRL", v["controllers_required"] ?? 0, "elv", title));
    items.add(_item("ACC-RDR", v["readers_total"] ?? 0, "elv", title));
    items.add(_item("ACC-LOCK", v["locks_total"] ?? 0, "elv", title));
    final blocks = v["total_blocks"] ?? 0;
    if (blocks > 0) items.add(_item("BAT-12V", blocks, "elv", title));
  }
  steps.add("$title: fire/ELV items taken off.");
}

void _takeoffPower(BoqSource src, List<BoqItem> items, List<String> steps) {
  final v = src.result.values;
  final name = src.result.calculator;
  final title = src.title;
  if (name == "transformer_sizing" && (v["selected_kva"] ?? 0) > 0) {
    final units = (v["parallel_units"] ?? 1).round();
    items.add(_item("TRF-KVA", v["selected_kva"]! * units, "power", title,
        "${v["selected_kva"]} kVA × $units"));
  } else if (name == "generator_sizing" && (v["selected_kva"] ?? 0) > 0) {
    items.add(_item("GEN-KVA", v["selected_kva"]!, "power", title,
        "${v["selected_kva"]} kVA standby"));
  } else if (name == "ups_sizing" && (v["selected_kva"] ?? 0) > 0) {
    items.add(_item("UPS-KVA", v["selected_kva"]!, "power", title,
        "${v["selected_kva"]} kVA"));
    final blocks = v["total_blocks"] ?? 0;
    if (blocks > 0) {
      items.add(_item("BAT-12V", blocks, "power", title, "${v["block_ah"]} Ah blocks"));
    }
  } else if (name == "pf_correction" && (v["bank_kvar"] ?? 0) > 0) {
    items.add(_item("CAP-KVAR", v["bank_kvar"]!, "power", title,
        "${v["steps_count"]} step(s) × ${v["step_kvar"]} kvar"));
  } else if (name == "earthing") {
    final rods = v["required_rods"] ?? 0;
    if (rods > 0) {
      items.add(_item("ROD", rods, "earthing", title));
      final spacing = _num(src.result.details["rod_spacing_m"], 3);
      items.add(_item("EARTH-COND", rods * spacing + 10, "earthing", title,
          "rod interconnect + tail allowance"));
    }
  }
  steps.add("$title: power/earthing items taken off.");
}

/// Quantity takeoff from saved calculation results.
CalcResult quantityTakeoff(List<BoqSource> sources, {double wastePct = 10}) {
  if (sources.isEmpty) {
    throw const CalcValidationException(
        "calculations", "err_required", "At least one calculation is required");
  }
  _requireRange("waste_pct", wastePct, 0, 50);
  final items = <BoqItem>[];
  final steps = <String>[];
  final warnings = <String>[];
  final skipped = <String>[];

  // Phase 9: drawing-plan routed lengths replace panel cable-length
  // estimates for circuits with matching names.
  final routedNames = <String>{};
  for (final src in sources) {
    if (src.result.calculator == "drawing_route") {
      for (final c in (src.result.details["circuits"] as List? ?? [])) {
        final name = "${(c as Map)["circuit_name"] ?? ""}".trim().toLowerCase();
        if (name.isNotEmpty) routedNames.add(name);
      }
    }
  }

  for (final src in sources) {
    final name = src.result.calculator;
    if (!src.result.ok) warnings.add("warn_boq_failed_source");
    if (name == "panel_design") {
      _takeoffPanel(src, wastePct, items, steps, routedNames);
    } else if (name == "drawing_route") {
      for (final raw in (src.result.details["takeoff_items"] as List? ?? [])) {
        final m = Map<String, dynamic>.from(raw as Map);
        final code = "${m["code"] ?? ""}";
        if (code.isEmpty) continue;
        items.add(_item(code, _num(m["qty"]),
            "${m["section"] ?? "cables"}", "${m["source"] ?? src.title}",
            "${m["note"] ?? ""}"));
      }
      steps.add(
          "${src.title}: routed cable lengths + conduit/trunking accessories taken off from the drawing plan.");
    } else if (name == "cable_sizing") {
      final size = src.result.values["selected_size_mm2"] ??
          src.result.values["size_mm2"] ??
          0;
      final length = _num(src.result.details["length_m"]);
      if (size > 0 && length > 0) {
        final cores = _num(src.result.details["phases"], 3).round() == 3 ? 5 : 3;
        items.add(_item("CAB-${_fmtSize(size)}-${cores}C",
            length * (1 + wastePct / 100), "cables", src.title,
            "${_fmtSize(length)} m + ${_fmtSize(wastePct)}% waste"));
        steps.add("${src.title}: cable taken off.");
      } else {
        skipped.add(src.title);
      }
    } else if (name == "lighting" ||
        name == "lighting_layout" ||
        name == "lighting_point_grid") {
      _takeoffLighting(src, items, steps);
    } else if (name == "detector_layout" ||
        name == "sounder_coverage" ||
        name == "fire_loop" ||
        name == "fire_battery" ||
        name == "cctv_budget" ||
        name == "access_control") {
      _takeoffFireElv(src, wastePct, items, steps);
    } else if (name == "transformer_sizing" ||
        name == "generator_sizing" ||
        name == "ups_sizing" ||
        name == "pf_correction" ||
        name == "earthing") {
      _takeoffPower(src, items, steps);
    } else {
      skipped.add("${src.title} ($name)");
    }
  }

  final merged = _merge(items.where((it) => it.qty > 0).toList());
  final sectionCounts = <String, int>{};
  for (final it in merged) {
    sectionCounts[it.section] = (sectionCounts[it.section] ?? 0) + 1;
  }
  if (skipped.isNotEmpty) warnings.add("warn_boq_skipped");
  steps.add("Takeoff complete: ${merged.length} merged item line(s) "
      "across ${sectionCounts.length} section(s).");

  return CalcResult(
    calculator: "quantity_takeoff",
    inputs: {
      "calculations": "${sources.length}",
      "waste_pct": "${_fmtSize(wastePct)} %",
    },
    values: {"item_count": merged.length.toDouble()},
    steps: steps,
    assumptions: const [
      "Seed unit rates are typical Egyptian market estimates for budgeting only — update every rate with current supplier/contractor prices before tender or purchase.",
      "Cable lengths are circuit route lengths from the panel design plus the stated waste allowance; when a drawing-plan routing result is included, its Manhattan routed lengths replace the panel estimates for circuits with matching names and conduit/trunking/junction-box quantities are taken off from the plan.",
      "Single-phase circuits use 3-core cable (L, N, PE); three-phase circuits use 5-core (3L, N, PE).",
    ],
    warningKeys: warnings,
    references: const [
      "Quantities derive from the saved Electro Engineer calculation selections (Phases 1–7)"
    ],
    clauseRefs: clauseRefsFor("quantity_takeoff"),
    ok: merged.isNotEmpty,
    details: {
      "items": merged.map((it) => it.toJson()).toList(),
      "section_counts": sectionCounts,
      "skipped": skipped,
    },
  );
}

/// Price BOQ items (EGP) with seed/user rates and % additions.
CalcResult priceBoq(List<BoqItem> items,
    {Map<String, double> rates = const {},
    double contingencyPct = 5,
    double vatPct = 0}) {
  if (items.isEmpty) {
    throw const CalcValidationException(
        "items", "err_required", "At least one BOQ item is required");
  }
  _requireRange("contingency_pct", contingencyPct, 0, 100);
  _requireRange("vat_pct", vatPct, 0, 100);
  final warnings = <String>["warn_rates_estimate"];
  final sectionSubtotals = <String, double>{};
  var subtotal = 0.0;
  final priced = <BoqItem>[];
  for (final raw in items) {
    final seed = seedRateFor(raw.code);
    double rate;
    String source;
    if (rates.containsKey(raw.code)) {
      rate = rates[raw.code]!;
      source = "user";
    } else if (raw.rateEgp != null) {
      rate = raw.rateEgp!;
      source = "user";
    } else if (seed != null) {
      rate = seed.$4;
      source = "seed";
    } else {
      rate = 0;
      source = "missing";
      warnings.add("warn_boq_missing_rate");
    }
    final section = boqSections.contains(raw.section) ? raw.section : "panels";
    final total = _round2(raw.qty * rate);
    subtotal += total;
    sectionSubtotals[section] =
        _round2((sectionSubtotals[section] ?? 0) + total);
    priced.add(BoqItem(
      code: raw.code,
      descriptionEn: raw.descriptionEn.isNotEmpty ? raw.descriptionEn : (seed?.$1 ?? raw.code),
      descriptionAr: raw.descriptionAr.isNotEmpty ? raw.descriptionAr : (seed?.$2 ?? raw.code),
      unit: raw.unit.isNotEmpty ? raw.unit : (seed?.$3 ?? "no"),
      qty: _round2(raw.qty),
      section: section,
      source: raw.source,
      note: raw.note,
      rateEgp: _round2(rate),
      rateSource: source,
      totalEgp: total,
    ));
  }
  subtotal = _round2(subtotal);
  final contingencyAmt = _round2(subtotal * contingencyPct / 100);
  final vatBase = subtotal + contingencyAmt;
  final vatAmt = _round2(vatBase * vatPct / 100);
  final grandTotal = _round2(vatBase + vatAmt);
  final steps = <String>[
    "Subtotal = Σ(qty × rate) = ${subtotal.toStringAsFixed(2)} EGP over ${priced.length} line(s).",
    "Contingency ${_fmtSize(contingencyPct)}% = ${contingencyAmt.toStringAsFixed(2)} EGP.",
    if (vatPct > 0)
      "VAT ${_fmtSize(vatPct)}% on ${vatBase.toStringAsFixed(2)} = ${vatAmt.toStringAsFixed(2)} EGP.",
    "Grand total = ${grandTotal.toStringAsFixed(2)} EGP.",
  ];
  return CalcResult(
    calculator: "boq_pricing",
    inputs: {
      "item_count": "${priced.length}",
      "contingency_pct": "${_fmtSize(contingencyPct)} %",
      "vat_pct": "${_fmtSize(vatPct)} %",
    },
    values: {
      "subtotal_egp": subtotal,
      "contingency_pct": contingencyPct,
      "contingency_egp": contingencyAmt,
      "vat_pct": vatPct,
      "vat_egp": vatAmt,
      "grand_total_egp": grandTotal,
    },
    steps: steps,
    assumptions: const [
      "Seed unit rates are typical Egyptian market estimates for budgeting only — update every rate with current supplier/contractor prices before tender or purchase."
    ],
    warningKeys: warnings,
    references: const [
      "Egyptian market budget estimates (seed library) — update before tender"
    ],
    clauseRefs: clauseRefsFor("boq_pricing"),
    ok: true,
    details: {
      "items": priced.map((it) => it.toJson()).toList(),
      "section_subtotals": sectionSubtotals,
      "currency": "EGP",
    },
  );
}

/// Cable schedule (from/to/type/size/length) from panel results.
CalcResult cableSchedule(List<BoqSource> sources, {double wastePct = 10}) {
  if (sources.isEmpty) {
    throw const CalcValidationException(
        "calculations", "err_required", "At least one calculation is required");
  }
  _requireRange("waste_pct", wastePct, 0, 50);
  final cables = <Map<String, dynamic>>[];
  final steps = <String>[];
  var totalLength = 0.0;
  for (final src in sources) {
    if (src.result.calculator == "panel_design") {
      final circuits = (src.result.details["circuits"] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map));
      for (final c in circuits) {
        final size = _num(c["cable_size_mm2"]);
        if (size <= 0) continue;
        final phases = _num(c["phases"], 1).round();
        final length = _num(c["length_m"]);
        final withWaste = _round2(length * (1 + wastePct / 100));
        totalLength += withWaste;
        cables.add({
          "cable_no": cables.length + 1,
          "from": src.title,
          "to": "${c["name"] ?? "circuit"}",
          "type": "Cu/PVC ${phases == 3 ? 5 : 3}-core",
          "size_mm2": size,
          "pe_size_mm2": _num(c["pe_size_mm2"]),
          "cores": phases == 3 ? 5 : 3,
          "phases": phases,
          "length_m": length,
          "length_with_waste_m": withWaste,
          "breaker": "${c["breaker_curve"] ?? ""}${_fmtSize(_num(c["breaker_in_a"]))}",
          "route_note": "",
        });
      }
      steps.add("${src.title}: ${cables.length} cable(s) scheduled so far.");
    }
  }
  // Phase 9: drawing-plan routed circuits join the schedule with
  // their Manhattan routed lengths, replacing panel estimates for
  // circuits with matching names.
  final routedNames = <String>{};
  for (final src in sources) {
    if (src.result.calculator == "drawing_route") {
      for (final c in (src.result.details["circuits"] as List? ?? [])) {
        final name = "${(c as Map)["circuit_name"] ?? ""}".trim().toLowerCase();
        if (name.isNotEmpty) routedNames.add(name);
      }
    }
  }
  if (routedNames.isNotEmpty) {
    cables.removeWhere(
        (c) => routedNames.contains("${c["to"]}".trim().toLowerCase()));
    totalLength = cables.fold(
        0.0, (a, c) => a + _num(c["length_with_waste_m"]));
    for (var i = 0; i < cables.length; i++) {
      cables[i]["cable_no"] = i + 1;
    }
  }
  for (final src in sources) {
    if (src.result.calculator != "drawing_route") continue;
    for (final raw in (src.result.details["circuits"] as List? ?? [])) {
      final c = Map<String, dynamic>.from(raw as Map);
      final length = _num(c["length_m"]);
      if (length <= 0) continue;
      final phases = _num(c["phases"], 1).round();
      final size = _num(c["cable_size_mm2"]);
      final withWaste = _round2(length * (1 + wastePct / 100));
      totalLength += withWaste;
      cables.add({
        "cable_no": cables.length + 1,
        "from": "${c["panel_name"] ?? "Panel"}",
        "to": "${c["circuit_name"] ?? "circuit"}",
        "type": "Cu/PVC ${phases == 3 ? 5 : 3}-core",
        "size_mm2": size,
        "pe_size_mm2": _num(c["pe_size_mm2"]) == 0 ? size : _num(c["pe_size_mm2"]),
        "cores": phases == 3 ? 5 : 3,
        "phases": phases,
        "length_m": length,
        "length_with_waste_m": withWaste,
        "breaker": "",
        "route_note": "routed on drawing plan (Manhattan); "
            "${size > 0 ? "size from plan circuit" : "size from panel design"}",
      });
    }
    steps.add("${src.title}: routed circuits scheduled from the drawing plan.");
  }
  steps.add("Cable schedule complete: ${cables.length} cable(s), "
      "${totalLength.toStringAsFixed(1)} m incl. ${_fmtSize(wastePct)}% waste.");
  return CalcResult(
    calculator: "cable_schedule",
    inputs: {
      "calculation_count": "${sources.length}",
      "waste_pct": "${_fmtSize(wastePct)} %",
    },
    values: {
      "cable_count": cables.length.toDouble(),
      "total_length_with_waste_m": _round2(totalLength),
    },
    steps: steps,
    assumptions: const [
      "Lengths are the panel-design route lengths; add vertical drops and termination allowances on site drawings.",
      "Cable type defaults to Cu/PVC multicore; record the installed type (armoured/XLPE/Elsewedy reference) in the route note when it differs.",
    ],
    warningKeys: cables.isEmpty ? const ["warn_boq_skipped"] : const [],
    references: const ["Cable selections from Phase 1/4 calculations"],
    clauseRefs: clauseRefsFor("cable_schedule"),
    ok: cables.isNotEmpty,
    details: {"cables": cables},
  );
}

const List<(String, String, String)> packSections = [
  ("cover", "Cover & project data", "الغلاف وبيانات المشروع"),
  ("summary", "Executive summary", "الملخص التنفيذي"),
  ("calculations", "Calculation results", "نتائج الحسابات"),
  ("panels", "Panel schedules", "جداول اللوحات"),
  ("sld", "Single-line diagrams", "المخططات أحادية الخط"),
  ("cables", "Cable schedule", "جدول الكابلات"),
  ("boq", "Bill of quantities", "المقايسة"),
  ("certificates", "Test certificates", "شهادات الاختبار"),
];

/// Combined project report-pack manifest.
CalcResult reportPack({
  required String projectName,
  required List<BoqSource> sources,
  List<String>? sections,
  CalcResult? boq,
  String client = "",
  String site = "",
  String jurisdiction = "EG",
}) {
  if (projectName.trim().isEmpty) {
    throw const CalcValidationException(
        "project_name", "err_required", "Project name is required");
  }
  if (sources.isEmpty) {
    throw const CalcValidationException(
        "calculations", "err_required", "At least one calculation is required");
  }
  final valid = packSections.map((s) => s.$1).toList();
  final chosen = sections ?? valid;
  for (final s in chosen) {
    if (!valid.contains(s)) {
      throw CalcValidationException("sections", "err_choice", "Unknown section $s");
    }
  }
  final byCalc = <String, List<String>>{};
  for (final src in sources) {
    byCalc.putIfAbsent(src.result.calculator, () => []).add(src.title);
  }
  List<String> sectionItems(String section) {
    switch (section) {
      case "calculations":
        return sources.map((s) => s.title).toList();
      case "panels":
        return byCalc["panel_design"] ?? [];
      case "sld":
        return byCalc["sld_generation"] ?? byCalc["panel_design"] ?? [];
      case "cables":
        return [...?byCalc["panel_design"], ...?byCalc["cable_sizing"]];
      case "certificates":
        return [
          for (final e in byCalc.entries)
            if (e.key.startsWith("insulation") ||
                e.key.startsWith("earth_") ||
                e.key.startsWith("rcd_") ||
                e.key.startsWith("continuity") ||
                e.key.startsWith("test_"))
              ...e.value
        ];
      default:
        return [];
    }
  }

  final toc = <Map<String, dynamic>>[];
  var page = 1;
  for (final (sid, en, ar) in packSections) {
    if (!chosen.contains(sid)) continue;
    var items = sectionItems(sid);
    if (sid == "boq" && boq != null) {
      final count = (boq.details["items"] as List? ?? []).length;
      items = ["$count BOQ line(s), grand total ${boq.values["grand_total_egp"]} EGP"];
    }
    final estPages =
        (sid == "cover" || sid == "summary") ? 1 : (items.isEmpty ? 1 : items.length);
    toc.add({
      "section": sid,
      "title_en": en,
      "title_ar": ar,
      "items": items,
      "start_page": page,
      "estimated_pages": estPages,
    });
    page += estPages;
  }
  final passed = sources.where((s) => s.result.ok).length;
  final gate = releaseGate();
  final summaryLines = <String>[
    "Project: $projectName",
    "Issuance status: ${gate.statusEn} / ${gate.statusAr}",
    "Calculations included: ${sources.length} ($passed passed, ${sources.length - passed} with failed checks)",
    if (boq != null)
      "BOQ grand total: ${boq.values["grand_total_egp"]} EGP (subtotal ${boq.values["subtotal_egp"]} EGP)",
    "Seed unit rates are typical Egyptian market estimates for budgeting only — update every rate with current supplier/contractor prices before tender or purchase.",
  ];
  return CalcResult(
    calculator: "report_pack",
    inputs: {
      "project_name": projectName,
      "client": client,
      "site": site,
      "jurisdiction": jurisdiction,
      "calculation_count": "${sources.length}",
    },
    values: {
      "total_estimated_pages": (page - 1).toDouble(),
      "calculations_passed": passed.toDouble(),
      "calculations_failed": (sources.length - passed).toDouble(),
      "boq_grand_total_egp": boq?.values["grand_total_egp"] ?? 0,
    },
    steps: [
      "Report pack for '$projectName': ${toc.length} section(s), ≈${page - 1} page(s), ${sources.length} calculation(s) referenced."
    ],
    assumptions: const [
      "The pack references the saved calculation results as-is; re-run calculations after any design change before issuing.",
      "Seed unit rates are typical Egyptian market estimates for budgeting only — update every rate with current supplier/contractor prices before tender or purchase.",
    ],
    warningKeys: [
      if (!gate.gateOpen) "warn_release_gate_closed",
      if (passed != sources.length) "warn_boq_failed_source",
    ],
    references: const ["Electro Engineer Phases 1–7 calculation records"],
    clauseRefs: clauseRefsFor("report_pack"),
    ok: true,
    details: {
      "project_name": projectName,
      "client": client,
      "site": site,
      "jurisdiction": jurisdiction,
      "toc": toc,
      "summary_lines": summaryLines,
      "issuance_state": gate.issuanceState,
      "release_gate_blocking_open": gate.blockingOpen,
    },
  );
}

/// CSV rendering of a priced BOQ result (Dart side; XLSX via backend).
String boqToCsv(CalcResult priced) {
  final items = (priced.details["items"] as List? ?? [])
      .map((e) => BoqItem.fromJson(Map<String, dynamic>.from(e as Map)))
      .toList();
  String esc(Object? v) {
    final s = "$v";
    return s.contains(",") || s.contains('"') ? '"${s.replaceAll('"', '""')}"' : s;
  }

  final gate = releaseGate();
  final lines = <String>[
    "issuance_status,${gate.statusEn},${gate.statusAr},blocking_open=${gate.blockingOpen}",
    "item_no,code,description_en,description_ar,section,unit,qty,rate_egp,total_egp,source"
  ];
  for (var i = 0; i < items.length; i++) {
    final it = items[i];
    lines.add([
      i + 1,
      it.code,
      esc(it.descriptionEn),
      esc(it.descriptionAr),
      it.section,
      it.unit,
      it.qty,
      it.rateEgp ?? 0,
      it.totalEgp,
      esc(it.source),
    ].join(","));
  }
  lines.add("");
  lines.add(",,Subtotal,,,,,,${priced.values["subtotal_egp"]}");
  lines.add(",,Contingency ${priced.values["contingency_pct"]}%,,,,,,${priced.values["contingency_egp"]}");
  if ((priced.values["vat_pct"] ?? 0) > 0) {
    lines.add(",,VAT ${priced.values["vat_pct"]}%,,,,,,${priced.values["vat_egp"]}");
  }
  lines.add(",,Grand total (EGP),,,,,,${priced.values["grand_total_egp"]}");
  return lines.join("\n");
}
