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

  /// Structured non-scalar payload (Phase 3): e.g. lighting lux grids,
  /// luminaire positions, route profiles. JSON-safe values only.
  final Map<String, dynamic> details;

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
    this.details = const {},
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
        "details": details,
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
        details: Map<String, dynamic>.from(j["details"] as Map? ?? {}),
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

const String engineVersion = "1.3.0";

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
  // Phase 3 — lighting depth
  "warn_below_target_lux":
      "Average illuminance is below the target — add luminaires or choose a higher-output luminaire.",
  "warn_u0_below_target":
      "Uniformity U0 is below the target — reduce spacing or use a wider distribution.",
  "warn_direct_only":
      "Direct component only: interreflected light is excluded, so values are conservative.",
  "warn_photometry_typical":
      "Seed luminaire photometry is typical (analytic distributions, not manufacturer data) — use manufacturer IES/LDT photometry for detailed design.",
  "warn_space_guidance":
      "Target illuminance/uniformity are EN 12464-1 guidance at metadata level — verify against the licensed standard and governing code.",
  "warn_layout_not_converged":
      "The layout could not meet all targets within the luminaire cap — see steps for the failing check.",
  "warn_emergency_min_lux":
      "Centre-line minimum illuminance is below the escape-route guidance — reduce spacing or use a higher-output emergency luminaire.",
  "warn_emergency_ratio":
      "Max:min illuminance ratio exceeds the guidance — closer spacing evens out the route illuminance.",
  "warn_emergency_spacing":
      "Spacing exceeds the estimated maximum for the minimum illuminance at this mounting height.",
  "warn_emergency_wide_route":
      "Route wider than 2 m: verify the central band and anti-panic/open-area lighting in detailed design.",
  "warn_emergency_guidance":
      "Emergency criteria are EN 1838 guidance at metadata level — verify against the licensed standard and governing fire/building code; final design needs a risk assessment.",
  // Phase 4 — panel design
  "warn_icu":
      "Breaking capacity: a device Icu is below the prospective fault current — select a higher-Icu device or verify backup protection.",
  "warn_disconnection":
      "Disconnection within the required time is not guaranteed for a circuit — increase cable/PE size, use a faster curve, or provide RCD fault protection; verify with manufacturer curves.",
  "warn_selectivity":
      "Selectivity ratio vs the incoming device is low — full selectivity is unlikely; verify with manufacturer selectivity tables.",
  "warn_busbar":
      "Busbar rating (derated) is below the incoming device rating — increase the busbar size.",
  "warn_incoming":
      "Incoming device rating is below the panel demand current — increase the incoming rating or split the panel.",
  "warn_rcd_tt":
      "RCD guidance: TT systems require RCD fault protection (Ra x Idn <= 50 V); final circuits need 30 mA for additional personnel protection.",
  "warn_sc_thermal":
      "Cable is below the short-circuit thermal minimum size — increase the size or verify against manufacturer let-through I2t data.",
  "warn_panel_guidance":
      "Panel guidance values (disconnection times, Icu series, busbar ratings, selectivity ratios, enclosure space) are typical — verify against licensed IEC 60364-4-41/-4-43/-5-53, the Egyptian Code and manufacturer data.",  // Phase 5 — power distribution depth
  "warn_power_guidance":
      "Power guidance values (transformer losses/uk, generator starting multiples/Xd''/fuel, UPS battery factors, capacitor steps, rod factors, MCCB/ACB Icu) are typical — verify against manufacturer data and licensed IEC 60364-1/-4-41/-5-53/-5-54 and the Egyptian Code.",
  "warn_overload": "Loading exceeds 100% of the selected rating — select a larger unit.",
  "warn_high_loading":
      "Loading above 90% leaves little margin — consider the next size up.",
  "warn_low_loading":
      "Loading below 30%: no-load losses / wet-stacking risk dominate — confirm the sizing case.",
  "warn_parallel_transformer":
      "Parallel transformers must match ratio, vector group and uk (within ~±10%); load shares by rating/uk.",
  "warn_voltage_dip":
      "Estimated starting voltage dip exceeds 20% — consider soft-start/VSD or a larger set.",
  "warn_dol_starting":
      "Direct-on-line starting dominates the sizing — star-delta/soft-start/VSD would reduce the set size.",
  "warn_long_autonomy":
      "Autonomy above 60 min: confirm a generator changeover is not the intended backup.",
  "warn_battery_discharge":
      "Low discharge factor: verify against manufacturer constant-power discharge tables.",
  "warn_leading_pf":
      "Bank over-compensates at this load (leading pf) — the controller must switch steps out at light load.",
  "warn_resonance":
      "Resonance order is close to the 5th/7th harmonic — use detuned (reactor) steps: 7% ~189 Hz, 5.67% ~210 Hz.",
  "warn_detuned_harmonics":
      "Harmonics present: use detuned capacitor steps (5.67% or 7% reactors) and verify harmonic current rating.",
  "warn_high_pf_target":
      "Target pf above 0.98 risks leading pf at light load — confirm the tariff requirement.",
  "warn_earth_target":
      "Earth resistance exceeds the target — add rods (see required count) or use a grid/ring.",
  "warn_earth_tt_rcd":
      "TT with RCD requires Ra <= 50/Idn — add rods or use a more sensitive RCD.",
  "warn_rod_spacing":
      "Rod spacing below the rod length reduces utilisation — space rods at least one length apart.",
  "warn_sld_failed_feeders":
      "Some feeders failed Phase 4 checks (shown red on the SLD) — resolve before issuing for construction.",
  "warn_extended_frame":
      "Incoming device is an MCCB/ACB frame (Phase 5 extended data, typical Icu) — verify frame/trip/Icu against manufacturer data.",
};
