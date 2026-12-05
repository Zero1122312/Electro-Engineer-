import "dart:math";
import "calc_result.dart";
import "clause_links.dart";
import "constants.dart";
import "elsewedy_data.dart";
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
  String reference = "elsewedy_eg", // elsewedy_eg (default, approved 2026-12-04) | iec_typical
  String installation = "free_air", // free_air | ground | duct (Elsewedy)
}) {
  if ((powerKw == null) == (currentA == null)) {
    throw const CalcValidationException(
        "load_power_kw", "err_required", "Provide exactly one of power or current");
  }
  if (phases != 1 && phases != 3) {
    throw const CalcValidationException("phases", "err_range", "Phases must be 1 or 3");
  }
  if (voltageV <= 0) {
    throw const CalcValidationException(
        "voltage_v", "err_positive", "Voltage must be > 0");
  }
  if (pf <= 0 || pf > 1) {
    throw const CalcValidationException("pf", "err_pf", "pf must be in (0,1]");
  }
  if (material != "Cu" && material != "Al") {
    throw const CalcValidationException(
        "material", "err_choice", "Material must be Cu or Al");
  }
  if (insulation != "PVC" && insulation != "XLPE") {
    throw const CalcValidationException(
        "insulation", "err_choice", "Insulation must be PVC or XLPE");
  }
  if (reference != "iec_typical" && reference != "elsewedy_eg") {
    throw const CalcValidationException(
        "reference", "err_choice", "Reference must be iec_typical or elsewedy_eg");
  }
  if (installation != "free_air" && installation != "ground" && installation != "duct") {
    throw const CalcValidationException(
        "installation", "err_choice", "Installation must be free_air, ground or duct");
  }
  final useElsewedy = reference == "elsewedy_eg";
  final tMax = tMaxFor(insulation);
  if (ambientC < -10 || ambientC > 60 || ambientC >= tMax) {
    throw const CalcValidationException(
        "ambient_temp_c", "err_range", "Ambient must be -10..60 and < Tmax");
  }
  final kgIec = groupingFactor(groupedCircuits);
  if (kgIec == null) {
    throw const CalcValidationException(
        "grouped_circuits", "err_range", "Grouped circuits must be 1..20");
  }
  var kgClamped = false;
  double kg = kgIec;
  if (useElsewedy) {
    final (kgCat, clamped) = elsewedyKg(groupedCircuits, installation);
    kgClamped = clamped;
    if (kgCat != null) kg = kgCat;
  }
  if (lengthM <= 0) {
    throw const CalcValidationException(
        "length_m", "err_positive", "Length must be > 0");
  }
  if (vdLimitPercent <= 0) {
    throw const CalcValidationException(
        "voltage_drop_limit_pct", "err_positive", "Limit must be > 0");
  }
  if (powerKw != null && powerKw <= 0) {
    throw const CalcValidationException(
        "load_power_kw", "err_positive", "Power must be > 0");
  }
  if (currentA != null && currentA <= 0) {
    throw const CalcValidationException(
        "design_current_a", "err_positive", "Current must be > 0");
  }
  if ((shortCircuitKa == null) != (faultTimeS == null)) {
    throw const CalcValidationException(
        "short_circuit_ka", "err_required", "Provide both Isc and fault time, or neither");
  }
  if (shortCircuitKa != null && shortCircuitKa <= 0) {
    throw const CalcValidationException(
        "short_circuit_ka", "err_positive", "Isc must be > 0");
  }
  if (faultTimeS != null && faultTimeS <= 0) {
    throw const CalcValidationException(
        "disconnection_time_s", "err_positive", "Fault time must be > 0");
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

  var ktClamped = false;
  double kt;
  if (useElsewedy) {
    final (ktCat, clamped) = elsewedyKt(insulation, ambientC, installation);
    kt = ktCat;
    ktClamped = clamped;
  } else {
    kt = tempFactor(tMax, ambientC);
  }
  final inBreaker = nextBreaker(ib);
  if (inBreaker == null) {
    // Parity with the Python engine: an ok=false result, not an error.
    final w = <String>[];
    if (pf < 0.8) w.add("warn_low_pf");
    if (ktClamped) w.add("warn_kt_clamped");
    if (kgClamped) w.add("warn_kg_clamped");
    w.add("warn_no_size");
    return CalcResult(
      calculator: "cable_sizing",
      inputs: _inputs(powerKw, currentA, phases, voltageV, pf, material,
          insulation, ambientC, groupedCircuits, lengthM, vdLimitPercent,
          shortCircuitKa, faultTimeS, reference, installation),
      values: {"ib_a": ib, "kt": kt, "kg": kg},
      steps: [
        ibStep,
        "In: Ib = ${ib.toStringAsFixed(2)} A exceeds the largest standard breaker (630 A)",
      ],
      assumptions: _assumptions(material, insulation, useElsewedy, installation, phases),
      warningKeys: w,
      references: _refs(useElsewedy, material, insulation, installation),
      clauseRefs: clauseRefsFor("cable_sizing"),
      ok: false,
    );
  }
  final it = inBreaker / (kt * kg);

  final Map<double, double> table;
  if (useElsewedy) {
    table = {
      for (final s in elsewedySizes(material, insulation, phases))
        s: elsewedyIz0(material, insulation, phases, s, installation)
    };
  } else {
    table = ampacityTable(material, insulation);
  }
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
  // Elsewedy is the approved default reference (Mohamed, 2026-12-04) —
  // no pending-sign-off warning. Anomaly A1 warning is added below when
  // the affected Cu/PVC 10 mm2 free-air selection is made.
  if (ktClamped) warnings.add("warn_kt_clamped");
  if (kgClamped) warnings.add("warn_kg_clamped");
  if (chosen == null) {
    warnings.add("warn_no_size");
    return CalcResult(
      calculator: "cable_sizing",
      inputs: _inputs(powerKw, currentA, phases, voltageV, pf, material,
          insulation, ambientC, groupedCircuits, lengthM, vdLimitPercent,
          shortCircuitKa, faultTimeS, reference, installation),
      values: {"ib_a": ib, "in_a": inBreaker, "kt": kt, "kg": kg, "it_a": it},
      steps: [
        ibStep,
        "In = ${inBreaker.toStringAsFixed(0)} A (smallest breaker >= Ib)",
        useElsewedy
            ? "kt = ${kt.toStringAsFixed(4)} (Elsewedy catalog, p.19)"
            : "kt = sqrt((Tmax-Ta)/(Tmax-30)) = ${kt.toStringAsFixed(4)}",
        "kg = ${kg.toStringAsFixed(2)} ($groupedCircuits circuits)",
        "It = In/(kt*kg) = ${it.toStringAsFixed(2)} A — no standard size reaches It",
      ],
      assumptions: _assumptions(material, insulation, useElsewedy, installation, phases),
      warningKeys: warnings,
      references: _refs(useElsewedy, material, insulation, installation),
      clauseRefs: clauseRefsFor("cable_sizing"),
      ok: false,
    );
  }

  var size = chosen;
  var iz = table[size]! * kt * kg;

  // Short-circuit thermal check: S >= Isc*sqrt(t)/k
  double scRequired = 0;
  if (shortCircuitKa != null) {
    final k = useElsewedy ? elsewedyScK(material, insulation) : kFactor(material, insulation);
    scRequired = shortCircuitKa * 1000 * sqrt(faultTimeS!) / k;
    bool scOk(double s) => s >= scRequired &&
        (!useElsewedy || elsewedyScOk(material, insulation, s, shortCircuitKa, faultTimeS));
    if (!scOk(size)) {
      warnings.add("warn_sc_upsize");
      final bigger = sizes.where(scOk).toList();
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
  double dropFor(double s) {
    if (useElsewedy) {
      final (rKm, xKm) = elsewedyRxOhmKm(material, insulation, s);
      final sinPhi = sqrt(1 - pf * pf);
      final z = (rKm / 1000) * pf + (xKm / 1000) * sinPhi;
      return phases == 3 ? sqrt(3) * ib * lengthM * z : 2 * ib * lengthM * z;
    }
    return voltageDropVolts(
      currentA: ib,
      lengthM: lengthM,
      sizeMm2: s,
      material: material,
      phases: phases,
      pf: pf,
      conductorTempC: tMax,
    );
  }

  double dv = dropFor(size);
  var pct = dv / voltageV * 100;
  while (pct > vdLimitPercent) {
    final idx = sizes.indexOf(size);
    if (idx >= sizes.length - 1) break;
    size = sizes[idx + 1];
    iz = table[size]! * kt * kg;
    dv = dropFor(size);
    pct = dv / voltageV * 100;
  }
  if (useElsewedy &&
      material == "Cu" &&
      insulation == "PVC" &&
      size == 10 &&
      installation == "free_air") {
    // Catalog anomaly A1 (p.63): single-core 10 mm2 free-air prints "9";
    // treated as 69 A (print error, approved 2026-12-04).
    warnings.add("warn_elsewedy_a1");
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
  if (scRequired > 0 &&
      (size < scRequired ||
          (useElsewedy && !elsewedyScOk(material, insulation, size, shortCircuitKa!, faultTimeS!)))) {
    ok = false;
  }

  final steps = <String>[
    ibStep,
    "In = ${inBreaker.toStringAsFixed(0)} A (smallest breaker >= Ib)",
    useElsewedy
        ? "kt = ${kt.toStringAsFixed(4)} (Elsewedy ${installation == "free_air" ? "Table 3" : "Table 4"}, p.19)"
        : "kt = sqrt(($tMax-$ambientC)/($tMax-30)) = ${kt.toStringAsFixed(4)}",
    useElsewedy
        ? "kg = ${kg.toStringAsFixed(2)} (Elsewedy ${installation == "free_air" ? "Table 10" : installation == "ground" ? "Table 9" : "IEC fallback for duct"}, $groupedCircuits circuits)"
        : "kg = ${kg.toStringAsFixed(2)} ($groupedCircuits circuits)",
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
        shortCircuitKa, faultTimeS, reference, installation),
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
    assumptions: _assumptions(material, insulation, useElsewedy, installation, phases),
    warningKeys: warnings,
    references: _refs(useElsewedy, material, insulation, installation),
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
    double? faultTimeS,
    String reference,
    String installation) {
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
    "Reference": reference,
    if (reference == "elsewedy_eg") "Installation": installation,
  };
}

List<String> _assumptions(String material, String insulation, bool useElsewedy,
        String installation, int phases) =>
    useElsewedy
        ? [
            "Elsewedy Cables catalogue (Egyptian manufacturer reference): multicore unarmoured 0.6/1 kV, ${phases == 3 ? "3-core" : "2-core"} table, installation $installation.",
            "Elsewedy ratings per IEC 60287 at catalog conditions (air 30 C shaded / ground 20 C, soil 1.0 K.m/W, 0.5 m depth, p.18) — not IEC method C values.",
            "Elsewedy dataset: approved Egyptian reference (Mohamed, 2026-12-04; TABLE_VERIFICATION 2.26). Manufacturer data does not by itself establish Egyptian Code compliance.",
            "Voltage drop at Ib, conductor at Tmax; R from catalog DC20 + alpha, X derived from Table 19 (p.27).",
          ]
        : [
            "Ampacity Iz0: installation method C at 30 C (typical table values) — verify against the adopted licensed code/manufacturer tables.",
            "Temperature factor kt = sqrt((Tmax-Ta)/(Tmax-30)), Tmax = ${tMaxFor(insulation)} C for $insulation.",
            "Voltage drop checked at Ib with conductor at Tmax; X = 0.08 ohm/km.",
          ];

List<String> _refs(bool useElsewedy, String material, String insulation,
        String installation) =>
    useElsewedy
        ? [
            "Elsewedy Power Cables Catalogue (PDF 2024), p.${elsewedyMcPage["${material}_$insulation"]} (multicore ratings, $installation) — approved reference (Mohamed, 2026-12-04)",
            "Elsewedy Power Cables Catalogue (PDF 2024), p.19 (Tables 3-4), p.21 (Tables 9-10), p.27 (Table 19), pp.24-25 (Tables 14-17)",
            "IEC 60364-4-43 (overload coordination Ib<=In<=Iz)",
            "Egyptian Code / SBC 401 (verify adopted edition)",
          ]
        : [
            "IEC 60364-5-52 (cable selection & ampacity)",
            "IEC 60364-4-43 (overload coordination Ib<=In<=Iz)",
            "Egyptian Code / SBC 401 (verify adopted edition)",
          ];
