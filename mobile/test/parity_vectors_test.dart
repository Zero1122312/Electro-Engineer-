/// Phase 15C Python↔Dart parity harness.
///
/// Reads the shared reference vectors
/// (``calculation_engine/reference_vectors.json``) and asserts that the
/// Dart mirror reproduces, for every core-calculator case:
///   * identical numeric results (relative tolerance from the file),
///   * identical warning-code sets (``expected_warnings``),
///   * identical validation outcomes (``expected_error`` field + code).
///
/// Key-name differences between the engines are mapped explicitly below
/// (see docs/PARITY.md). Python ``None`` results correspond to the Dart
/// 0 sentinel in value maps (Dart values are ``Map<String, double>``).
library;

import "dart:convert";
import "dart:io";

import "package:flutter_test/flutter_test.dart";

import "package:electro_engineer/core/calc/cable_sizing.dart";
import "package:electro_engineer/core/calc/drawing.dart";
import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/calc/lighting.dart";
import "package:electro_engineer/core/calc/load_schedule.dart";
import "package:electro_engineer/core/calc/models3d.dart";
import "package:electro_engineer/core/calc/panel_design.dart";
import "package:electro_engineer/core/calc/power_design.dart";
import "package:electro_engineer/core/calc/verification.dart";
import "package:electro_engineer/core/calc/voltage_drop.dart";

double? _d(Map<String, dynamic> m, String k) =>
    (m[k] as num?)?.toDouble();
int? _i(Map<String, dynamic> m, String k) => (m[k] as num?)?.toInt();
String? _s(Map<String, dynamic> m, String k) => m[k] as String?;

List<CableSegment> _chain(Map<String, dynamic> inputs) {
  final raw = inputs["cable_chain"] as List<dynamic>? ?? const [];
  return [
    for (final seg in raw.cast<Map<String, dynamic>>())
      CableSegment(
        lengthM: _d(seg, "length_m")!,
        sizeMm2: _d(seg, "size_mm2")!,
        material: _s(seg, "material") ?? "Cu",
        parallelRuns: _i(seg, "parallel_runs") ?? 1,
        reactanceOhmPerKm: _d(seg, "reactance_ohm_per_km") ?? 0.08,
        resistanceTempC: _d(seg, "resistance_temp_c") ?? 20,
      )
  ];
}

CalcResult _voltageDrop(Map<String, dynamic> i) => calculateVoltageDrop(
      currentA: _d(i, "current_a")!,
      lengthM: _d(i, "length_m")!,
      sizeMm2: _d(i, "size_mm2")!,
      material: _s(i, "material")!,
      phases: _i(i, "phases")!,
      voltageV: _d(i, "voltage_v")!,
      pf: _d(i, "pf")!,
      conductorTempC: _d(i, "conductor_temp_c") ?? 70,
      reactanceOhmPerKm: _d(i, "reactance_ohm_per_km") ?? 0.08,
      limitPercent: _d(i, "limit_pct") ?? 5,
      insulation: _s(i, "insulation"),
    );

CalcResult _sizeCable(Map<String, dynamic> i) {
  final phases = _i(i, "phases")!;
  return calculateCableSizing(
    powerKw: _d(i, "load_power_kw"),
    currentA: _d(i, "design_current_a"),
    phases: phases,
    voltageV: _d(i, "voltage_v") ?? (phases == 3 ? 400 : 230),
    pf: _d(i, "pf") ?? 1.0,
    material: _s(i, "material")!,
    insulation: _s(i, "insulation")!,
    ambientC: _d(i, "ambient_temp_c")!,
    groupedCircuits: _i(i, "grouped_circuits")!,
    lengthM: _d(i, "length_m")!,
    vdLimitPercent: _d(i, "voltage_drop_limit_pct") ?? 5,
    shortCircuitKa: _d(i, "short_circuit_ka"),
    faultTimeS: _d(i, "disconnection_time_s"),
    reference: _s(i, "reference") ?? "elsewedy_eg",
    installation: _s(i, "installation") ?? "free_air",
  );
}

CalcResult _loadSchedule(Map<String, dynamic> i) {
  final items = [
    for (final it
        in (i["items"] as List<dynamic>).cast<Map<String, dynamic>>())
      LoadItem(
        name: _s(it, "name") ?? "",
        qty: _i(it, "quantity") ?? 1,
        unitW: _d(it, "unit_power_w") ?? 0,
        pf: _d(it, "pf") ?? 1.0,
        demandFactor: _d(it, "demand_factor") ?? 1.0,
        phases: _i(it, "phases") ?? 1,
        phase: _s(it, "phase"),
      )
  ];
  return calculateLoadSchedule(
    items: items,
    voltageV: _d(i, "voltage_v")!,
    diversity: _d(i, "overall_diversity") ?? 1.0,
  );
}

CalcResult _lumen(Map<String, dynamic> i) => calculateLighting(
      lengthM: _d(i, "length_m")!,
      widthM: _d(i, "width_m")!,
      ceilingM: _d(i, "ceiling_height_m")!,
      workplaneM: _d(i, "working_plane_height_m")!,
      targetLux: _d(i, "target_lux")!,
      lumens: _d(i, "luminaire_lumens")!,
      watts: _d(i, "luminaire_watts")!,
      maintenanceFactor: _d(i, "maintenance_factor")!,
      reflectanceSet: _s(i, "reflectance_set") ?? "70/50/20",
      shrMax: _d(i, "shr_max") ?? 1.5,
    );

CalcResult _fault(Map<String, dynamic> i) => calculateFaultLevel(
      voltageV: _d(i, "voltage_v")!,
      phases: _i(i, "phases")!,
      sourceType: _s(i, "source_type")!,
      transformerKva: _d(i, "transformer_kva"),
      ukPct: _d(i, "uk_pct"),
      xrRatio: _d(i, "xr_ratio"),
      utilityFaultMva: _d(i, "utility_fault_mva"),
      utilityIkKa: _d(i, "utility_ik_ka"),
      voltageFactor: _d(i, "voltage_factor") ?? 1.05,
      cableChain: _chain(i),
    );

CalcResult _panel(Map<String, dynamic> i) {
  final p = i["panel"] as Map<String, dynamic>;
  final panel = PanelConfig(
    name: _s(p, "name") ?? "DB",
    phases: _i(p, "phases") ?? 3,
    voltageV: _d(p, "voltage_v") ?? 400,
    earthing: _s(p, "earthing_system") ?? "TN",
    incomingInA: _d(p, "incoming_in_a"),
    incomingCurve: _s(p, "incoming_curve") ?? "C",
    incomingSpareFactor: _d(p, "incoming_spare_factor") ?? 1.0,
    busbarRatingA: _d(p, "busbar_rating_a"),
    busbarDerating: _d(p, "busbar_derating") ?? 1.0,
    diversity: _d(p, "diversity") ?? 1.0,
    ambientC: _d(p, "ambient_temp_c") ?? 30,
    groupedCircuits: _i(p, "grouped_circuits") ?? 1,
    spareModulesPct: _d(p, "spare_modules_pct") ?? 20,
    modulesPerRow: _i(p, "modules_per_row") ?? 18,
    earthElectrodeOhm: _d(p, "earth_electrode_ohm"),
  );
  final circuits = [
    for (final c
        in (i["circuits"] as List<dynamic>).cast<Map<String, dynamic>>())
      PanelCircuit(
        name: _s(c, "name") ?? "",
        loadKw: _d(c, "load_kw"),
        currentA: _d(c, "current_a"),
        pf: _d(c, "pf") ?? 1.0,
        phases: _i(c, "phases") ?? 1,
        phase: _s(c, "phase"),
        fixedPhase: c["fixed_phase"] == true,
        demandFactor: _d(c, "demand_factor") ?? 1.0,
        lengthM: _d(c, "length_m") ?? 0,
        material: _s(c, "material") ?? "Cu",
        insulation: _s(c, "insulation") ?? "PVC",
        ambientC: _d(c, "ambient_temp_c"),
        groupedCircuits: _i(c, "grouped_circuits"),
        vdLimitPct: _d(c, "vd_limit_pct") ?? 5,
        breakerInA: _d(c, "breaker_in_a"),
        breakerCurve: _s(c, "breaker_curve") ?? "C",
        breakerIcuKa: _d(c, "breaker_icu_ka"),
        cableSizeMm2: _d(c, "cable_size_mm2"),
        peSizeMm2: _d(c, "pe_size_mm2"),
        circuitType: _s(c, "circuit_type") ?? "final",
        rcdMa: _d(c, "rcd_ma"),
      )
  ];
  FaultOutcome? fault;
  if (i["fault"] != null) {
    final f = i["fault"] as Map<String, dynamic>;
    fault = computeFaultLevel(
      voltageV: _d(f, "voltage_v") ?? panel.voltageV,
      phases: _i(f, "phases") ?? panel.phases,
      sourceType: _s(f, "source_type")!,
      transformerKva: _d(f, "transformer_kva"),
      ukPct: _d(f, "uk_pct"),
      xrRatio: _d(f, "xr_ratio"),
      utilityFaultMva: _d(f, "utility_fault_mva"),
      utilityIkKa: _d(f, "utility_ik_ka"),
      voltageFactor: _d(f, "voltage_factor") ?? 1.05,
      cableChain: _chain(f),
    );
  }
  return designPanel(
    panel: panel,
    circuits: circuits,
    fault: fault,
    ikKa: _d(i, "ik_ka"),
  ).result;
}

CalcResult _earthFaultLoop(Map<String, dynamic> i) => calculateEarthFaultLoop(
      voltageV: _d(i, "voltage_v") ?? 400,
      phases: _i(i, "phases") ?? 3,
      earthingSystem: _s(i, "earthing_system") ?? "TN",
      sourceType: _s(i, "source_type") ?? "transformer",
      transformerKva: _d(i, "transformer_kva"),
      ukPct: _d(i, "uk_pct"),
      xrRatio: _d(i, "xr_ratio"),
      utilityFaultMva: _d(i, "utility_fault_mva"),
      utilityIkKa: _d(i, "utility_ik_ka"),
      cableChain: _chain(i),
      lengthM: _d(i, "length_m")!,
      sizeMm2: _d(i, "size_mm2")!,
      peSizeMm2: _d(i, "pe_size_mm2"),
      material: _s(i, "material") ?? "Cu",
      insulation: _s(i, "insulation") ?? "PVC",
      breakerInA: _d(i, "breaker_in_a")!,
      breakerCurve: _s(i, "breaker_curve") ?? "C",
      circuitType: _s(i, "circuit_type") ?? "final",
      rcdMa: _d(i, "rcd_ma"),
      earthElectrodeOhm: _d(i, "earth_electrode_ohm"),
      reactanceOhmPerKm: _d(i, "reactance_ohm_per_km") ?? 0.08,
    );

CalcResult _transformer(Map<String, dynamic> i) => calculateTransformerSizing(
      demandKva: _d(i, "demand_kva"),
      demandKw: _d(i, "demand_kw"),
      pf: _d(i, "pf") ?? 0.9,
      loadingTarget: _d(i, "loading_target") ?? 0.8,
      voltageV: _d(i, "voltage_v") ?? 400,
      futureGrowthPct: _d(i, "future_growth_pct") ?? 0,
      parallelUnits: _i(i, "parallel_units") ?? 1,
      ukPct: _d(i, "uk_pct"),
      loadFactor: _d(i, "load_factor") ?? 0.6,
      operatingHours: _d(i, "operating_hours") ?? 8760,
    );

CalcResult _generator(Map<String, dynamic> i) => calculateGeneratorSizing(
      runningKw: _d(i, "running_kw")!,
      runningPf: _d(i, "running_pf") ?? 0.8,
      largestMotorKw: _d(i, "largest_motor_kw") ?? 0,
      motorPf: _d(i, "motor_pf") ?? 0.85,
      motorEfficiency: _d(i, "motor_efficiency") ?? 0.9,
      startMethod: _s(i, "start_method") ?? "dol",
      loadingTarget: _d(i, "loading_target") ?? 0.85,
      stepAcceptance: _d(i, "step_acceptance") ?? gensetStepAcceptance,
      xdPu: _d(i, "xd_pu") ?? gensetXdPu,
      tankLitres: _d(i, "tank_litres"),
    );

CalcResult _ups(Map<String, dynamic> i) => calculateUpsSizing(
      loadKw: _d(i, "load_kw")!,
      loadPf: _d(i, "load_pf") ?? 0.9,
      autonomyMin: _d(i, "autonomy_min") ?? 10,
      batteryVoltageV: _d(i, "battery_voltage_v") ?? 192,
      inverterEfficiency: _d(i, "inverter_efficiency") ?? 0.92,
      dischargeFactor: _d(i, "discharge_factor") ?? 0.85,
      agingFactor: _d(i, "aging_factor") ?? 0.8,
      temperatureFactor: _d(i, "temperature_factor") ?? 1.0,
      maxLoading: _d(i, "max_loading") ?? 0.8,
    );

CalcResult _pf(Map<String, dynamic> i) => calculatePfCorrection(
      loadKw: _d(i, "load_kw")!,
      pfInitial: _d(i, "pf_initial")!,
      pfTarget: _d(i, "pf_target") ?? 0.95,
      voltageV: _d(i, "voltage_v") ?? 400,
      phases: _i(i, "phases") ?? 3,
      stepKvar: _d(i, "step_kvar"),
      shortCircuitKva: _d(i, "short_circuit_kva"),
      harmonicsPresent: i["harmonics_present"] == true,
    );

CalcResult _earthing(Map<String, dynamic> i) => calculateEarthing(
      soilResistivityOhmM: _d(i, "soil_resistivity_ohm_m")!,
      rodLengthM: _d(i, "rod_length_m")!,
      rodDiameterMm: _d(i, "rod_diameter_mm")!,
      rodCount: _i(i, "rod_count")!,
      rodSpacingM: _d(i, "rod_spacing_m"),
      targetOhm: _d(i, "target_ohm"),
      earthingSystem: _s(i, "earthing_system") ?? "TN",
      rcdMa: _d(i, "rcd_ma"),
      plateAreaM2: _d(i, "plate_area_m2"),
      gridAreaM2: _d(i, "grid_area_m2"),
      gridLengthM: _d(i, "grid_length_m"),
      gridDepthM: _d(i, "grid_depth_m") ?? 0.5,
    );

CalcResult _model3d(Map<String, dynamic> i) {
  final params = <String, double>{
    for (final e
        in ((i["params"] as Map<String, dynamic>?) ?? const {}).entries)
      e.key: (e.value as num).toDouble()
  };
  return model3dGeometryCalc(
    modelId: _s(i, "model_id")!,
    params: params,
    x: _d(i, "x") ?? 0,
    y: _d(i, "y") ?? 0,
    rotationDeg: _d(i, "rotation_deg") ?? 0,
    mountHeightM: _d(i, "mount_height_m"),
    includeMesh: i["include_mesh"] == true,
    points: i["points"] == null
        ? null
        : [
            for (final p in i["points"] as List<dynamic>)
              (((p as List<dynamic>)[0] as num).toDouble(),
                  (p[1] as num).toDouble())
          ],
  );
}

CalcResult _model3dCollisions(Map<String, dynamic> i) =>
    model3dCollisionsCalc(
        plan: FloorPlan.fromJson(
            Map<String, dynamic>.from(i["plan"] as Map)));

CalcResult _verification(Map<String, dynamic> i) =>
    verificationStatus(module: _s(i, "module"));

final Map<String, CalcResult Function(Map<String, dynamic>)> _adapters = {
  "voltage_drop": _voltageDrop,
  "size_cable": _sizeCable,
  "load_schedule": _loadSchedule,
  "lumen_method": _lumen,
  "fault_level": _fault,
  "panel_design": _panel,
  "earth_fault_loop": _earthFaultLoop,
  "transformer_sizing": _transformer,
  "generator_sizing": _generator,
  "ups_sizing": _ups,
  "pf_correction": _pf,
  "earthing": _earthing,
  "model3d_geometry": _model3d,
  "model3d_collisions": _model3dCollisions,
  "verification_status": _verification,
};

/// Python expected key -> Dart value key (identity unless listed).
const Map<String, Map<String, String>> _keyMap = {
  "voltage_drop": {
    "r_ohm_per_km": "r_ohm_km",
    "drop_v": "vd_v",
    "drop_pct": "vd_percent",
  },
  "size_cable": {
    "breaker_in_a": "in_a",
    "selected_size_mm2": "size_mm2",
    "voltage_drop_v": "vd_v",
    "voltage_drop_pct": "vd_percent",
    "sc_min_size_mm2": "sc_min_mm2",
  },
  "load_schedule": {
    "phase_l1_kva": "l1_kva",
    "phase_l2_kva": "l2_kva",
    "phase_l3_kva": "l3_kva",
    "imbalance_pct": "imbalance_percent",
    "suggested_breaker_a": "breaker_a",
    "suggested_transformer_kva": "transformer_kva",
  },
  "lumen_method": {
    "room_index_k": "k",
    "spacing_x_m": "spacing_l_m",
    "spacing_y_m": "spacing_w_m",
    "total_power_w": "total_w",
    "lpd_w_per_m2": "lpd_w_m2",
  },
  "panel_design": {
    "imbalance_pct": "imbalance_percent",
  },
};

/// Python key -> scale applied to the Dart value before comparison.
const Map<String, Map<String, double>> _scaleMap = {
  "load_schedule": {"connected_kw": 0.001}, // Dart connected_w
};

void main() {
  final file = File("../calculation_engine/reference_vectors.json");
  final doc = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final relTol =
      ((doc["tolerance"] as Map<String, dynamic>)["relative"] as num)
          .toDouble();
  final cases = (doc["cases"] as List<dynamic>)
      .cast<Map<String, dynamic>>()
      .where((c) => _adapters.containsKey(c["calculator"]))
      // Phase 15B2: all model3d vectors (CA-CT) run here now that
      // the Dart builders + collisions mirror have landed.
      .toList();

  group("Python-Dart parity vectors (${cases.length} core cases)", () {
    for (final c in cases) {
      test(c["id"] as String, () {
        final calc = c["calculator"] as String;
        final inputs = c["inputs"] as Map<String, dynamic>;
        final expectedError = c["expected_error"] as Map<String, dynamic>?;
        if (expectedError != null) {
          try {
            _adapters[calc]!(inputs);
            fail("${c["id"]}: expected CalcValidationException");
          } on CalcValidationException catch (e) {
            expect(e.field, expectedError["field"], reason: "${c["id"]} field");
            expect(e.messageKey, expectedError["code"],
                reason: "${c["id"]} code");
          }
          return;
        }
        final result = _adapters[calc]!(inputs);
        final expected = c["expected"] as Map<String, dynamic>;
        for (final entry in expected.entries) {
          final key = entry.key;
          final exp = entry.value;
          if (key == "ok") {
            expect(result.ok, exp, reason: "${c["id"]}: ok");
            continue;
          }
          if (key == "coordination_ok") {
            final v = result.values;
            final coord = v["ib_a"]! <= v["in_a"]! + 1e-9 &&
                v["in_a"]! <= v["iz_a"]! + 1e-9;
            expect(coord, exp, reason: "${c["id"]}: coordination_ok");
            continue;
          }
          final dartKey = _keyMap[calc]?[key] ?? key;
          if (exp == null) {
            // Python None <-> Dart 0 sentinel (or absent key).
            final dv = result.values[dartKey];
            expect(dv == null || dv == 0, isTrue,
                reason: "${c["id"]}: $key expected null, got $dv");
            continue;
          }
          if (exp is bool) {
            expect(result.values[dartKey], exp ? 1 : 0,
                reason: "${c["id"]}: $key");
            continue;
          }
          final scale = _scaleMap[calc]?[key] ?? 1.0;
          final rawKey = key == "connected_kw" ? "connected_w" : dartKey;
          final dv = result.values[rawKey];
          expect(dv, isNotNull, reason: "${c["id"]}: missing $rawKey");
          final expectedNum = (exp as num).toDouble();
          final tol = relTol * expectedNum.abs() + 1e-9;
          expect((dv! * scale - expectedNum).abs(), lessThanOrEqualTo(tol),
              reason: "${c["id"]}: $key dart=${dv * scale} py=$expectedNum");
        }
        final expectedWarnings = c["expected_warnings"] as List<dynamic>?;
        if (expectedWarnings != null) {
          final dartSet = result.warningKeys.toSet();
          final pySet = expectedWarnings.cast<String>().toSet();
          expect(dartSet, pySet,
              reason: "${c["id"]}: warnings dart=$dartSet py=$pySet");
        }
      });
    }
  });
}
