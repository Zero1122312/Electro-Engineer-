import "dart:math";
import "calc_result.dart";
import "clause_links.dart";
import "constants.dart";

double resistanceOhmPerKm(String material, double sizeMm2, double tempC) {
  final rho = resistivity20(material) * (1 + alphaFor(material) * (tempC - 20));
  return rho * 1000 / sizeMm2;
}

/// Raw voltage drop in volts.
double voltageDropVolts({
  required double currentA,
  required double lengthM,
  required double sizeMm2,
  required String material,
  required int phases,
  required double pf,
  required double conductorTempC,
  double reactanceOhmPerKm = 0.08,
}) {
  final r = resistanceOhmPerKm(material, sizeMm2, conductorTempC);
  final sinPhi = sqrt(max(0.0, 1 - pf * pf));
  final lKm = lengthM / 1000;
  final z = r * pf + reactanceOhmPerKm * sinPhi;
  if (phases == 3) {
    return sqrt(3) * currentA * lKm * z;
  }
  return 2 * currentA * lKm * z;
}

CalcResult calculateVoltageDrop({
  required double currentA,
  required double lengthM,
  required double sizeMm2,
  required String material, // Cu | Al
  required int phases, // 1 | 3
  required double voltageV,
  required double pf,
  required double conductorTempC,
  double reactanceOhmPerKm = 0.08,
  double limitPercent = 5,
  String? insulation,
}) {
  if (material != "Cu" && material != "Al") {
    throw const CalcValidationException(
        "material", "err_choice", "Material must be Cu or Al");
  }
  if (insulation != null && insulation != "PVC" && insulation != "XLPE") {
    throw const CalcValidationException(
        "insulation", "err_choice", "Insulation must be PVC or XLPE");
  }
  if (currentA <= 0) {
    throw const CalcValidationException(
        "current_a", "err_positive", "Current must be > 0");
  }
  if (lengthM <= 0) {
    throw const CalcValidationException(
        "length_m", "err_positive", "Length must be > 0");
  }
  if (sizeMm2 <= 0) {
    throw const CalcValidationException(
        "size_mm2", "err_positive", "Size must be > 0");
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
  if (limitPercent <= 0) {
    throw const CalcValidationException(
        "limit_pct", "err_positive", "Limit must be > 0");
  }
  final r = resistanceOhmPerKm(material, sizeMm2, conductorTempC);
  final dv = voltageDropVolts(
    currentA: currentA,
    lengthM: lengthM,
    sizeMm2: sizeMm2,
    material: material,
    phases: phases,
    pf: pf,
    conductorTempC: conductorTempC,
    reactanceOhmPerKm: reactanceOhmPerKm,
  );
  final pct = dv / voltageV * 100;
  final warnings = <String>[];
  if (insulation != null && conductorTempC > tMaxFor(insulation)) {
    warnings.add("warn_conductor_temp");
  }
  if (pf < 0.8) warnings.add("warn_low_pf");
  final ok = pct <= limitPercent;
  if (!ok) warnings.add("warn_vd_exceeded");
  final sinPhi = sqrt(max(0.0, 1 - pf * pf));
  final factor = phases == 3 ? "sqrt(3)" : "2";
  final steps = <String>[
    "R = rho_T * 1000 / S = ${r.toStringAsFixed(4)} ohm/km",
    "sin(phi) = sqrt(1 - pf^2) = ${sinPhi.toStringAsFixed(4)}",
    "dV = $factor * I * L_km * (R*cos(phi) + X*sin(phi))",
    "dV = ${dv.toStringAsFixed(3)} V = ${pct.toStringAsFixed(3)} % of $voltageV V",
  ];
  return CalcResult(
    calculator: "voltage_drop",
    inputs: {
      "I": "$currentA A",
      "L": "$lengthM m",
      "S": "$sizeMm2 mm2",
      "Material": material,
      "Phases": "$phases",
      "V": "$voltageV V",
      "pf": "$pf",
      "T": "$conductorTempC C",
      "X": "$reactanceOhmPerKm ohm/km",
      "Limit": "$limitPercent %",
    },
    values: {
      "r_ohm_km": r,
      "x_ohm_per_km": reactanceOhmPerKm,
      "vd_v": dv,
      "vd_percent": pct,
    },
    steps: steps,
    assumptions: [
      "Reactance X = $reactanceOhmPerKm ohm/km (typical LV multicore).",
      "Conductor temperature $conductorTempC C for resistance correction.",
    ],
    warningKeys: warnings,
    references: [
      "IEC 60364-5-52 (voltage drop)",
      "Egyptian Code / SBC 401 (verify adopted edition)",
    ],
    clauseRefs: clauseRefsFor("voltage_drop"),
    ok: ok,
  );
}
