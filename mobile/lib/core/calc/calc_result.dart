/// Result of a calculation. Steps are English engineering notation;
/// warnings are stored as keys (localized in UI) with English defaults
/// kept in [warningTextsEn] for PDF/tests fallback.
library;

import "../codes/standard_models.dart";

class CalcResult {
  final String calculator;
  final Map<String, String> inputs; // label -> "value unit"
  final Map<String, double> values;
  final List<String> steps;
  final List<String> assumptions;
  final List<String> warningKeys;
  final List<String> references;

  /// Codes Library clause references linked to this calculator (Phase 2).
  final List<ClauseRef> clauseRefs;
  final bool ok;

  const CalcResult({
    required this.calculator,
    required this.inputs,
    required this.values,
    required this.steps,
    required this.assumptions,
    required this.warningKeys,
    required this.references,
    this.clauseRefs = const [],
    required this.ok,
  });

  Map<String, dynamic> toJson() => {
        "calculator": calculator,
        "inputs": inputs,
        "values": values,
        "steps": steps,
        "assumptions": assumptions,
        "warningKeys": warningKeys,
        "references": references,
        "clauseRefs": clauseRefs.map((c) => c.toJson()).toList(),
        "ok": ok,
      };

  factory CalcResult.fromJson(Map<String, dynamic> j) => CalcResult(
        calculator: j["calculator"] as String? ?? "",
        inputs: Map<String, String>.from(
            (j["inputs"] as Map?)?.map((k, v) => MapEntry("$k", "$v")) ?? {}),
        values: Map<String, double>.from((j["values"] as Map?)
                ?.map((k, v) => MapEntry("$k", (v as num).toDouble())) ??
            {}),
        steps: List<String>.from(j["steps"] as List? ?? []),
        assumptions: List<String>.from(j["assumptions"] as List? ?? []),
        warningKeys: List<String>.from(j["warningKeys"] as List? ?? []),
        references: List<String>.from(j["references"] as List? ?? []),
        clauseRefs: (j["clauseRefs"] as List? ?? [])
            .map((e) =>
                ClauseRef.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        ok: j["ok"] as bool? ?? true,
      );
}

class CalcValidationException implements Exception {
  final String field;
  final String messageKey;
  final String message;
  const CalcValidationException(this.field, this.messageKey, this.message);
  @override
  String toString() => "CalcValidationException($field): $message";
}

const String engineVersion = "1.0.0";

const Map<String, String> warningTextsEn = {
  "warn_low_pf": "Low power factor (< 0.8) — consider power-factor correction.",
  "warn_vd_exceeded":
      "Voltage drop exceeds the limit even at the largest size — review the route length or limit.",
  "warn_coordination":
      "Coordination Ib <= In <= Iz is not satisfied — review the selection.",
  "warn_no_size":
      "No standard size is sufficient — required current exceeds Phase 1 tables.",
  "warn_imbalance":
      "Phase imbalance exceeds 15% — redistribute single-phase loads.",
  "warn_spacing":
      "Luminaire spacing exceeds the maximum ratio — add luminaires or reduce spacing.",
  "warn_uf_clamped": "Room index outside the table range — nearest value used.",
  "warn_mf": "Maintenance factor outside the usual range (0.6-0.9).",
  "warn_sc_upsize": "Size increased to pass the short-circuit thermal check.",
};
