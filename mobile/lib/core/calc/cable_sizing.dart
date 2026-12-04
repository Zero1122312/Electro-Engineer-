import "dart:math";
import "calc_result.dart";
import "clause_links.dart";
import "constants.dart";
import "voltage_drop.dart";

CalcResult calculateCableSizing({
  double? powerKw,
  double? currentA,
  required int phases,
  required double voltageV,
  required double pf,
  required String material, // Cu | Al
  required String insulation, // PVC | XLPE
  required double ambientC,
  required int groupedCircuits,
  required double lengthM,
  double vdLimitPercent = 5,
  double? shortCircuitKa,
  double? faultTimeS,
}) {
  if ((powerKw == null) == (currentA == null)) {
    throw const CalcValidationException(
        "power", "err_required", "Provide exactly one of power or current");
  }
  if (phases != 1 && phases != 3) {
    throw const CalcValidationException("phases", "err_range", "Phases must be 1 or 3");
  }
  if (voltageV <= 0) {
    throw const CalcValidationException(
        "voltage", "err_positive", "Voltage must be > 0");
  }
  if (pf <= 0 || pf > 1) {
    throw const CalcValidationException("pf", "err_pf", "pf must be in (0,1]");
  }
  final tMax = tMaxFor(insulation);
  if (ambientC < -10 || ambientC > 60 || ambientC >= tMax) {
    throw const CalcValidationException(
        "ambient", "err_range", "Ambient must be -10..60 and < Tmax");
  }
  final kg = groupingFactor(groupedCircuits);
  if (kg == null) {
    throw const CalcValidationException(
        "grouped", "err_range", "Grouped circuits must be 1..20");
  }
  if (lengthM <= 0) {
    throw const CalcValidationException(
        "length", "err_positive", "Length must be > 0");
  }
  if (vdLimitPercent <= 0 || vdLimitPercent > 15) {
    throw const CalcValidationException(
        "limit", "err_range", "Limit must be in (0,15]");
  }
  if (powerKw != null && powerKw <= 0) {
    throw const CalcValidationException(
        "power", "err_positive", "Power must be > 0");
  }
  if (currentA != null && currentA <= 0) {
    throw const CalcValidationException(
        "current", "err_positive", "Current must be > 0");
  }
  if ((shortCircuitKa == null) != (faultTimeS == null)) {
    throw const CalcValidationException(
        "sc", "err_required", "Provide both Isc and fault time, or neither");
  }
  if (shortCircuitKa != null && shortCircuitKa <= 0) {
    throw const CalcValidationException(
        "sc", "err_positive", "Isc must be > 0");
  }
  if (faultTimeS != null && faultTimeS <= 0) {
    throw const CalcValidationException(
        "sc_time", "err_positive", "Fault time must be > 0");
  }

  final double ib;
  final String ibStep;
  if (currentA != null) {
    ib = currentA;
    ibStep = "Ib = ${ib.toStringAsFixed(2)} A (given)";
  } else if (phases == 3) {
    ib = powerKw! * 1000 / (sqrt(3) * voltageV * pf);
    ibStep =
        "Ib = P*1000/(sqrt(3)*V*pf) = ${ib.toStringAsFixed(2)} A";
  } else {
    ib = powerKw! * 1000 / (voltageV * pf);
    ibStep = "Ib = P*1000/(V*pf) = ${ib.toStringAsFixed(2)} A";
  }

  final inBreaker = nextBreaker(ib);
  if (inBreaker == null) {
    throw const CalcValidationException(
        "current", "err_range", "Load current exceeds 630 A breaker range");
  }
  final kt = tempFactor(tMax, ambientC);
  final it = inBreaker / (kt * kg);

  final table = ampacityTable(material, insulation);
  final sizes = table.keys.toList()..sort();
  double? chosen;
  for (final s in sizes) {
    if (table[s]! >= it) {
      chosen = s;
      break;
    }
  }
  final warnings = <String>[];
  if (pf < 0.8) warnings.add("warn_low_pf");
  if (chosen == null) {
    warnings.add("warn_no_size");
    return CalcResult(
      calculator: "cable_sizing",
      inputs: _inputs(powerKw, currentA, phases, voltageV, pf, material,
          insulation, ambientC, groupedCircuits, lengthM, vdLimitPercent,
          shortCircuitKa, faultTimeS),
      values: {"ib_a": ib, "in_a": inBreaker, "kt": kt, "kg": kg, "it_a": it},
      steps: [
        ibStep,
        "In = ${inBreaker.toStringAsFixed(0)} A (smallest breaker >= Ib)",
        "kt = sqrt((Tmax-Ta)/(Tmax-30)) = ${kt.toStringAsFixed(4)}",
        "kg = ${kg.toStringAsFixed(2)} ($groupedCircuits circuits)",
        "It = In/(kt*kg) = ${it.toStringAsFixed(2)} A — no standard size reaches It",
      ],
      assumptions: _assumptions(material, insulation),
      warningKeys: warnings,
      references: _refs(),
      clauseRefs: clauseRefsFor("cable_sizing"),
      ok: false,
    );
  }

  var size = chosen;
  var iz = table[size]! * kt * kg;

  // Short-circuit thermal check: S >= Isc*sqrt(t)/k
  double scRequired = 0;
  if (shortCircuitKa != null) {
    final k = kFactor(material, insulation);
    scRequired = shortCircuitKa * 1000 * sqrt(faultTimeS!) / k;
    if (size < scRequired) {
      warnings.add("warn_sc_upsize");
      final bigger = sizes.where((s) => s >= scRequired).toList();
      if (bigger.isEmpty) {
        warnings.add("warn_no_size");
        size = sizes.last;
      } else {
        size = bigger.first;
      }
      iz = table[size]! * kt * kg;
    }
  }

  // Voltage-drop check at Ib, T=Tmax; upsize until OK or exhausted.
  double dv = voltageDropVolts(
    currentA: ib,
    lengthM: lengthM,
    sizeMm2: size,
    material: material,
    phases: phases,
    pf: pf,
    conductorTempC: tMax,
  );
  var pct = dv / voltageV * 100;
  while (pct > vdLimitPercent) {
    final idx = sizes.indexOf(size);
    if (idx >= sizes.length - 1) break;
    size = sizes[idx + 1];
    iz = table[size]! * kt * kg;
    dv = voltageDropVolts(
      currentA: ib,
      lengthM: lengthM,
      sizeMm2: size,
      material: material,
      phases: phases,
      pf: pf,
      conductorTempC: tMax,
    );
    pct = dv / voltageV * 100;
  }
  var ok = true;
  if (pct > vdLimitPercent) {
    warnings.add("warn_vd_exceeded");
    ok = false;
  }
  final coordinated = ib <= inBreaker && inBreaker <= iz + 1e-9;
  if (!coordinated) {
    warnings.add("warn_coordination");
    ok = false;
  }
  if (scRequired > 0 && size < scRequired) ok = false;

  final steps = <String>[
    ibStep,
    "In = ${inBreaker.toStringAsFixed(0)} A (smallest breaker >= Ib)",
    "kt = sqrt(($tMax-$ambientC)/($tMax-30)) = ${kt.toStringAsFixed(4)}",
    "kg = ${kg.toStringAsFixed(2)} ($groupedCircuits circuits)",
    "It = In/(kt*kg) = ${it.toStringAsFixed(2)} A",
    "Selected S = ${size.toStringAsFixed(size % 1 == 0 ? 0 : 1)} mm2, Iz0 = ${table[size]} A",
    "Iz = Iz0*kt*kg = ${iz.toStringAsFixed(2)} A",
    "Coordination Ib<=In<=Iz: ${ib.toStringAsFixed(2)} <= ${inBreaker.toStringAsFixed(0)} <= ${iz.toStringAsFixed(2)} -> ${coordinated ? "OK" : "FAIL"}",
    "dV at Ib (T=Tmax): ${dv.toStringAsFixed(3)} V = ${pct.toStringAsFixed(3)} % (limit $vdLimitPercent %)",
  ];
  if (scRequired > 0) {
    steps.add(
        "SC check: Smin = Isc*sqrt(t)/k = ${scRequired.toStringAsFixed(2)} mm2");
  }

  return CalcResult(
    calculator: "cable_sizing",
    inputs: _inputs(powerKw, currentA, phases, voltageV, pf, material,
        insulation, ambientC, groupedCircuits, lengthM, vdLimitPercent,
        shortCircuitKa, faultTimeS),
    values: {
      "ib_a": ib,
      "in_a": inBreaker,
      "kt": kt,
      "kg": kg,
      "it_a": it,
      "size_mm2": size,
      "iz0_a": table[size]!,
      "iz_a": iz,
      "vd_v": dv,
      "vd_percent": pct,
      if (scRequired > 0) "sc_min_mm2": scRequired,
    },
    steps: steps,
    assumptions: _assumptions(material, insulation),
    warningKeys: warnings,
    references: _refs(),
      clauseRefs: clauseRefsFor("cable_sizing"),
    ok: ok,
  );
}

Map<String, String> _inputs(
    double? powerKw,
    double? currentA,
    int phases,
    double voltageV,
    double pf,
    String material,
    String insulation,
    double ambientC,
    int groupedCircuits,
    double lengthM,
    double vdLimitPercent,
    double? shortCircuitKa,
    double? faultTimeS) {
  return {
    if (powerKw != null) "P": "$powerKw kW",
    if (currentA != null) "I": "$currentA A",
    "Phases": "$phases",
    "V": "$voltageV V",
    "pf": "$pf",
    "Material": material,
    "Insulation": insulation,
    "Ta": "$ambientC C",
    "Grouped": "$groupedCircuits",
    "L": "$lengthM m",
    "VD limit": "$vdLimitPercent %",
    if (shortCircuitKa != null) "Isc": "$shortCircuitKa kA",
    if (faultTimeS != null) "t": "$faultTimeS s",
  };
}

List<String> _assumptions(String material, String insulation) => [
      "Ampacity Iz0: installation method C at 30 C (typical table values) — verify against the adopted licensed code/manufacturer tables.",
      "Temperature factor kt = sqrt((Tmax-Ta)/(Tmax-30)), Tmax = ${tMaxFor(insulation)} C for $insulation.",
      "Voltage drop checked at Ib with conductor at Tmax; X = 0.08 ohm/km.",
    ];

List<String> _refs() => [
      "IEC 60364-5-52 (cable selection & ampacity)",
      "IEC 60364-4-43 (overload coordination Ib<=In<=Iz)",
      "Egyptian Code / SBC 401 (verify adopted edition)",
    ];
