/// Lighting design depth (Phase 3) — Dart mirror of
/// calculation_engine/lighting_design.py.
///
/// Formulas, rounding rules, grid generation and the layout search are
/// identical to the Python engine so reference vectors match on both
/// sides (see calculation_engine/reference_vectors.json cases I/J/K).
library;

import "dart:math";

import "../calc/calc_result.dart";
import "../calc/clause_links.dart";
import "../calc/constants.dart";
import "luminaire_models.dart";
import "luminaire_seed.dart";

const double _eps = 1e-9;
const int _layoutGridCap = 21;
const int _maxLayoutIterations = 40;

/// Round half up with float-boundary epsilon (mirrors Python).
int roundHalfUp(double value) => (value + 0.5 + 1e-9).floor();

(int, int) defaultGridCounts(double lengthM, double widthM) {
  final nx = max(5, min(41, roundHalfUp(lengthM / 0.5)));
  final ny = max(5, min(41, roundHalfUp(widthM / 0.5)));
  return (nx, ny);
}

(List<double>, List<double>) gridAxes(
  double lengthM,
  double widthM,
  int nx,
  int ny, [
  double wallMarginM = 0.0,
]) {
  final spanX = lengthM - 2 * wallMarginM;
  final spanY = widthM - 2 * wallMarginM;
  return (
    [for (var i = 0; i < nx; i++) wallMarginM + (i + 0.5) * spanX / nx],
    [for (var j = 0; j < ny; j++) wallMarginM + (j + 0.5) * spanY / ny],
  );
}

List<(double, double)> layoutPositions(
    double lengthM, double widthM, int rows, int cols) {
  return [
    for (var r = 0; r < rows; r++)
      for (var c = 0; c < cols; c++)
        ((c + 0.5) * lengthM / cols, (r + 0.5) * widthM / rows)
  ];
}

double pointIlluminanceDirect(
  Luminaire luminaire,
  List<(double, double)> positions,
  double xM,
  double yM,
  double mountingHeightM, [
  double maintenanceFactor = 1.0,
]) {
  final hm = mountingHeightM;
  var total = 0.0;
  for (final (lx, ly) in positions) {
    final dx = xM - lx;
    final dy = yM - ly;
    final horizontal = sqrt(dx * dx + dy * dy);
    final thetaDeg = atan2(horizontal, hm) * 180 / pi;
    if (thetaDeg >= 90.0) continue;
    final cosTheta = hm / sqrt(horizontal * horizontal + hm * hm);
    final phiDeg = atan2(dy, dx) * 180 / pi % 360.0;
    total +=
        luminaire.intensityCdPhi(thetaDeg, phiDeg) * pow(cosTheta, 3) / (hm * hm);
  }
  return total * maintenanceFactor;
}

List<List<double>> _gridDirect(
  Luminaire luminaire,
  List<(double, double)> positions,
  List<double> xs,
  List<double> ys,
  double hm,
  double mf,
) =>
    [
      for (final y in ys)
        [
          for (final x in xs)
            pointIlluminanceDirect(luminaire, positions, x, y, hm, mf)
        ]
    ];

(double, double, double) _gridStats(List<List<double>> grid) {
  var sum = 0.0;
  var mn = double.infinity;
  var mx = double.negativeInfinity;
  var count = 0;
  for (final row in grid) {
    for (final v in row) {
      sum += v;
      if (v < mn) mn = v;
      if (v > mx) mx = v;
      count++;
    }
  }
  return (sum / count, mn, mx);
}

class UfBreakdown {
  final double uf;
  final double directRatio;
  final double indirectComponent;
  final double fDown;
  final double fUp;
  final double rhoAvg;
  final int repRows;
  final int repCols;
  final double roomIndexK;
  final bool ufClamped;

  const UfBreakdown({
    required this.uf,
    required this.directRatio,
    required this.indirectComponent,
    required this.fDown,
    required this.fUp,
    required this.rhoAvg,
    required this.repRows,
    required this.repCols,
    required this.roomIndexK,
    required this.ufClamped,
  });
}

/// Photometric utilisation factor via the split-flux method (mirror of
/// the Python photometric_uf).
UfBreakdown photometricUf(
  Luminaire luminaire, {
  required double lengthM,
  required double widthM,
  required double mountingHeightM,
  required double rhoCeiling,
  required double rhoWall,
  required double rhoFloor,
}) {
  final area = lengthM * widthM;
  final hm = mountingHeightM;
  final roomIndex = area / (hm * (lengthM + widthM));

  final repCols = max(1, roundHalfUp(lengthM / hm));
  final repRows = max(1, roundHalfUp(widthM / hm));
  final positions = layoutPositions(lengthM, widthM, repRows, repCols);
  var (nx, ny) = defaultGridCounts(lengthM, widthM);
  nx = min(nx, _layoutGridCap);
  ny = min(ny, _layoutGridCap);
  final (xs, ys) = gridAxes(lengthM, widthM, nx, ny);
  final grid = _gridDirect(luminaire, positions, xs, ys, hm, 1.0);
  final (eAvgDirect, _, _) = _gridStats(grid);
  final directRatio = eAvgDirect * area / (positions.length * luminaire.lumens);

  final (fDown, fUp, _) = luminaire.fluxFractions();
  final fWall = max(fDown - directRatio, 0.0);
  final fCeil = fUp;
  final fWp = directRatio;

  final aWall = 2.0 * (lengthM + widthM) * hm;
  final aTotal = 2.0 * area + aWall;
  final rhoAvg =
      (rhoCeiling * area + rhoWall * aWall + rhoFloor * area) / aTotal;
  final reflected = fCeil * rhoCeiling + fWall * rhoWall + fWp * rhoFloor;
  final indirect =
      rhoAvg >= 1.0 ? 0.0 : reflected / (1.0 - rhoAvg) * (area / aTotal);

  var uf = directRatio + indirect;
  var clamped = false;
  if (uf > 0.98) {
    uf = 0.98;
    clamped = true;
  }
  return UfBreakdown(
    uf: uf,
    directRatio: directRatio,
    indirectComponent: indirect,
    fDown: fDown,
    fUp: fUp,
    rhoAvg: rhoAvg,
    repRows: repRows,
    repCols: repCols,
    roomIndexK: roomIndex,
    ufClamped: clamped,
  );
}

// ---------------------------------------------------------------------------
// Validation helpers (field names mirror the Python engine)
// ---------------------------------------------------------------------------

double _positive(String field, double? v) {
  if (v == null || v.isNaN || v.isInfinite) {
    throw CalcValidationException(field, "err_required", "$field is required");
  }
  if (v <= 0) {
    throw CalcValidationException(field, "err_positive", "$field must be > 0");
  }
  return v;
}

double _nonNegative(String field, double? v) {
  if (v == null || v.isNaN || v.isInfinite) {
    throw CalcValidationException(field, "err_required", "$field is required");
  }
  if (v < 0) {
    throw CalcValidationException(field, "err_range", "$field must be >= 0");
  }
  return v;
}

(double, double, double, double, double) _validateRoom(
  double? lengthM,
  double? widthM,
  double? ceilingM,
  double? workplaneM,
) {
  final length = _positive("length_m", lengthM);
  final width = _positive("width_m", widthM);
  final ceiling = _positive("ceiling_height_m", ceilingM);
  final workplane = _nonNegative("working_plane_height_m", workplaneM);
  if (workplane >= ceiling) {
    throw const CalcValidationException("working_plane_height_m", "err_range",
        "Workplane must be below the ceiling");
  }
  return (length, width, ceiling, workplane, ceiling - workplane);
}

(double, double, double, String) parseReflectances(
  String? reflectanceSet,
  double? rhoCeiling,
  double? rhoWall,
  double? rhoFloor,
) {
  if (rhoCeiling != null || rhoWall != null || rhoFloor != null) {
    double check(String f, double? v) {
      final value = _nonNegative(f, v);
      if (value > 1) {
        throw CalcValidationException(f, "err_range", "$f must be in [0,1]");
      }
      return value;
    }

    final rc = check("rho_ceiling", rhoCeiling);
    final rw = check("rho_wall", rhoWall);
    final rf = check("rho_floor", rhoFloor);
    return (
      rc,
      rw,
      rf,
      "${(rc * 100).toStringAsFixed(0)}/${(rw * 100).toStringAsFixed(0)}/${(rf * 100).toStringAsFixed(0)}"
    );
  }
  final preset = reflectanceSet ?? "70/50/20";
  if (!ufTables.containsKey(preset)) {
    throw const CalcValidationException(
        "reflectance_set", "err_range", "Unknown reflectance set");
  }
  final parts = preset.split("/").map((p) => double.parse(p) / 100).toList();
  return (parts[0], parts[1], parts[2], preset);
}

double _validateWallMargin(double margin, double lengthM, double widthM) {
  final m = _nonNegative("wall_margin_m", margin);
  if (2 * m >= min(lengthM, widthM)) {
    throw const CalcValidationException("wall_margin_m", "err_range",
        "Wall margin must be less than half the smaller room dimension");
  }
  return m;
}

Luminaire resolveSeedLuminaire(String? luminaireId) {
  final lum = seedLuminaireById[luminaireId];
  if (lum == null) {
    throw CalcValidationException(
        "luminaire_id", "err_range", "Unknown luminaire $luminaireId");
  }
  return lum;
}

// ---------------------------------------------------------------------------
// Outcome types
// ---------------------------------------------------------------------------

class LightingOutcome {
  final CalcResult result;
  final List<List<double>> grid;
  final List<double> gridX;
  final List<double> gridY;
  final List<(double, double)> positions;
  final double lengthM;
  final double widthM;
  final double wallMarginM;

  const LightingOutcome({
    required this.result,
    required this.grid,
    required this.gridX,
    required this.gridY,
    required this.positions,
    required this.lengthM,
    required this.widthM,
    required this.wallMarginM,
  });

  /// Rebuild the visualisation payload from a saved result's details.
  factory LightingOutcome.fromResult(CalcResult result) {
    final d = result.details;
    List<List<double>> parseGrid(dynamic raw) => [
          for (final row in (raw as List? ?? const []))
            [for (final v in (row as List)) (v as num).toDouble()]
        ];
    List<double> parseList(dynamic raw) =>
        [for (final v in (raw as List? ?? const [])) (v as num).toDouble()];
    return LightingOutcome(
      result: result,
      grid: parseGrid(d["grid_lux"]),
      gridX: parseList(d["grid_x_m"]),
      gridY: parseList(d["grid_y_m"]),
      positions: [
        for (final p in (d["positions"] as List? ?? const []))
          (((p as List)[0] as num).toDouble(), (p[1] as num).toDouble())
      ],
      lengthM: (d["length_m"] as num?)?.toDouble() ?? 0,
      widthM: (d["width_m"] as num?)?.toDouble() ?? 0,
      wallMarginM: (d["wall_margin_m"] as num?)?.toDouble() ?? 0.5,
    );
  }
}

Map<String, dynamic> _gridDetails(
  List<List<double>> grid,
  List<double> xs,
  List<double> ys,
  List<(double, double)> positions,
  Luminaire lum,
  double lengthM,
  double widthM,
  double margin,
) =>
    {
      "grid_lux": grid,
      "grid_x_m": xs,
      "grid_y_m": ys,
      "positions": [
        for (final (x, y) in positions) [x, y]
      ],
      "luminaire_id": lum.id,
      "luminaire_name_en": lum.nameEn,
      "luminaire_name_ar": lum.nameAr,
      "length_m": lengthM,
      "width_m": widthM,
      "wall_margin_m": margin,
    };

// ---------------------------------------------------------------------------
// Point-by-point grid
// ---------------------------------------------------------------------------

LightingOutcome calculatePointGrid({
  required double lengthM,
  required double widthM,
  required double ceilingM,
  required double workplaneM,
  required Luminaire luminaire,
  int? rows,
  int? cols,
  List<(double, double)>? positions,
  double maintenanceFactor = 0.8,
  String reflectanceSet = "70/50/20",
  double? rhoCeiling,
  double? rhoWall,
  double? rhoFloor,
  int? gridNx,
  int? gridNy,
  bool includeIndirect = true,
  double? targetLux,
  double? u0Target,
  double? shrMax,
  double wallMarginM = 0.5,
}) {
  final (length, width, ceiling, workplane, hm) =
      _validateRoom(lengthM, widthM, ceilingM, workplaneM);
  final lum = luminaire;
  if (maintenanceFactor <= 0 || maintenanceFactor > 1) {
    throw const CalcValidationException(
        "maintenance_factor", "err_range", "MF must be in (0,1]");
  }
  final mf = maintenanceFactor;
  final (rc, rw, rf, reflLabel) =
      parseReflectances(reflectanceSet, rhoCeiling, rhoWall, rhoFloor);

  final List<(double, double)> pos;
  final int rowsV;
  final int colsV;
  if (positions != null) {
    if (rows != null || cols != null) {
      throw const CalcValidationException(
          "positions", "err_range", "Give either positions or rows/cols");
    }
    if (positions.isEmpty) {
      throw const CalcValidationException(
          "positions", "err_required", "Positions must not be empty");
    }
    for (var i = 0; i < positions.length; i++) {
      final (x, y) = positions[i];
      if (x < 0 || x > length) {
        throw CalcValidationException(
            "positions[$i].x_m", "err_range", "x outside room");
      }
      if (y < 0 || y > width) {
        throw CalcValidationException(
            "positions[$i].y_m", "err_range", "y outside room");
      }
    }
    pos = positions;
    rowsV = 0;
    colsV = 0;
  } else {
    rowsV = rows ?? 1;
    colsV = cols ?? 1;
    if (rowsV < 1) {
      throw const CalcValidationException("rows", "err_positive", "rows >= 1");
    }
    if (colsV < 1) {
      throw const CalcValidationException("cols", "err_positive", "cols >= 1");
    }
    pos = layoutPositions(length, width, rowsV, colsV);
  }
  final nLuminaires = pos.length;

  final (defNx, defNy) = defaultGridCounts(length, width);
  final nx = gridNx ?? defNx;
  final ny = gridNy ?? defNy;
  if (nx < 2) {
    throw const CalcValidationException("grid_nx", "err_range", "grid_nx >= 2");
  }
  if (ny < 2) {
    throw const CalcValidationException("grid_ny", "err_range", "grid_ny >= 2");
  }
  if (nx > 101 || ny > 101) {
    throw const CalcValidationException(
        "grid_nx", "err_range", "grid counts must be <= 101");
  }

  final target = targetLux == null ? null : _positive("target_lux", targetLux);
  double? u0Goal;
  if (u0Target != null) {
    if (u0Target <= 0 || u0Target > 1) {
      throw const CalcValidationException(
          "u0_target", "err_range", "U0 target must be in (0,1]");
    }
    u0Goal = u0Target;
  }
  final shrLimit = shrMax == null ? lum.shrMax : _positive("shr_max", shrMax);
  final margin = _validateWallMargin(wallMarginM, length, width);

  final area = length * width;
  final (xs, ys) = gridAxes(length, width, nx, ny, margin);
  final directGrid = _gridDirect(lum, pos, xs, ys, hm, mf);
  final (eAvgDirect, _, _) = _gridStats(directGrid);

  final ufInfo = photometricUf(
    lum,
    lengthM: length,
    widthM: width,
    mountingHeightM: hm,
    rhoCeiling: rc,
    rhoWall: rw,
    rhoFloor: rf,
  );
  final eIndirect = includeIndirect
      ? nLuminaires * lum.lumens * ufInfo.indirectComponent * mf / area
      : 0.0;
  final grid = [
    for (final row in directGrid) [for (final v in row) v + eIndirect]
  ];
  final (eAvg, eMin, eMax) = _gridStats(grid);
  final u0 = eAvg > 0 ? eMin / eAvg : 0.0;
  final u1 = eMax > 0 ? eMin / eMax : 0.0;

  final spacingX = colsV > 0 ? length / colsV : 0.0;
  final spacingY = rowsV > 0 ? width / rowsV : 0.0;
  final shrX = colsV > 0 ? spacingX / hm : 0.0;
  final shrY = rowsV > 0 ? spacingY / hm : 0.0;
  final totalPower = nLuminaires * lum.watts;
  final lpd = totalPower / area;

  final warnings = <String>[];
  var ok = true;
  if (target != null && eAvg + _eps < target) {
    ok = false;
    warnings.add("warn_below_target_lux");
  }
  if (u0Goal != null && u0 + _eps < u0Goal) {
    ok = false;
    warnings.add("warn_u0_below_target");
  }
  if (colsV > 0 && (shrX > shrLimit || shrY > shrLimit)) {
    ok = false;
    warnings.add("warn_spacing");
  }
  if (!includeIndirect) warnings.add("warn_direct_only");
  if (ufInfo.ufClamped) warnings.add("warn_uf_clamped");
  if (mf < 0.6 || mf > 0.9) warnings.add("warn_mf");
  if (lum.verificationStatus == "typical_photometry") {
    warnings.add("warn_photometry_typical");
  } else if (lum.verificationStatus == "manufacturer_file") {
    warnings.add("warn_manufacturer_file");
  }

  final steps = <String>[
    "hm = ceiling - workplane = ${ceiling.toStringAsFixed(2)} - ${workplane.toStringAsFixed(2)} = ${hm.toStringAsFixed(2)} m; A = ${area.toStringAsFixed(1)} m2",
    "Luminaire: ${lum.nameEn} - Phi = ${lum.lumens.toStringAsFixed(0)} lm, ${lum.watts.toStringAsFixed(0)} W, I(0) = ${lum.intensityCd(0).toStringAsFixed(1)} cd",
    "E = sum I(theta)*cos^3(theta)/hm^2 * MF (MF = $mf), ${nx}x$ny grid, wall margin $margin m",
    "Direct: Eavg,direct = ${eAvgDirect.toStringAsFixed(1)} lx; photometric UF = ${ufInfo.uf.toStringAsFixed(3)} (direct ratio ${ufInfo.directRatio.toStringAsFixed(3)} + interreflected ${ufInfo.indirectComponent.toStringAsFixed(3)}, reflectances $reflLabel)",
    if (includeIndirect)
      "E_indirect = N*Phi*IRC*MF/A = ${eIndirect.toStringAsFixed(1)} lx"
    else
      "Interreflected component excluded (direct only).",
    "Grid: Eavg = ${eAvg.toStringAsFixed(1)} lx, Emin = ${eMin.toStringAsFixed(1)} lx, Emax = ${eMax.toStringAsFixed(1)} lx",
    "Uniformity: U0 = Emin/Eavg = ${u0.toStringAsFixed(3)}; U1 = Emin/Emax = ${u1.toStringAsFixed(3)}",
    if (colsV > 0)
      "Spacing: x = ${spacingX.toStringAsFixed(2)} m (SHR ${shrX.toStringAsFixed(2)}), y = ${spacingY.toStringAsFixed(2)} m (SHR ${shrY.toStringAsFixed(2)}), SHRmax = $shrLimit",
    "Total power = ${totalPower.toStringAsFixed(0)} W; LPD = ${lpd.toStringAsFixed(2)} W/m2",
  ];

  final result = CalcResult(
    calculator: "lighting_point_grid",
    inputs: {
      "Room": "$lengthM x $widthM m",
      "Ceiling": "$ceilingM m",
      "Workplane": "$workplaneM m",
      "Luminaire": "${lum.nameEn} (${lum.lumens.toStringAsFixed(0)} lm, ${lum.watts.toStringAsFixed(0)} W)",
      "Layout": colsV > 0 ? "$colsV cols x $rowsV rows" : "${pos.length} positions",
      "MF": "$mf",
      "Reflectances": reflLabel,
      "Wall margin": "$margin m",
      if (target != null) "E target": "$target lx",
      if (u0Goal != null) "U0 target": "$u0Goal",
    },
    values: {
      "e_avg_lux": eAvg,
      "e_min_lux": eMin,
      "e_max_lux": eMax,
      "u0": u0,
      "u1": u1,
      "e_avg_direct_lux": eAvgDirect,
      "e_indirect_lux": eIndirect,
      "uf_photometric": ufInfo.uf,
      "direct_ratio": ufInfo.directRatio,
      "indirect_component": ufInfo.indirectComponent,
      "room_index_k": ufInfo.roomIndexK,
      "n_luminaires": nLuminaires.toDouble(),
      "rows": rowsV.toDouble(),
      "cols": colsV.toDouble(),
      "spacing_x_m": spacingX,
      "spacing_y_m": spacingY,
      "shr_x": shrX,
      "shr_y": shrY,
      "total_power_w": totalPower,
      "lpd_w_per_m2": lpd,
      "area_m2": area,
      "mounting_height_m": hm,
      "wall_margin_m": margin,
    },
    steps: steps,
    assumptions: [
      "Point-by-point direct illuminance from rotationally symmetric photometry I(theta); luminaires are point sources at the ceiling plane.",
      "Interreflected light is a uniform component from the split-flux UF breakdown; detailed design should use full photometric simulation (e.g. DIALux) with manufacturer files.",
      "Reflectances $reflLabel (ceiling/wall/floor); maintenance factor MF = $mf.",
      "Statistics cover the calculation area inset $margin m from the walls (EN 12464-1 task-area practice); wall-adjacent points read lower.",
      "Glare (UGR), colour rendering and daylight are not assessed.",
    ],
    warningKeys: warnings,
    references: [
      "Point-by-point (inverse-square + cosine) method - CIE/IES practice",
      "EN 12464-1 (lighting of work places) - verify applicability and current edition",
      "Manufacturer photometry (IES/LDT) required for detailed design",
    ],
    clauseRefs: clauseRefsFor("lighting_point_grid"),
    ok: ok,
    details: _gridDetails(grid, xs, ys, pos, lum, length, width, margin),
  );

  return LightingOutcome(
    result: result,
    grid: grid,
    gridX: xs,
    gridY: ys,
    positions: pos,
    lengthM: length,
    widthM: width,
    wallMarginM: margin,
  );
}

// ---------------------------------------------------------------------------
// Layout assistant
// ---------------------------------------------------------------------------

LightingOutcome calculateLayout({
  required double lengthM,
  required double widthM,
  required double ceilingM,
  required double workplaneM,
  required Luminaire luminaire,
  String? spaceTypeId,
  double? targetLux,
  double? u0Target,
  double maintenanceFactor = 0.8,
  String reflectanceSet = "70/50/20",
  double? rhoCeiling,
  double? rhoWall,
  double? rhoFloor,
  double? shrMax,
  int maxLuminaires = 200,
  double wallMarginM = 0.5,
}) {
  final (length, width, ceiling, workplane, hm) =
      _validateRoom(lengthM, widthM, ceilingM, workplaneM);
  final lum = luminaire;
  if (maintenanceFactor <= 0 || maintenanceFactor > 1) {
    throw const CalcValidationException(
        "maintenance_factor", "err_range", "MF must be in (0,1]");
  }
  final mf = maintenanceFactor;
  final (rc, rw, rf, reflLabel) =
      parseReflectances(reflectanceSet, rhoCeiling, rhoWall, rhoFloor);
  if (maxLuminaires < 1) {
    throw const CalcValidationException(
        "max_luminaires", "err_positive", "max_luminaires >= 1");
  }

  SpaceType? space;
  if (spaceTypeId != null) {
    for (final s in spaceTypes) {
      if (s.id == spaceTypeId) space = s;
    }
    if (space == null) {
      throw CalcValidationException(
          "space_type", "err_range", "Unknown space type $spaceTypeId");
    }
  }
  final double target;
  if (targetLux != null) {
    target = _positive("target_lux", targetLux);
  } else if (space != null) {
    target = space.targetLux;
  } else {
    throw const CalcValidationException(
        "target_lux", "err_required", "target_lux is required (or space_type)");
  }
  final double u0Goal;
  if (u0Target != null) {
    if (u0Target <= 0 || u0Target > 1) {
      throw const CalcValidationException(
          "u0_target", "err_range", "U0 target must be in (0,1]");
    }
    u0Goal = u0Target;
  } else {
    u0Goal = space?.u0Target ?? 0.6;
  }
  final shrLimit = shrMax == null ? lum.shrMax : _positive("shr_max", shrMax);
  final margin = _validateWallMargin(wallMarginM, length, width);

  final area = length * width;
  final ufInfo = photometricUf(
    lum,
    lengthM: length,
    widthM: width,
    mountingHeightM: hm,
    rhoCeiling: rc,
    rhoWall: rw,
    rhoFloor: rf,
  );
  final uf = ufInfo.uf;
  final nExact = target * area / (lum.lumens * uf * mf);
  final nStart = max(1, (nExact - _eps).ceil());
  var cols = max(1, sqrt(nStart * length / width).ceil());
  var rows = max(1, (nStart / cols).ceil());
  while (rows * cols > maxLuminaires) {
    if (cols >= rows && cols > 1) {
      cols -= 1;
    } else if (rows > 1) {
      rows -= 1;
    } else {
      break;
    }
  }

  final (nx, ny) = defaultGridCounts(length, width);
  final iterNx = min(nx, _layoutGridCap);
  final iterNy = min(ny, _layoutGridCap);
  final (iterXs, iterYs) = gridAxes(length, width, iterNx, iterNy, margin);

  (List<List<double>>, double, double, double, double, double, double, bool)
      evaluate(int r, int c, List<double> xs, List<double> ys) {
    final pos = layoutPositions(length, width, r, c);
    final direct = _gridDirect(lum, pos, xs, ys, hm, mf);
    final eInd = pos.length * lum.lumens * ufInfo.indirectComponent * mf / area;
    final grid = [
      for (final row in direct) [for (final v in row) v + eInd]
    ];
    final (eAvg, eMin, eMax) = _gridStats(grid);
    final u0 = eAvg > 0 ? eMin / eAvg : 0.0;
    final shrX = (length / c) / hm;
    final shrY = (width / r) / hm;
    final passed = eAvg + _eps >= target &&
        u0 + _eps >= u0Goal &&
        shrX <= shrLimit + _eps &&
        shrY <= shrLimit + _eps;
    return (grid, eAvg, eMin, eMax, u0, shrX, shrY, passed);
  }

  var iterations = 0;
  while (true) {
    final (_, _, _, _, _, shrX, shrY, passed) =
        evaluate(rows, cols, iterXs, iterYs);
    if (passed || iterations >= _maxLayoutIterations) break;
    if (shrX >= shrY) {
      if (rows * (cols + 1) <= maxLuminaires) {
        cols += 1;
      } else if ((rows + 1) * cols <= maxLuminaires) {
        rows += 1;
      } else {
        break;
      }
    } else {
      if ((rows + 1) * cols <= maxLuminaires) {
        rows += 1;
      } else if (rows * (cols + 1) <= maxLuminaires) {
        cols += 1;
      } else {
        break;
      }
    }
    iterations += 1;
  }

  final (xs, ys) = gridAxes(length, width, nx, ny, margin);
  final (grid, eAvg, eMin, eMax, u0, shrX, shrY, passed) =
      evaluate(rows, cols, xs, ys);
  final u1 = eMax > 0 ? eMin / eMax : 0.0;
  final nInstalled = rows * cols;
  final spacingX = length / cols;
  final spacingY = width / rows;
  final eIndirect =
      nInstalled * lum.lumens * ufInfo.indirectComponent * mf / area;
  final totalPower = nInstalled * lum.watts;
  final lpd = totalPower / area;
  final positions = layoutPositions(length, width, rows, cols);

  final warnings = <String>[];
  if (!passed) {
    warnings.add("warn_layout_not_converged");
    if (eAvg + _eps < target) warnings.add("warn_below_target_lux");
    if (u0 + _eps < u0Goal) warnings.add("warn_u0_below_target");
    if (shrX > shrLimit || shrY > shrLimit) warnings.add("warn_spacing");
  }
  if (space != null) warnings.add("warn_space_guidance");
  if (lum.verificationStatus == "typical_photometry") {
    warnings.add("warn_photometry_typical");
  } else if (lum.verificationStatus == "manufacturer_file") {
    warnings.add("warn_manufacturer_file");
  }
  if (mf < 0.6 || mf > 0.9) warnings.add("warn_mf");

  final steps = <String>[
    "hm = ${ceiling.toStringAsFixed(2)} - ${workplane.toStringAsFixed(2)} = ${hm.toStringAsFixed(2)} m; A = ${area.toStringAsFixed(1)} m2; K = ${ufInfo.roomIndexK.toStringAsFixed(3)}",
    "Photometric UF = ${uf.toStringAsFixed(3)} (direct ratio ${ufInfo.directRatio.toStringAsFixed(3)} + interreflected ${ufInfo.indirectComponent.toStringAsFixed(3)}, reflectances $reflLabel)",
    if (space != null)
      "Space type '${space.id}': target $target lx, U0 >= $u0Goal (EN 12464-1 guidance)",
    "Lumen estimate: N = E*A/(Phi*UF*MF) = ${nExact.toStringAsFixed(2)} -> start $nStart luminaires",
    "Layout search: $iterations adjustment(s) -> $cols cols x $rows rows = $nInstalled; spacing ${spacingX.toStringAsFixed(2)} x ${spacingY.toStringAsFixed(2)} m (SHR ${shrX.toStringAsFixed(2)}/${shrY.toStringAsFixed(2)}, max $shrLimit); wall offsets ${(spacingX / 2).toStringAsFixed(2)} / ${(spacingY / 2).toStringAsFixed(2)} m",
    "Verified on ${nx}x$ny grid (margin $margin m): Eavg = ${eAvg.toStringAsFixed(1)} lx (target $target), Emin = ${eMin.toStringAsFixed(1)}, Emax = ${eMax.toStringAsFixed(1)}, U0 = ${u0.toStringAsFixed(3)} (target $u0Goal)",
    "Total power = ${totalPower.toStringAsFixed(0)} W; LPD = ${lpd.toStringAsFixed(2)} W/m2",
  ];

  final result = CalcResult(
    calculator: "lighting_layout",
    inputs: {
      "Room": "$lengthM x $widthM m",
      "Ceiling": "$ceilingM m",
      "Workplane": "$workplaneM m",
      "Luminaire": "${lum.nameEn} (${lum.lumens.toStringAsFixed(0)} lm, ${lum.watts.toStringAsFixed(0)} W)",
      if (space != null) "Space type": space.nameEn,
      "E target": "$target lx",
      "U0 target": "$u0Goal",
      "MF": "$mf",
      "Reflectances": reflLabel,
      "Wall margin": "$margin m",
    },
    values: {
      "rows": rows.toDouble(),
      "cols": cols.toDouble(),
      "n_installed": nInstalled.toDouble(),
      "n_exact": nExact,
      "iterations": iterations.toDouble(),
      "spacing_x_m": spacingX,
      "spacing_y_m": spacingY,
      "wall_offset_x_m": spacingX / 2,
      "wall_offset_y_m": spacingY / 2,
      "shr_x": shrX,
      "shr_y": shrY,
      "e_avg_lux": eAvg,
      "e_min_lux": eMin,
      "e_max_lux": eMax,
      "u0": u0,
      "u1": u1,
      "e_indirect_lux": eIndirect,
      "uf_photometric": uf,
      "direct_ratio": ufInfo.directRatio,
      "indirect_component": ufInfo.indirectComponent,
      "room_index_k": ufInfo.roomIndexK,
      "total_power_w": totalPower,
      "lpd_w_per_m2": lpd,
      "area_m2": area,
      "mounting_height_m": hm,
      "wall_margin_m": margin,
    },
    steps: steps,
    assumptions: [
      "Regular grid layout with wall offset = half spacing; luminaires ceiling-mounted at hm above the workplane.",
      "Layout verified with the point-by-point grid including the uniform interreflected component (split-flux UF breakdown).",
      "Reflectances $reflLabel (ceiling/wall/floor); maintenance factor MF = $mf.",
      "Uniformity is assessed over the calculation area inset $margin m from the walls (EN 12464-1 task-area practice).",
      "Glare (UGR), daylight and controls are not assessed; verify in detailed photometric design.",
    ],
    warningKeys: warnings,
    references: [
      "Lumen method with photometric UF (split-flux) + point-by-point verification",
      "EN 12464-1 (lighting of work places) - verify applicability and current edition",
      "Manufacturer photometry (IES/LDT) required for detailed design",
    ],
    clauseRefs: clauseRefsFor("lighting_layout"),
    ok: passed,
    details: _gridDetails(grid, xs, ys, positions, lum, length, width, margin),
  );

  return LightingOutcome(
    result: result,
    grid: grid,
    gridX: xs,
    gridY: ys,
    positions: positions,
    lengthM: length,
    widthM: width,
    wallMarginM: margin,
  );
}

// ---------------------------------------------------------------------------
// Emergency lighting
// ---------------------------------------------------------------------------

(double, double, int, List<double>, List<double>) _routeStats(
  Luminaire luminaire,
  double routeLengthM,
  double mountingHeightM,
  double spacingM,
  double mf,
) {
  final n = max(1, (routeLengthM / spacingM - _eps).ceil());
  final positions = [for (var i = 0; i < n; i++) ((i + 0.5) * spacingM, 0.0)];
  final samples = max(9, (routeLengthM / 0.25).toInt() + 1);
  final xs = [
    for (var i = 0; i < samples; i++) routeLengthM * i / (samples - 1)
  ];
  final values = [
    for (final x in xs)
      pointIlluminanceDirect(luminaire, positions, x, 0.0, mountingHeightM, mf)
  ];
  var mn = values.first;
  var mx = values.first;
  for (final v in values) {
    if (v < mn) mn = v;
    if (v > mx) mx = v;
  }
  return (mn, mx, n, xs, values);
}

double _maxSpacingForMinLux(
  Luminaire luminaire,
  double mountingHeightM,
  double minLux,
  double mf,
) {
  var best = 0.0;
  for (var t = 5; t <= 300; t++) {
    final spacing = t / 10;
    final (eMin, _, _, _, _) =
        _routeStats(luminaire, 60.0, mountingHeightM, spacing, mf);
    if (eMin + _eps >= minLux) best = spacing;
  }
  return best;
}

CalcResult calculateEmergency({
  required double routeLengthM,
  required double routeWidthM,
  required double mountingHeightM,
  required double spacingM,
  Luminaire? luminaire,
  double durationH = 1.0,
  double minLux = 1.0,
  double maxMinRatio = 40.0,
  double maintenanceFactor = 1.0,
  double batteryVoltageV = 3.6,
  double driverEfficiency = 0.85,
  double agingFactor = 0.8,
}) {
  final routeLength = _positive("route_length_m", routeLengthM);
  final routeWidth = _positive("route_width_m", routeWidthM);
  final hm = _positive("mounting_height_m", mountingHeightM);
  final spacing = _positive("spacing_m", spacingM);
  final lum = luminaire ?? resolveSeedLuminaire("led_emergency_3w");
  if (durationH != 1.0 && durationH != 3.0) {
    throw const CalcValidationException(
        "duration_h", "err_range", "Duration must be 1 or 3 hours");
  }
  final minLuxV = _positive("min_lux", minLux);
  final ratioLimit = _positive("max_min_ratio", maxMinRatio);
  if (maintenanceFactor <= 0 || maintenanceFactor > 1) {
    throw const CalcValidationException(
        "maintenance_factor", "err_range", "MF must be in (0,1]");
  }
  final mf = maintenanceFactor;
  final battV = _positive("battery_voltage_v", batteryVoltageV);
  if (driverEfficiency <= 0 || driverEfficiency > 1) {
    throw const CalcValidationException(
        "driver_efficiency", "err_range", "Efficiency must be in (0,1]");
  }
  if (agingFactor <= 0 || agingFactor > 1) {
    throw const CalcValidationException(
        "aging_factor", "err_range", "Aging factor must be in (0,1]");
  }

  final (eMin, eMax, nLuminaires, xs, profile) =
      _routeStats(lum, routeLength, hm, spacing, mf);
  final ratio = eMin > 0 ? eMax / eMin : double.infinity;
  final maxSpacing = _maxSpacingForMinLux(lum, hm, minLuxV, mf);
  final batteryWh = lum.watts * durationH / (driverEfficiency * agingFactor);
  final batteryAh = batteryWh / battV;
  final totalPower = nLuminaires * lum.watts;

  final ok = eMin + _eps >= minLuxV && ratio <= ratioLimit + _eps;
  final warnings = <String>[];
  if (eMin + _eps < minLuxV) warnings.add("warn_emergency_min_lux");
  if (ratio > ratioLimit + _eps) warnings.add("warn_emergency_ratio");
  if (spacing > maxSpacing && maxSpacing > 0) {
    warnings.add("warn_emergency_spacing");
  }
  if (routeWidth > 2.0) warnings.add("warn_emergency_wide_route");
  warnings.add("warn_emergency_guidance");
  if (lum.verificationStatus == "typical_photometry") {
    warnings.add("warn_photometry_typical");
  } else if (lum.verificationStatus == "manufacturer_file") {
    warnings.add("warn_manufacturer_file");
  }

  final steps = <String>[
    "Route $routeLength m x $routeWidth m; luminaires on centre line at $hm m, spacing $spacing m -> $nLuminaires luminaires",
    "Centre-line illuminance at floor (direct only, MF = $mf): Emin = ${eMin.toStringAsFixed(2)} lx, Emax = ${eMax.toStringAsFixed(2)} lx",
    "Checks: Emin >= $minLuxV lx; Emax/Emin = ${ratio.isFinite ? ratio.toStringAsFixed(1) : 'inf'} <= $ratioLimit",
    if (maxSpacing > 0)
      "Maximum spacing for $minLuxV lx at $hm m mounting height ~= ${maxSpacing.toStringAsFixed(1)} m (long-route estimate)",
    "Battery per luminaire: ${lum.watts.toStringAsFixed(0)} W x $durationH h / (eff $driverEfficiency x aging $agingFactor) = ${batteryWh.toStringAsFixed(1)} Wh ~= ${batteryAh.toStringAsFixed(2)} Ah at $battV V",
  ];

  return CalcResult(
    calculator: "emergency_lighting",
    inputs: {
      "Route": "$routeLengthM x $routeWidthM m",
      "Mounting height": "$mountingHeightM m",
      "Spacing": "$spacingM m",
      "Luminaire": "${lum.nameEn} (${lum.lumens.toStringAsFixed(0)} lm, ${lum.watts.toStringAsFixed(0)} W)",
      "Duration": "$durationH h",
      "Min lux": "$minLuxV lx",
      "Max:min ratio": "$ratioLimit",
    },
    values: {
      "e_min_lux": eMin,
      "e_max_lux": eMax,
      "ratio_max_min": ratio.isFinite ? ratio : 999.0,
      "n_luminaires": nLuminaires.toDouble(),
      "max_spacing_m": maxSpacing,
      "battery_wh": batteryWh,
      "battery_ah": batteryAh,
      "total_power_w": totalPower,
      "duration_h": durationH,
    },
    steps: steps,
    assumptions: [
      "Direct component only (interreflection excluded) - conservative for emergency design.",
      "Luminaire lumens are the emergency-mode output maintained at the end of the rated duration; confirm from the manufacturer datasheet.",
      "Centre-line evaluation at floor level; luminaires on the route centre line at uniform spacing.",
      "Battery estimate: driver efficiency $driverEfficiency, aging factor $agingFactor, nominal $battV V - size the actual battery per manufacturer data.",
      "Route geometry, exit signage, glare limits and testing requirements must be verified against the governing fire/building code and a risk assessment.",
    ],
    warningKeys: warnings,
    references: [
      "EN 1838 (emergency lighting applications) - verify current edition",
      "EN 12464-1 for normal-lighting design of the same spaces",
      "Manufacturer emergency-luminaire data required for detailed design",
    ],
    clauseRefs: clauseRefsFor("emergency_lighting"),
    ok: ok,
    details: {
      "route_profile_lux": profile,
      "route_profile_x_m": xs,
      "route_length_m": routeLength,
      "spacing_m": spacing,
      "luminaire_id": lum.id,
      "luminaire_name_en": lum.nameEn,
      "luminaire_name_ar": lum.nameAr,
    },
  );
}
