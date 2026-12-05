import "dart:math";
import "calc_result.dart";
import "clause_links.dart";
import "constants.dart";

class LoadItem {
  final String name;
  final int qty;
  final double unitW;
  final double pf;
  final double demandFactor;
  final int phases; // 1 | 3
  final String? phase; // L1|L2|L3 for 1ph explicit, null = auto

  const LoadItem({
    required this.name,
    required this.qty,
    required this.unitW,
    required this.pf,
    required this.demandFactor,
    required this.phases,
    this.phase,
  });

  double get connectedW => qty * unitW;
  double get demandW => connectedW * demandFactor;
  double get demandKva => demandW / 1000 / pf;
}

CalcResult calculateLoadSchedule({
  required List<LoadItem> items,
  required double voltageV,
  double diversity = 1.0,
}) {
  if (items.isEmpty) {
    throw const CalcValidationException(
        "items", "err_required", "At least one load item is required");
  }
  if (voltageV <= 0) {
    throw const CalcValidationException(
        "voltage_v", "err_positive", "Voltage must be > 0");
  }
  if (diversity <= 0 || diversity > 1) {
    throw const CalcValidationException(
        "overall_diversity", "err_range", "Diversity must be in (0,1]");
  }
  for (var i = 0; i < items.length; i++) {
    final it = items[i];
    if (it.qty <= 0) {
      throw CalcValidationException(
          "items[$i].quantity", "err_range", "Quantity must be a positive integer");
    }
    if (it.unitW <= 0) {
      throw CalcValidationException(
          "items[$i].unit_power_w", "err_positive", "Unit power must be > 0");
    }
    if (it.pf <= 0 || it.pf > 1) {
      throw CalcValidationException("items[$i].pf", "err_pf", "pf must be in (0,1]");
    }
    if (it.demandFactor < 0 || it.demandFactor > 1) {
      throw CalcValidationException(
          "items[$i].demand_factor", "err_df", "Demand factor must be in [0,1]");
    }
    if (it.phases != 1 && it.phases != 3) {
      throw CalcValidationException(
          "items[$i].phases", "err_range", "Phases must be 1 or 3");
    }
    if (it.name.trim().isEmpty) {
      throw CalcValidationException(
          "items[$i].name", "err_required", "Name must not be empty");
    }
    if (it.phase != null && it.phases == 3) {
      throw CalcValidationException("items[$i].phase", "err_choice",
          "An explicit phase applies only to single-phase items");
    }
    if (it.phase != null &&
        it.phase != "L1" &&
        it.phase != "L2" &&
        it.phase != "L3") {
      throw CalcValidationException(
          "items[$i].phase", "err_choice", "Phase must be L1/L2/L3");
    }
  }

  final connectedW = items.fold(0.0, (s, e) => s + e.connectedW);
  final demandW = items.fold(0.0, (s, e) => s + e.demandW);

  // Phase allocation in demand kVA (before diversity; diversity scales totals).
  final phasesKva = <String, double>{"L1": 0, "L2": 0, "L3": 0};
  final assignment = <int, String>{};
  // 3ph split equally
  for (var i = 0; i < items.length; i++) {
    final it = items[i];
    if (it.phases == 3) {
      final each = it.demandKva / 3;
      phasesKva["L1"] = phasesKva["L1"]! + each;
      phasesKva["L2"] = phasesKva["L2"]! + each;
      phasesKva["L3"] = phasesKva["L3"]! + each;
      assignment[i] = "L1+L2+L3";
    }
  }
  // 1ph explicit first
  for (var i = 0; i < items.length; i++) {
    final it = items[i];
    if (it.phases == 1 && it.phase != null) {
      phasesKva[it.phase!] = phasesKva[it.phase!]! + it.demandKva;
      assignment[i] = it.phase!;
    }
  }
  // 1ph auto: greedy largest-demand-kVA-first -> lightest phase
  final autoIdx = <int>[
    for (var i = 0; i < items.length; i++)
      if (items[i].phases == 1 && items[i].phase == null) i
  ]..sort((a, b) => items[b].demandKva.compareTo(items[a].demandKva));
  for (final i in autoIdx) {
    var lightest = "L1";
    for (final p in ["L1", "L2", "L3"]) {
      if (phasesKva[p]! < phasesKva[lightest]!) lightest = p;
    }
    phasesKva[lightest] = phasesKva[lightest]! + items[i].demandKva;
    assignment[i] = lightest;
  }

  final l1 = phasesKva["L1"]! * diversity;
  final l2 = phasesKva["L2"]! * diversity;
  final l3 = phasesKva["L3"]! * diversity;
  final demandKva = (l1 + l2 + l3);
  final demandKw = demandW * diversity / 1000;
  final avg = demandKva / 3;
  final mx = max(l1, max(l2, l3));
  final mn = min(l1, min(l2, l3));
  final imbalance = avg > 0 ? (mx - mn) / avg * 100 : 0.0;
  final demandCurrent = demandKva * 1000 / (sqrt(3) * voltageV);
  final breaker = nextBreaker(demandCurrent);
  final transformer = nextTransformer(demandKva * 1.25);

  final warnings = <String>[];
  if (imbalance > 15) warnings.add("warn_imbalance");
  if (breaker == null) warnings.add("warn_no_size");
  if (transformer == null) warnings.add("warn_transformer_size");
  if (demandKva == 0) {
    warnings.add("warn_zero_demand");
  } else if (demandKw / demandKva < 0.8) {
    warnings.add("warn_low_pf");
  }

  final steps = <String>[
    "Connected = sum(qty*W) = ${connectedW.toStringAsFixed(1)} W",
    "Demand = sum(qty*W*df) = ${demandW.toStringAsFixed(1)} W",
    for (var i = 0; i < items.length; i++)
      "${items[i].name}: ${items[i].qty} x ${items[i].unitW} W, df=${items[i].demandFactor}, pf=${items[i].pf} -> ${items[i].demandKva.toStringAsFixed(4)} kVA on ${assignment[i]}",
    "Phases (x diversity $diversity): L1=${l1.toStringAsFixed(4)}, L2=${l2.toStringAsFixed(4)}, L3=${l3.toStringAsFixed(4)} kVA",
    "Demand kVA = ${demandKva.toStringAsFixed(4)}, imbalance = (max-min)/avg = ${imbalance.toStringAsFixed(2)} %",
    "I = kVA*1000/(sqrt(3)*V) = ${demandCurrent.toStringAsFixed(2)} A -> breaker ${breaker ?? 0} A",
    "Transformer: ${demandKva.toStringAsFixed(3)}*1.25 = ${(demandKva * 1.25).toStringAsFixed(3)} kVA -> ${transformer ?? 0} kVA",
  ];

  return CalcResult(
    calculator: "load_schedule",
    inputs: {
      "Items": "${items.length}",
      "V": "$voltageV V",
      "Diversity": "$diversity",
      for (var i = 0; i < items.length; i++)
        items[i].name:
            "${items[i].qty} x ${items[i].unitW} W, pf ${items[i].pf}, df ${items[i].demandFactor}, ${items[i].phases}ph -> ${assignment[i]}",
    },
    values: {
      "connected_w": connectedW,
      "connected_kva": items.fold(0.0, (s, e) => s + e.connectedW / 1000 / e.pf),
      "demand_w": demandW * diversity,
      "demand_kw": demandKw,
      "demand_kva": demandKva,
      "l1_kva": l1,
      "l2_kva": l2,
      "l3_kva": l3,
      "imbalance_percent": imbalance,
      "demand_current_a": demandCurrent,
      "breaker_a": breaker ?? 0,
      "transformer_kva": transformer ?? 0,
    },
    steps: steps,
    assumptions: [
      "Single-phase auto loads balanced greedily (largest demand kVA first to lightest phase).",
      "Transformer sized at demand kVA x 1.25 (25% margin), next standard size.",
      "Demand current uses balanced three-phase formula at $voltageV V.",
    ],
    warningKeys: warnings,
    references: [
      "IEC 60364 / Egyptian Code load estimation (verify adopted edition)",
      "SBC 401 (verify adopted edition)",
    ],
    clauseRefs: clauseRefsFor("load_schedule"),
    ok: imbalance <= 15,
  );
}
