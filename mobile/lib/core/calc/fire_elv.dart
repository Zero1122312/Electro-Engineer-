/// Fire & ELV mirror (Phase 6) — Dart counterpart of
/// calculation_engine/fire_elv.py. Formulas and selection rules are
/// kept identical so the shared reference vectors (cases Y-AE in
/// calculation_engine/reference_vectors.json) reproduce in both
/// engines.
///
/// Covers point-detector layout (EN 54-14 guidance), addressable loop
/// design, fire-alarm battery sizing (EN 54-4 style), sounder
/// coverage, CCTV PoE/storage budgets, access-control power budgets
/// and structured-cabling / PoE channel checks. All tabulated values
/// are typical guidance — see docs/TABLE_VERIFICATION.md §2.20-2.25.
library;

import "dart:math";
import "calc_result.dart";
import "clause_links.dart";
import "constants.dart";

const double _eps = 1e-9;

// --- Typical data (flagged — docs/TABLE_VERIFICATION.md §2.20-2.25) ------

/// Point-detector guidance: type -> (max ceiling m, max area m2,
/// max spacing m) bands.
const Map<String, List<(double, double, double)>> detectorGuidance = {
  "smoke": [(6, 60, 7.5), (12, 80, 8.5)],
  "heat": [(6, 30, 5.0), (7.5, 40, 5.5)],
};
const double corridorMaxWidthM = 2.0;
const Map<String, double> corridorSpacingM = {"smoke": 15, "heat": 10};
const double minWallDistanceM = 0.5;
const double beamDepthRatio = 0.10;

const List<double> fireBatteryAh = [7, 12, 17, 24, 38, 65, 100, 150, 200];
const double batteryBlockV = 12;
const int maxBatteryStrings = 4;

const double sounderMinDba = 65;
const double sounderSleepingDba = 75;
const double sounderAboveAmbientDb = 5;
const double vadAmbientDba = 85;
const double sounderMaxDba = 120;

/// IEEE 802.3 PoE class -> PSE watts.
const Map<int, double> poeClassPseW = {
  0: 15.4, 1: 4.0, 2: 7.0, 3: 15.4, 4: 30.0,
  5: 45.0, 6: 60.0, 7: 75.0, 8: 90.0,
};
const Map<String, int> poeClassAliases = {
  "af": 3, "at": 4, "bt3": 6, "bt4": 8,
};

/// PoE standard -> (PSE max W, PD max W, PD min V, powered pairs).
const Map<String, (double, double, double, int)> poeStandards = {
  "af": (15.4, 12.95, 37.0, 2),
  "at": (30.0, 25.5, 42.5, 2),
  "bt3": (60.0, 51.0, 42.5, 4),
  "bt4": (90.0, 71.3, 41.1, 4),
};

/// Conductor DC resistance at 20 C (ohm per 100 m, per conductor).
const Map<String, double> categoryROhmPer100m = {
  "cat5e": 9.4, "cat6": 9.4, "cat6a": 8.2,
};

const Map<String, double> lockDefaultsMa = {"maglock": 500, "strike": 300};
const Map<String, double> lockDutyDefaultsPct = {"maglock": 100, "strike": 10};
const List<double> psuStandardA = [2, 3, 5, 7, 10, 15, 20, 25, 30];
const List<double> upsStandardVa = [
  500, 750, 1000, 1500, 2000, 3000, 5000, 6000, 10000
];

const List<double> loopCableTypicalMm2 = [1.0, 1.5, 2.5, 4.0, 6.0];

double? _smallestAtLeast(List<double> series, double value) {
  for (final v in series) {
    if (v >= value - _eps) return v;
  }
  return null;
}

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

void _requireRange(String field, double v, double lo, double hi,
    {bool loInclusive = true}) {
  final below = loInclusive ? v < lo : v <= lo;
  if (below || v > hi) {
    throw CalcValidationException(
        field, "err_range", "Value must be in range ($lo, $hi]");
  }
}

/// Battery selection shared by fire/access calculators:
/// (blockAh, blocksPerString, strings, selectedTotalAh); blockAh null
/// when more than [maxBatteryStrings] strings would be needed.
(double?, int, int, double) _selectBattery(double requiredAh, double voltageV) {
  final blocksPerString = (voltageV / batteryBlockV).round();
  var strings = (requiredAh / fireBatteryAh.last).ceil();
  if (strings < 1) strings = 1;
  if (strings > maxBatteryStrings) {
    return (null, blocksPerString, strings, 0);
  }
  final blockAh = _smallestAtLeast(fireBatteryAh, requiredAh / strings)!;
  return (blockAh, blocksPerString, strings, blockAh * strings);
}

void _requireBatteryVoltage(String field, double voltageV) {
  _requirePositive(field, voltageV);
  final blocks = voltageV / batteryBlockV;
  if ((blocks - blocks.round()).abs() > 1e-6 || blocks < 1) {
    throw CalcValidationException(
        field, "err_range", "Voltage must be a multiple of 12 V");
  }
}

// ---------------------------------------------------------------------------
// Detector layout
// ---------------------------------------------------------------------------

/// Visualisation payload for the detector plan (positions in metres,
/// origin bottom-left, x along length).
class DetectorLayoutOutcome {
  final CalcResult result;
  final List<(double, double)> positions;
  final double lengthM;
  final double widthM;

  /// Worst ceiling-point distance to a detector (coverage circle
  /// radius drawn on the plan).
  final double coverageRadiusM;

  const DetectorLayoutOutcome({
    required this.result,
    required this.positions,
    required this.lengthM,
    required this.widthM,
    required this.coverageRadiusM,
  });

  factory DetectorLayoutOutcome.fromResult(CalcResult result) {
    final d = result.details;
    final raw = d["positions"] as List? ?? const [];
    return DetectorLayoutOutcome(
      result: result,
      positions: [
        for (final p in raw)
          (((p as List)[0] as num).toDouble(), (p[1] as num).toDouble())
      ],
      lengthM: (d["length_m"] as num?)?.toDouble() ?? 0,
      widthM: (d["width_m"] as num?)?.toDouble() ?? 0,
      coverageRadiusM:
          (d["coverage_radius_m"] as num?)?.toDouble() ?? 0,
    );
  }
}

CalcResult calculateDetectorLayout({
  required double lengthM,
  required double widthM,
  required double ceilingHeightM,
  String detectorType = "smoke",
  String spaceKind = "room",
  double beamDepthM = 0,
  int? beamBays,
  double? maxAreaPerDetectorM2,
  double? maxSpacingM,
  double? wallDistanceMaxM,
  int maxDetectors = 400,
}) {
  _requirePositive("length_m", lengthM);
  _requirePositive("width_m", widthM);
  _requirePositive("ceiling_height_m", ceilingHeightM);
  final dtype = detectorType.trim().toLowerCase();
  if (!detectorGuidance.containsKey(dtype)) {
    throw const CalcValidationException(
        "detector_type", "err_choice", "Detector type must be smoke or heat");
  }
  final kind = spaceKind.trim().toLowerCase();
  if (kind != "room" && kind != "corridor") {
    throw const CalcValidationException(
        "space_kind", "err_choice", "Space kind must be room or corridor");
  }
  _requireNonNegative("beam_depth_m", beamDepthM);
  if (beamBays != null && beamBays < 1) {
    throw CalcValidationException(
        "beam_bays", "err_range", "Beam bays must be >= 1");
  }
  if (maxDetectors < 1) {
    throw CalcValidationException(
        "max_detectors", "err_range", "Max detectors must be >= 1");
  }

  final bands = detectorGuidance[dtype]!;
  var areaGuidance = bands.last.$2;
  var spacingGuidance = bands.last.$3;
  var heightOk = false;
  for (final (maxH, a, s) in bands) {
    if (ceilingHeightM <= maxH + _eps) {
      areaGuidance = a;
      spacingGuidance = s;
      heightOk = true;
      break;
    }
  }
  final areaLimit = maxAreaPerDetectorM2 ?? areaGuidance;
  if (maxAreaPerDetectorM2 != null) {
    _requirePositive("max_area_per_detector_m2", maxAreaPerDetectorM2);
  }
  var spacingLimit = maxSpacingM ?? spacingGuidance;
  if (maxSpacingM != null) _requirePositive("max_spacing_m", maxSpacingM);
  var wallLimit = spacingLimit / 2;
  if (wallDistanceMaxM != null) {
    _requirePositive("wall_distance_max_m", wallDistanceMaxM);
    wallLimit = wallDistanceMaxM;
    spacingLimit = min(spacingLimit, 2 * wallLimit);
  }

  final area = lengthM * widthM;
  final warnings = <String>["warn_fire_guidance"];
  final steps = <String>[
    "Room ${lengthM.toStringAsFixed(1)} x ${widthM.toStringAsFixed(1)} m = ${area.toStringAsFixed(1)} m2, ceiling ${ceilingHeightM.toStringAsFixed(1)} m, $dtype ($kind)",
    "Guidance: max area ${areaLimit.toStringAsFixed(0)} m2/detector, max spacing ${spacingLimit.toStringAsFixed(1)} m, max wall distance ${wallLimit.toStringAsFixed(2)} m",
  ];
  if (!heightOk) {
    warnings.add("warn_detector_height");
  }
  final deepBeams = beamDepthM > beamDepthRatio * ceilingHeightM + _eps;
  if (beamDepthM > 0 && deepBeams) {
    warnings.add("warn_detector_beams");
  } else if (beamDepthM > 0) {
    steps.add(
        "Beam depth ${beamDepthM.toStringAsFixed(2)} m within 10% of ceiling height — no bay constraint");
  }

  var rows = 1, cols = 1, iterations = 0;
  var spacingX = lengthM, spacingY = widthM;
  var maxPoint = 0.0;
  var spacingOk = true, wallOk = true, corridorApplied = false;
  final positions = <(double, double)>[];

  if (kind == "corridor" && min(lengthM, widthM) <= corridorMaxWidthM + _eps) {
    corridorApplied = true;
    final along = max(lengthM, widthM);
    final across = min(lengthM, widthM);
    final corridorSpacing = corridorSpacingM[dtype]!;
    var n = max(1, (along / corridorSpacing).ceil());
    while (area / n > areaLimit + _eps && n < maxDetectors) {
      n++;
    }
    final spacingAlong = along / n;
    if (lengthM >= widthM) {
      cols = n;
      rows = 1;
      spacingX = spacingAlong;
      spacingY = widthM;
      for (var i = 0; i < n; i++) {
        positions.add(((i + 0.5) * spacingAlong, widthM / 2));
      }
    } else {
      cols = 1;
      rows = n;
      spacingX = lengthM;
      spacingY = spacingAlong;
      for (var i = 0; i < n; i++) {
        positions.add((lengthM / 2, (i + 0.5) * spacingAlong));
      }
    }
    spacingOk = spacingAlong <= corridorSpacing + _eps;
    wallOk = spacingAlong / 2 <= corridorSpacing / 2 + _eps &&
        across / 2 <= wallLimit + _eps;
    maxPoint = 0.5 * sqrt(spacingAlong * spacingAlong + across * across);
    steps.add(
        "Corridor width ${across.toStringAsFixed(1)} m: single row at <= ${corridorSpacing.toStringAsFixed(0)} m spacing -> $n detector(s), spacing ${spacingAlong.toStringAsFixed(2)} m");
  } else {
    if (kind == "corridor") warnings.add("warn_detector_corridor_wide");
    final minCols = (deepBeams && beamBays != null) ? beamBays : 1;
    final nArea = max(1, (area / areaLimit).ceil());
    cols = max(minCols, sqrt(nArea * lengthM / widthM).ceil());
    rows = max(1, (nArea / cols).ceil());
    while (rows * cols > maxDetectors) {
      if (cols >= rows && cols > minCols) {
        cols--;
      } else if (rows > 1) {
        rows--;
      } else {
        break;
      }
    }
    while (true) {
      spacingX = lengthM / cols;
      spacingY = widthM / rows;
      final areaPer = area / (rows * cols);
      final passed = spacingX <= spacingLimit + _eps &&
          spacingY <= spacingLimit + _eps &&
          areaPer <= areaLimit + _eps &&
          cols >= minCols;
      if (passed || iterations >= 100) break;
      iterations++;
      if (spacingX / spacingLimit >= spacingY / spacingLimit) {
        if (rows * (cols + 1) <= maxDetectors) {
          cols++;
        } else if ((rows + 1) * cols <= maxDetectors) {
          rows++;
        } else {
          break;
        }
      } else {
        if ((rows + 1) * cols <= maxDetectors) {
          rows++;
        } else if (rows * (cols + 1) <= maxDetectors) {
          cols++;
        } else {
          break;
        }
      }
    }
    spacingX = lengthM / cols;
    spacingY = widthM / rows;
    spacingOk = spacingX <= spacingLimit + _eps &&
        spacingY <= spacingLimit + _eps;
    wallOk = spacingX / 2 <= wallLimit + _eps &&
        spacingY / 2 <= wallLimit + _eps;
    maxPoint = 0.5 * sqrt(spacingX * spacingX + spacingY * spacingY);
    for (var j = 0; j < rows; j++) {
      for (var i = 0; i < cols; i++) {
        positions.add(((i + 0.5) * spacingX, (j + 0.5) * spacingY));
      }
    }
    steps.add(
        "Area estimate: ${area.toStringAsFixed(1)} / ${areaLimit.toStringAsFixed(0)} = $nArea detector(s) minimum -> grid $rows row(s) x $cols column(s) ($iterations adjustment(s))");
  }

  final nDetectors = rows * cols;
  final areaPer = area / nDetectors;
  final wallX = spacingX / 2;
  final wallY = spacingY / 2;
  final coverageOk =
      areaPer <= areaLimit + _eps && spacingOk && wallOk;
  steps.add(
      "Layout: $nDetectors detector(s), spacing ${spacingX.toStringAsFixed(2)} x ${spacingY.toStringAsFixed(2)} m, area/detector ${areaPer.toStringAsFixed(1)} m2, wall distances ${wallX.toStringAsFixed(2)} / ${wallY.toStringAsFixed(2)} m, farthest point ${maxPoint.toStringAsFixed(2)} m");
  if (!coverageOk) warnings.add("warn_detector_coverage");
  if (wallX < minWallDistanceM - _eps || wallY < minWallDistanceM - _eps) {
    warnings.add("warn_detector_wall_close");
  }

  return CalcResult(
    calculator: "detector_layout",
    inputs: {
      "Room": "${lengthM.toStringAsFixed(1)} x ${widthM.toStringAsFixed(1)} m",
      "Ceiling": "${ceilingHeightM.toStringAsFixed(1)} m",
      "Detector": dtype,
      "Space": kind,
    },
    values: {
      "area_m2": area,
      "max_area_per_detector_m2": areaLimit,
      "max_spacing_m": spacingLimit,
      "wall_distance_max_m": wallLimit,
      "rows": rows.toDouble(),
      "cols": cols.toDouble(),
      "n_detectors": nDetectors.toDouble(),
      "spacing_x_m": spacingX,
      "spacing_y_m": spacingY,
      "area_per_detector_m2": areaPer,
      "wall_distance_x_m": wallX,
      "wall_distance_y_m": wallY,
      "max_point_distance_m": maxPoint,
      "coverage_ok": coverageOk ? 1 : 0,
      "height_ok": heightOk ? 1 : 0,
      "corridor_applied": corridorApplied ? 1 : 0,
      "iterations": iterations.toDouble(),
    },
    steps: steps,
    assumptions: const [
      "EN 54-14 style guidance bands: smoke 60 m2/7.5 m to 6 m ceiling, 80 m2/8.5 m to 12 m; heat 30 m2/5.0 m to 6 m, 40 m2/5.5 m to 7.5 m; wall limit = half spacing.",
      "Detectors centred in equal cells; keep sensing element 25-600 mm below ceiling and >= 0.5 m from walls/diffusers — final positions need a site survey.",
      "Corridor spacing (15 m smoke / 10 m heat) only for corridors up to 2 m wide.",
      "Detection spacing only — zoning, cause-and-effect and sounder coverage are separate steps.",
    ],
    warningKeys: warnings,
    references: const [
      "EN 54-14 (planning and design guidelines)",
      "Egyptian Code for Fire Protection of Buildings (verify adopted edition)",
    ],
    clauseRefs: clauseRefsFor("detector_layout"),
    ok: coverageOk && heightOk,
    details: {
      "positions": [
        for (final p in positions) [p.$1, p.$2]
      ],
      "length_m": lengthM,
      "width_m": widthM,
      "coverage_radius_m": maxPoint,
    },
  );
}

// ---------------------------------------------------------------------------
// Addressable loop design
// ---------------------------------------------------------------------------

CalcResult calculateFireLoop({
  int detectors = 0,
  int callPoints = 0,
  int sounders = 0,
  int ioModules = 0,
  int devicesPerLoop = 126,
  int isolatorEvery = 32,
  required double loopLengthM,
  double cableSizeMm2 = 1.5,
  double conductorTempC = 20,
  double supplyVoltageV = 24,
  double minDeviceVoltageV = 17,
  double quiescentMaPerDevice = 0.5,
  double detectorAlarmMa = 15,
  double sounderAlarmMa = 20,
  int alarmDetectors = 1,
  double loopMaxCurrentMa = 500,
}) {
  for (final (field, v) in [
    ("detectors", detectors),
    ("call_points", callPoints),
    ("sounders", sounders),
    ("io_modules", ioModules),
  ]) {
    if (v < 0) {
      throw CalcValidationException(field, "err_range", "Count must be >= 0");
    }
  }
  final total = detectors + callPoints + sounders + ioModules;
  if (total < 1) {
    throw CalcValidationException(
        "detectors", "err_required", "At least one loop device is required");
  }
  if (devicesPerLoop < 1) {
    throw CalcValidationException(
        "devices_per_loop", "err_range", "Devices per loop must be >= 1");
  }
  if (isolatorEvery < 1) {
    throw CalcValidationException(
        "isolator_every", "err_range", "Isolator interval must be >= 1");
  }
  _requirePositive("loop_length_m", loopLengthM);
  _requirePositive("cable_size_mm2", cableSizeMm2);
  _requireRange("conductor_temp_c", conductorTempC, -10, 70);
  _requirePositive("supply_voltage_v", supplyVoltageV);
  _requirePositive("min_device_voltage_v", minDeviceVoltageV);
  if (minDeviceVoltageV >= supplyVoltageV) {
    throw CalcValidationException("min_device_voltage_v", "err_range",
        "Minimum device voltage must be below the supply voltage");
  }
  _requireNonNegative("quiescent_ma_per_device", quiescentMaPerDevice);
  _requireNonNegative("detector_alarm_ma", detectorAlarmMa);
  _requireNonNegative("sounder_alarm_ma", sounderAlarmMa);
  if (alarmDetectors < 0) {
    throw CalcValidationException(
        "alarm_detectors", "err_range", "Alarm detectors must be >= 0");
  }
  _requirePositive("loop_max_current_ma", loopMaxCurrentMa);

  final loops = (total / devicesPerLoop).ceil();
  final devicesOnLoop = (total / loops).ceil();
  final soundersOnLoop = sounders > 0 ? (sounders / loops).ceil() : 0;
  final isolatorsPerLoop = (devicesOnLoop / isolatorEvery).ceil();
  final isolatorsTotal = isolatorsPerLoop * loops;

  final quiescentMa = devicesOnLoop * quiescentMaPerDevice;
  final alarmMa = quiescentMa +
      min(alarmDetectors, detectors) * detectorAlarmMa +
      soundersOnLoop * sounderAlarmMa;
  final rho = resistivity20("Cu") * (1 + alphaFor("Cu") * (conductorTempC - 20));
  final rLoop = 2 * rho * loopLengthM / cableSizeMm2;
  final vdBreak = alarmMa / 1000 * rLoop;
  final vdNormal = vdBreak / 4;
  final endBreak = supplyVoltageV - vdBreak;
  final endNormal = supplyVoltageV - vdNormal;
  final voltageOk = endBreak >= minDeviceVoltageV - _eps;
  final currentOk = alarmMa <= loopMaxCurrentMa + _eps;

  double? recommendedSize;
  if (!voltageOk) {
    final requiredSize =
        2 * rho * loopLengthM * (alarmMa / 1000) / (supplyVoltageV - minDeviceVoltageV);
    recommendedSize = _smallestAtLeast(loopCableTypicalMm2, requiredSize);
  }

  final warnings = <String>["warn_fire_guidance"];
  if (!voltageOk) warnings.add("warn_loop_voltage");
  if (!currentOk) warnings.add("warn_loop_current");
  if (devicesOnLoop > 0.9 * devicesPerLoop) warnings.add("warn_loop_spare");
  if (loopLengthM > 1000) warnings.add("warn_loop_length");
  if (!loopCableTypicalMm2.contains(cableSizeMm2)) {
    warnings.add("warn_loop_cable_size");
  }

  final values = <String, double>{
    "total_devices": total.toDouble(),
    "loops_required": loops.toDouble(),
    "devices_per_loop_used": devicesOnLoop.toDouble(),
    "sounders_per_loop": soundersOnLoop.toDouble(),
    "isolators_per_loop": isolatorsPerLoop.toDouble(),
    "isolators_total": isolatorsTotal.toDouble(),
    "quiescent_current_ma": quiescentMa,
    "alarm_current_ma": alarmMa,
    "loop_resistance_ohm": rLoop,
    "voltage_drop_break_v": vdBreak,
    "voltage_drop_normal_v": vdNormal,
    "end_voltage_break_v": endBreak,
    "end_voltage_normal_v": endNormal,
    "voltage_ok": voltageOk ? 1 : 0,
    "current_ok": currentOk ? 1 : 0,
  };
  if (recommendedSize != null) {
    values["recommended_cable_mm2"] = recommendedSize;
  }

  return CalcResult(
    calculator: "fire_loop",
    inputs: {
      "Devices": "$total (det $detectors, cp $callPoints, snd $sounders, io $ioModules)",
      "Loop length": "${loopLengthM.toStringAsFixed(0)} m",
      "Cable": "${cableSizeMm2.toStringAsFixed(1)} mm2 Cu",
      "Supply": "${supplyVoltageV.toStringAsFixed(0)} V",
    },
    values: values,
    steps: [
      "Devices: $detectors detectors + $callPoints call points + $sounders sounders + $ioModules I/O modules = $total",
      "Loops = ceil($total / $devicesPerLoop) = $loops; busiest loop $devicesOnLoop devices; isolators $isolatorsPerLoop per loop ($isolatorsTotal total)",
      "Loop currents: quiescent ${quiescentMa.toStringAsFixed(1)} mA; alarm ${alarmMa.toStringAsFixed(1)} mA",
      "Loop resistance = 2 x ${rho.toStringAsFixed(4)} x ${loopLengthM.toStringAsFixed(0)} / ${cableSizeMm2.toStringAsFixed(1)} = ${rLoop.toStringAsFixed(2)} ohm",
      "Voltage drop (break case) = ${vdBreak.toStringAsFixed(2)} V -> end voltage ${endBreak.toStringAsFixed(2)} V (min ${minDeviceVoltageV.toStringAsFixed(0)} V); intact loop ${endNormal.toStringAsFixed(2)} V",
    ],
    assumptions: const [
      "Typical device currents (quiescent 0.5 mA, detector alarm 15 mA, sounder 20 mA) and 126-device capacity are manufacturer-dependent — use the panel loop calculator for final design.",
      "Voltage drop checked with alarm current lumped at the far end through the full loop resistance (single-break case); intact-loop midpoint drop is one quarter of that.",
      "Isolators counted per devices-per-isolator guidance; zone-boundary isolators may add to the count.",
      "Loop cable must be fire-resistant per the governing fire code.",
    ],
    warningKeys: warnings,
    references: const [
      "EN 54-14 (planning and design guidelines)",
      "EN 54-17 (short-circuit isolators)",
      "Egyptian Code for Fire Protection of Buildings (verify adopted edition)",
    ],
    clauseRefs: clauseRefsFor("fire_loop"),
    ok: voltageOk && currentOk,
  );
}

// ---------------------------------------------------------------------------
// Fire-alarm battery
// ---------------------------------------------------------------------------

CalcResult calculateFireBattery({
  required double quiescentCurrentMa,
  required double alarmCurrentMa,
  double standbyHours = 24,
  double alarmMinutes = 30,
  double agingFactor = 1.25,
  double batteryVoltageV = 24,
  double? chargerCurrentA,
}) {
  _requirePositive("quiescent_current_ma", quiescentCurrentMa);
  _requirePositive("alarm_current_ma", alarmCurrentMa);
  if (alarmCurrentMa < quiescentCurrentMa - _eps) {
    throw CalcValidationException("alarm_current_ma", "err_range",
        "Alarm current cannot be below the quiescent current");
  }
  _requirePositive("standby_hours", standbyHours);
  _requirePositive("alarm_minutes", alarmMinutes);
  _requireRange("aging_factor", agingFactor, 1, 2);
  _requireBatteryVoltage("battery_voltage_v", batteryVoltageV);
  if (chargerCurrentA != null) {
    _requirePositive("charger_current_a", chargerCurrentA);
  }

  final iq = quiescentCurrentMa / 1000;
  final ia = alarmCurrentMa / 1000;
  final alarmH = alarmMinutes / 60;
  final standbyAh = iq * standbyHours;
  final alarmAh = ia * alarmH;
  final requiredAh = (standbyAh + alarmAh) * agingFactor;
  final (blockAh, blocksPerString, strings, selectedAh) =
      _selectBattery(requiredAh, batteryVoltageV);

  final warnings = <String>["warn_fire_guidance"];
  var ok = blockAh != null;
  double? achievedH, chargerRequired;
  bool? chargerOk;
  final steps = <String>[
    "Standby: ${iq.toStringAsFixed(3)} A x ${standbyHours.toStringAsFixed(0)} h = ${standbyAh.toStringAsFixed(2)} Ah; alarm: ${ia.toStringAsFixed(3)} A x ${alarmMinutes.toStringAsFixed(0)} min = ${alarmAh.toStringAsFixed(2)} Ah",
    "Required = (${standbyAh.toStringAsFixed(2)} + ${alarmAh.toStringAsFixed(2)}) x $agingFactor = ${requiredAh.toStringAsFixed(2)} Ah",
  ];
  if (blockAh == null) {
    warnings.add("warn_battery_strings");
    steps.add("No practical standard battery selection");
  } else {
    achievedH = (selectedAh / agingFactor - alarmAh) / iq;
    chargerRequired = iq + 0.8 * selectedAh / 24;
    steps.add(
        "Selected: $blocksPerString x 12 V blocks of ${blockAh.toStringAsFixed(0)} Ah = ${selectedAh.toStringAsFixed(0)} Ah -> achieved standby ${achievedH.toStringAsFixed(1)} h");
    steps.add(
        "Charger: quiescent ${iq.toStringAsFixed(3)} A + recharge 80% in 24 h = ${chargerRequired.toStringAsFixed(2)} A minimum");
  }
  if (chargerCurrentA != null && chargerRequired != null) {
    chargerOk = chargerCurrentA >= chargerRequired - _eps;
    if (!chargerOk) {
      ok = false;
      warnings.add("warn_charger");
    }
  }
  if (standbyHours < 24) warnings.add("warn_standby_short");

  final values = <String, double>{
    "standby_ah": standbyAh,
    "alarm_ah": alarmAh,
    "required_ah": requiredAh,
    "selected_ah": selectedAh,
    "blocks_per_string": blocksPerString.toDouble(),
    "strings": strings.toDouble(),
  };
  if (blockAh != null) {
    values["block_ah"] = blockAh;
    values["total_blocks"] = (blocksPerString * strings).toDouble();
    values["achieved_standby_h"] = achievedH!;
    values["charger_required_a"] = chargerRequired!;
  }
  if (chargerOk != null) values["charger_ok"] = chargerOk ? 1 : 0;

  return CalcResult(
    calculator: "fire_battery",
    inputs: {
      "Quiescent": "${quiescentCurrentMa.toStringAsFixed(0)} mA",
      "Alarm": "${alarmCurrentMa.toStringAsFixed(0)} mA",
      "Standby": "${standbyHours.toStringAsFixed(0)} h + ${alarmMinutes.toStringAsFixed(0)} min alarm",
      "Battery": "${batteryVoltageV.toStringAsFixed(0)} V",
    },
    values: values,
    steps: steps,
    assumptions: const [
      "EN 54-4 style: 24 h standby + 30 min alarm x 1.25 aging (reciprocal of the Phase 5 UPS aging factor 0.8). Confirm durations against the governing fire code.",
      "Quiescent current includes panel, loops, standby sounders and interfaces; alarm current adds devices in alarm and all sounders.",
      "12 V SLA typical block sizes; temperature/discharge derating per manufacturer data.",
    ],
    warningKeys: warnings,
    references: const [
      "EN 54-4 (power supply equipment)",
      "EN 54-14 (planning and design guidelines)",
      "Egyptian Code for Fire Protection of Buildings (verify adopted edition)",
    ],
    clauseRefs: clauseRefsFor("fire_battery"),
    ok: ok,
  );
}

// ---------------------------------------------------------------------------
// Sounder coverage
// ---------------------------------------------------------------------------

CalcResult calculateSounderCoverage({
  required double areaM2,
  double ambientNoiseDba = 55,
  bool sleepingArea = false,
  double sounderOutputDba = 100,
  double roomLossDb = 6,
  int enclosedRooms = 0,
  double? requiredDba,
  int maxSounders = 500,
}) {
  _requirePositive("area_m2", areaM2);
  _requireRange("ambient_noise_dba", ambientNoiseDba, 0, 140);
  _requirePositive("sounder_output_dba", sounderOutputDba);
  _requireNonNegative("room_loss_db", roomLossDb);
  if (enclosedRooms < 0) {
    throw CalcValidationException(
        "enclosed_rooms", "err_range", "Enclosed rooms must be >= 0");
  }
  if (maxSounders < 1) {
    throw CalcValidationException(
        "max_sounders", "err_range", "Max sounders must be >= 1");
  }
  final double required;
  if (requiredDba != null) {
    _requirePositive("required_dba", requiredDba);
    required = requiredDba;
  } else {
    final base = sleepingArea ? sounderSleepingDba : sounderMinDba;
    required = max(base, ambientNoiseDba + sounderAboveAmbientDb);
  }

  final radius = pow(10, (sounderOutputDba - roomLossDb - required) / 20).toDouble();
  final spacingMax = radius * sqrt(2);
  final areaPer = spacingMax * spacingMax;

  double minSpl(int count) {
    final spacing = sqrt(areaM2 / count);
    final worstD = spacing / sqrt(2);
    return sounderOutputDba - roomLossDb - 20 * log(max(worstD, 1.0)) / ln10;
  }

  var count = max(1, max(enclosedRooms, (areaM2 / areaPer).ceil()));
  while (count <= maxSounders && minSpl(count) < required - _eps) {
    count++;
  }
  final converged = count <= maxSounders && minSpl(count) >= required - _eps;
  if (!converged) count = maxSounders;
  final spacing = sqrt(areaM2 / count);
  final splMin = minSpl(count);
  final beacons = ambientNoiseDba >= vadAmbientDba;

  final warnings = <String>["warn_fire_guidance"];
  var ok = converged;
  if (!converged) warnings.add("warn_sounder_count");
  if (radius < 1.0) {
    ok = false;
    warnings.add("warn_sounder_output");
  }
  if (sounderOutputDba > sounderMaxDba) warnings.add("warn_sounder_max");
  if (beacons) warnings.add("warn_sounder_vad");
  if (sleepingArea) warnings.add("warn_sounder_sleeping");

  return CalcResult(
    calculator: "sounder_coverage",
    inputs: {
      "Area": "${areaM2.toStringAsFixed(0)} m2",
      "Ambient": "${ambientNoiseDba.toStringAsFixed(0)} dB(A)",
      "Sounder": "${sounderOutputDba.toStringAsFixed(0)} dB(A) @1m",
      "Sleeping": sleepingArea ? "yes" : "no",
    },
    values: {
      "required_dba": required,
      "coverage_radius_m": radius,
      "max_spacing_m": spacingMax,
      "area_per_sounder_m2": areaPer,
      "sounder_count": count.toDouble(),
      "spacing_m": spacing,
      "min_spl_dba": splMin,
      "beacons_recommended": beacons ? 1 : 0,
    },
    steps: [
      "Required level = max(${sleepingArea ? 75 : 65} dB(A), ${ambientNoiseDba.toStringAsFixed(0)} + 5) = ${required.toStringAsFixed(0)} dB(A)",
      "Coverage radius = 10^((${sounderOutputDba.toStringAsFixed(0)} - ${roomLossDb.toStringAsFixed(0)} - ${required.toStringAsFixed(0)}) / 20) = ${radius.toStringAsFixed(2)} m -> spacing <= ${spacingMax.toStringAsFixed(2)} m, ${areaPer.toStringAsFixed(1)} m2 per sounder",
      "Sounders = $count -> spacing ${spacing.toStringAsFixed(2)} m, minimum level ${splMin.toStringAsFixed(1)} dB(A)",
    ],
    assumptions: const [
      "Criteria: 65 dB(A) minimum, >= 5 dB above ambient, 75 dB(A) at bedheads; VADs at >= 85 dB(A) ambient. Verify against licensed EN 54-14 / national guidance.",
      "Inverse-square falloff with a flat room-loss allowance; closed doors attenuate ~10-15 dB, so every enclosed room needs its own sounder.",
      "Sounder current feeds the loop/battery calculators; verify output/current at the chosen tone and volume.",
    ],
    warningKeys: warnings,
    references: const [
      "EN 54-3 (sounders)",
      "EN 54-23 (visual alarm devices)",
      "EN 54-14 (planning and design guidelines)",
    ],
    clauseRefs: clauseRefsFor("sounder_coverage"),
    ok: ok,
  );
}

// ---------------------------------------------------------------------------
// CCTV budget
// ---------------------------------------------------------------------------

/// One camera group for the CCTV budget.
class CameraGroup {
  final int count;
  final double? wattsEach;
  final Object? poeClass; // int 0-8 or "af"/"at"/"bt3"/"bt4"
  final double bitrateMbpsEach;
  final double recordHoursPerDay;
  final double motionPct;

  const CameraGroup({
    required this.count,
    this.wattsEach,
    this.poeClass,
    this.bitrateMbpsEach = 4,
    this.recordHoursPerDay = 24,
    this.motionPct = 100,
  });
}

double _poeClassPseW(String field, Object? value) {
  if (value is String) {
    final key = value.trim().toLowerCase();
    final alias = poeClassAliases[key];
    if (alias != null) return poeClassPseW[alias]!;
    final parsed = int.tryParse(key);
    if (parsed != null && poeClassPseW.containsKey(parsed)) {
      return poeClassPseW[parsed]!;
    }
  } else if (value is num && value == value.roundToDouble()) {
    final v = value.toInt();
    if (poeClassPseW.containsKey(v)) return poeClassPseW[v]!;
  }
  throw CalcValidationException(
      field, "err_choice", "PoE class must be 0-8 or af/at/bt3/bt4");
}

CalcResult calculateCctvBudget({
  required List<CameraGroup> cameras,
  double? switchPoeBudgetW,
  int? nvrChannels,
  double recordingDays = 30,
  double storageOverheadPct = 10,
  double? diskSizeTb,
  double nvrWatts = 50,
  double switchWatts = 30,
  double upsAutonomyMin = 30,
  double loadPf = 0.9,
  double upsMaxLoading = 0.8,
}) {
  if (cameras.isEmpty) {
    throw CalcValidationException(
        "cameras", "err_required", "At least one camera group is required");
  }
  if (switchPoeBudgetW != null) {
    _requirePositive("switch_poe_budget_w", switchPoeBudgetW);
  }
  if (nvrChannels != null && nvrChannels < 1) {
    throw CalcValidationException(
        "nvr_channels", "err_range", "NVR channels must be >= 1");
  }
  _requirePositive("recording_days", recordingDays);
  _requireRange("storage_overhead_pct", storageOverheadPct, 0, 100);
  if (diskSizeTb != null) _requirePositive("disk_size_tb", diskSizeTb);
  _requireNonNegative("nvr_watts", nvrWatts);
  _requireNonNegative("switch_watts", switchWatts);
  _requirePositive("ups_autonomy_min", upsAutonomyMin);
  _requireRange("load_pf", loadPf, 0, 1, loInclusive: false);
  _requireRange("ups_max_loading", upsMaxLoading, 0, 1, loInclusive: false);

  var totalCameras = 0;
  var poeTotalW = 0.0;
  var gbPerDay = 0.0;
  var lowBitrate = false;
  for (var i = 0; i < cameras.length; i++) {
    final g = cameras[i];
    final prefix = "cameras[$i]";
    if (g.count < 1) {
      throw CalcValidationException(
          "$prefix.count", "err_range", "Count must be >= 1");
    }
    final double watts;
    if (g.wattsEach != null) {
      _requirePositive("$prefix.watts_each", g.wattsEach!);
      watts = g.wattsEach!;
    } else if (g.poeClass != null) {
      watts = _poeClassPseW("$prefix.poe_class", g.poeClass);
    } else {
      throw CalcValidationException("$prefix.watts_each", "err_required",
          "Give watts_each or poe_class for each camera group");
    }
    _requireNonNegative("$prefix.bitrate_mbps_each", g.bitrateMbpsEach);
    _requireRange("$prefix.record_hours_per_day", g.recordHoursPerDay, 0, 24,
        loInclusive: false);
    _requireRange("$prefix.motion_pct", g.motionPct, 0, 100);
    totalCameras += g.count;
    poeTotalW += g.count * watts;
    gbPerDay += g.count *
        g.bitrateMbpsEach *
        3600 *
        g.recordHoursPerDay *
        g.motionPct /
        100 /
        8 /
        1000;
    if (g.bitrateMbpsEach > 0 && g.bitrateMbpsEach < 1.0) lowBitrate = true;
  }
  final storageTb = gbPerDay * recordingDays / 1000;
  final requiredTb = storageTb * (1 + storageOverheadPct / 100);
  final int? disks =
      diskSizeTb != null ? (requiredTb / diskSizeTb).ceil() : null;
  final utilization =
      switchPoeBudgetW != null ? poeTotalW / switchPoeBudgetW * 100 : null;
  final poeOk =
      switchPoeBudgetW != null ? poeTotalW <= switchPoeBudgetW + _eps : null;
  final recommendedBudget = poeTotalW * 1.25;
  final nvrOk = nvrChannels != null ? totalCameras <= nvrChannels : null;

  final totalLoadW = poeTotalW + nvrWatts + switchWatts;
  final upsRequiredVa = totalLoadW / loadPf / upsMaxLoading;
  final upsSelected = _smallestAtLeast(upsStandardVa, upsRequiredVa);
  final batteryWh = totalLoadW *
      (upsAutonomyMin / 60) /
      (0.92 * 0.85 * 0.8 * 1.0); // Phase 5 UPS factors

  final warnings = <String>["warn_fire_guidance"];
  var ok = true;
  if (poeOk == false) {
    ok = false;
    warnings.add("warn_poe_budget");
  } else if (utilization != null && utilization > 80) {
    warnings.add("warn_poe_spare");
  }
  if (nvrOk == false) {
    ok = false;
    warnings.add("warn_nvr_channels");
  }
  if (upsSelected == null) {
    ok = false;
    warnings.add("warn_ups_series");
  }
  if (lowBitrate) warnings.add("warn_bitrate_low");

  final values = <String, double>{
    "total_cameras": totalCameras.toDouble(),
    "poe_total_w": poeTotalW,
    "recommended_budget_w": recommendedBudget,
    "storage_gb_per_day": gbPerDay,
    "storage_tb": storageTb,
    "required_storage_tb": requiredTb,
    "total_load_w": totalLoadW,
    "ups_required_va": upsRequiredVa,
    "battery_wh": batteryWh,
  };
  if (utilization != null) values["poe_utilization_pct"] = utilization;
  if (poeOk != null) values["poe_ok"] = poeOk ? 1 : 0;
  if (nvrOk != null) values["nvr_channels_ok"] = nvrOk ? 1 : 0;
  if (disks != null) values["disks_required"] = disks.toDouble();
  if (upsSelected != null) values["ups_selected_va"] = upsSelected;

  return CalcResult(
    calculator: "cctv_budget",
    inputs: {
      "Cameras": "$totalCameras in ${cameras.length} group(s)",
      "Retention": "${recordingDays.toStringAsFixed(0)} days",
      "UPS autonomy": "${upsAutonomyMin.toStringAsFixed(0)} min",
    },
    values: values,
    steps: [
      "Cameras: $totalCameras; PoE demand = ${poeTotalW.toStringAsFixed(1)} W${switchPoeBudgetW != null ? " of ${switchPoeBudgetW.toStringAsFixed(0)} W budget (${utilization!.toStringAsFixed(1)}%)" : "; recommended budget >= ${recommendedBudget.toStringAsFixed(0)} W"}",
      "Storage: ${gbPerDay.toStringAsFixed(1)} GB/day x ${recordingDays.toStringAsFixed(0)} days = ${storageTb.toStringAsFixed(2)} TB; with ${storageOverheadPct.toStringAsFixed(0)}% overhead ${requiredTb.toStringAsFixed(2)} TB${disks != null ? " -> $disks disk(s)" : ""}",
      "Load: PoE ${poeTotalW.toStringAsFixed(1)} W + NVR ${nvrWatts.toStringAsFixed(0)} W + switch ${switchWatts.toStringAsFixed(0)} W = ${totalLoadW.toStringAsFixed(1)} W -> UPS ${upsRequiredVa.toStringAsFixed(0)} VA${upsSelected != null ? ", select ${upsSelected.toStringAsFixed(0)} VA" : ""}; battery ${batteryWh.toStringAsFixed(0)} Wh",
    ],
    assumptions: const [
      "PoE class powers are IEEE 802.3 PSE values (af 15.4 W, at 30 W, bt3 60 W, bt4 90 W); camera watts should include IR/heaters/PTZ maxima.",
      "Storage uses decimal TB and average bitrate with motion factor; confirm with the manufacturer's storage calculator. RAID is additional to the overhead allowance.",
      "UPS battery energy reuses Phase 5 factors (0.92/0.85/0.8); use the Phase 5 UPS calculator for block selection.",
    ],
    warningKeys: warnings,
    references: const [
      "IEEE 802.3 (PoE clauses 802.3af/at/bt)",
      "EN 62676 (video surveillance systems)",
      "ANSI/TIA-568 (structured cabling)",
    ],
    clauseRefs: clauseRefsFor("cctv_budget"),
    ok: ok,
  );
}

// ---------------------------------------------------------------------------
// Access control
// ---------------------------------------------------------------------------

CalcResult calculateAccessControl({
  required int doors,
  int readersPerDoor = 1,
  double readerCurrentMa = 100,
  String lockType = "maglock",
  double? lockCurrentMa,
  double? lockDutyPct,
  int doorsPerController = 2,
  double controllerCurrentMa = 300,
  double ancillaryCurrentMa = 0,
  double psuVoltageV = 12,
  double? psuCurrentA,
  double standbyHours = 4,
  double alarmMinutes = 30,
  double agingFactor = 1.25,
}) {
  if (doors < 1) {
    throw CalcValidationException(
        "doors", "err_range", "Doors must be >= 1");
  }
  if (readersPerDoor < 1 || readersPerDoor > 2) {
    throw CalcValidationException(
        "readers_per_door", "err_range", "Readers per door must be 1 or 2");
  }
  _requireNonNegative("reader_current_ma", readerCurrentMa);
  final ltype = lockType.trim().toLowerCase();
  if (!lockDefaultsMa.containsKey(ltype)) {
    throw const CalcValidationException(
        "lock_type", "err_choice", "Lock type must be maglock or strike");
  }
  final lockMa = lockCurrentMa ?? lockDefaultsMa[ltype]!;
  if (lockCurrentMa != null) _requirePositive("lock_current_ma", lockCurrentMa);
  final duty = lockDutyPct ?? lockDutyDefaultsPct[ltype]!;
  if (lockDutyPct != null) _requireRange("lock_duty_pct", lockDutyPct, 0, 100);
  if (doorsPerController < 1) {
    throw CalcValidationException("doors_per_controller", "err_range",
        "Doors per controller must be >= 1");
  }
  _requireNonNegative("controller_current_ma", controllerCurrentMa);
  _requireNonNegative("ancillary_current_ma", ancillaryCurrentMa);
  _requireBatteryVoltage("psu_voltage_v", psuVoltageV);
  if (psuCurrentA != null) _requirePositive("psu_current_a", psuCurrentA);
  _requirePositive("standby_hours", standbyHours);
  _requirePositive("alarm_minutes", alarmMinutes);
  _requireRange("aging_factor", agingFactor, 1, 2);

  final controllers = (doors / doorsPerController).ceil();
  final readers = doors * readersPerDoor;
  final locks = doors;
  final baseMa =
      controllers * controllerCurrentMa + readers * readerCurrentMa + ancillaryCurrentMa;
  final quiescentA = (baseMa + locks * lockMa * duty / 100) / 1000;
  final peakA = (baseMa + locks * lockMa) / 1000;

  final recommendedPsu = _smallestAtLeast(psuStandardA, peakA * 1.25);
  final psuLoading = psuCurrentA != null ? peakA / psuCurrentA * 100 : null;
  final psuOk = psuCurrentA != null ? peakA <= psuCurrentA + _eps : null;

  final alarmH = alarmMinutes / 60;
  final requiredAh = (quiescentA * standbyHours + peakA * alarmH) * agingFactor;
  final (blockAh, blocksPerString, strings, selectedAh) =
      _selectBattery(requiredAh, psuVoltageV);
  final achievedH = (blockAh != null && quiescentA > 0)
      ? (selectedAh / agingFactor - peakA * alarmH) / quiescentA
      : null;

  final warnings = <String>["warn_fire_guidance"];
  var ok = blockAh != null;
  if (psuOk == false) {
    ok = false;
    warnings.add("warn_psu_overload");
  } else if (psuLoading != null && psuLoading > 80) {
    warnings.add("warn_psu_margin");
  }
  if (blockAh == null) warnings.add("warn_battery_strings");
  warnings.add("warn_fire_release");

  final values = <String, double>{
    "controllers_required": controllers.toDouble(),
    "readers_total": readers.toDouble(),
    "locks_total": locks.toDouble(),
    "quiescent_current_a": quiescentA,
    "peak_current_a": peakA,
    "battery_ah_required": requiredAh,
    "battery_selected_ah": selectedAh,
  };
  if (recommendedPsu != null) values["recommended_psu_a"] = recommendedPsu;
  if (psuLoading != null) values["psu_loading_pct"] = psuLoading;
  if (psuOk != null) values["psu_ok"] = psuOk ? 1 : 0;
  if (blockAh != null) {
    values["block_ah"] = blockAh;
    values["total_blocks"] = (blocksPerString * strings).toDouble();
  }
  if (achievedH != null) values["achieved_standby_h"] = achievedH;

  return CalcResult(
    calculator: "access_control",
    inputs: {
      "Doors": "$doors",
      "Locks": "$ltype ${lockMa.toStringAsFixed(0)} mA",
      "PSU": "${psuVoltageV.toStringAsFixed(0)} V${psuCurrentA != null ? " / ${psuCurrentA.toStringAsFixed(0)} A" : ""}",
      "Standby": "${standbyHours.toStringAsFixed(0)} h",
    },
    values: values,
    steps: [
      "Doors $doors: controllers $controllers, readers $readers, $ltype locks $locks",
      "Standby current = ${quiescentA.toStringAsFixed(2)} A; peak (all locks energised) = ${peakA.toStringAsFixed(2)} A",
      psuCurrentA != null
          ? "PSU ${psuCurrentA.toStringAsFixed(0)} A loading = ${psuLoading!.toStringAsFixed(1)}%"
          : "Recommended PSU >= ${(peakA * 1.25).toStringAsFixed(2)} A${recommendedPsu != null ? " -> ${recommendedPsu.toStringAsFixed(0)} A" : ""}",
      "Battery = (${quiescentA.toStringAsFixed(2)} x ${standbyHours.toStringAsFixed(0)} h + ${peakA.toStringAsFixed(2)} x ${alarmMinutes.toStringAsFixed(0)} min) x $agingFactor = ${requiredAh.toStringAsFixed(2)} Ah${blockAh != null ? " -> ${selectedAh.toStringAsFixed(0)} Ah, achieved standby ${achievedH!.toStringAsFixed(1)} h" : ""}",
    ],
    assumptions: const [
      "Typical currents (reader 100 mA, maglock 500 mA continuous, strike 300 mA at 10% duty, controller 300 mA) — use selected hardware data incl. inrush and REX loads.",
      "Battery formula mirrors the fire basis (standby + alarm x 1.25 aging); standby duration from the project spec / EN 60839-11 grading.",
      "Cable voltage drop to remote locks is not modelled — verify the longest run with the voltage-drop calculator.",
    ],
    warningKeys: warnings,
    references: const [
      "EN 60839-11 (electronic access control systems)",
      "EN 54-4 (power supply equipment)",
      "Egyptian Code for Fire Protection of Buildings (escape-route locking)",
    ],
    clauseRefs: clauseRefsFor("access_control"),
    ok: ok,
  );
}

// ---------------------------------------------------------------------------
// Structured cabling & PoE
// ---------------------------------------------------------------------------

CalcResult calculateStructuredCabling({
  required double horizontalLengthM,
  double patchCordM = 10,
  String category = "cat6",
  String poeStandard = "at",
  double pseVoltageV = 48,
  required double pdPowerW,
  double conductorTempC = 20,
}) {
  _requirePositive("horizontal_length_m", horizontalLengthM);
  _requireNonNegative("patch_cord_m", patchCordM);
  final cat = category.trim().toLowerCase();
  if (!categoryROhmPer100m.containsKey(cat)) {
    throw const CalcValidationException(
        "category", "err_choice", "Category must be cat5e, cat6 or cat6a");
  }
  final std = poeStandard.trim().toLowerCase();
  if (!poeStandards.containsKey(std)) {
    throw const CalcValidationException(
        "poe_standard", "err_choice", "PoE standard must be af/at/bt3/bt4");
  }
  _requirePositive("pse_voltage_v", pseVoltageV);
  _requirePositive("pd_power_w", pdPowerW);
  _requireRange("conductor_temp_c", conductorTempC, -10, 70);
  final (pseMaxW, pdMaxW, pdMinV, pairs) = poeStandards[std]!;
  if (pseVoltageV <= pdMinV) {
    throw CalcValidationException("pse_voltage_v", "err_range",
        "PSE voltage must exceed the PD minimum voltage");
  }

  final channel = horizontalLengthM + patchCordM;
  final channelOk = horizontalLengthM <= 90 + _eps &&
      patchCordM <= 10 + _eps &&
      channel <= 100 + _eps;
  final r100 = categoryROhmPer100m[cat]!;
  final tempFactor = 1 + alphaFor("Cu") * (conductorTempC - 20);
  final rLoop = 2 * (r100 / 100) * channel * tempFactor;
  final rEff = rLoop / pairs;

  final disc = pseVoltageV * pseVoltageV - 4 * pdPowerW * rEff;
  double? pdVoltage, pdCurrent, cableLoss, psePower;
  if (disc >= 0) {
    pdVoltage = (pseVoltageV + sqrt(disc)) / 2;
    pdCurrent = pdPowerW / pdVoltage;
    cableLoss = pdCurrent * pdCurrent * rEff;
    psePower = pdPowerW + cableLoss;
  }
  final voltageLimitedW = pdMinV * (pseVoltageV - pdMinV) / rEff;
  final maxPdW = min(pdMaxW, voltageLimitedW);
  final voltageOk = pdVoltage != null &&
      pdVoltage >= pdMinV - _eps &&
      pdPowerW <= pdMaxW + _eps &&
      psePower != null &&
      psePower <= pseMaxW + _eps;

  final warnings = <String>["warn_fire_guidance"];
  if (horizontalLengthM > 90 + _eps) warnings.add("warn_channel_horizontal");
  if (patchCordM > 10 + _eps) warnings.add("warn_channel_patch");
  if (channel > 100 + _eps) warnings.add("warn_channel_total");
  if (pdVoltage != null && pdVoltage < pdMinV - _eps) {
    warnings.add("warn_pd_voltage");
  }
  if (pdPowerW > pdMaxW + _eps) warnings.add("warn_pd_power");
  if (pairs == 4 && channel > 60) warnings.add("warn_poe_bundle");

  final values = <String, double>{
    "channel_length_m": channel,
    "channel_ok": channelOk ? 1 : 0,
    "loop_resistance_ohm": rLoop,
    "effective_resistance_ohm": rEff,
    "voltage_limited_power_w": voltageLimitedW,
    "max_pd_power_w": maxPdW,
    "voltage_ok": voltageOk ? 1 : 0,
  };
  if (pdVoltage != null) {
    values["pd_voltage_v"] = pdVoltage;
    values["pd_current_a"] = pdCurrent!;
    values["cable_power_loss_w"] = cableLoss!;
    values["pse_power_w"] = psePower!;
  }

  return CalcResult(
    calculator: "structured_cabling",
    inputs: {
      "Horizontal": "${horizontalLengthM.toStringAsFixed(0)} m + ${patchCordM.toStringAsFixed(0)} m patch",
      "Category": cat,
      "PoE": "802.3$std, PD ${pdPowerW.toStringAsFixed(0)} W",
      "PSE": "${pseVoltageV.toStringAsFixed(0)} V",
    },
    values: values,
    steps: [
      "Channel = ${horizontalLengthM.toStringAsFixed(0)} m horizontal + ${patchCordM.toStringAsFixed(0)} m patch = ${channel.toStringAsFixed(0)} m (limits 90 / 10 / 100 m)",
      "Loop resistance ($cat) = ${rLoop.toStringAsFixed(2)} ohm; $pairs-pair powering -> R_eff = ${rEff.toStringAsFixed(2)} ohm",
      pdVoltage != null
          ? "PD voltage = ${pdVoltage.toStringAsFixed(2)} V at ${pdCurrent!.toStringAsFixed(3)} A (min ${pdMinV.toStringAsFixed(1)} V); cable loss ${cableLoss!.toStringAsFixed(2)} W, PSE power ${psePower!.toStringAsFixed(2)} W (max ${pseMaxW.toStringAsFixed(1)} W)"
          : "PD power ${pdPowerW.toStringAsFixed(0)} W cannot be delivered over ${rEff.toStringAsFixed(2)} ohm from ${pseVoltageV.toStringAsFixed(0)} V",
      "Maximum PD power on this channel = ${maxPdW.toStringAsFixed(1)} W (class ${pdMaxW.toStringAsFixed(1)} W, voltage-limited ${voltageLimitedW.toStringAsFixed(1)} W)",
    ],
    assumptions: const [
      "Channel rules 90 m + 10 m = 100 m; conductor resistance Cat5e/Cat6 9.4, Cat6A 8.2 ohm/100 m at 20 C — verify against TIA-568 and manufacturer data.",
      "PoE limits per IEEE 802.3 (af 15.4/12.95 W 37 V; at 30/25.5 W 42.5 V; bt3 60/51 W 42.5 V; bt4 90/71.3 W 41.1 V). Use the switch's actual PSE voltage range for final checks.",
      "Connector resistance and bundle heating covered only by warnings.",
    ],
    warningKeys: warnings,
    references: const [
      "ANSI/TIA-568 (structured cabling)",
      "IEEE 802.3 (PoE clauses)",
      "ISO/IEC 11801 (generic cabling)",
    ],
    clauseRefs: clauseRefsFor("structured_cabling"),
    ok: channelOk && voltageOk,
  );
}
