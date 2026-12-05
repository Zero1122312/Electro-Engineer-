/// Panel design mirror (Phase 4) — Dart counterpart of
/// calculation_engine/panels.py. Formulas and selection rules are kept
/// identical so the shared reference vectors (cases P/Q/R in
/// calculation_engine/reference_vectors.json) reproduce in both engines.
library;

import "dart:math";
import "calc_result.dart";
import "clause_links.dart";
import "constants.dart";
import "power_design.dart" show selectIncomingDevice;
import "voltage_drop.dart";

const List<double> standardIcuKa = [4.5, 6, 10, 15, 25, 36, 50, 65, 80, 100];
const List<double> standardBusbarA = [
  63, 100, 125, 160, 200, 250, 315, 400, 500, 630, 800, 1000, 1250, 1600,
  2000, 2500, 3200, 4000
];
const Map<String, double> curveIaMultiple = {"B": 5, "C": 10, "D": 20};
const double cMinFault = 0.95;

double kappaFactor(double r, double x) =>
    x <= 0 ? 1.02 : 1.02 + 0.98 * exp(-3 * r / x);

/// Maximum disconnection time (s); null for IT (first-fault alarm).
double? requiredDisconnectionTimeS(
    String earthing, String circuitType, double breakerIn) {
  final fin = circuitType == "final" && breakerIn <= 32;
  if (earthing == "TN") return fin ? 0.4 : 5.0;
  if (earthing == "TT") return fin ? 0.2 : 1.0;
  return null;
}

class CableSegment {
  final double lengthM;
  final double sizeMm2;
  final String material;
  final int parallelRuns;
  final double reactanceOhmPerKm;
  final double resistanceTempC;
  const CableSegment({
    required this.lengthM,
    required this.sizeMm2,
    this.material = "Cu",
    this.parallelRuns = 1,
    this.reactanceOhmPerKm = 0.08,
    this.resistanceTempC = 20,
  });
}

class FaultOutcome {
  final double ikKa, ik3phKa, ik1phKa, ipKa, kappa, sourceIkKa;
  final double rSource, xSource, rCable, xCable, vPh;
  const FaultOutcome({
    required this.ikKa,
    required this.ik3phKa,
    required this.ik1phKa,
    required this.ipKa,
    required this.kappa,
    required this.sourceIkKa,
    required this.rSource,
    required this.xSource,
    required this.rCable,
    required this.xCable,
    required this.vPh,
  });
}

FaultOutcome computeFaultLevel({
  required double voltageV,
  required int phases,
  required String sourceType, // transformer | utility
  double? transformerKva,
  double? ukPct,
  double? xrRatio,
  double? utilityFaultMva,
  double? utilityIkKa,
  double voltageFactor = 1.05,
  List<CableSegment> cableChain = const [],
}) {
  if (phases != 1 && phases != 3) {
    throw const CalcValidationException("phases", "err_range", "Phases must be 1 or 3");
  }
  if (voltageV <= 0) {
    throw const CalcValidationException("voltage_v", "err_positive", "Voltage must be > 0");
  }
  final vLl = phases == 3 ? voltageV : voltageV * sqrt(3);
  final vPh = vLl / sqrt(3);
  double zSrc;
  double xr;
  if (sourceType == "transformer") {
    if (transformerKva == null || transformerKva <= 0) {
      throw const CalcValidationException(
          "transformer_kva", "err_positive", "Transformer kVA must be > 0");
    }
    if (ukPct == null || ukPct <= 0 || ukPct > 30) {
      throw const CalcValidationException("uk_pct", "err_range", "uk% must be in (0,30]");
    }
    zSrc = (ukPct / 100) * vLl * vLl / (transformerKva * 1000);
    xr = xrRatio ?? 5;
  } else if (sourceType == "utility") {
    if ((utilityFaultMva == null) == (utilityIkKa == null)) {
      throw const CalcValidationException("utility_fault_mva", "err_required",
          "Exactly one of utility fault MVA / Ik is required");
    }
    zSrc = utilityFaultMva != null
        ? vLl * vLl / (utilityFaultMva * 1e6)
        : vPh / (utilityIkKa! * 1000);
    xr = xrRatio ?? 10;
  } else {
    throw const CalcValidationException(
        "source_type", "err_choice", "Source must be transformer or utility");
  }
  if (xr <= 0) {
    throw const CalcValidationException("xr_ratio", "err_positive", "X/R must be > 0");
  }
  final rSrc = zSrc / sqrt(1 + xr * xr);
  final xSrc = xr * rSrc;
  var rCab = 0.0, xCab = 0.0;
  for (final seg in cableChain) {
    if (seg.lengthM <= 0 || seg.sizeMm2 <= 0 || seg.parallelRuns < 1) {
      throw const CalcValidationException(
          "cable_chain", "err_positive", "Cable segment values must be > 0");
    }
    final rho = resistivity20(seg.material) *
        (1 + alphaFor(seg.material) * (seg.resistanceTempC - 20));
    rCab += rho * seg.lengthM / seg.sizeMm2 / seg.parallelRuns;
    xCab += seg.reactanceOhmPerKm * seg.lengthM / 1000 / seg.parallelRuns;
  }
  (double, double, double) fault(double r, double x) {
    final z = sqrt(r * r + x * x);
    final ik = voltageFactor * vPh / z / 1000;
    final kap = kappaFactor(r, x);
    return (ik, kap, kap * sqrt(2) * ik);
  }

  final f3 = fault(rSrc + rCab, xSrc + xCab);
  final f1 = fault(rSrc + 2 * rCab, xSrc + 2 * xCab);
  final src = fault(rSrc, xSrc);
  final primary = phases == 3 ? f3 : f1;
  return FaultOutcome(
    ikKa: primary.$1,
    ik3phKa: f3.$1,
    ik1phKa: f1.$1,
    ipKa: primary.$3,
    kappa: primary.$2,
    sourceIkKa: src.$1,
    rSource: rSrc,
    xSource: xSrc,
    rCable: rCab,
    xCable: xCab,
    vPh: vPh,
  );
}

CalcResult calculateFaultLevel({
  required double voltageV,
  required int phases,
  required String sourceType,
  double? transformerKva,
  double? ukPct,
  double? xrRatio,
  double? utilityFaultMva,
  double? utilityIkKa,
  double voltageFactor = 1.05,
  List<CableSegment> cableChain = const [],
}) {
  final f = computeFaultLevel(
    voltageV: voltageV,
    phases: phases,
    sourceType: sourceType,
    transformerKva: transformerKva,
    ukPct: ukPct,
    xrRatio: xrRatio,
    utilityFaultMva: utilityFaultMva,
    utilityIkKa: utilityIkKa,
    voltageFactor: voltageFactor,
    cableChain: cableChain,
  );
  final rTot = phases == 3 ? f.rSource + f.rCable : f.rSource + 2 * f.rCable;
  final xTot = phases == 3 ? f.xSource + f.xCable : f.xSource + 2 * f.xCable;
  final warnings = <String>["warn_panel_guidance"];
  if (f.ikKa > 100) warnings.add("warn_icu");
  return CalcResult(
    calculator: "fault_level",
    inputs: {
      "V": "$voltageV V",
      "Phases": "$phases",
      "Source": sourceType,
      if (transformerKva != null) "Transformer": "$transformerKva kVA, uk $ukPct%",
      if (utilityFaultMva != null) "Utility fault": "$utilityFaultMva MVA",
      if (utilityIkKa != null) "Utility Ik": "$utilityIkKa kA",
      "c": "$voltageFactor",
      "Cable chain": "${cableChain.length} segment(s)",
    },
    values: {
      "ik_ka": f.ikKa,
      "ik_3ph_ka": f.ik3phKa,
      "ik_1ph_ka": f.ik1phKa,
      "ip_ka": f.ipKa,
      "kappa": f.kappa,
      "source_ik_ka": f.sourceIkKa,
      "z_total_ohm": sqrt(rTot * rTot + xTot * xTot),
    },
    steps: [
      "Z_source = ${sqrt(f.rSource * f.rSource + f.xSource * f.xSource).toStringAsFixed(5)} ohm/phase",
      "Z_cable = ${sqrt(f.rCable * f.rCable + f.xCable * f.xCable).toStringAsFixed(5)} ohm/conductor",
      "Ik'' = c*Uph/|Z| = ${f.ikKa.toStringAsFixed(3)} kA",
      "kappa = ${f.kappa.toStringAsFixed(3)}; ip = kappa*sqrt(2)*Ik'' = ${f.ipKa.toStringAsFixed(3)} kA",
    ],
    assumptions: [
      "Ohmic per-phase impedance method (IEC 60909 structure); motor contribution neglected.",
      "Cable resistance at 20 C unless stated (maximum-fault basis).",
      "1-phase fault loop = source + 2 x cable impedance; zero-sequence differences neglected.",
    ],
    warningKeys: warnings,
    references: [
      "IEC 60909 (short-circuit currents)",
      "IEC 60364-4-43 (breaking capacity)",
      "Egyptian Code / SBC 401 (verify adopted edition)",
    ],
    clauseRefs: clauseRefsFor("fault_level"),
    ok: true,
  );
}

class PanelConfig {
  final String name;
  final int phases;
  final double voltageV;
  final String earthing; // TN | TT | IT
  final double? incomingInA;
  final String incomingCurve;
  final double incomingSpareFactor;
  final double? busbarRatingA;
  final double busbarDerating;
  final double diversity;
  final double ambientC;
  final int groupedCircuits;
  final double spareModulesPct;
  final int modulesPerRow;
  final double? earthElectrodeOhm;
  const PanelConfig({
    required this.name,
    this.phases = 3,
    this.voltageV = 400,
    this.earthing = "TN",
    this.incomingInA,
    this.incomingCurve = "C",
    this.incomingSpareFactor = 1.0,
    this.busbarRatingA,
    this.busbarDerating = 1.0,
    this.diversity = 1.0,
    this.ambientC = 30,
    this.groupedCircuits = 1,
    this.spareModulesPct = 20,
    this.modulesPerRow = 18,
    this.earthElectrodeOhm,
  });
}

class PanelCircuit {
  final String name;
  final double? loadKw;
  final double? currentA;
  final double pf;
  final int phases;
  final String? phase;
  final bool fixedPhase;
  final double demandFactor;
  final double lengthM;
  final String material;
  final String insulation;
  final double? ambientC;
  final int? groupedCircuits;
  final double vdLimitPct;
  final double? breakerInA;
  final String breakerCurve;
  final double? breakerIcuKa;
  final double? cableSizeMm2;
  final double? peSizeMm2;
  final String circuitType; // final | distribution
  final double? rcdMa;
  const PanelCircuit({
    required this.name,
    this.loadKw,
    this.currentA,
    this.pf = 1.0,
    this.phases = 1,
    this.phase,
    this.fixedPhase = false,
    this.demandFactor = 1.0,
    required this.lengthM,
    this.material = "Cu",
    this.insulation = "PVC",
    this.ambientC,
    this.groupedCircuits,
    this.vdLimitPct = 5,
    this.breakerInA,
    this.breakerCurve = "C",
    this.breakerIcuKa,
    this.cableSizeMm2,
    this.peSizeMm2,
    this.circuitType = "final",
    this.rcdMa,
  });
}

class CircuitOutcome {
  final String name;
  final int phases;
  final String assignedPhase;
  final double ibA, demandCurrentA, demandKw, demandKva;
  final double? breakerInA;
  final String breakerCurve;
  final double? cableSizeMm2, peSizeMm2, izA, vdPct, faultCurrentEndA, iaA;
  final double? icuRequiredKa, maxLengthM, zsOhm;
  final bool coordinationOk, vdOk, scThermalOk, icuOk, disconnectionOk, rcdOk, ok;
  final String disconnectionMode, selectivity;
  final double? selectivityRatio, rcdMa;
  final double rcdSuggestedMa;

  /// Circuit route length (Phase 8 BOQ takeoff / cable schedule).
  final double lengthM;
  final List<String> warningKeys;
  const CircuitOutcome({
    required this.name,
    required this.phases,
    required this.assignedPhase,
    required this.ibA,
    required this.demandCurrentA,
    required this.demandKw,
    required this.demandKva,
    required this.breakerInA,
    required this.breakerCurve,
    required this.cableSizeMm2,
    required this.peSizeMm2,
    required this.izA,
    required this.vdPct,
    required this.faultCurrentEndA,
    required this.iaA,
    required this.icuRequiredKa,
    required this.maxLengthM,
    required this.zsOhm,
    required this.coordinationOk,
    required this.vdOk,
    required this.scThermalOk,
    required this.icuOk,
    required this.disconnectionOk,
    required this.rcdOk,
    required this.ok,
    required this.disconnectionMode,
    required this.selectivity,
    required this.selectivityRatio,
    required this.rcdMa,
    required this.rcdSuggestedMa,
    required this.warningKeys,
    this.lengthM = 0,
  });

  Map<String, dynamic> toJson() => {
        "name": name,
        "phases": phases,
        "assigned_phase": assignedPhase,
        "ib_a": ibA,
        "demand_current_a": demandCurrentA,
        "breaker_in_a": breakerInA,
        "breaker_curve": breakerCurve,
        "cable_size_mm2": cableSizeMm2,
        "pe_size_mm2": peSizeMm2,
        "length_m": lengthM,
        "iz_a": izA,
        "vd_pct": vdPct,
        "fault_current_end_a": faultCurrentEndA,
        "ia_a": iaA,
        "icu_required_ka": icuRequiredKa,
        "coordination_ok": coordinationOk,
        "vd_ok": vdOk,
        "sc_thermal_ok": scThermalOk,
        "icu_ok": icuOk,
        "disconnection_ok": disconnectionOk,
        "disconnection_mode": disconnectionMode,
        "rcd_ok": rcdOk,
        "rcd_ma": rcdMa,
        "selectivity": selectivity,
        "ok": ok,
      };
}

class PanelOutcome {
  final CalcResult result;
  final List<CircuitOutcome> circuits;
  final Map<String, String> balanceChanges;
  final double? suggestedImbalancePct;
  const PanelOutcome({
    required this.result,
    required this.circuits,
    required this.balanceChanges,
    required this.suggestedImbalancePct,
  });
}

double? _smallestAtLeast(List<double> series, double value) {
  for (final v in series) {
    if (v >= value - 1e-9) return v;
  }
  return null;
}

PanelOutcome designPanel({
  required PanelConfig panel,
  required List<PanelCircuit> circuits,
  FaultOutcome? fault,
  double? ikKa,
}) {
  if (circuits.isEmpty) {
    throw const CalcValidationException(
        "circuits", "err_required", "At least one circuit is required");
  }
  if ((fault == null) == (ikKa == null)) {
    throw const CalcValidationException(
        "fault", "err_required", "Exactly one of fault / Ik is required");
  }
  if (panel.diversity <= 0 || panel.diversity > 1) {
    throw const CalcValidationException(
        "panel.diversity", "err_range", "Diversity must be in (0,1]");
  }
  final vLl = panel.phases == 3 ? panel.voltageV : panel.voltageV * sqrt(3);
  final vPh = panel.phases == 3 ? vLl / sqrt(3) : panel.voltageV;
  final double ik;
  double rSrc, xSrc;
  if (fault != null) {
    ik = fault.ikKa;
    // Phase 15C: earth-fault loops include the supply PE conductor as
    // well as the phase conductor (2x per-conductor chain impedance),
    // matching the fault_level single-phase loop convention.
    rSrc = fault.rSource + 2 * fault.rCable;
    xSrc = fault.xSource + 2 * fault.xCable;
  } else {
    ik = ikKa!;
    if (ik <= 0) {
      throw const CalcValidationException("ik_ka", "err_positive", "Ik must be > 0");
    }
    final z = vPh / (ik * 1000);
    rSrc = z / sqrt(26);
    xSrc = 5 * rSrc;
  }

  final warnings = <String>["warn_panel_guidance"];
  final steps = <String>["Fault level at panel: Ik = ${ik.toStringAsFixed(3)} kA"];

  // Per-circuit design (selectivity filled after incoming selection).
  final raw = <Map<String, dynamic>>[];
  for (var idx = 0; idx < circuits.length; idx++) {
    final c = circuits[idx];
    if ((c.loadKw == null) == (c.currentA == null)) {
      throw CalcValidationException("circuits[$idx].load_kw", "err_required",
          "Exactly one of load kW / current is required");
    }
    if (c.lengthM <= 0) {
      throw CalcValidationException(
          "circuits[$idx].length_m", "err_positive", "Circuit length must be > 0");
    }
    if (c.pf <= 0 || c.pf > 1) {
      throw CalcValidationException("circuits[$idx].pf", "err_pf", "pf must be in (0,1]");
    }
    if (panel.phases == 1 && c.phases == 3) {
      throw CalcValidationException(
          "circuits[$idx].phases", "err_range", "3-phase circuit on a single-phase panel");
    }
    if (!curveIaMultiple.containsKey(c.breakerCurve)) {
      throw CalcValidationException("circuits[$idx].breaker_curve", "err_choice",
          "Curve must be B, C or D");
    }
    if (c.material != "Cu" && c.material != "Al") {
      throw CalcValidationException("circuits[$idx].material", "err_choice",
          "Material must be Cu or Al");
    }
    if (c.insulation != "PVC" && c.insulation != "XLPE") {
      throw CalcValidationException("circuits[$idx].insulation", "err_choice",
          "Insulation must be PVC or XLPE");
    }
    if (c.circuitType != "final" && c.circuitType != "distribution") {
      throw CalcValidationException("circuits[$idx].circuit_type", "err_choice",
          "Circuit type must be final or distribution");
    }
    final ib = c.loadKw != null
        ? (c.phases == 3
            ? c.loadKw! * 1000 / (sqrt(3) * vLl * c.pf)
            : c.loadKw! * 1000 / (vPh * c.pf))
        : c.currentA!;
    final demandIb = ib * c.demandFactor;
    final demandKva = c.phases == 3
        ? sqrt(3) * vLl * demandIb / 1000
        : vPh * demandIb / 1000;
    final demandKw = demandKva * c.pf;
    final breakerIn = c.breakerInA ?? nextBreaker(ib);
    final cw = <String>[];
    final m = <String, dynamic>{
      "name": c.name, "phases": c.phases, "ib": ib, "demandIb": demandIb,
      "lengthM": c.lengthM,
      "demandKw": demandKw, "demandKva": demandKva, "breakerIn": breakerIn,
      "curve": c.breakerCurve, "warnings": cw, "rcdMa": c.rcdMa,
      "rcdSuggested": c.circuitType == "final" ? 30.0 : 300.0,
    };
    if (breakerIn == null) {
      m.addAll({
        "size": null, "pe": null, "iz": null, "vdPct": null, "ifEnd": null,
        "ia": null, "icuReq": _smallestAtLeast(standardIcuKa, ik),
        "zs": null, "maxLen": null, "coord": false, "vdOk": false,
        "scOk": false, "icuOk": false, "discOk": false,
        "discMode": "not_guaranteed", "rcdOk": false,
      });
      cw.add("warn_no_size");
      raw.add(m);
      continue;
    }
    final tDisc = requiredDisconnectionTimeS(panel.earthing, c.circuitType, breakerIn);
    final ambient = c.ambientC ?? panel.ambientC;
    final tMax = tMaxFor(c.insulation);
    if (ambient >= tMax) {
      throw CalcValidationException(
          "circuits[$idx].ambient_temp_c", "err_range", "Ambient must be below conductor Tmax");
    }
    final kt = tempFactor(tMax, ambient);
    final kg = groupingFactor(c.groupedCircuits ?? panel.groupedCircuits);
    if (kg == null) {
      throw CalcValidationException(
          "circuits[$idx].grouped_circuits", "err_range", "Grouped circuits must be 1..20");
    }
    final table = ampacityTable(c.material, c.insulation);
    final sizes = table.keys.toList()..sort();
    final ia = curveIaMultiple[c.breakerCurve]! * breakerIn;
    final rhoHot = resistivity20(c.material) *
        (1 + alphaFor(c.material) * (tMax - 20));

    double vdPctFor(double size) {
      final dv = voltageDropVolts(
        currentA: ib, lengthM: c.lengthM, sizeMm2: size, material: c.material,
        phases: c.phases, pf: c.pf, conductorTempC: tMax,
      );
      return dv / (c.phases == 3 ? vLl : vPh) * 100;
    }

    (double, double) faultEnd(double size, double pe) {
      var rLoop = rhoHot * c.lengthM * (1 / size + 1 / pe);
      if (panel.earthing == "TT") rLoop += panel.earthElectrodeOhm ?? 20;
      final xLoop = 2 * 0.08 * c.lengthM / 1000;
      final zs = sqrt(pow(rSrc + rLoop, 2) + pow(xSrc + xLoop, 2));
      return (cMinFault * vPh / zs, zs);
    }

    double scMinFor(double size, double pe) {
      final ifEnd = faultEnd(size, pe).$1;
      final tEff = ifEnd >= ia ? 0.02 : (tDisc ?? 5.0);
      return ifEnd * sqrt(tEff) / kFactor(c.material, c.insulation);
    }

    double size;
    double pe;
    if (c.cableSizeMm2 != null) {
      size = c.cableSizeMm2!;
      if (!table.containsKey(size)) {
        throw CalcValidationException("circuits[$idx].cable_size_mm2", "err_range",
            "$size mm2 is not an offered ${c.material}/${c.insulation} size");
      }
      pe = c.peSizeMm2 ?? size;
    } else {
      final it = breakerIn / (kt * kg);
      size = sizes.last;
      for (final s in sizes) {
        if (table[s]! >= it - 1e-9) {
          size = s;
          break;
        }
      }
      while (vdPctFor(size) > c.vdLimitPct + 1e-9 &&
          sizes.indexOf(size) < sizes.length - 1) {
        size = sizes[sizes.indexOf(size) + 1];
      }
      pe = c.peSizeMm2 ?? size;
      var scMin = scMinFor(size, pe);
      while (size < scMin - 1e-9 && sizes.indexOf(size) < sizes.length - 1) {
        size = sizes[sizes.indexOf(size) + 1];
        pe = c.peSizeMm2 ?? size;
        scMin = scMinFor(size, pe);
      }
    }
    final iz = table[size]! * kt * kg;
    final vdPct = vdPctFor(size);
    final vdOk = vdPct <= c.vdLimitPct + 1e-9;
    final scMin = scMinFor(size, pe);
    final scOk = size >= scMin - 1e-9;
    final coord = ib <= breakerIn + 1e-9 && breakerIn <= iz + 1e-9;
    if (!coord) cw.add("warn_coordination");
    if (!vdOk) cw.add("warn_vd_exceeded");
    if (!scOk) cw.add("warn_sc_thermal");

    final icuReq = _smallestAtLeast(standardIcuKa, ik);
    final icuOk = c.breakerIcuKa != null ? c.breakerIcuKa! >= ik - 1e-9 : icuReq != null;
    if (!icuOk) cw.add("warn_icu");

    final fe = faultEnd(size, pe);
    final ifEnd = fe.$1, zs = fe.$2;
    final zsMax = cMinFault * vPh / ia;
    var rLoopOnly = rhoHot * c.lengthM * (1 / size + 1 / pe);
    if (panel.earthing == "TT") rLoopOnly += panel.earthElectrodeOhm ?? 20;
    final xLoopOnly = 2 * 0.08 * c.lengthM / 1000;
    final zPerM = sqrt(rLoopOnly * rLoopOnly + xLoopOnly * xLoopOnly) / c.lengthM;
    final zSrcMag = sqrt(rSrc * rSrc + xSrc * xSrc);
    final maxLen = zPerM > 0 ? max(0.0, (zsMax - zSrcMag) / zPerM) : 0.0;

    bool discOk;
    String discMode;
    if (tDisc == null) {
      discOk = true;
      discMode = "it_first_fault_alarm";
      cw.add("warn_it_first_fault");
    } else if (ifEnd >= ia - 1e-9) {
      discOk = true;
      discMode = "instantaneous";
    } else {
      discOk = false;
      discMode = "not_guaranteed";
      cw.add("warn_disconnection");
    }
    if (!discOk && c.rcdMa != null && tDisc != null && ifEnd >= 5 * c.rcdMa! / 1000) {
      discOk = true;
      discMode = "rcd";
      cw.remove("warn_disconnection");
    }
    var rcdOk = true;
    if (panel.earthing == "TT") {
      rcdOk = c.rcdMa != null;
      if (!rcdOk) cw.add("warn_rcd_tt");
      final ra = panel.earthElectrodeOhm ?? 20;
      if (c.rcdMa != null && ra * c.rcdMa! / 1000 > 50) cw.add("warn_rcd_tt");
    }
    if (c.rcdMa != null && c.circuitType == "final" && c.rcdMa! > 30) {
      cw.add("warn_rcd_tt");
    }

    m.addAll({
      "size": size, "pe": pe, "iz": iz, "vdPct": vdPct, "ifEnd": ifEnd,
      "ia": ia, "icuReq": icuReq, "zs": zs, "maxLen": maxLen,
      "coord": coord, "vdOk": vdOk, "scOk": scOk, "icuOk": icuOk,
      "discOk": discOk, "discMode": discMode, "rcdOk": rcdOk,
    });
    steps.add(
        "${c.name}: Ib=${ib.toStringAsFixed(2)} A, In=${breakerIn.toStringAsFixed(0)} A (${c.breakerCurve}), ${size} mm2, dV=${vdPct.toStringAsFixed(2)}%, If=${ifEnd.toStringAsFixed(1)} A vs Ia=${ia.toStringAsFixed(0)} A");
    raw.add(m);
  }

  // Phase assignment + balancing.
  const phaseNames = ["L1", "L2", "L3"];
  final assignment = <int, String>{};
  Map<String, double> currentsFor(Map<int, String> assign) {
    final cur = {"L1": 0.0, "L2": 0.0, "L3": 0.0};
    for (var i = 0; i < raw.length; i++) {
      final d = raw[i]["demandIb"] as double;
      if (raw[i]["phases"] == 3) {
        for (final p in phaseNames) {
          cur[p] = cur[p]! + d;
        }
      } else if (panel.phases == 1) {
        cur["L1"] = cur["L1"]! + d;
      } else {
        cur[assign[i]!] = cur[assign[i]!]! + d;
      }
    }
    return cur;
  }

  double imbalanceOf(Map<String, double> cur) {
    final vals = [cur["L1"]!, cur["L2"]!, cur["L3"]!];
    final avg = vals.reduce((a, b) => a + b) / 3;
    if (avg <= 0) return 0;
    return (vals.reduce(max) - vals.reduce(min)) / avg * 100;
  }

  if (panel.phases == 3) {
    final base = {"L1": 0.0, "L2": 0.0, "L3": 0.0};
    for (var i = 0; i < raw.length; i++) {
      final d = raw[i]["demandIb"] as double;
      if (raw[i]["phases"] == 3) {
        for (final p in phaseNames) {
          base[p] = base[p]! + d;
        }
      } else if (circuits[i].phase != null) {
        assignment[i] = circuits[i].phase!;
        base[assignment[i]!] = base[assignment[i]!]! + d;
      }
    }
    final auto = [
      for (var i = 0; i < raw.length; i++)
        if (raw[i]["phases"] == 1 && !assignment.containsKey(i)) i
    ]..sort((a, b) =>
        (raw[b]["demandIb"] as double).compareTo(raw[a]["demandIb"] as double));
    for (final i in auto) {
      var lightest = "L1";
      for (final p in phaseNames) {
        if (base[p]! < base[lightest]!) lightest = p;
      }
      assignment[i] = lightest;
      base[lightest] = base[lightest]! + (raw[i]["demandIb"] as double);
    }
  }
  final rawCurrents = currentsFor(assignment);
  final phaseCurrents = {
    for (final p in phaseNames) p: rawCurrents[p]! * panel.diversity
  };
  final imbalance = panel.phases == 3 ? imbalanceOf(phaseCurrents) : 0.0;
  final demandCurrent = phaseCurrents.values.reduce(max);
  final demandKw =
      raw.fold(0.0, (s, e) => s + (e["demandKw"] as double)) * panel.diversity;
  final demandKva =
      raw.fold(0.0, (s, e) => s + (e["demandKva"] as double)) * panel.diversity;
  steps.add(
      "Phases: L1=${phaseCurrents["L1"]!.toStringAsFixed(2)} A, L2=${phaseCurrents["L2"]!.toStringAsFixed(2)} A, L3=${phaseCurrents["L3"]!.toStringAsFixed(2)} A; imbalance=${imbalance.toStringAsFixed(2)}%");

  // Balance suggestion.
  final changes = <String, String>{};
  double? sugImbalance;
  if (panel.phases == 3) {
    final fixedBase = {"L1": 0.0, "L2": 0.0, "L3": 0.0};
    final movable = <int>[];
    for (var i = 0; i < raw.length; i++) {
      final d = raw[i]["demandIb"] as double;
      if (raw[i]["phases"] == 3) {
        for (final p in phaseNames) {
          fixedBase[p] = fixedBase[p]! + d;
        }
      } else if (circuits[i].fixedPhase && circuits[i].phase != null) {
        fixedBase[circuits[i].phase!] = fixedBase[circuits[i].phase!]! + d;
      } else {
        movable.add(i);
      }
    }
    final sugAssign = Map<int, String>.from(assignment);
    final sugBase = Map<String, double>.from(fixedBase);
    movable.sort((a, b) =>
        (raw[b]["demandIb"] as double).compareTo(raw[a]["demandIb"] as double));
    for (final i in movable) {
      var lightest = "L1";
      for (final p in phaseNames) {
        if (sugBase[p]! < sugBase[lightest]!) lightest = p;
      }
      sugAssign[i] = lightest;
      sugBase[lightest] = sugBase[lightest]! + (raw[i]["demandIb"] as double);
    }
    final sugCurrents = {
      for (final p in phaseNames) p: sugBase[p]! * panel.diversity
    };
    final si = imbalanceOf(sugCurrents);
    for (final i in movable) {
      if (sugAssign[i] != assignment[i]) {
        changes[raw[i]["name"] as String] = sugAssign[i]!;
      }
    }
    if (changes.isNotEmpty && si < imbalance - 1e-9) {
      sugImbalance = si;
      steps.add("Balance suggestion: ${changes.length} move(s) -> ${si.toStringAsFixed(2)}%");
    } else {
      changes.clear();
    }
  }
  if (imbalance > 15) warnings.add("warn_imbalance");

  // Incoming, selectivity, busbar, neutral, enclosure.
  // Phase 5: incoming selection uses extended MCCB/ACB frames above 630 A.
  final incomingDevice = panel.incomingInA != null
      ? selectIncomingDevice(panel.incomingInA!, ik)
      : selectIncomingDevice(demandCurrent * panel.incomingSpareFactor, ik);
  final incomingIn = panel.incomingInA ?? incomingDevice?.ratingA;
  final incomingIcuOk = incomingDevice?.icuOk;
  final incomingOk = incomingIn != null &&
      incomingIn >= demandCurrent - 1e-9 &&
      incomingIcuOk != false;
  if (!incomingOk) warnings.add("warn_incoming");
  if (incomingIcuOk == false) warnings.add("warn_icu");
  if (incomingIn != null && incomingIn > 630) {
    warnings.add("warn_extended_frame");
  }
  steps.add(
      "Demand current=${demandCurrent.toStringAsFixed(2)} A -> incoming ${incomingIn ?? 0} A"
      "${incomingDevice != null ? " (${incomingDevice.deviceType}, Icu ${incomingDevice.icuKa ?? 0} kA)" : ""}");

  final outcomes = <CircuitOutcome>[];
  for (var i = 0; i < raw.length; i++) {
    final m = raw[i];
    final cw = List<String>.from(m["warnings"] as List);
    String selectivity;
    double? ratio;
    final bin = m["breakerIn"] as double?;
    if (incomingIn == null || bin == null) {
      selectivity = "not_assessed";
    } else {
      ratio = incomingIn / bin;
      if (ratio >= 2.0) {
        selectivity = "likely_indicative";
      } else if (ratio >= 1.6) {
        selectivity = "partial_indicative";
      } else {
        selectivity = "unlikely_indicative";
        cw.add("warn_selectivity");
      }
    }
    final ok = (m["coord"] as bool) &&
        (m["vdOk"] as bool) &&
        (m["scOk"] as bool) &&
        (m["icuOk"] as bool) &&
        (m["discOk"] as bool) &&
        (m["rcdOk"] as bool);
    outcomes.add(CircuitOutcome(
      name: m["name"] as String,
      phases: m["phases"] as int,
      assignedPhase: m["phases"] == 3
          ? "L1+L2+L3"
          : (panel.phases == 1 ? "L1" : assignment[i]!),
      ibA: m["ib"] as double,
      demandCurrentA: m["demandIb"] as double,
      demandKw: m["demandKw"] as double,
      demandKva: m["demandKva"] as double,
      breakerInA: bin,
      breakerCurve: m["curve"] as String,
      cableSizeMm2: m["size"] as double?,
      peSizeMm2: m["pe"] as double?,
      izA: m["iz"] as double?,
      vdPct: m["vdPct"] as double?,
      faultCurrentEndA: m["ifEnd"] as double?,
      iaA: m["ia"] as double?,
      icuRequiredKa: m["icuReq"] as double?,
      maxLengthM: m["maxLen"] as double?,
      zsOhm: m["zs"] as double?,
      coordinationOk: m["coord"] as bool,
      vdOk: m["vdOk"] as bool,
      scThermalOk: m["scOk"] as bool,
      icuOk: m["icuOk"] as bool,
      disconnectionOk: m["discOk"] as bool,
      rcdOk: m["rcdOk"] as bool,
      ok: ok,
      disconnectionMode: m["discMode"] as String,
      selectivity: selectivity,
      selectivityRatio: ratio,
      rcdMa: m["rcdMa"] as double?,
      rcdSuggestedMa: m["rcdSuggested"] as double,
      warningKeys: cw,
      lengthM: (m["lengthM"] as double?) ?? 0,
    ));
    warnings.addAll(cw);
  }

  final busbarRequired = incomingIn != null ? incomingIn / panel.busbarDerating : null;
  final busbarSuggested =
      busbarRequired != null ? _smallestAtLeast(standardBusbarA, busbarRequired) : null;
  final busbarOk = panel.busbarRatingA != null
      ? (incomingIn != null &&
          panel.busbarRatingA! * panel.busbarDerating >= incomingIn - 1e-9)
      : busbarSuggested != null;
  if (!busbarOk) warnings.add("warn_busbar");
  steps.add(
      "Busbar required >= ${busbarRequired?.toStringAsFixed(1) ?? "-"} A -> ${busbarSuggested ?? 0} A");

  final i1 = phaseCurrents["L1"]!, i2 = phaseCurrents["L2"]!, i3 = phaseCurrents["L3"]!;
  final neutral = sqrt(max(0.0, i1 * i1 + i2 * i2 + i3 * i3 - i1 * i2 - i2 * i3 - i3 * i1));
  final neutralGuidance =
      incomingIn != null ? max(neutral, 0.5 * incomingIn) : neutral;

  int incomingModules(double? rating) {
    if (rating == null) return 16;
    if (rating <= 63) return 4;
    if (rating <= 160) return 8;
    if (rating <= 250) return 12;
    return 16;
  }

  var modulesUsed = incomingModules(incomingIn);
  for (final o in outcomes) {
    modulesUsed += o.phases == 3 ? (o.rcdMa != null ? 4 : 3) : (o.rcdMa != null ? 2 : 1);
  }
  final modulesWithSpare =
      (modulesUsed * (1 + panel.spareModulesPct / 100)).ceil();
  final rows = (modulesWithSpare / panel.modulesPerRow).ceil();
  steps.add(
      "Enclosure: $modulesUsed modules, $modulesWithSpare with spare -> $rows row(s)");

  final passed = outcomes.where((o) => o.ok).length;
  final failed = outcomes.length - passed;
  final ok = failed == 0 && incomingOk && busbarOk;

  final result = CalcResult(
    calculator: "panel_design",
    inputs: {
      "Panel": panel.name,
      "System": "${panel.phases}ph ${panel.voltageV} V ${panel.earthing}",
      "Ik": "${ik.toStringAsFixed(2)} kA",
      "Diversity": "${panel.diversity}",
      "Circuits": "${circuits.length}",
      for (final o in outcomes)
        o.name:
            "Ib ${o.ibA.toStringAsFixed(1)} A, ${o.breakerCurve}${o.breakerInA ?? 0}, ${o.cableSizeMm2 ?? 0} mm2, ${o.assignedPhase}",
    },
    values: {
      "ik_ka": ik,
      "demand_kw": demandKw,
      "demand_kva": demandKva,
      "demand_current_a": demandCurrent,
      "phase_l1_a": i1,
      "phase_l2_a": i2,
      "phase_l3_a": i3,
      "imbalance_percent": imbalance,
      "incoming_in_a": incomingIn ?? 0,
      "incoming_icu_ka": incomingDevice?.icuKa ?? 0,
      "busbar_suggested_a": busbarSuggested ?? 0,
      "neutral_current_a": neutral,
      "neutral_guidance_a": neutralGuidance,
      "modules_used": modulesUsed.toDouble(),
      "modules_with_spare": modulesWithSpare.toDouble(),
      "enclosure_rows": rows.toDouble(),
      "circuits_passed": passed.toDouble(),
      "circuits_failed": failed.toDouble(),
    },
    steps: steps,
    assumptions: [
      "Ampacities: method C typical values — verify against licensed IEC 60364-5-52 / Egyptian Code.",
      "Disconnection: If uses 0.95 voltage factor + hot resistance; Ia = upper magnetic threshold (B5/C10/D20 x In).",
      "SC thermal: far-end fault, t_eff=0.02 s when If>=Ia else required time; verify manufacturer I2t.",
      "TT loop includes earth electrode Ra (20 ohm assumed if not measured).",
      "Selectivity by rating ratio only (indicative) — verify manufacturer tables.",
      "Neutral estimate assumes equal pf angles; enclosure is a module-count estimate.",
    ],
    warningKeys: warnings.toSet().toList(),
    references: [
      "IEC 60364-4-41 (disconnection times, RCD)",
      "IEC 60364-4-43 (Ib<=In<=Iz, breaking capacity)",
      "IEC 60364-5-53 (protective devices)",
      "IEC 60909 (short-circuit currents)",
      "Egyptian Code / SBC 401 (verify adopted edition)",
    ],
    clauseRefs: clauseRefsFor("panel_design"),
    ok: ok,
    details: {
      "incoming_device_type": incomingDevice?.deviceType,
      "circuits": outcomes.map((o) => o.toJson()).toList(),
      "balance_changes": changes,
      if (sugImbalance != null) "suggested_imbalance_pct": sugImbalance,
    },
  );
  return PanelOutcome(
    result: result,
    circuits: outcomes,
    balanceChanges: changes,
    suggestedImbalancePct: sugImbalance,
  );
}

/// Earth-fault loop impedance and automatic-disconnection check
/// (Phase 15C mirror of calculation_engine.panels.earth_fault_loop).
CalcResult calculateEarthFaultLoop({
  double voltageV = 400,
  int phases = 3,
  String earthingSystem = "TN",
  String sourceType = "transformer",
  double? transformerKva,
  double? ukPct,
  double? xrRatio,
  double? utilityFaultMva,
  double? utilityIkKa,
  List<CableSegment> cableChain = const [],
  required double lengthM,
  required double sizeMm2,
  double? peSizeMm2,
  String material = "Cu",
  String insulation = "PVC",
  required double breakerInA,
  String breakerCurve = "C",
  String circuitType = "final",
  double? rcdMa,
  double? earthElectrodeOhm,
  double reactanceOhmPerKm = 0.08,
}) {
  const eps = 1e-9;
  if (phases != 1 && phases != 3) {
    throw const CalcValidationException("phases", "err_range", "Phases must be 1 or 3");
  }
  if (voltageV <= 0) {
    throw const CalcValidationException("voltage_v", "err_positive", "Voltage must be > 0");
  }
  final system = earthingSystem.trim().toUpperCase();
  if (!["TN", "TT", "IT"].contains(system)) {
    throw const CalcValidationException(
        "earthing_system", "err_choice", "Earthing must be TN, TT or IT");
  }
  if (lengthM <= 0) {
    throw const CalcValidationException("length_m", "err_positive", "Length must be > 0");
  }
  if (sizeMm2 <= 0) {
    throw const CalcValidationException("size_mm2", "err_positive", "Size must be > 0");
  }
  final peSize = peSizeMm2 ?? sizeMm2;
  if (peSize <= 0) {
    throw const CalcValidationException("pe_size_mm2", "err_positive", "PE size must be > 0");
  }
  if (material != "Cu" && material != "Al") {
    throw const CalcValidationException("material", "err_choice", "Material must be Cu or Al");
  }
  if (insulation != "PVC" && insulation != "XLPE") {
    throw const CalcValidationException(
        "insulation", "err_choice", "Insulation must be PVC or XLPE");
  }
  if (breakerInA <= 0) {
    throw const CalcValidationException(
        "breaker_in_a", "err_positive", "Breaker In must be > 0");
  }
  final curve = breakerCurve.trim().toUpperCase();
  if (!curveIaMultiple.containsKey(curve)) {
    throw const CalcValidationException(
        "breaker_curve", "err_choice", "Curve must be B, C or D");
  }
  final ctype = circuitType.trim().toLowerCase();
  if (ctype != "final" && ctype != "distribution") {
    throw const CalcValidationException(
        "circuit_type", "err_choice", "Circuit type must be final or distribution");
  }
  if (rcdMa != null && rcdMa <= 0) {
    throw const CalcValidationException("rcd_ma", "err_positive", "RCD must be > 0");
  }
  if (earthElectrodeOhm != null && earthElectrodeOhm < 0) {
    throw const CalcValidationException(
        "earth_electrode_ohm", "err_non_negative", "Ra must be >= 0");
  }
  if (reactanceOhmPerKm < 0) {
    throw const CalcValidationException(
        "reactance_ohm_per_km", "err_non_negative", "Reactance must be >= 0");
  }

  final vLl = phases == 3 ? voltageV : voltageV * sqrt(3);
  final u0 = vLl / sqrt(3);
  final f = computeFaultLevel(
    voltageV: voltageV,
    phases: phases,
    sourceType: sourceType,
    transformerKva: transformerKva,
    ukPct: ukPct,
    xrRatio: xrRatio,
    utilityFaultMva: utilityFaultMva,
    utilityIkKa: utilityIkKa,
    cableChain: cableChain,
  );
  final r0 = f.rSource + 2 * f.rCable;
  final x0 = f.xSource + 2 * f.xCable;

  final warnings = <String>["warn_panel_guidance"];
  final steps = <String>[
    "U0=${u0.toStringAsFixed(2)} V; R0=${r0.toStringAsFixed(5)} X0=${x0.toStringAsFixed(5)} ohm",
  ];

  final rhoHot = resistivity20(material) *
      (1 + alphaFor(material) * (tMaxFor(insulation) - 20));
  final rPerM = rhoHot * (1 / sizeMm2 + 1 / peSize);
  final xPerM = 2 * reactanceOhmPerKm / 1000;
  var ra = 0.0;
  if (system == "TT") ra = earthElectrodeOhm ?? 20.0;
  final rLoop = rPerM * lengthM + ra;
  final xLoop = xPerM * lengthM;

  final zs = sqrt(pow(r0 + rLoop, 2) + pow(x0 + xLoop, 2));
  final ifA = cMinFault * u0 / zs;
  final ia = curveIaMultiple[curve]! * breakerInA;
  final zsMax = cMinFault * u0 / ia;
  final zsOk = zs <= zsMax + eps;
  steps.add("Zs=${zs.toStringAsFixed(5)} ohm; If=${ifA.toStringAsFixed(2)} A; "
      "Ia=$ia A; Zs_max=${zsMax.toStringAsFixed(5)} ohm");

  final tReq = requiredDisconnectionTimeS(system, ctype, breakerInA);
  bool discOk;
  String discMode;
  double discModeCode;
  if (tReq == null) {
    discOk = true;
    discMode = "it_first_fault_alarm";
    discModeCode = 0;
    warnings.add("warn_it_first_fault");
  } else if (ifA >= ia - eps) {
    discOk = true;
    discMode = "instantaneous";
    discModeCode = 1;
  } else {
    discOk = false;
    discMode = "not_guaranteed";
    discModeCode = 3;
    warnings.add("warn_disconnection");
  }
  if (!discOk && rcdMa != null && tReq != null && ifA >= 5 * rcdMa / 1000) {
    discOk = true;
    discMode = "rcd";
    discModeCode = 2;
    warnings.remove("warn_disconnection");
  }

  var touchOk = true;
  var rcdOk = true;
  var touchV = 0.0;
  if (system == "TT") {
    rcdOk = rcdMa != null;
    if (!rcdOk) {
      warnings.add("warn_rcd_tt");
    } else {
      touchV = ra * rcdMa / 1000;
      if (touchV > 50) {
        touchOk = false;
        warnings.add("warn_rcd_tt");
      }
    }
  }
  if (rcdMa != null && ctype == "final" && rcdMa > 30) {
    warnings.add("warn_rcd_tt");
  }

  final r0Eff = r0 + ra;
  final aQ = rPerM * rPerM + xPerM * xPerM;
  final bQ = 2 * (r0Eff * rPerM + x0 * xPerM);
  final cQ = r0Eff * r0Eff + x0 * x0 - zsMax * zsMax;
  double maxLength;
  if (cQ >= 0) {
    maxLength = 0;
  } else if (aQ > 0) {
    maxLength = (-bQ + sqrt(bQ * bQ - 4 * aQ * cQ)) / (2 * aQ);
  } else {
    maxLength = double.infinity;
  }

  final kFac = kFactor(material, insulation);
  final tEff = ifA >= ia ? 0.02 : (tReq ?? 5.0);
  final peMin = ifA * sqrt(tEff) / kFac;
  final peOk = peSize >= peMin - eps;
  if (!peOk) warnings.add("warn_sc_thermal");
  steps.add("Max length=${maxLength.toStringAsFixed(2)} m; "
      "PE min=${peMin.toStringAsFixed(3)} mm2");

  final ok = discOk && peOk && touchOk && rcdOk;
  return CalcResult(
    calculator: "earth_fault_loop",
    inputs: {
      "V": "$voltageV V",
      "Phases": "$phases",
      "Earthing": system,
      "Circuit": "$lengthM m, $sizeMm2 mm2 (PE $peSize)",
      "Breaker": "$curve$breakerInA",
      if (rcdMa != null) "RCD": "$rcdMa mA",
    },
    values: {
      "u0_v": u0,
      "zs_ohm": zs,
      "zs_max_ohm": zsMax,
      "zs_x_ia_v": zs * ia,
      "u0_check_v": cMinFault * u0,
      "if_a": ifA,
      "ia_a": ia,
      "zs_ok": zsOk ? 1 : 0,
      "t_req_s": tReq ?? 0,
      "disc_mode_code": discModeCode,
      "disconnection_ok": discOk ? 1 : 0,
      "max_length_m": maxLength,
      "r_loop_ohm": rLoop,
      "x_loop_ohm": xLoop,
      "r_source_loop_ohm": r0,
      "x_source_loop_ohm": x0,
      "ra_ohm": ra,
      "touch_voltage_v": touchV,
      "touch_ok": touchOk ? 1 : 0,
      "pe_min_size_mm2": peMin,
      "pe_ok": peOk ? 1 : 0,
    },
    steps: steps,
    assumptions: [
      "Minimum-fault basis: 0.95 voltage factor, circuit conductors at Tmax; supply chain at stated temperature.",
      "Ia = upper magnetic threshold (B5/C10/D20 x In); lower fault currents need manufacturer curves.",
      "Supply PE taken as the same impedance as the supply phase conductor.",
      "Indicative pending licensed-code sign-off (rows 18/19/24/48).",
    ],
    warningKeys: warnings.toSet().toList(),
    references: [
      "IEC 60364-4-41 (automatic disconnection; Zs x Ia <= U0)",
      "IEC 60364-4-43 (PE adiabatic S >= If*sqrt(t)/k)",
      "IEC 60364-5-54 (protective conductors)",
      "IEC 60909 (source impedance)",
    ],
    clauseRefs: clauseRefsFor("earth_fault_loop"),
    ok: ok,
    details: {"disc_mode": discMode},
  );
}
