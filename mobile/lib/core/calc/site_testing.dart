/// Site & testing mirror (Phase 7) — Dart counterpart of
/// calculation_engine/site_testing.py. Formulas and verdict rules are
/// kept identical so the shared reference vectors (cases AF-AL in
/// calculation_engine/reference_vectors.json) reproduce in both
/// engines.
///
/// Covers insulation-resistance evaluation (IEC 60364-6 Table 6.1
/// structure), earth-fault loop impedance checking (Zs <= U0/Ia),
/// RCD trip/ramp evaluation, earth-electrode fall-of-potential
/// evaluation, R1+R2 continuity expected values, structured test
/// records with session summaries, and IEC 60364-6 commissioning
/// checklists. All tabulated limits are guidance values — see
/// docs/TABLE_VERIFICATION.md §2.27-2.31.
library;

import "dart:math";
import "calc_result.dart";
import "clause_links.dart";
import "constants.dart";

const double _eps = 1e-9;

// --- Typical data (flagged — docs/TABLE_VERIFICATION.md §2.27-2.31) ------

/// Insulation band -> (minimum MOhm, DC test voltage V).
const Map<String, (double, double)> insulationTable = {
  "selv_pelv": (0.5, 250),
  "up_to_500v": (0.5, 500),
  "above_500v": (1.0, 1000),
};
const double insulationReferenceTempC = 20;
const double insulationTempHalvingC = 10;

const Map<String, double> curveIaMultiple = {"B": 5, "C": 10, "D": 20};
const double zsAmbientRuleFactor = 0.8;
const double touchVoltageLimitV = 50;

/// RCD kind -> (min 1x ms, max 1x ms, max 5x ms).
const Map<String, (double, double, double)> rcdLimitsMs = {
  "general": (0, 300, 40),
  "s_type": (130, 500, 150),
};
const double rcdRampMinFactor = 0.5;
const double rcdRampMaxFactor = 1.0;

const double probeCurrentDistanceFactor = 5.0;
const double probeVoltagePositionFactor = 0.62;
const double continuityDefaultTolerancePct = 10;

const List<String> testTypes = [
  "insulation",
  "loop_impedance",
  "rcd",
  "earth_electrode",
  "continuity",
  "polarity",
  "functional",
];

void _requirePositive(String field, double v) {
  if (v <= 0) {
    throw CalcValidationException(field, "err_positive", "Value must be > 0");
  }
}

void _requireNonNegative(String field, double v) {
  if (v < 0) {
    throw CalcValidationException(field, "err_positive", "Value must be >= 0");
  }
}

void _requireRange(String field, double v, double lo, double hi) {
  if (v < lo || v > hi) {
    throw CalcValidationException(
        field, "err_range", "Value must be in [$lo, $hi]");
  }
}

String _choice(String field, String value, List<String> options) {
  if (!options.contains(value)) {
    throw CalcValidationException(field, "err_choice", "Invalid choice");
  }
  return value;
}

double _resistivityAtTemp(String material, double tempC) =>
    resistivity20(material) * (1 + alphaFor(material) * (tempC - 20));

/// Required disconnection time (s) per IEC 60364-4-41 structure
/// (mirrors panels.required_disconnection_time_s); null for IT.
double? requiredDisconnectionTimeS(
    String earthingSystem, String circuitType, double breakerInA) {
  final isFinal = circuitType == "final" && breakerInA <= 32;
  if (earthingSystem == "TN") return isFinal ? 0.4 : 5.0;
  if (earthingSystem == "TT") return isFinal ? 0.2 : 1.0;
  return null;
}

// ---------------------------------------------------------------------------
// 1. Insulation resistance
// ---------------------------------------------------------------------------

CalcResult calculateInsulationTest({
  required double measuredMohm,
  double circuitVoltageV = 230,
  String circuitKind = "power",
  double? testVoltageV,
  double? ambientTempC,
  double? minRequiredMohm,
}) {
  _requirePositive("measured_mohm", measuredMohm);
  _requirePositive("circuit_voltage_v", circuitVoltageV);
  final kind = _choice(
      "circuit_kind", circuitKind.toLowerCase(), ["power", "selv_pelv"]);
  final band = kind == "selv_pelv"
      ? "selv_pelv"
      : (circuitVoltageV <= 500 ? "up_to_500v" : "above_500v");
  final (tableMin, tableTestV) = insulationTable[band]!;
  final minimum = minRequiredMohm ?? tableMin;
  if (minRequiredMohm != null) {
    _requirePositive("min_required_mohm", minRequiredMohm);
  }
  final testV = testVoltageV ?? tableTestV;
  if (testVoltageV != null) _requirePositive("test_voltage_v", testVoltageV);

  var corrected = measuredMohm;
  var tempFactor = 1.0;
  if (ambientTempC != null) {
    _requireRange("ambient_temp_c", ambientTempC, -20, 80);
    tempFactor = pow(2, (ambientTempC - insulationReferenceTempC) /
            insulationTempHalvingC)
        .toDouble();
    corrected = measuredMohm * tempFactor;
  }
  final passed = corrected + _eps >= minimum;
  final margin = corrected / minimum;

  final steps = <String>[
    "Circuit band $band: minimum ${minimum.toStringAsFixed(1)} MOhm, recommended test voltage ${tableTestV.toStringAsFixed(0)} V DC",
    "Measured ${measuredMohm.toStringAsFixed(2)} MOhm at ${testV.toStringAsFixed(0)} V DC",
  ];
  if (ambientTempC != null) {
    steps.add(
        "Temperature correction to 20 degC: ${measuredMohm.toStringAsFixed(2)} x 2^( (${ambientTempC.toStringAsFixed(0)} - 20) / 10 ) = ${corrected.toStringAsFixed(3)} MOhm");
  }
  steps.add(
      "Margin = ${corrected.toStringAsFixed(3)} / ${minimum.toStringAsFixed(1)} = ${margin.toStringAsFixed(2)} -> ${passed ? 'PASS' : 'FAIL'}");

  final warnings = <String>["warn_testing_guidance"];
  if (testV + _eps < tableTestV) warnings.add("warn_test_voltage_low");
  if (!passed) {
    warnings.add("warn_insulation_fail");
  } else if (margin < 2.0) {
    warnings.add("warn_insulation_margin");
  }

  return CalcResult(
    calculator: "insulation_test",
    inputs: {
      "Measured": "${measuredMohm.toStringAsFixed(2)} MOhm",
      "Circuit": "${circuitVoltageV.toStringAsFixed(0)} V ($kind)",
      "Test voltage": "${testV.toStringAsFixed(0)} V DC",
      if (ambientTempC != null)
        "Ambient": "${ambientTempC.toStringAsFixed(0)} °C",
    },
    values: {
      "min_required_mohm": minimum,
      "recommended_test_voltage_v": tableTestV,
      "corrected_resistance_mohm": corrected,
      "temperature_factor": tempFactor,
      "margin_ratio": margin,
      "passed": passed ? 1 : 0,
    },
    steps: steps,
    assumptions: const [
      "Minimum insulation resistance and test voltage follow the IEC 60364-6 Table 6.1 structure (guidance values).",
      "Temperature correction: resistance halves per 10 degC rise; corrected to 20 degC.",
      "Sensitive electronic equipment disconnected or protected before testing.",
    ],
    warningKeys: warnings,
    references: const [
      "IEC 60364-6 Table 6.1 structure (insulation resistance minima)",
      "IEC 61557-2 (insulation resistance measuring equipment)",
    ],
    clauseRefs: clauseRefsFor("insulation_test"),
    ok: passed,
  );
}

// ---------------------------------------------------------------------------
// 2. Earth fault loop impedance
// ---------------------------------------------------------------------------

CalcResult calculateLoopImpedanceTest({
  required double measuredZsOhm,
  double u0V = 230,
  double breakerInA = 16,
  String breakerCurve = "C",
  String deviceType = "mcb",
  double? rcdMa,
  String earthingSystem = "TN",
  String circuitType = "final",
}) {
  _requirePositive("measured_zs_ohm", measuredZsOhm);
  _requirePositive("u0_v", u0V);
  _requirePositive("breaker_in_a", breakerInA);
  final curve = _choice(
      "breaker_curve", breakerCurve.toUpperCase(), ["B", "C", "D"]);
  final device =
      _choice("device_type", deviceType.toLowerCase(), ["mcb", "rcd"]);
  final system = _choice(
      "earthing_system", earthingSystem.toUpperCase(), ["TN", "TT", "IT"]);
  final ctype = _choice(
      "circuit_type", circuitType.toLowerCase(), ["final", "distribution"]);

  final double ia;
  final double zsMax;
  final String iaLabel;
  if (device == "rcd") {
    if (rcdMa == null) {
      throw const CalcValidationException(
          "rcd_ma", "err_required", "Required for RCD fault protection");
    }
    _requirePositive("rcd_ma", rcdMa);
    ia = rcdMa / 1000;
    zsMax = touchVoltageLimitV / ia;
    iaLabel = "RCD I_dn = ${rcdMa.toStringAsFixed(0)} mA (touch-voltage criterion)";
  } else {
    ia = curveIaMultiple[curve]! * breakerInA;
    zsMax = u0V / ia;
    iaLabel =
        "Ia = ${curveIaMultiple[curve]!.toStringAsFixed(0)} x ${breakerInA.toStringAsFixed(0)} A (curve $curve)";
  }

  final pfcA = u0V / measuredZsOhm;
  final passed = measuredZsOhm <= zsMax + _eps;
  final zs80 = zsAmbientRuleFactor * zsMax;
  final margin = zsMax / measuredZsOhm;
  final tReq = requiredDisconnectionTimeS(system, ctype, breakerInA);

  final steps = <String>[
    "$iaLabel -> Ia = ${ia.toStringAsFixed(3)} A",
    "Zs_max = ${device == 'rcd' ? '50' : u0V.toStringAsFixed(0)} / ${ia.toStringAsFixed(3)} = ${zsMax.toStringAsFixed(4)} ohm",
    "Measured Zs = ${measuredZsOhm.toStringAsFixed(3)} ohm -> ${passed ? 'PASS' : 'FAIL'} (margin ${margin.toStringAsFixed(2)})",
    "Prospective fault current = ${u0V.toStringAsFixed(0)} / ${measuredZsOhm.toStringAsFixed(3)} = ${pfcA.toStringAsFixed(1)} A",
    "80 % ambient rule limit = ${zs80.toStringAsFixed(4)} ohm",
  ];
  if (tReq != null) {
    steps.add("Required disconnection time ($system, $ctype): ${tReq.toStringAsFixed(1)} s");
  }

  final warnings = <String>["warn_testing_guidance"];
  if (!passed) {
    warnings.add("warn_zs_fail");
  } else if (measuredZsOhm > zs80) {
    warnings.add("warn_zs_marginal");
  }
  if (system == "IT") warnings.add("warn_it_second_fault");

  final values = <String, double>{
    "ia_a": ia,
    "zs_max_ohm": zsMax,
    "zs_80pct_limit_ohm": zs80,
    "prospective_fault_current_a": pfcA,
    "prospective_fault_current_ka": pfcA / 1000,
    "margin_ratio": margin,
    "passed": passed ? 1 : 0,
  };
  if (tReq != null) values["required_disconnection_time_s"] = tReq;

  return CalcResult(
    calculator: "loop_impedance_test",
    inputs: {
      "Measured Zs": "${measuredZsOhm.toStringAsFixed(3)} Ω",
      "U0": "${u0V.toStringAsFixed(0)} V",
      "Device": device == "rcd"
          ? "RCD ${rcdMa!.toStringAsFixed(0)} mA"
          : "$curve${breakerInA.toStringAsFixed(0)}",
      "System": "$system / $ctype",
    },
    values: values,
    steps: steps,
    assumptions: const [
      "Ia is the upper magnetic-trip threshold of the MCB curve, guaranteeing instantaneous disconnection when If >= Ia.",
      "RCD fault protection uses the 50 V touch-voltage criterion Zs_max = 50 / I_dn.",
      "80 % rule: ambient-temperature readings are compared with 0.8 x Zs_max to allow for conductor heating under fault.",
    ],
    warningKeys: warnings,
    references: const [
      "IEC 60364-4-41 (automatic disconnection; Zs <= U0/Ia)",
      "IEC 60364-6 (loop impedance measurement)",
      "IEC 61557-3 (loop impedance measuring equipment)",
    ],
    clauseRefs: clauseRefsFor("loop_impedance_test"),
    ok: passed,
  );
}

// ---------------------------------------------------------------------------
// 3. RCD test
// ---------------------------------------------------------------------------

CalcResult calculateRcdTest({
  required double idnMa,
  double? tripTime1xMs,
  double? tripTime5xMs,
  double? rampTripMa,
  String rcdType = "general",
}) {
  _requirePositive("idn_ma", idnMa);
  final kind =
      _choice("rcd_type", rcdType.toLowerCase(), ["general", "s_type"]);
  if (tripTime1xMs == null && tripTime5xMs == null && rampTripMa == null) {
    throw const CalcValidationException("trip_time_1x_ms", "err_required",
        "At least one measurement is required");
  }
  final (min1x, max1x, max5x) = rcdLimitsMs[kind]!;
  final rampMin = rcdRampMinFactor * idnMa;
  final rampMax = rcdRampMaxFactor * idnMa;

  final steps = <String>[
    "RCD I_dn = ${idnMa.toStringAsFixed(0)} mA ($kind): limits 1x ${min1x.toStringAsFixed(0)}-${max1x.toStringAsFixed(0)} ms, 5x <= ${max5x.toStringAsFixed(0)} ms, ramp ${rampMin.toStringAsFixed(0)} < I_trip <= ${rampMax.toStringAsFixed(0)} mA",
  ];
  final warnings = <String>["warn_testing_guidance"];
  final values = <String, double>{
    "limit_1x_min_ms": min1x,
    "limit_1x_max_ms": max1x,
    "limit_5x_max_ms": max5x,
    "ramp_min_ma": rampMin,
    "ramp_max_ma": rampMax,
  };
  var passed = true;

  if (tripTime1xMs != null) {
    _requirePositive("trip_time_1x_ms", tripTime1xMs);
    final ok1 = tripTime1xMs >= min1x - _eps && tripTime1xMs <= max1x + _eps;
    values["trip_time_1x_ms"] = tripTime1xMs;
    values["passed_1x"] = ok1 ? 1 : 0;
    steps.add(
        "At 1xI_dn (${idnMa.toStringAsFixed(0)} mA): ${tripTime1xMs.toStringAsFixed(0)} ms -> ${ok1 ? 'PASS' : 'FAIL'}");
    if (!ok1) {
      passed = false;
      warnings.add("warn_rcd_time_1x");
    }
  }
  if (tripTime5xMs != null) {
    _requirePositive("trip_time_5x_ms", tripTime5xMs);
    final ok5 = tripTime5xMs <= max5x + _eps;
    values["trip_time_5x_ms"] = tripTime5xMs;
    values["passed_5x"] = ok5 ? 1 : 0;
    steps.add(
        "At 5xI_dn (${(5 * idnMa).toStringAsFixed(0)} mA): ${tripTime5xMs.toStringAsFixed(0)} ms -> ${ok5 ? 'PASS' : 'FAIL'}");
    if (!ok5) {
      passed = false;
      warnings.add("warn_rcd_time_5x");
    }
  }
  if (rampTripMa != null) {
    _requirePositive("ramp_trip_ma", rampTripMa);
    final okRamp = rampTripMa > rampMin + _eps && rampTripMa <= rampMax + _eps;
    values["ramp_trip_ma"] = rampTripMa;
    values["ramp_trip_factor"] = rampTripMa / idnMa;
    values["passed_ramp"] = okRamp ? 1 : 0;
    steps.add(
        "Ramp trip at ${rampTripMa.toStringAsFixed(0)} mA (${(rampTripMa / idnMa).toStringAsFixed(2)} x I_dn) -> ${okRamp ? 'PASS' : 'FAIL'}");
    if (!okRamp) {
      passed = false;
      warnings.add(rampTripMa <= rampMin + _eps
          ? "warn_rcd_ramp_low"
          : "warn_rcd_ramp_high");
    }
  }
  values["passed"] = passed ? 1 : 0;

  return CalcResult(
    calculator: "rcd_test",
    inputs: {
      "IΔn": "${idnMa.toStringAsFixed(0)} mA ($kind)",
      if (tripTime1xMs != null)
        "Trip 1x": "${tripTime1xMs.toStringAsFixed(0)} ms",
      if (tripTime5xMs != null)
        "Trip 5x": "${tripTime5xMs.toStringAsFixed(0)} ms",
      if (rampTripMa != null)
        "Ramp": "${rampTripMa.toStringAsFixed(0)} mA",
    },
    values: values,
    steps: steps,
    assumptions: const [
      "Trip-time limits follow the IEC 61008 general / S-type structure (guidance values).",
      "Tests performed at both 0 deg and 180 deg phase angles; the slower result governs.",
      "Standing leakage current on the circuit is small compared with I_dn.",
    ],
    warningKeys: warnings,
    references: const [
      "IEC 61008 (RCD performance requirements)",
      "IEC 60364-6 (RCD testing)",
      "IEC 61557-6 (RCD measuring equipment)",
    ],
    clauseRefs: clauseRefsFor("rcd_test"),
    ok: passed,
  );
}

// ---------------------------------------------------------------------------
// 4. Earth electrode
// ---------------------------------------------------------------------------

CalcResult calculateEarthElectrodeTest({
  required double measuredRaOhm,
  double? idnMa,
  double? targetRaOhm,
  double? electrodeLengthM,
  double seasonalFactor = 1.0,
}) {
  _requirePositive("measured_ra_ohm", measuredRaOhm);
  _requireRange("seasonal_factor", seasonalFactor, 1, 5);
  final double target;
  final String targetLabel;
  if (targetRaOhm != null) {
    _requirePositive("target_ra_ohm", targetRaOhm);
    target = targetRaOhm;
    targetLabel = "specified target ${target.toStringAsFixed(1)} ohm";
    if (idnMa != null) _requirePositive("idn_ma", idnMa);
  } else if (idnMa != null) {
    _requirePositive("idn_ma", idnMa);
    target = touchVoltageLimitV / (idnMa / 1000);
    targetLabel =
        "50 V / ${idnMa.toStringAsFixed(0)} mA = ${target.toStringAsFixed(1)} ohm (TT criterion)";
  } else {
    throw const CalcValidationException("target_ra_ohm", "err_required",
        "Provide target_ra_ohm or idn_ma");
  }

  final corrected = measuredRaOhm * seasonalFactor;
  final passed = corrected <= target + _eps;
  final margin = target / corrected;

  final steps = <String>[
    "Target: $targetLabel",
    "Measured Ra = ${measuredRaOhm.toStringAsFixed(2)} ohm${seasonalFactor != 1.0 ? ' x seasonal factor $seasonalFactor = ${corrected.toStringAsFixed(2)} ohm' : ''}",
    "${corrected.toStringAsFixed(2)} ohm vs ${target.toStringAsFixed(2)} ohm -> ${passed ? 'PASS' : 'FAIL'} (margin ${margin.toStringAsFixed(2)})",
  ];
  final values = <String, double>{
    "target_ra_ohm": target,
    "corrected_ra_ohm": corrected,
    "margin_ratio": margin,
    "passed": passed ? 1 : 0,
  };
  if (idnMa != null) {
    final touch = corrected * idnMa / 1000;
    values["touch_voltage_v"] = touch;
    steps.add(
        "Touch voltage at I_dn: ${corrected.toStringAsFixed(2)} x ${(idnMa / 1000).toStringAsFixed(3)} = ${touch.toStringAsFixed(2)} V (limit 50 V)");
  }
  if (electrodeLengthM != null) {
    _requirePositive("electrode_length_m", electrodeLengthM);
    final dCurrent = probeCurrentDistanceFactor * electrodeLengthM;
    final dVoltage = probeVoltagePositionFactor * dCurrent;
    values["current_probe_distance_m"] = dCurrent;
    values["voltage_probe_distance_m"] = dVoltage;
    steps.add(
        "Probe placement for a ${electrodeLengthM.toStringAsFixed(1)} m electrode: current probe >= ${dCurrent.toStringAsFixed(1)} m, voltage probe at 62 % = ${dVoltage.toStringAsFixed(1)} m");
  }

  final warnings = <String>["warn_testing_guidance"];
  if (!passed) warnings.add("warn_earth_fail");
  if (seasonalFactor == 1.0) warnings.add("warn_earth_seasonal");

  return CalcResult(
    calculator: "earth_electrode_test",
    inputs: {
      "Measured Ra": "${measuredRaOhm.toStringAsFixed(2)} Ω",
      if (idnMa != null) "IΔn": "${idnMa.toStringAsFixed(0)} mA",
      if (targetRaOhm != null)
        "Target": "${targetRaOhm.toStringAsFixed(1)} Ω",
      if (electrodeLengthM != null)
        "Electrode": "${electrodeLengthM.toStringAsFixed(1)} m",
    },
    values: values,
    steps: steps,
    assumptions: const [
      "Fall-of-potential (62 % rule) measurement with probes outside the electrode's resistance area.",
      "TT criterion Ra x I_dn <= 50 V where an RCD provides fault protection.",
      "Seasonal factor accounts for soil drying/freezing between test and worst-case conditions.",
    ],
    warningKeys: warnings,
    references: const [
      "IEC 60364-5-54 (earthing arrangements)",
      "IEC 60364-6 (earth electrode resistance measurement)",
      "IEC 61557-5 (earth resistance measuring equipment)",
    ],
    clauseRefs: clauseRefsFor("earth_electrode_test"),
    ok: passed,
  );
}

// ---------------------------------------------------------------------------
// 5. Continuity R1+R2
// ---------------------------------------------------------------------------

CalcResult calculateContinuityR1R2({
  required double lengthM,
  required double phaseSizeMm2,
  required double cpcSizeMm2,
  String material = "Cu",
  String insulation = "PVC",
  double testTempC = 20,
  double? measuredOhm,
  double tolerancePct = continuityDefaultTolerancePct,
  double? zeOhm,
  double? breakerInA,
  String breakerCurve = "C",
  double u0V = 230,
}) {
  _requirePositive("length_m", lengthM);
  _requirePositive("phase_size_mm2", phaseSizeMm2);
  _requirePositive("cpc_size_mm2", cpcSizeMm2);
  final mat = _choice("material", material, ["Cu", "Al"]);
  final ins =
      _choice("insulation", insulation.toUpperCase(), ["PVC", "XLPE"]);
  _requireRange("test_temp_c", testTempC, -20, 80);
  _requireRange("tolerance_pct", tolerancePct, 0, 100);
  _requirePositive("u0_v", u0V);

  final rhoTest = _resistivityAtTemp(mat, testTempC);
  final r1 = rhoTest / phaseSizeMm2 * lengthM;
  final r2 = rhoTest / cpcSizeMm2 * lengthM;
  final expected = r1 + r2;
  final rhoHot = _resistivityAtTemp(mat, tMaxFor(ins));
  final expectedHot = (rhoHot / phaseSizeMm2 + rhoHot / cpcSizeMm2) * lengthM;

  final steps = <String>[
    "rho($mat, ${testTempC.toStringAsFixed(0)} degC) = ${rhoTest.toStringAsFixed(5)} ohm.mm2/m",
    "R1 = ${rhoTest.toStringAsFixed(5)} / ${phaseSizeMm2.toStringAsFixed(1)} x ${lengthM.toStringAsFixed(0)} = ${r1.toStringAsFixed(4)} ohm; R2 = ${rhoTest.toStringAsFixed(5)} / ${cpcSizeMm2.toStringAsFixed(1)} x ${lengthM.toStringAsFixed(0)} = ${r2.toStringAsFixed(4)} ohm",
    "R1+R2 expected = ${expected.toStringAsFixed(4)} ohm (${expectedHot.toStringAsFixed(4)} ohm at ${tMaxFor(ins).toStringAsFixed(0)} degC operating)",
  ];
  final values = <String, double>{
    "r1_ohm": r1,
    "r2_ohm": r2,
    "expected_r1r2_ohm": expected,
    "expected_r1r2_hot_ohm": expectedHot,
    "resistivity_ohm_mm2_per_m": rhoTest,
  };
  final warnings = <String>["warn_testing_guidance"];
  var passed = true;

  if (measuredOhm != null) {
    _requirePositive("measured_ohm", measuredOhm);
    final deviation = (measuredOhm - expected) / expected * 100;
    final okMeas = measuredOhm <= expected * (1 + tolerancePct / 100) + _eps;
    values["measured_ohm"] = measuredOhm;
    values["deviation_pct"] = deviation;
    values["passed_continuity"] = okMeas ? 1 : 0;
    steps.add(
        "Measured ${measuredOhm.toStringAsFixed(3)} ohm vs expected ${expected.toStringAsFixed(4)} ohm (${deviation >= 0 ? '+' : ''}${deviation.toStringAsFixed(1)} %, tolerance +${tolerancePct.toStringAsFixed(0)} %) -> ${okMeas ? 'PASS' : 'FAIL'}");
    if (!okMeas) {
      passed = false;
      warnings.add("warn_continuity_high");
    }
    if (deviation < -tolerancePct) warnings.add("warn_continuity_low");
  }

  if (zeOhm != null) {
    _requireNonNegative("ze_ohm", zeOhm);
    final zsEst = zeOhm + expectedHot;
    values["zs_estimated_ohm"] = zsEst;
    steps.add(
        "Zs estimated = Ze ${zeOhm.toStringAsFixed(2)} + (R1+R2)hot ${expectedHot.toStringAsFixed(4)} = ${zsEst.toStringAsFixed(4)} ohm");
    if (breakerInA != null) {
      _requirePositive("breaker_in_a", breakerInA);
      final curve = _choice(
          "breaker_curve", breakerCurve.toUpperCase(), ["B", "C", "D"]);
      final ia = curveIaMultiple[curve]! * breakerInA;
      final zsMax = u0V / ia;
      final okZs = zsEst <= zsMax + _eps;
      values["zs_max_ohm"] = zsMax;
      values["passed_zs_estimate"] = okZs ? 1 : 0;
      steps.add(
          "Zs_max = ${u0V.toStringAsFixed(0)} / ${ia.toStringAsFixed(0)} = ${zsMax.toStringAsFixed(4)} ohm -> ${okZs ? 'PASS' : 'FAIL'}");
      if (!okZs) {
        passed = false;
        warnings.add("warn_zs_estimate_fail");
      }
    }
  }
  values["passed"] = passed ? 1 : 0;

  return CalcResult(
    calculator: "continuity_test",
    inputs: {
      "Length": "${lengthM.toStringAsFixed(0)} m",
      "Conductors":
          "$mat ${phaseSizeMm2.toStringAsFixed(1)} / CPC ${cpcSizeMm2.toStringAsFixed(1)} mm² $ins",
      if (measuredOhm != null)
        "Measured": "${measuredOhm.toStringAsFixed(3)} Ω",
      if (zeOhm != null) "Ze": "${zeOhm.toStringAsFixed(2)} Ω",
    },
    values: values,
    steps: steps,
    assumptions: const [
      "Expected R1+R2 uses conductor resistivity at the test temperature; the hot value uses the insulation maximum operating temperature.",
      "Test leads nulled/zeroed before measurement.",
      "Estimated Zs uses the hot R1+R2 (fault-temperature conductors).",
    ],
    warningKeys: warnings,
    references: const [
      "IEC 60364-6 (continuity of protective conductors)",
      "IEC 61557-4 (low-resistance measuring equipment)",
    ],
    clauseRefs: clauseRefsFor("continuity_test"),
    ok: passed,
  );
}

// ---------------------------------------------------------------------------
// 6. Test records & session summary
// ---------------------------------------------------------------------------

/// One structured test record (Phase 7), persisted locally by the
/// Site & Testing feature and summarised into session verdicts.
class TestRecord {
  final String id;
  final String testType;
  final bool passed;
  final String projectName;
  final String panelName;
  final String circuitRef;
  final String instrument;
  final String tester;
  final String dateIso;
  final Map<String, double> measured;
  final String notes;

  const TestRecord({
    required this.id,
    required this.testType,
    required this.passed,
    this.projectName = "",
    this.panelName = "",
    this.circuitRef = "",
    this.instrument = "",
    this.tester = "",
    this.dateIso = "",
    this.measured = const {},
    this.notes = "",
  });

  Map<String, dynamic> toJson() => {
        "id": id,
        "test_type": testType,
        "verdict": passed ? "pass" : "fail",
        "project_name": projectName,
        "panel_name": panelName,
        "circuit_ref": circuitRef,
        "instrument": instrument,
        "tester": tester,
        "date_iso": dateIso,
        "measured": measured,
        "notes": notes,
      };

  factory TestRecord.fromJson(Map<String, dynamic> j) => TestRecord(
        id: j["id"] as String? ?? "",
        testType: j["test_type"] as String? ?? "functional",
        passed: (j["verdict"] as String? ?? "fail") == "pass",
        projectName: j["project_name"] as String? ?? "",
        panelName: j["panel_name"] as String? ?? "",
        circuitRef: j["circuit_ref"] as String? ?? "",
        instrument: j["instrument"] as String? ?? "",
        tester: j["tester"] as String? ?? "",
        dateIso: j["date_iso"] as String? ?? "",
        measured: Map<String, double>.from(
            (j["measured"] as Map?)?.map(
                    (k, v) => MapEntry("$k", (v as num).toDouble())) ??
                {}),
        notes: j["notes"] as String? ?? "",
      );
}

CalcResult calculateTestSession({
  required List<TestRecord> records,
  String projectName = "",
  String panelName = "",
}) {
  if (records.isEmpty) {
    throw const CalcValidationException(
        "records", "err_required", "At least one record is required");
  }
  for (final r in records) {
    _choice("test_type", r.testType, testTypes);
  }
  final total = records.length;
  final passedCount = records.where((r) => r.passed).length;
  final failedCount = total - passedCount;
  final passRate = passedCount / total * 100;
  final overall = failedCount == 0;

  final values = <String, double>{
    "total_records": total.toDouble(),
    "passed_records": passedCount.toDouble(),
    "failed_records": failedCount.toDouble(),
    "pass_rate_pct": passRate,
    "passed": overall ? 1 : 0,
  };
  final steps = <String>[
    "$total records: $passedCount pass, $failedCount fail (${passRate.toStringAsFixed(1)} % pass rate)",
  ];
  for (final t in testTypes) {
    final subset = records.where((r) => r.testType == t).toList();
    if (subset.isEmpty) continue;
    final p = subset.where((r) => r.passed).length;
    values["count_$t"] = subset.length.toDouble();
    values["passed_$t"] = p.toDouble();
    steps.add("$t: $p/${subset.length} pass");
  }
  steps.add(
      "Session verdict: ${overall ? 'PASS' : 'FAIL — failures must be rectified and retested'}");

  final warnings = <String>["warn_testing_guidance"];
  if (!overall) warnings.add("warn_session_failures");

  return CalcResult(
    calculator: "test_session",
    inputs: {
      if (projectName.isNotEmpty) "Project": projectName,
      if (panelName.isNotEmpty) "Panel": panelName,
      "Records": "$total",
    },
    values: values,
    steps: steps,
    assumptions: const [
      "Every record carries a final pass/fail verdict from its own test evaluation.",
      "A session passes only when all records pass (IEC 60364-6 verification philosophy).",
    ],
    warningKeys: warnings,
    references: const [
      "IEC 60364-6 (verification reporting and certification)",
    ],
    clauseRefs: clauseRefsFor("test_session"),
    ok: overall,
    details: {
      "records": records.map((r) => r.toJson()).toList(),
    },
  );
}

// ---------------------------------------------------------------------------
// 7. Commissioning checklist
// ---------------------------------------------------------------------------

class ChecklistItem {
  final String id;
  final String group; // visual | tests
  final String textEn;
  final int order;
  const ChecklistItem(this.id, this.group, this.textEn, this.order);
}

const List<(String, String)> _visualBase = [
  ("vis_shock", "Protection against electric shock: basic protection (insulation, barriers, enclosures) intact"),
  ("vis_enclosures", "Enclosures and covers complete, IP rating suitable, no damage"),
  ("vis_identification", "Conductors and circuits identified; panel schedules and labels match the installation"),
  ("vis_cable_routing", "Cables correctly routed, supported and protected against mechanical damage"),
  ("vis_device_ratings", "Protective devices rated and set for the circuits they protect"),
  ("vis_earthing", "Earthing and bonding conductors present, correctly sized and terminated"),
  ("vis_connections", "Connections tight and accessible; no signs of overheating"),
  ("vis_diagrams", "Single-line diagrams, charts and warning notices in place"),
];
const List<(String, String)> _testSequenceBase = [
  ("tst_continuity", "Continuity of protective conductors and ring final circuits (R1+R2)"),
  ("tst_insulation", "Insulation resistance of every circuit"),
  ("tst_polarity", "Polarity of all circuits and accessories"),
  ("tst_earth_electrode", "Earth electrode resistance (where applicable)"),
  ("tst_loop", "Earth fault loop impedance Zs at the furthest point of each circuit"),
  ("tst_rcd", "RCD operation: trip times at 1x and 5x Idn and ramp test"),
  ("tst_functional", "Functional tests: switchgear, interlocks, alarms and controls"),
];
const Map<String, List<(String, String)>> _visualExtra = {
  "main": [
    ("vis_incoming", "Incoming device, metering and utility seals verified"),
    ("vis_surge", "Surge protective devices (SPD) status indicators healthy"),
  ],
  "distribution": [
    ("vis_busbar", "Busbar insulation, phase identification and spare ways blanked"),
  ],
  "final": [
    ("vis_accessories", "Accessories (sockets, switches) correctly wired and earthed"),
    ("vis_lighting", "Luminaires, emergency lighting and exit signs in place"),
  ],
};
const Map<String, List<(String, String)>> _testExtra = {
  "main": [
    ("tst_phase_sequence", "Phase sequence verified at the main board"),
    ("tst_voltage_drop", "Voltage drop within limits on the longest final circuit"),
  ],
  "distribution": [
    ("tst_phase_sequence", "Phase sequence verified at the distribution board"),
  ],
  "final": [
    ("tst_socket_polarity", "Socket-outlet polarity and earth continuity at every outlet"),
  ],
};

List<ChecklistItem> commissioningChecklistItems({
  String panelType = "distribution",
  String earthingSystem = "TN",
  bool hasRcd = true,
  int phases = 3,
}) {
  final ptype = _choice("panel_type", panelType.toLowerCase(),
      ["main", "distribution", "final"]);
  final system = _choice(
      "earthing_system", earthingSystem.toUpperCase(), ["TN", "TT", "IT"]);
  if (phases != 1 && phases != 3) {
    throw const CalcValidationException("phases", "err_range", "Must be 1 or 3");
  }
  final items = <ChecklistItem>[];
  void add(String group, List<(String, String)> bank) {
    for (final (id, text) in bank) {
      items.add(ChecklistItem(id, group, text, items.length + 1));
    }
  }

  add("visual", _visualBase);
  add("visual", _visualExtra[ptype] ?? const []);
  var tests = List<(String, String)>.of(_testSequenceBase);
  if (!hasRcd) tests = tests.where((t) => t.$1 != "tst_rcd").toList();
  if (system == "TN") {
    tests = tests
        .map((t) => t.$1 == "tst_earth_electrode"
            ? (t.$1, "${t.$2} (where an installation earth electrode is provided)")
            : t)
        .toList();
  }
  var extra = List<(String, String)>.of(_testExtra[ptype] ?? const []);
  if (phases == 1) {
    extra = extra.where((t) => t.$1 != "tst_phase_sequence").toList();
  }
  add("tests", tests);
  add("tests", extra);
  return items;
}

CalcResult calculateCommissioningChecklist({
  String panelType = "distribution",
  String earthingSystem = "TN",
  bool hasRcd = true,
  int phases = 3,
}) {
  final items = commissioningChecklistItems(
    panelType: panelType,
    earthingSystem: earthingSystem,
    hasRcd: hasRcd,
    phases: phases,
  );
  final visual = items.where((i) => i.group == "visual").toList();
  final tests = items.where((i) => i.group == "tests").toList();
  final steps = <String>[
    "Visual inspection (${visual.length} items):",
    ...visual.map((i) => "${i.order}. ${i.textEn}"),
    "Tests (${tests.length} items):",
    ...tests.map((i) => "${i.order}. ${i.textEn}"),
  ];
  return CalcResult(
    calculator: "commissioning_checklist",
    inputs: {
      "Panel type": panelType,
      "Earthing": earthingSystem,
      "Phases": "$phases",
    },
    values: {
      "visual_items": visual.length.toDouble(),
      "test_items": tests.length.toDouble(),
      "total_items": items.length.toDouble(),
    },
    steps: steps,
    assumptions: const [
      "Verification follows the IEC 60364-6 sequence: visual inspection before testing, dead tests before live tests.",
      "Checklist is a starting point — adapt to the installation and the authority's requirements.",
    ],
    warningKeys: const ["warn_testing_guidance"],
    references: const [
      "IEC 60364-6 (initial verification: inspection and testing)",
    ],
    clauseRefs: clauseRefsFor("commissioning_checklist"),
    ok: true,
    details: {
      "items": items
          .map((i) => {
                "id": i.id,
                "group": i.group,
                "text_en": i.textEn,
                "order": i.order,
              })
          .toList(),
    },
  );
}
