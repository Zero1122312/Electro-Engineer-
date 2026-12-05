/// Power distribution depth mirror (Phase 5) — Dart counterpart of
/// calculation_engine/power.py. Formulas and selection rules are kept
/// identical so the shared reference vectors (cases S-X in
/// calculation_engine/reference_vectors.json) reproduce in both engines.
///
/// Covers transformer / generator / UPS sizing, power-factor
/// correction, earthing electrodes, extended MCCB/ACB incoming-device
/// data above 630 A, and single-line diagram (SLD) generation from a
/// Phase 4 panel schedule (structured data rendered by a CustomPainter
/// in the UI layer; layout numbers mirror the Python SVG renderer).
library;

import "dart:math";
import "calc_result.dart";
import "clause_links.dart";
import "constants.dart";

const double _eps = 1e-9;
final double _sqrt3 = sqrt(3);

// --- Typical data (flagged — docs/TABLE_VERIFICATION.md §2.14-2.19) -------

/// Oil-immersed transformer typical losses (W): rating kVA -> (P0, Pk).
final Map<double, (double, double)> transformerLossesW = {
  100: (280, 1750), 125: (340, 2050), 160: (400, 2350), 200: (480, 2750),
  250: (560, 3250), 315: (650, 3850), 400: (750, 4600), 500: (930, 5500),
  630: (1100, 6500), 800: (1300, 7800), 1000: (1550, 9300),
  1250: (1850, 11000), 1600: (2200, 13000), 2000: (2600, 16000),
  2500: (3100, 19500),
};

double transformerUkGuidance(double kva) =>
    kva <= 630 ? 4 : (kva <= 1250 ? 5 : (kva <= 2000 ? 6 : 7));

(double, double) transformerLosses(double kva) {
  final sizes = transformerLossesW.keys.toList()..sort();
  if (kva <= sizes.first) return transformerLossesW[sizes.first]!;
  if (kva >= sizes.last) return transformerLossesW[sizes.last]!;
  for (var i = 0; i < sizes.length - 1; i++) {
    final lo = sizes[i], hi = sizes[i + 1];
    if (kva >= lo && kva <= hi) {
      final f = (kva - lo) / (hi - lo);
      final a = transformerLossesW[lo]!, b = transformerLossesW[hi]!;
      return (a.$1 + f * (b.$1 - a.$1), a.$2 + f * (b.$2 - a.$2));
    }
  }
  return transformerLossesW[sizes.last]!;
}

const List<double> standardGensetKva = [
  10, 15, 20, 30, 40, 50, 60, 80, 100, 125, 150, 200, 250, 300, 400,
  500, 625, 750, 1000, 1250, 1500, 2000, 2500
];
const Map<String, double> motorStartMultiples = {
  "dol": 6, "star_delta": 2, "soft_start": 3, "vsd": 1.2
};
const double gensetXdPu = 0.12;
const double gensetStepAcceptance = 0.60;

const List<double> standardUpsKva = [
  1, 2, 3, 5, 6, 10, 15, 20, 30, 40, 60, 80, 100, 120, 160, 200, 250,
  300, 400, 500, 600, 800, 1000
];
const List<double> batteryBlockAh = [7, 9, 12, 18, 26, 38, 65, 100, 150, 200];
const double batteryBlockV = 12;

const List<double> capacitorStepsKvar = [5, 10, 20, 25, 50];
const int capacitorMaxSteps = 12;
const double capacitorBreakerFactor = 1.5;

const Map<int, double> rodUtilization = {
  1: 1.00, 2: 0.85, 3: 0.80, 4: 0.75, 5: 0.72, 6: 0.70, 7: 0.68,
  8: 0.67, 9: 0.66, 10: 0.65
};

/// Extended incoming frames above 630 A: (rating A, type, typical Icu kA).
const List<(double, String, double)> extendedBreakerSeries = [
  (800, "MCCB", 50), (1000, "MCCB", 50), (1250, "MCCB", 65),
  (1600, "MCCB", 65), (2000, "ACB", 65), (2500, "ACB", 80),
  (3200, "ACB", 100),
];
const List<double> standardIcuKaPower = [4.5, 6, 10, 15, 25, 36, 50, 65, 80, 100];

class IncomingDevice {
  final double ratingA;
  final String deviceType;
  final double? icuKa;
  final bool? icuOk;
  const IncomingDevice(this.ratingA, this.deviceType, this.icuKa, this.icuOk);
}

/// Incoming-device selection incl. Phase 5 MCCB/ACB frames above 630 A.
/// Mirrors calculation_engine.power.select_incoming_device.
IncomingDevice? selectIncomingDevice(double requiredA, [double? ikKa]) {
  if (requiredA <= 0) {
    throw const CalcValidationException(
        "required_a", "err_positive", "Required current must be > 0");
  }
  for (final rating in standardBreakers) {
    if (rating >= requiredA - _eps) {
      double? icu;
      if (ikKa != null) {
        for (final v in standardIcuKaPower) {
          if (v >= ikKa - _eps) {
            icu = v;
            break;
          }
        }
      }
      return IncomingDevice(rating, rating <= 63 ? "MCB" : "MCCB", icu,
          ikKa == null ? null : icu != null);
    }
  }
  for (final (rating, type, icu) in extendedBreakerSeries) {
    if (rating >= requiredA - _eps) {
      return IncomingDevice(
          rating, type, icu, ikKa == null ? null : icu >= ikKa - _eps);
    }
  }
  return null;
}

double? _smallestAtLeast(List<double> series, double value) {
  for (final v in series) {
    if (v >= value - _eps) return v;
  }
  return null;
}

double _tanPhi(double pf) => sqrt(max(0, 1 - pf * pf)) / pf;

void _requirePf(String field, double pf) {
  if (pf <= 0 || pf > 1) {
    throw CalcValidationException(field, "err_pf", "Power factor must be in (0,1]");
  }
}

void _requirePositive(String field, double v) {
  if (v <= 0) {
    throw CalcValidationException(field, "err_positive", "Value must be > 0");
  }
}

void _requireRange(String field, double v, double lo, double hi,
    {bool loInclusive = true}) {
  final below = loInclusive ? v < lo : v <= lo;
  if (below || v > hi) {
    throw CalcValidationException(
        field, "err_range", "Value must be in range ($lo, $hi]");
  }
}

// ---------------------------------------------------------------------------
// Transformer
// ---------------------------------------------------------------------------

CalcResult calculateTransformerSizing({
  double? demandKva,
  double? demandKw,
  double pf = 0.9,
  double loadingTarget = 0.8,
  double voltageV = 400,
  double futureGrowthPct = 0,
  int parallelUnits = 1,
  double? ukPct,
  double loadFactor = 0.6,
  double operatingHours = 8760,
}) {
  if ((demandKva == null) == (demandKw == null)) {
    throw const CalcValidationException("demand_kva", "err_required",
        "Exactly one of demand kVA / kW is required");
  }
  _requirePf("pf", pf);
  final double kva, kw;
  if (demandKw != null) {
    _requirePositive("demand_kw", demandKw);
    kw = demandKw;
    kva = kw / pf;
  } else {
    _requirePositive("demand_kva", demandKva!);
    kva = demandKva;
    kw = kva * pf;
  }
  _requireRange("loading_target", loadingTarget, 0, 1, loInclusive: false);
  _requirePositive("voltage_v", voltageV);
  _requireRange("future_growth_pct", futureGrowthPct, 0, 200);
  if (parallelUnits < 1 || parallelUnits > 4) {
    throw const CalcValidationException(
        "parallel_units", "err_range", "Units must be 1..4");
  }
  _requireRange("load_factor", loadFactor, 0, 1, loInclusive: false);
  _requirePositive("operating_hours", operatingHours);
  if (ukPct != null) _requireRange("uk_pct", ukPct, 0, 30, loInclusive: false);

  final designKva = kva * (1 + futureGrowthPct / 100);
  final requiredTotal = designKva / loadingTarget;
  final requiredUnit = requiredTotal / parallelUnits;
  final selected = _smallestAtLeast(standardTransformers, requiredUnit);

  final steps = <String>[
    "Demand = ${kva.toStringAsFixed(2)} kVA (${kw.toStringAsFixed(2)} kW at pf $pf)",
    "Design demand with $futureGrowthPct% growth = ${designKva.toStringAsFixed(2)} kVA",
    "Required = ${designKva.toStringAsFixed(2)} / $loadingTarget = ${requiredTotal.toStringAsFixed(2)} kVA",
  ];
  final warnings = <String>["warn_power_guidance"];
  final values = <String, double>{
    "demand_kva": kva,
    "demand_kw": kw,
    "design_kva": designKva,
    "required_kva": requiredTotal,
    "required_unit_kva": requiredUnit,
    "parallel_units": parallelUnits.toDouble(),
  };
  var ok = selected != null;
  if (selected == null) {
    warnings.add("warn_no_size");
    values.addAll({
      "selected_kva": 0, "loading_pct": 0, "loading_now_pct": 0,
      "rated_current_a": 0, "total_loss_w": 0, "efficiency_pct": 0,
      "annual_loss_kwh": 0, "ik_terminal_ka": 0,
    });
  } else {
    final totalSelected = selected * parallelUnits;
    final loading = designKva / totalSelected * 100;
    final loadingNow = kva / totalSelected * 100;
    final ratedCurrent = selected * 1000 / (_sqrt3 * voltageV);
    final (p0, pk) = transformerLosses(selected);
    final frac = designKva / totalSelected;
    final totalLoss = parallelUnits * (p0 + pk * frac * frac);
    final pOutW = designKva * 1000 * pf;
    final efficiency = pOutW / (pOutW + totalLoss) * 100;
    final annualLoss =
        parallelUnits * (p0 + pk * loadFactor * loadFactor) * operatingHours / 1000;
    final ukUsed = ukPct ?? transformerUkGuidance(selected);
    final ikTerminal = selected / (_sqrt3 * (voltageV / 1000) * ukUsed / 100) / 1000;
    steps.add(
        "Selected = ${selected.toStringAsFixed(0)} kVA x $parallelUnits -> loading ${loading.toStringAsFixed(1)}%");
    steps.add(
        "Rated current = ${ratedCurrent.toStringAsFixed(1)} A/unit; losses P0=${p0.toStringAsFixed(0)} W, Pk=${pk.toStringAsFixed(0)} W -> total ${totalLoss.toStringAsFixed(0)} W; efficiency ${efficiency.toStringAsFixed(2)}%");
    steps.add(
        "Annual loss energy = ${annualLoss.toStringAsFixed(0)} kWh; uk=$ukUsed% -> Ik~${ikTerminal.toStringAsFixed(2)} kA/unit");
    if (loading > 100) {
      warnings.add("warn_overload");
      ok = false;
    } else if (loading > 90) {
      warnings.add("warn_high_loading");
    }
    if (loadingNow < 30) warnings.add("warn_low_loading");
    if (parallelUnits > 1) warnings.add("warn_parallel_transformer");
    values.addAll({
      "selected_kva": selected,
      "loading_pct": loading,
      "loading_now_pct": loadingNow,
      "rated_current_a": ratedCurrent,
      "total_rated_current_a": ratedCurrent * parallelUnits,
      "no_load_loss_w": p0,
      "load_loss_w": pk,
      "total_loss_w": totalLoss,
      "efficiency_pct": efficiency,
      "annual_loss_kwh": annualLoss,
      "uk_pct_used": ukUsed,
      "ik_terminal_ka": ikTerminal,
    });
  }
  return CalcResult(
    calculator: "transformer_sizing",
    inputs: {
      "Demand": "${kva.toStringAsFixed(2)} kVA",
      "pf": "$pf",
      "Loading target": "$loadingTarget",
      "Voltage": "$voltageV V",
      "Growth": "$futureGrowthPct%",
      "Units": "$parallelUnits",
    },
    values: values,
    steps: steps,
    assumptions: const [
      "Typical oil-immersed losses/uk — verify against manufacturer data.",
      "Total loss = P0 + Pk x (loading fraction)^2 per unit.",
      "Terminal Ik estimate at c=1.0 from uk only; use fault-level calculator for design.",
    ],
    warningKeys: warnings,
    references: const [
      "IEC 60076 (power transformers)",
      "IEC 60364-1 (general characteristics)",
      "Egyptian Code / SBC 401 (verify adopted edition)",
    ],
    clauseRefs: clauseRefsFor("transformer_sizing"),
    ok: ok,
  );
}

// ---------------------------------------------------------------------------
// Generator
// ---------------------------------------------------------------------------

CalcResult calculateGeneratorSizing({
  required double runningKw,
  double runningPf = 0.8,
  double largestMotorKw = 0,
  double motorPf = 0.85,
  double motorEfficiency = 0.9,
  String startMethod = "dol",
  double loadingTarget = 0.85,
  double stepAcceptance = gensetStepAcceptance,
  double xdPu = gensetXdPu,
  double? tankLitres,
}) {
  _requirePositive("running_kw", runningKw);
  _requirePf("running_pf", runningPf);
  if (largestMotorKw < 0 || largestMotorKw > runningKw) {
    throw const CalcValidationException("largest_motor_kw", "err_range",
        "Motor kW must be between 0 and the running load");
  }
  _requirePf("motor_pf", motorPf);
  _requireRange("motor_efficiency", motorEfficiency, 0, 1, loInclusive: false);
  final multiple = motorStartMultiples[startMethod];
  if (multiple == null) {
    throw const CalcValidationException(
        "start_method", "err_choice", "Unknown starting method");
  }
  _requireRange("loading_target", loadingTarget, 0, 1, loInclusive: false);
  _requireRange("step_acceptance", stepAcceptance, 0, 1, loInclusive: false);
  _requireRange("xd_pu", xdPu, 0, 0.5, loInclusive: false);
  if (tankLitres != null) _requirePositive("tank_litres", tankLitres);

  final runningKva = runningKw / runningPf;
  final motorKva =
      largestMotorKw > 0 ? largestMotorKw / (motorEfficiency * motorPf) : 0.0;
  final otherKva = (runningKw - largestMotorKw) / runningPf;
  final startingKva = motorKva * multiple;
  final peakKva = otherKva + startingKva;
  final stepKva = max(0.0, startingKva - motorKva);
  final requiredRunning = runningKva / loadingTarget;
  final requiredStep = stepKva > 0 ? stepKva / stepAcceptance : 0.0;
  final required = max(requiredRunning, requiredStep);
  final selected = _smallestAtLeast(standardGensetKva, required);

  final steps = <String>[
    "Running load = $runningKw kW / $runningPf = ${runningKva.toStringAsFixed(2)} kVA",
    if (largestMotorKw > 0)
      "Motor rated ${motorKva.toStringAsFixed(2)} kVA; starting ($startMethod) = ${startingKva.toStringAsFixed(2)} kVA; peak ${peakKva.toStringAsFixed(2)} kVA; step ${stepKva.toStringAsFixed(2)} kVA",
    "Required: running ${requiredRunning.toStringAsFixed(2)} kVA, step ${requiredStep.toStringAsFixed(2)} kVA -> ${required.toStringAsFixed(2)} kVA",
  ];
  final warnings = <String>["warn_power_guidance"];
  final values = <String, double>{
    "running_kva": runningKva,
    "motor_kva": motorKva,
    "starting_kva": startingKva,
    "peak_kva": peakKva,
    "step_kva": stepKva,
    "required_kva": required,
    "required_running_kva": requiredRunning,
    "required_step_kva": requiredStep,
  };
  var ok = selected != null;
  if (selected == null) {
    warnings.add("warn_no_size");
    values.addAll({
      "selected_kva": 0, "loading_pct": 0, "step_pct": 0,
      "voltage_dip_pct": 0, "fuel_lph": 0, "runtime_h": 0,
    });
  } else {
    final loading = runningKva / selected * 100;
    final stepPct = stepKva / selected * 100;
    final dip =
        startingKva > 0 ? startingKva / (startingKva + selected / xdPu) * 100 : 0.0;
    final ratedKw = selected * 0.8;
    final loadFraction = runningKw / ratedKw;
    final fuel = ratedKw * (0.06 + 0.21 * loadFraction);
    final runtime = tankLitres != null ? tankLitres / fuel : 0.0;
    steps.add(
        "Selected = ${selected.toStringAsFixed(0)} kVA -> loading ${loading.toStringAsFixed(1)}%, step ${stepPct.toStringAsFixed(1)}%");
    if (startingKva > 0) {
      steps.add("Voltage dip at start ~${dip.toStringAsFixed(1)}% (Xd''=$xdPu pu)");
    }
    steps.add(
        "Fuel ~${fuel.toStringAsFixed(1)} L/h${tankLitres != null ? " -> runtime ${runtime.toStringAsFixed(1)} h" : ""}");
    if (loading > 100) {
      warnings.add("warn_overload");
      ok = false;
    }
    if (loading < 30) warnings.add("warn_low_loading");
    if (dip > 20) warnings.add("warn_voltage_dip");
    if (startMethod == "dol" && largestMotorKw > 0 && stepPct > 40) {
      warnings.add("warn_dol_starting");
    }
    values.addAll({
      "selected_kva": selected,
      "loading_pct": loading,
      "step_pct": stepPct,
      "voltage_dip_pct": dip,
      "fuel_lph": fuel,
      "runtime_h": runtime,
    });
  }
  return CalcResult(
    calculator: "generator_sizing",
    inputs: {
      "Running load": "$runningKw kW",
      "Running pf": "$runningPf",
      "Largest motor": "$largestMotorKw kW ($startMethod)",
      "Loading target": "$loadingTarget",
      if (tankLitres != null) "Tank": "$tankLitres L",
    },
    values: values,
    steps: steps,
    assumptions: const [
      "Starting multiples typical (DOL 6x, star-delta 2x, soft-start 3x, VSD 1.2x); nameplate locked-rotor kVA governs.",
      "Step acceptance / Xd'' typical diesel values — verify with manufacturer data (ISO 8528).",
      "Fuel: L/h = rated kW x (0.06 + 0.21 x load fraction), typical diesel.",
    ],
    warningKeys: warnings,
    references: const [
      "ISO 8528 (generating sets)",
      "IEC 60364-5-53 (protective devices)",
      "Egyptian Code / SBC 401 (verify adopted edition)",
    ],
    clauseRefs: clauseRefsFor("generator_sizing"),
    ok: ok,
  );
}

// ---------------------------------------------------------------------------
// UPS
// ---------------------------------------------------------------------------

CalcResult calculateUpsSizing({
  required double loadKw,
  double loadPf = 0.9,
  double autonomyMin = 10,
  double batteryVoltageV = 192,
  double inverterEfficiency = 0.92,
  double dischargeFactor = 0.85,
  double agingFactor = 0.8,
  double temperatureFactor = 1.0,
  double maxLoading = 0.8,
}) {
  _requirePositive("load_kw", loadKw);
  _requirePf("load_pf", loadPf);
  _requirePositive("autonomy_min", autonomyMin);
  _requirePositive("battery_voltage_v", batteryVoltageV);
  final blocksExact = batteryVoltageV / batteryBlockV;
  if ((blocksExact - blocksExact.round()).abs() > 1e-6 || blocksExact < 1) {
    throw const CalcValidationException("battery_voltage_v", "err_range",
        "Battery voltage must be a multiple of 12 V");
  }
  final blocks = blocksExact.round();
  _requireRange("inverter_efficiency", inverterEfficiency, 0, 1, loInclusive: false);
  _requireRange("discharge_factor", dischargeFactor, 0, 1, loInclusive: false);
  _requireRange("aging_factor", agingFactor, 0, 1, loInclusive: false);
  _requireRange("temperature_factor", temperatureFactor, 0, 1, loInclusive: false);
  _requireRange("max_loading", maxLoading, 0, 1, loInclusive: false);

  final loadKva = loadKw / loadPf;
  final requiredKva = loadKva / maxLoading;
  final selected = _smallestAtLeast(standardUpsKva, requiredKva);
  final batteryWh = loadKw *
      1000 *
      (autonomyMin / 60) /
      (inverterEfficiency * dischargeFactor * agingFactor * temperatureFactor);
  final batteryAh = batteryWh / batteryVoltageV;
  final strings = max(1, (batteryAh / batteryBlockAh.last - _eps).ceil());
  final blockAh = _smallestAtLeast(batteryBlockAh, batteryAh / strings)!;

  final warnings = <String>["warn_power_guidance"];
  if (selected == null) warnings.add("warn_no_size");
  if (autonomyMin > 60) warnings.add("warn_long_autonomy");
  if (dischargeFactor < 0.7) warnings.add("warn_battery_discharge");

  return CalcResult(
    calculator: "ups_sizing",
    inputs: {
      "Load": "$loadKw kW",
      "Load pf": "$loadPf",
      "Autonomy": "$autonomyMin min",
      "Battery voltage": "$batteryVoltageV V",
    },
    values: {
      "load_kva": loadKva,
      "required_kva": requiredKva,
      "selected_kva": selected ?? 0,
      "loading_pct": selected != null ? loadKva / selected * 100 : 0,
      "battery_wh": batteryWh,
      "battery_ah": batteryAh,
      "blocks_per_string": blocks.toDouble(),
      "strings": strings.toDouble(),
      "block_ah": blockAh,
      "total_blocks": (blocks * strings).toDouble(),
    },
    steps: [
      "Load = $loadKw kW / $loadPf = ${loadKva.toStringAsFixed(2)} kVA -> required ${requiredKva.toStringAsFixed(2)} kVA",
      "Selected UPS = ${selected?.toStringAsFixed(0) ?? "-"} kVA",
      "Battery energy = ${batteryWh.toStringAsFixed(0)} Wh -> ${batteryAh.toStringAsFixed(2)} Ah at $batteryVoltageV V",
      "$blocks x 12 V blocks x $strings string(s) of ${blockAh.toStringAsFixed(0)} Ah",
    ],
    assumptions: const [
      "Discharge factor stands in for manufacturer constant-power discharge tables — final selection must use those tables.",
      "Aging factor 0.8 sizes the battery at end-of-life capacity.",
    ],
    warningKeys: warnings,
    references: const [
      "IEC 62040 (UPS systems)",
      "IEC 60364-5-53 (protective devices)",
      "Egyptian Code / SBC 401 (verify adopted edition)",
    ],
    clauseRefs: clauseRefsFor("ups_sizing"),
    ok: selected != null,
  );
}

// ---------------------------------------------------------------------------
// PF correction
// ---------------------------------------------------------------------------

CalcResult calculatePfCorrection({
  required double loadKw,
  required double pfInitial,
  double pfTarget = 0.95,
  double voltageV = 400,
  int phases = 3,
  double? stepKvar,
  double? shortCircuitKva,
  bool harmonicsPresent = false,
}) {
  _requirePositive("load_kw", loadKw);
  _requirePf("pf_initial", pfInitial);
  _requirePf("pf_target", pfTarget);
  if (pfTarget <= pfInitial) {
    throw const CalcValidationException(
        "pf_target", "err_range", "Target pf must exceed initial pf");
  }
  _requirePositive("voltage_v", voltageV);
  if (phases != 1 && phases != 3) {
    throw const CalcValidationException(
        "phases", "err_range", "Phases must be 1 or 3");
  }
  if (shortCircuitKva != null) {
    _requirePositive("short_circuit_kva", shortCircuitKva);
  }
  if (stepKvar != null) _requirePositive("step_kvar", stepKvar);

  final q1 = loadKw * _tanPhi(pfInitial);
  final q2 = loadKw * _tanPhi(pfTarget);
  final qcRequired = q1 - q2;
  double step;
  if (stepKvar != null) {
    step = stepKvar;
  } else {
    step = capacitorStepsKvar.last;
    for (final candidate in capacitorStepsKvar) {
      if ((qcRequired / candidate - _eps).ceil() <= capacitorMaxSteps) {
        step = candidate;
        break;
      }
    }
  }
  final stepsCount = max(1, (qcRequired / step - _eps).ceil());
  final bankKvar = stepsCount * step;
  final q2Achieved = q1 - bankKvar;
  var achievedPf = loadKw / sqrt(loadKw * loadKw + q2Achieved * q2Achieved);
  final leading = q2Achieved < 0;
  if (leading) achievedPf = -achievedPf;

  final ic = bankKvar * 1000 / (phases == 3 ? _sqrt3 * voltageV : voltageV);
  final device = selectIncomingDevice(capacitorBreakerFactor * ic);
  final breakerA = device?.ratingA ?? 0;
  final i1 = loadKw * 1000 / (phases == 3 ? _sqrt3 * voltageV * pfInitial : voltageV * pfInitial);
  final i2 = loadKw * 1000 / (phases == 3 ? _sqrt3 * voltageV * achievedPf.abs() : voltageV * achievedPf.abs());
  final reduction = (i1 - i2) / i1 * 100;
  final resonance =
      shortCircuitKva != null ? sqrt(shortCircuitKva / bankKvar) : 0.0;

  final warnings = <String>["warn_power_guidance"];
  var detuned = false;
  if (leading) warnings.add("warn_leading_pf");
  if (shortCircuitKva != null) {
    for (final h in [5.0, 7.0]) {
      if ((resonance - h).abs() <= 0.5) detuned = true;
    }
    if (detuned) warnings.add("warn_resonance");
  }
  if (harmonicsPresent && !detuned) {
    detuned = true;
    warnings.add("warn_detuned_harmonics");
  }
  if (pfTarget > 0.98) warnings.add("warn_high_pf_target");

  return CalcResult(
    calculator: "pf_correction",
    inputs: {
      "Load": "$loadKw kW",
      "pf": "$pfInitial -> $pfTarget",
      "Voltage": "$voltageV V ($phases ph)",
      if (shortCircuitKva != null) "Ssc": "$shortCircuitKva kVA",
    },
    values: {
      "q1_kvar": q1,
      "q2_kvar": q2,
      "qc_required_kvar": qcRequired,
      "bank_kvar": bankKvar,
      "step_kvar": step,
      "steps_count": stepsCount.toDouble(),
      "achieved_pf": achievedPf,
      "capacitor_current_a": ic,
      "recommended_breaker_a": breakerA,
      "current_before_a": i1,
      "current_after_a": i2,
      "current_reduction_pct": reduction,
      "resonance_order": resonance,
      "detuned_recommended": detuned ? 1 : 0,
    },
    steps: [
      "Q1 = ${q1.toStringAsFixed(2)} kvar; Q2 = ${q2.toStringAsFixed(2)} kvar",
      "Qc required = ${qcRequired.toStringAsFixed(2)} kvar -> bank $stepsCount x ${step.toStringAsFixed(0)} = ${bankKvar.toStringAsFixed(0)} kvar",
      "Achieved pf = ${achievedPf.abs().toStringAsFixed(3)}${leading ? " (leading)" : ""}",
      "Ic = ${ic.toStringAsFixed(1)} A -> breaker >= ${(capacitorBreakerFactor * ic).toStringAsFixed(1)} A -> ${breakerA.toStringAsFixed(0)} A",
      if (shortCircuitKva != null)
        "Resonance order hr = ${resonance.toStringAsFixed(2)}",
    ],
    assumptions: const [
      "Sized at maximum load; the controller switches steps with load.",
      "Breaker >= 1.5 x Ic (capacitor duty); allow for harmonics/inrush per manufacturer data.",
      "Detuned reactors 5.67% (~210 Hz) / 7% (~189 Hz) move tuning below the 5th harmonic.",
    ],
    warningKeys: warnings,
    references: const [
      "IEC 61921 / IEC 60831 (power capacitors)",
      "IEC 60364-1 (general characteristics)",
      "Egyptian Code / SBC 401 (verify adopted edition)",
    ],
    clauseRefs: clauseRefsFor("pf_correction"),
    ok: true,
  );
}

// ---------------------------------------------------------------------------
// Earthing
// ---------------------------------------------------------------------------

double rodUtilizationFactor(int count, double spacingM, double lengthM) {
  var eta = rodUtilization[count] ?? (0.65 - 0.005 * (count - 10));
  final ratio = spacingM / lengthM;
  if (ratio < 1) {
    eta -= 0.05;
  } else if (ratio >= 2) {
    eta += 0.05;
  }
  return min(0.95, max(0.30, eta));
}

CalcResult calculateEarthing({
  required double soilResistivityOhmM,
  double rodLengthM = 3,
  double rodDiameterMm = 16,
  int rodCount = 1,
  double? rodSpacingM,
  double? targetOhm,
  String earthingSystem = "TT",
  double? rcdMa,
  double? plateAreaM2,
  double? gridAreaM2,
  double? gridLengthM,
  double gridDepthM = 0.5,
}) {
  _requirePositive("soil_resistivity_ohm_m", soilResistivityOhmM);
  _requirePositive("rod_length_m", rodLengthM);
  _requirePositive("rod_diameter_mm", rodDiameterMm);
  if (rodCount < 1 || rodCount > 50) {
    throw const CalcValidationException(
        "rod_count", "err_range", "Rod count must be 1..50");
  }
  final spacing = rodSpacingM ?? rodLengthM;
  _requirePositive("rod_spacing_m", spacing);
  if (targetOhm != null) _requirePositive("target_ohm", targetOhm);
  final system = earthingSystem.toUpperCase();
  if (!["TN", "TT", "IT"].contains(system)) {
    throw const CalcValidationException(
        "earthing_system", "err_choice", "System must be TN, TT or IT");
  }
  if (rcdMa != null) _requirePositive("rcd_ma", rcdMa);
  if (plateAreaM2 != null) _requirePositive("plate_area_m2", plateAreaM2);
  if ((gridAreaM2 == null) != (gridLengthM == null)) {
    throw const CalcValidationException("grid_area_m2", "err_required",
        "Grid area and length must be given together");
  }
  if (gridAreaM2 != null) {
    _requirePositive("grid_area_m2", gridAreaM2);
    _requirePositive("grid_length_m", gridLengthM!);
  }
  _requirePositive("grid_depth_m", gridDepthM);

  final dM = rodDiameterMm / 1000;
  final rSingle =
      soilResistivityOhmM / (2 * pi * rodLengthM) * log(4 * rodLengthM / dM);
  final eta = rodUtilizationFactor(rodCount, spacing, rodLengthM);
  final rRods = rSingle / (rodCount * eta);
  final steps = <String>[
    "Single rod R = ${rSingle.toStringAsFixed(2)} ohm",
    "$rodCount rod(s), eta=${eta.toStringAsFixed(2)} -> R = ${rRods.toStringAsFixed(2)} ohm",
  ];
  var rPlate = 0.0;
  if (plateAreaM2 != null) {
    final rEq = sqrt(plateAreaM2 / pi);
    rPlate = soilResistivityOhmM / (4 * rEq);
    steps.add("Plate R = ${rPlate.toStringAsFixed(2)} ohm");
  }
  var rGrid = 0.0;
  if (gridAreaM2 != null) {
    final s20 = sqrt(20 * gridAreaM2);
    rGrid = soilResistivityOhmM *
        (1 / gridLengthM! + 1 / s20 * (1 + 1 / (1 + gridDepthM * s20)));
    steps.add("Grid (Sverak) R = ${rGrid.toStringAsFixed(2)} ohm");
  }
  var requiredRods = 0;
  if (targetOhm != null) {
    for (var n = 1; n <= 20; n++) {
      if (rSingle / (n * rodUtilizationFactor(n, spacing, rodLengthM)) <=
          targetOhm + _eps) {
        requiredRods = n;
        break;
      }
    }
    steps.add("Target $targetOhm ohm -> required rods = ${requiredRods == 0 ? ">20" : requiredRods}");
  }
  final maxRaRcd = rcdMa != null ? 50 / (rcdMa / 1000) : 0.0;
  final warnings = <String>["warn_power_guidance"];
  var ok = true;
  if (targetOhm != null && rRods > targetOhm + _eps) {
    ok = false;
    warnings.add("warn_earth_target");
  }
  if (system == "TT" && rcdMa != null && rRods > maxRaRcd + _eps) {
    ok = false;
    warnings.add("warn_earth_tt_rcd");
  }
  if (system == "TT" && rcdMa == null) warnings.add("warn_rcd_tt");
  if (spacing < rodLengthM) warnings.add("warn_rod_spacing");

  return CalcResult(
    calculator: "earthing",
    inputs: {
      "Soil resistivity": "$soilResistivityOhmM ohm·m",
      "Rod": "$rodLengthM m x $rodDiameterMm mm x $rodCount",
      "System": system,
      if (targetOhm != null) "Target": "$targetOhm ohm",
      if (rcdMa != null) "RCD": "$rcdMa mA",
    },
    values: {
      "r_single_rod_ohm": rSingle,
      "utilization_factor": eta,
      "r_rods_ohm": rRods,
      "r_plate_ohm": rPlate,
      "r_grid_ohm": rGrid,
      "required_rods": requiredRods.toDouble(),
      "max_ra_for_rcd_ohm": maxRaRcd,
      "target_met": targetOhm == null ? -1 : (rRods <= targetOhm + _eps ? 1 : 0),
    },
    steps: steps,
    assumptions: const [
      "Uniform soil; measure with the Wenner method (rho = 2*pi*a*R); dry-season values govern.",
      "Typical rho: wet clay 10-50, loam 50-100, sandy 200-1000, rock >1000 ohm·m.",
      "Grid: IEEE 80 Sverak simplified formula; step/touch voltages not verified here.",
      "Use the achieved Ra in the Phase 4 TT panel checks (replace the 20 ohm default).",
    ],
    warningKeys: warnings,
    references: const [
      "IEC 60364-5-54 (earthing arrangements)",
      "IEC 60364-4-41 (TT conditions)",
      "IEEE 80 (Sverak grid formula)",
      "Egyptian Code / SBC 401 (verify adopted edition)",
    ],
    clauseRefs: clauseRefsFor("earthing"),
    ok: ok,
  );
}


// ---------------------------------------------------------------------------
// Single-line diagram (SLD) generation
// ---------------------------------------------------------------------------

const double sldMargin = 40;
const double sldPitch = 150;
const double sldMinWidth = 640;
const double sldHeight = 560;
const double sldSourceY = 24;
const double sldSourceH = 54;
const double sldIncomerCy = 140;
const double sldBusbarY = 200;
const double sldBreakerY = 240;
const double sldBreakerH = 32;
const double sldLoadY = 320;
const double sldLoadH = 36;

double sldFeederX(int index) => sldMargin + sldPitch * (index + 0.5);
double sldWidth(int feederCount) =>
    max(sldMinWidth, 2 * sldMargin + feederCount * sldPitch);

class SldFeederInput {
  final String name;
  final int phases;
  final String? assignedPhase;
  final double? breakerInA;
  final String breakerCurve;
  final double? cableSizeMm2;
  final double? lengthM;
  final double? demandKw;
  final double? rcdMa;
  final bool? ok;
  const SldFeederInput({
    required this.name,
    this.phases = 1,
    this.assignedPhase,
    this.breakerInA,
    this.breakerCurve = "C",
    this.cableSizeMm2,
    this.lengthM,
    this.demandKw,
    this.rcdMa,
    this.ok,
  });
}

class SldFeeder {
  final String name;
  final String phaseLabel;
  final String breakerLabel;
  final String cableLabel;
  final String loadLabel;
  final String rcdLabel;
  final bool? ok;
  final double x;
  const SldFeeder({
    required this.name,
    required this.phaseLabel,
    required this.breakerLabel,
    required this.cableLabel,
    required this.loadLabel,
    required this.rcdLabel,
    required this.ok,
    required this.x,
  });

  Map<String, dynamic> toJson() => {
        "name": name,
        "phase": phaseLabel,
        "breaker": breakerLabel,
        "cable": cableLabel,
        "load": loadLabel,
        "rcd": rcdLabel,
        "ok": ok,
        "x": x,
      };
}

class SldOutcome {
  final CalcResult result;
  final String panelName;
  final double voltageV;
  final int phases;
  final String earthing;
  final double? incomingInA;
  final String incomingCurve;
  final double? busbarA;
  final double? ikKa;
  final String sourceLabel;
  final String sourceDetail;
  final List<SldFeeder> feeders;
  final double widthPx;
  const SldOutcome({
    required this.result,
    required this.panelName,
    required this.voltageV,
    required this.phases,
    required this.earthing,
    required this.incomingInA,
    required this.incomingCurve,
    required this.busbarA,
    required this.ikKa,
    required this.sourceLabel,
    required this.sourceDetail,
    required this.feeders,
    required this.widthPx,
  });

  double get centerX => widthPx / 2;
}

String _fmtNum(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : "$v";

/// Generate an SLD from a Phase 4 panel schedule. Mirrors
/// calculation_engine.power.generate_sld (layout numbers locked).
SldOutcome generateSld({
  required String panelName,
  double voltageV = 400,
  int phases = 3,
  String earthing = "TN",
  double? incomingInA,
  String incomingCurve = "C",
  double? busbarA,
  double? ikKa,
  required List<SldFeederInput> circuits,
  String sourceLabel = "Utility supply",
  String sourceDetail = "",
}) {
  if (panelName.trim().isEmpty) {
    throw const CalcValidationException(
        "panel.name", "err_required", "Panel name is required");
  }
  if (circuits.isEmpty) {
    throw const CalcValidationException(
        "circuits", "err_required", "At least one circuit is required");
  }
  if (circuits.length > 60) {
    throw const CalcValidationException(
        "circuits", "err_range", "At most 60 feeders per SLD sheet");
  }
  if (phases != 1 && phases != 3) {
    throw const CalcValidationException(
        "phases", "err_range", "Phases must be 1 or 3");
  }
  _requirePositive("voltage_v", voltageV);

  final feeders = <SldFeeder>[];
  for (var i = 0; i < circuits.length; i++) {
    final c = circuits[i];
    if (c.name.trim().isEmpty) {
      throw CalcValidationException(
          "circuits[$i].name", "err_required", "Circuit name is required");
    }
    final phaseLabel = c.phases == 3
        ? "L1+L2+L3"
        : (["L1", "L2", "L3"].contains(c.assignedPhase)
            ? c.assignedPhase!
            : "L1");
    final curve = ["B", "C", "D"].contains(c.breakerCurve.toUpperCase())
        ? c.breakerCurve.toUpperCase()
        : "C";
    feeders.add(SldFeeder(
      name: c.name,
      phaseLabel: phaseLabel,
      breakerLabel:
          c.breakerInA != null ? "$curve${_fmtNum(c.breakerInA!)} A" : "—",
      cableLabel: c.cableSizeMm2 != null
          ? "${_fmtNum(c.cableSizeMm2!)} mm²${c.lengthM != null ? " · ${_fmtNum(c.lengthM!)} m" : ""}"
          : "—",
      loadLabel:
          c.demandKw != null ? "${c.demandKw!.toStringAsFixed(2)} kW" : "",
      rcdLabel: c.rcdMa != null ? "RCD ${_fmtNum(c.rcdMa!)} mA" : "",
      ok: c.ok,
      x: sldFeederX(i),
    ));
  }
  final width = sldWidth(feeders.length);
  final failed = feeders.where((f) => f.ok == false).length;
  final warnings = <String>[];
  if (failed > 0) warnings.add("warn_sld_failed_feeders");

  final result = CalcResult(
    calculator: "sld_generation",
    inputs: {
      "Panel": panelName,
      "System": "$phases ph $voltageV V $earthing",
      "Feeders": "${feeders.length}",
      "Source": sourceLabel,
    },
    values: {
      "feeder_count": feeders.length.toDouble(),
      "width_px": width,
      "height_px": sldHeight,
      "busbar_y": sldBusbarY,
      "center_x": width / 2,
      "first_feeder_x": sldFeederX(0),
      "last_feeder_x": sldFeederX(feeders.length - 1),
      "failed_feeders": failed.toDouble(),
    },
    steps: [
      "SLD for $panelName: ${feeders.length} feeder(s), sheet ${width.toStringAsFixed(0)} x ${sldHeight.toStringAsFixed(0)} px",
      "Layout: source -> incomer -> busbar -> feeders (breaker, cable, load)",
    ],
    assumptions: const [
      "The SLD reflects the Phase 4 panel schedule as calculated.",
      "One line per feeder with breaker/cable/load labels; PE/N not drawn.",
      "Verify against the panel schedule PDF before construction issue.",
    ],
    warningKeys: warnings,
    references: const [
      "IEC 60364-5-53 (protective devices)",
      "IEC 60617 (graphical symbols)",
    ],
    clauseRefs: clauseRefsFor("sld_generation"),
    ok: failed == 0,
    details: {
      "panel_name": panelName,
      "source_label": sourceLabel,
      "feeders": feeders.map((f) => f.toJson()).toList(),
    },
  );
  return SldOutcome(
    result: result,
    panelName: panelName,
    voltageV: voltageV,
    phases: phases,
    earthing: earthing,
    incomingInA: incomingInA,
    incomingCurve: incomingCurve,
    busbarA: busbarA,
    ikKa: ikKa,
    sourceLabel: sourceLabel,
    sourceDetail: sourceDetail,
    feeders: feeders,
    widthPx: width,
  );
}
