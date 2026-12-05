/// Lighting Studio Pro (Phase 16) — Dart mirror of
/// calculation_engine/lighting_advisor.py.
///
/// ``room_geometry`` turns a traced room polygon into floor area,
/// perimeter, per-wall lengths, bounding-box dimensions, centroid
/// and the room index K = A / (hm * (L + W)).
///
/// ``lighting_advisor`` evaluates a chosen luminaire + layout with
/// the lumen method (photometric UF) and the point-by-point grid,
/// checks Eavg / U0 / UGR / Ra against EN 12464-1 guidance for the
/// space type, and for every shortfall computes a concrete fix by
/// re-running the candidate layout/model through the same engine
/// (grow/shrink the grid, swap to a named alternative). Candidate
/// layouts are lumen start -> grow until Eavg/U0 pass -> shrink
/// while still passing, identical to the Python engine.
///
/// Non-rectangular rooms: the layout grid spans the polygon bounding
/// box; luminaire positions and grid points outside the polygon are
/// excluded, and the polygon area replaces L*W in flux averages.
library;

import "dart:math";

import "../lighting/lighting_design.dart";
import "../lighting/luminaire_models.dart";
import "../lighting/luminaire_seed.dart";
import "calc_result.dart";
import "clause_links.dart";
import "photometry.dart";

const double _eps = 1e-9;
const int _maxFixIterations = 40;
const int _maxLuminaires = 400;
const double _overlitFactor = 1.3;
const double _efficacyGain = 1.15;

// ---------------------------------------------------------------------------
// Validation helpers (field names + codes mirror the Python engine)
// ---------------------------------------------------------------------------

double _positive(String field, double v) {
  if (v.isNaN || v.isInfinite) {
    throw CalcValidationException(field, "err_required", "$field is required");
  }
  if (v <= 0) {
    throw CalcValidationException(
        field, "err_positive", "$field must be greater than 0");
  }
  return v;
}

double _positiveN(String field, double? v) {
  if (v == null) {
    throw CalcValidationException(field, "err_required", "$field is required");
  }
  return _positive(field, v);
}

double _nonNegative(String field, double v) {
  if (v.isNaN || v.isInfinite) {
    throw CalcValidationException(field, "err_required", "$field is required");
  }
  if (v < 0) {
    throw CalcValidationException(
        field, "err_non_negative", "$field must be 0 or greater");
  }
  return v;
}

double _range(String field, double v, double lo, double hi,
    {bool minInclusive = true}) {
  if (v.isNaN || v.isInfinite) {
    throw CalcValidationException(field, "err_required", "$field is required");
  }
  final below = minInclusive ? v < lo : v <= lo;
  if (below || v > hi) {
    throw CalcValidationException(field, "err_range",
        "$field must be in ${minInclusive ? "[" : "("}${_g(lo)}, ${_g(hi)}]");
  }
  return v;
}

double _pf(String field, double v) {
  if (v.isNaN || v.isInfinite) {
    throw CalcValidationException(field, "err_required", "$field is required");
  }
  if (v <= 0 || v > 1) {
    throw CalcValidationException(
        field, "err_pf", "$field must be in range (0, 1]");
  }
  return v;
}

/// Python ``:g``-style compact number formatting for steps.
String _g(double v) {
  if (v == v.roundToDouble() && v.abs() < 1e15) return "${v.toInt()}";
  var s = v.toStringAsFixed(4);
  while (s.contains(".") && s.endsWith("0")) {
    s = s.substring(0, s.length - 1);
  }
  if (s.endsWith(".")) s = s.substring(0, s.length - 1);
  return s;
}

// ---------------------------------------------------------------------------
// Polygon helpers
// ---------------------------------------------------------------------------

List<(double, double)> _normalisePoints(List<(double, double)> points) {
  if (points.length < 3) {
    throw const CalcValidationException(
        "points", "err_validation", "a room polygon needs at least 3 points");
  }
  for (var i = 0; i < points.length; i++) {
    final (x, y) = points[i];
    if (x.isNaN || x.isInfinite) {
      throw CalcValidationException(
          "points[$i].x_m", "err_number", "must be a finite number");
    }
    if (y.isNaN || y.isInfinite) {
      throw CalcValidationException(
          "points[$i].y_m", "err_number", "must be a finite number");
    }
  }
  var pts = List<(double, double)>.of(points);
  // Drop a repeated closing vertex.
  if (pts.length > 3 && pts.first == pts.last) {
    pts = pts.sublist(0, pts.length - 1);
  }
  return pts;
}

double _polygonArea2(List<(double, double)> pts) {
  var total = 0.0;
  for (var i = 0; i < pts.length; i++) {
    final (x1, y1) = pts[i];
    final (x2, y2) = pts[(i + 1) % pts.length];
    total += x1 * y2 - x2 * y1;
  }
  return total;
}

/// Proper crossing of segments ab and cd (shared endpoints excluded).
bool _segCross((double, double) a, (double, double) b, (double, double) c,
    (double, double) d) {
  int orient((double, double) p, (double, double) q, (double, double) r) {
    final v = (q.$1 - p.$1) * (r.$2 - p.$2) - (q.$2 - p.$2) * (r.$1 - p.$1);
    return v.abs() <= _eps ? 0 : (v > 0 ? 1 : -1);
  }

  final o1 = orient(a, b, c);
  final o2 = orient(a, b, d);
  final o3 = orient(c, d, a);
  final o4 = orient(c, d, b);
  return o1 * o2 < 0 && o3 * o4 < 0;
}

/// Validate a simple polygon; return its (positive) area.
double _validatePolygon(List<(double, double)> pts) {
  final n = pts.length;
  for (var i = 0; i < n; i++) {
    final a = pts[i];
    final b = pts[(i + 1) % n];
    final dx = b.$1 - a.$1;
    final dy = b.$2 - a.$2;
    if (sqrt(dx * dx + dy * dy) <= _eps) {
      throw CalcValidationException("points[$i]", "err_validation",
          "zero-length wall (repeated point)");
    }
  }
  for (var i = 0; i < n; i++) {
    final a = pts[i];
    final b = pts[(i + 1) % n];
    for (var j = i + 1; j < n; j++) {
      if (j == i || (j + 1) % n == i || (i + 1) % n == j) {
        continue; // adjacent edges share a vertex
      }
      final c = pts[j];
      final d = pts[(j + 1) % n];
      if (_segCross(a, b, c, d)) {
        throw CalcValidationException("points", "err_validation",
            "polygon self-intersects at walls ${i + 1}/${j + 1}");
      }
    }
  }
  final area = _polygonArea2(pts).abs() / 2.0;
  if (area <= 1e-6) {
    throw const CalcValidationException("points", "err_validation",
        "polygon area is zero (collinear points?)");
  }
  return area;
}

/// Even-odd ray casting; boundary points count as inside.
bool _pointInPolygon(double x, double y, List<(double, double)> pts) {
  final n = pts.length;
  for (var i = 0; i < n; i++) {
    final (ax, ay) = pts[i];
    final (bx, by) = pts[(i + 1) % n];
    // On-segment check (collinear + within bounds).
    final cross = (x - ax) * (by - ay) - (y - ay) * (bx - ax);
    if (cross.abs() <= 1e-9) {
      if (x >= min(ax, bx) - 1e-9 &&
          x <= max(ax, bx) + 1e-9 &&
          y >= min(ay, by) - 1e-9 &&
          y <= max(ay, by) + 1e-9) {
        return true;
      }
    }
  }
  var inside = false;
  for (var i = 0; i < n; i++) {
    final (ax, ay) = pts[i];
    final (bx, by) = pts[(i + 1) % n];
    if ((ay > y) != (by > y)) {
      final xHit = ax + (y - ay) * (bx - ax) / (by - ay);
      if (x < xHit) inside = !inside;
    }
  }
  return inside;
}

class _PolygonMetrics {
  final double areaM2;
  final double perimeterM;
  final List<Map<String, dynamic>> walls;
  final double bboxLengthM;
  final double bboxWidthM;
  final double centroidXM;
  final double centroidYM;
  final int vertexCount;

  const _PolygonMetrics({
    required this.areaM2,
    required this.perimeterM,
    required this.walls,
    required this.bboxLengthM,
    required this.bboxWidthM,
    required this.centroidXM,
    required this.centroidYM,
    required this.vertexCount,
  });
}

_PolygonMetrics _polygonMetrics(List<(double, double)> pts) {
  final area = _validatePolygon(pts);
  final walls = <Map<String, dynamic>>[];
  var perimeter = 0.0;
  for (var i = 0; i < pts.length; i++) {
    final a = pts[i];
    final b = pts[(i + 1) % pts.length];
    final dx = b.$1 - a.$1;
    final dy = b.$2 - a.$2;
    final length = sqrt(dx * dx + dy * dy);
    perimeter += length;
    walls.add({"index": i + 1, "length_m": length});
  }
  var minX = pts.first.$1, maxX = pts.first.$1;
  var minY = pts.first.$2, maxY = pts.first.$2;
  var sumX = 0.0, sumY = 0.0;
  for (final (x, y) in pts) {
    minX = min(minX, x);
    maxX = max(maxX, x);
    minY = min(minY, y);
    maxY = max(maxY, y);
    sumX += x;
    sumY += y;
  }
  // Polygon centroid (shoelace-weighted).
  final a2 = _polygonArea2(pts);
  var cx = 0.0, cy = 0.0;
  for (var i = 0; i < pts.length; i++) {
    final (x1, y1) = pts[i];
    final (x2, y2) = pts[(i + 1) % pts.length];
    final cross = x1 * y2 - x2 * y1;
    cx += (x1 + x2) * cross;
    cy += (y1 + y2) * cross;
  }
  if (a2.abs() > _eps) {
    cx /= 3.0 * a2;
    cy /= 3.0 * a2;
  } else {
    cx = sumX / pts.length;
    cy = sumY / pts.length;
  }
  return _PolygonMetrics(
    areaM2: area,
    perimeterM: perimeter,
    walls: walls,
    bboxLengthM: maxX - minX,
    bboxWidthM: maxY - minY,
    centroidXM: cx,
    centroidYM: cy,
    vertexCount: pts.length,
  );
}

// ---------------------------------------------------------------------------
// Room geometry calculator
// ---------------------------------------------------------------------------

/// Geometry of a traced room polygon (area, walls, room index K).
CalcResult roomGeometryCalc({
  required List<(double, double)> points,
  required double ceilingHeightM,
  double workingPlaneHeightM = 0.8,
}) {
  final pts = _normalisePoints(points);
  final ceiling = _positive("ceiling_height_m", ceilingHeightM);
  final workplane =
      _nonNegative("working_plane_height_m", workingPlaneHeightM);
  if (workplane >= ceiling) {
    throw CalcValidationException("working_plane_height_m", "err_validation",
        "must be below the ceiling height (${_g(ceiling)} m), got ${_g(workplane)}");
  }
  final hm = ceiling - workplane;
  final m = _polygonMetrics(pts);
  final length = m.bboxLengthM;
  final width = m.bboxWidthM;
  final roomIndex = m.areaM2 / (hm * (length + width));
  final wallText = m.walls
      .map((w) => "W${w["index"]} ${(w["length_m"] as double).toStringAsFixed(2)} m")
      .join(", ");
  return CalcResult(
    calculator: "room_geometry",
    inputs: {
      "Polygon": "${m.vertexCount} corners",
      "Ceiling": "${_g(ceiling)} m",
      "Workplane": "${_g(workplane)} m",
    },
    values: {
      "area_m2": m.areaM2,
      "perimeter_m": m.perimeterM,
      "bbox_length_m": length,
      "bbox_width_m": width,
      "centroid_x_m": m.centroidXM,
      "centroid_y_m": m.centroidYM,
      "vertex_count": m.vertexCount.toDouble(),
      "mounting_height_m": hm,
      "room_index_k": roomIndex,
    },
    steps: [
      "Polygon with ${m.vertexCount} corners; walls: $wallText.",
      "Area (shoelace) = ${m.areaM2.toStringAsFixed(3)} m2; perimeter = ${m.perimeterM.toStringAsFixed(3)} m.",
      "Bounding box ${length.toStringAsFixed(3)} x ${width.toStringAsFixed(3)} m; centroid (${m.centroidXM.toStringAsFixed(3)}, ${m.centroidYM.toStringAsFixed(3)}) m.",
      "hm = ${_g(ceiling)} - ${_g(workplane)} = ${_g(hm)} m; room index K = A/(hm*(L+W)) = ${m.areaM2.toStringAsFixed(3)}/(${_g(hm)} x ${(length + width).toStringAsFixed(3)}) = ${roomIndex.toStringAsFixed(4)}.",
    ],
    assumptions: const [
      "Room index uses the bounding-box L/W with the true polygon area (rectangular rooms: identical to the classic K).",
      "Wall lengths are centreline lengths between traced corners; wall thickness is not deducted.",
    ],
    warningKeys: const [],
    references: const [
      "EN 12464-1 room index / utilisation-factor method (verify current edition)",
    ],
    clauseRefs: clauseRefsFor("room_geometry"),
    ok: true,
    details: {
      "walls": m.walls,
      "points": [
        for (final (x, y) in pts) [x, y]
      ],
    },
  );
}

// ---------------------------------------------------------------------------
// Lighting advisor
// ---------------------------------------------------------------------------

class _Eval {
  final String luminaireId;
  final int rows;
  final int cols;
  final int count;
  final List<(double, double)> positions;
  final double eAvgLux;
  final double eMinLux;
  final double eMaxLux;
  final double u0;
  final double? ugr;
  final double uf;
  final double roomIndexK;
  final double totalPowerW;
  final double lpdWPerM2;
  final double leniKwhM2Year;
  final double shrX;
  final double shrY;

  const _Eval({
    required this.luminaireId,
    required this.rows,
    required this.cols,
    required this.count,
    required this.positions,
    required this.eAvgLux,
    required this.eMinLux,
    required this.eMaxLux,
    required this.u0,
    required this.ugr,
    required this.uf,
    required this.roomIndexK,
    required this.totalPowerW,
    required this.lpdWPerM2,
    required this.leniKwhM2Year,
    required this.shrX,
    required this.shrY,
  });
}

double _ugrOr999(double? u) => (u == null || u == 0) ? 999.0 : u;

/// Evaluate a luminaire choice and compute fixes for shortfalls.
///
/// The current design is ``rows`` x ``cols`` when given, else the
/// lumen-method starting grid. Every suggested fix is produced by
/// running the candidate layout/model through the point-by-point
/// grid and the CIE 117 UGR calculation.
CalcResult lightingAdvisorCalc({
  double? lengthM,
  double? widthM,
  List<(double, double)>? points,
  required double ceilingHeightM,
  double workingPlaneHeightM = 0.8,
  required Luminaire luminaire,
  List<Luminaire> alternatives = const [],
  String? spaceType,
  double? targetLux,
  double? u0Target,
  double? ugrLimit,
  double? raMin,
  int? rows,
  int? cols,
  double maintenanceFactor = 0.8,
  String? reflectanceSet = "70/50/20",
  double? rhoCeiling,
  double? rhoWall,
  double? rhoFloor,
  double operatingHours = 2500,
  double occupancyFactor = 1.0,
  double daylightFactor = 1.0,
}) {
  // --- Room -------------------------------------------------------------
  List<(double, double)>? polygon;
  List<Map<String, dynamic>>? walls;
  final double length, width, ceiling, workplane, hm, area;
  if (points != null) {
    final pts = _normalisePoints(points);
    final metrics = _polygonMetrics(pts);
    area = metrics.areaM2;
    length = metrics.bboxLengthM;
    width = metrics.bboxWidthM;
    walls = metrics.walls;
    var minX = pts.first.$1, minY = pts.first.$2;
    for (final (x, y) in pts) {
      minX = min(minX, x);
      minY = min(minY, y);
    }
    // Normalise to the bounding-box origin for layout/grid work.
    polygon = [for (final (x, y) in pts) (x - minX, y - minY)];
    ceiling = _positive("ceiling_height_m", ceilingHeightM);
    workplane = _nonNegative("working_plane_height_m", workingPlaneHeightM);
    if (workplane >= ceiling) {
      throw CalcValidationException(
          "working_plane_height_m", "err_validation",
          "must be below the ceiling height (${_g(ceiling)} m), got ${_g(workplane)}");
    }
    hm = ceiling - workplane;
  } else {
    length = _positiveN("length_m", lengthM);
    width = _positiveN("width_m", widthM);
    ceiling = _positive("ceiling_height_m", ceilingHeightM);
    workplane = _nonNegative("working_plane_height_m", workingPlaneHeightM);
    if (workplane >= ceiling) {
      throw CalcValidationException(
          "working_plane_height_m", "err_validation",
          "must be below the ceiling height (${_g(ceiling)} m), got ${_g(workplane)}");
    }
    hm = ceiling - workplane;
    area = length * width;
  }

  final lum = luminaire;
  final alts = alternatives;
  final mf = _pf("maintenance_factor", maintenanceFactor);
  final (rc, rw, rf, reflLabel) =
      parseReflectances(reflectanceSet, rhoCeiling, rhoWall, rhoFloor);
  final hours = _positive("operating_hours", operatingHours);
  final fo = _range("occupancy_factor", occupancyFactor, 0, 1,
      minInclusive: false);
  final fd = _range("daylight_factor", daylightFactor, 0, 1,
      minInclusive: false);

  SpaceType? space;
  if (spaceType != null) {
    for (final s in spaceTypes) {
      if (s.id == spaceType) space = s;
    }
    if (space == null) {
      throw CalcValidationException("space_type", "err_choice",
          "must be one of ${spaceTypes.map((s) => s.id).join(", ")}, got $spaceType");
    }
  }
  final double target;
  if (targetLux != null) {
    target = _positive("target_lux", targetLux);
  } else if (space != null) {
    target = space.targetLux;
  } else {
    throw const CalcValidationException("target_lux", "err_validation",
        "is required (or choose a space_type)");
  }
  final double u0Req = u0Target != null
      ? _range("u0_target", u0Target, 0, 1, minInclusive: false)
      : (space?.u0Target ?? 0.6);
  final double? ugrReq =
      ugrLimit != null ? _positive("ugr_limit", ugrLimit) : space?.ugrLimit;
  final double? raReq =
      raMin != null ? _range("ra_min", raMin, 0, 100) : space?.raMin;

  // --- Evaluation core --------------------------------------------------
  final (nx, ny) = defaultGridCounts(length, width);
  final (xsAll, ysAll) = gridAxes(length, width, nx, ny, 0.5);
  final List<(double, double)> gridPts;
  if (polygon != null) {
    final poly = polygon;
    gridPts = [
      for (final y in ysAll)
        for (final x in xsAll)
          if (_pointInPolygon(x, y, poly)) (x, y)
    ];
    if (gridPts.isEmpty) {
      throw const CalcValidationException("points", "err_validation",
          "no calculation grid points inside the polygon");
    }
  } else {
    gridPts = [
      for (final y in ysAll)
        for (final x in xsAll) (x, y)
    ];
  }

  // Photometric UF depends only on the candidate + room (not on the
  // layout), so it is computed once per candidate.
  final ufCache = <Luminaire, UfBreakdown>{};
  UfBreakdown ufFor(Luminaire candidate) => ufCache.putIfAbsent(
        candidate,
        () => photometricUf(
          candidate,
          lengthM: length,
          widthM: width,
          mountingHeightM: hm,
          rhoCeiling: rc,
          rhoWall: rw,
          rhoFloor: rf,
        ),
      );

  _Eval evaluate(Luminaire candidate, int r, int c) {
    final ufInfo = ufFor(candidate);
    var pos = layoutPositions(length, width, r, c);
    final poly = polygon;
    if (poly != null) {
      pos = [
        for (final p in pos)
          if (_pointInPolygon(p.$1, p.$2, poly)) p
      ];
      if (pos.isEmpty) pos = [(length / 2.0, width / 2.0)];
    }
    final eInd =
        pos.length * candidate.lumens * ufInfo.indirectComponent * mf / area;
    var sum = 0.0;
    var eMin = double.infinity;
    var eMax = double.negativeInfinity;
    for (final (x, y) in gridPts) {
      final e =
          pointIlluminanceDirect(candidate, pos, x, y, hm, mf) + eInd;
      sum += e;
      if (e < eMin) eMin = e;
      if (e > eMax) eMax = e;
    }
    final eAvg = sum / gridPts.length;
    final u0 = eAvg > 0 ? eMin / eAvg : 0.0;
    double? ugr;
    if (candidate.luminousAreaM2 > 0) {
      ugr = calculateUgr(
        lengthM: length,
        widthM: width,
        ceilingM: ceiling,
        workplaneM: workplane,
        luminaire: candidate,
        positions: pos,
        maintenanceFactor: mf,
        reflectanceSet: reflLabel,
      ).values["ugr_max"];
    }
    final power = pos.length * candidate.watts;
    return _Eval(
      luminaireId: candidate.id,
      rows: r,
      cols: c,
      count: pos.length,
      positions: pos,
      eAvgLux: eAvg,
      eMinLux: eMin,
      eMaxLux: eMax,
      u0: u0,
      ugr: ugr,
      uf: ufInfo.uf,
      roomIndexK: ufInfo.roomIndexK,
      totalPowerW: power,
      lpdWPerM2: power / area,
      leniKwhM2Year: power * hours * fo * fd / 1000.0 / area,
      shrX: (length / c) / hm,
      shrY: (width / r) / hm,
    );
  }

  (int, int, double) lumenStart(Luminaire candidate) {
    final uf = ufFor(candidate).uf;
    final nExact = target * area / (candidate.lumens * uf * mf);
    final nStart = max(1, (nExact - _eps).ceil());
    final c = max(1, sqrt(nStart * length / width).ceil());
    final r = max(1, (nStart / c).ceil());
    return (r, c, nExact);
  }

  /// Add rows/cols (larger spacing ratio first) until targets met.
  _Eval growUntil(Luminaire candidate, int r, int c, bool needE, bool needU0) {
    var ev = evaluate(candidate, r, c);
    for (var i = 0; i < _maxFixIterations; i++) {
      final okE = ev.eAvgLux + _eps >= target;
      final okU = ev.u0 + _eps >= u0Req;
      if ((okE || !needE) && (okU || !needU0)) break;
      if (ev.count >= _maxLuminaires) break;
      if (ev.shrX >= ev.shrY) {
        c += 1;
      } else {
        r += 1;
      }
      ev = evaluate(candidate, r, c);
    }
    return ev;
  }

  /// E/U0/UGR/Ra pass (overlit handled separately).
  bool passesCore(Luminaire candidate, _Eval ev) {
    if (ev.eAvgLux + _eps < target || ev.u0 + _eps < u0Req) return false;
    if (ugrReq != null && (ev.ugr == null || ev.ugr! > ugrReq + _eps)) {
      return false;
    }
    if (raReq != null && candidate.cri + _eps < raReq) return false;
    return true;
  }

  /// Remove rows/cols while the design still passes E/U0/UGR/Ra.
  ///
  /// Preferred removal: a column when cols >= rows (and cols > 1),
  /// else a row; if the preferred removal breaks a core check, try
  /// the other axis before stopping. Used so a candidate layout is
  /// not left overlit when a smaller passing layout exists.
  _Eval shrinkWhilePassing(Luminaire candidate, _Eval ev) {
    var r = ev.rows;
    var c = ev.cols;
    for (var i = 0; i < _maxFixIterations; i++) {
      final trials = <(int, int)>[];
      if (c >= r && c > 1) trials.add((r, c - 1));
      if (r > 1) trials.add((r - 1, c));
      if (c < r && c > 1) trials.add((r, c - 1));
      _Eval? accepted;
      for (final (tr, tc) in trials) {
        final cand = evaluate(candidate, tr, tc);
        if (passesCore(candidate, cand)) {
          accepted = cand;
          r = tr;
          c = tc;
          break;
        }
      }
      if (accepted == null) break;
      ev = accepted;
    }
    return ev;
  }

  /// Lumen start -> grow to pass E/U0 -> shrink while still passing.
  _Eval candidateLayout(Luminaire candidate) {
    final (r0, c0, _) = lumenStart(candidate);
    var ev = growUntil(candidate, r0, c0, true, true);
    if (passesCore(candidate, ev)) {
      ev = shrinkWhilePassing(candidate, ev);
    }
    return ev;
  }

  /// Grow from an existing layout, then shrink while still passing.
  _Eval fixLayout(
      Luminaire candidate, int r, int c, bool needE, bool needU0) {
    var ev = growUntil(candidate, r, c, needE, needU0);
    if (passesCore(candidate, ev)) {
      ev = shrinkWhilePassing(candidate, ev);
    }
    return ev;
  }

  // --- Current design ---------------------------------------------------
  final int curR, curC;
  final double nExact;
  if (rows != null || cols != null) {
    curR = rows ?? 1;
    curC = cols ?? 1;
    if (curR < 1 || curC < 1) {
      throw const CalcValidationException(
          "rows", "err_validation", "rows/cols must be >= 1");
    }
    nExact = target * area / (lum.lumens * ufFor(lum).uf * mf);
  } else {
    final (r0, c0, n0) = lumenStart(lum);
    curR = r0;
    curC = c0;
    nExact = n0;
  }
  final cur = evaluate(lum, curR, curC);

  final passE = cur.eAvgLux + _eps >= target;
  final passU0 = cur.u0 + _eps >= u0Req;
  final passUgr =
      ugrReq == null || (cur.ugr != null && cur.ugr! <= ugrReq + _eps);
  final passRa = raReq == null || lum.cri + _eps >= raReq;
  final overlit = cur.eAvgLux > target * _overlitFactor + _eps;

  final findings = <String>[];
  if (!passE) findings.add("need_more");
  if (!passU0) findings.add("uniformity_fail");
  if (!passUgr) findings.add("glare_fail");
  if (!passRa) findings.add("ra_fail");
  if (overlit) findings.add("overlit");

  // --- Computed fixes ---------------------------------------------------
  final suggestions = <Map<String, dynamic>>[];

  void suggestion(String kind, _Eval ev, [double savingW = 0.0]) {
    suggestions.add({
      "kind": kind,
      "luminaire_id": ev.luminaireId,
      "rows": ev.rows,
      "cols": ev.cols,
      "count": ev.count,
      "e_avg_lux": ev.eAvgLux,
      "u0": ev.u0,
      "ugr": ev.ugr,
      "total_power_w": ev.totalPowerW,
      "saving_w": savingW,
      "leni_kwh_m2_year": ev.leniKwhM2Year,
    });
  }

  _Eval? altPassing(Luminaire candidate) {
    final ev = candidateLayout(candidate);
    if (!passesCore(candidate, ev)) return null;
    if (ev.eAvgLux > target * _overlitFactor + _eps) return null;
    return ev;
  }

  if (!passE) {
    suggestion("need_more", fixLayout(lum, curR, curC, true, true));
  }
  if (!passU0) {
    var ev = fixLayout(lum, curR, curC, false, true);
    if (!(passesCore(lum, ev) &&
        ev.eAvgLux <= target * _overlitFactor + _eps)) {
      for (final alt in alts) {
        final altEv = altPassing(alt);
        if (altEv != null) {
          ev = altEv;
          break;
        }
      }
    }
    suggestion("uniformity_fail", ev, cur.totalPowerW - ev.totalPowerW);
  }
  if (overlit) {
    final ev = passesCore(lum, cur) ? shrinkWhilePassing(lum, cur) : cur;
    if (ev.count < cur.count) {
      suggestion("overlit", ev, cur.totalPowerW - ev.totalPowerW);
    }
  }
  if (!passUgr) {
    _Eval? chosen;
    _Eval? best;
    for (final alt in alts) {
      final ev = candidateLayout(alt);
      if (best == null || _ugrOr999(ev.ugr) < _ugrOr999(best.ugr)) {
        best = ev;
      }
      if (passesCore(alt, ev) &&
          ev.eAvgLux <= target * _overlitFactor + _eps) {
        chosen = ev;
        break;
      }
    }
    final pick = chosen ?? best ?? cur;
    suggestion("glare_fail", pick, cur.totalPowerW - pick.totalPowerW);
  }
  if (!passRa) {
    for (final alt in alts) {
      if (alt.cri + _eps < raReq) continue;
      final ev = altPassing(alt);
      if (ev != null) {
        suggestion("ra_fail", ev, cur.totalPowerW - ev.totalPowerW);
        break;
      }
    }
  }
  // Efficacy tip: a materially more efficacious alternative that passes.
  for (final alt in alts) {
    if (alt.efficacyLmPerW >= lum.efficacyLmPerW * _efficacyGain) {
      final ev = altPassing(alt);
      if (ev != null && ev.totalPowerW < cur.totalPowerW) {
        findings.add("efficacy_tip");
        suggestion("efficacy_tip", ev, cur.totalPowerW - ev.totalPowerW);
        break;
      }
    }
  }

  final overallPass = passE && passU0 && passUgr && passRa && !overlit;
  final verdict = overallPass ? "pass" : findings.first;
  // Reported room index uses the true (polygon) area; the photometric
  // UF itself is evaluated on the bounding-box rectangle (documented
  // approximation for traced non-rectangular rooms).
  final roomIndexReport = area / (hm * (length + width));

  // --- Report -----------------------------------------------------------
  final warnings = <String>[];
  if (!passE) warnings.add("warn_advisor_need_more");
  if (!passU0) warnings.add("warn_advisor_uniformity");
  if (!passUgr) warnings.add("warn_advisor_glare");
  if (!passRa) warnings.add("warn_advisor_ra");
  if (overlit) warnings.add("warn_advisor_overlit");
  if (space != null) warnings.add("warn_space_guidance");
  if (lum.verificationStatus == "typical_photometry") {
    warnings.add("warn_photometry_typical");
  } else if (lum.verificationStatus == "published_specs") {
    warnings.add("warn_photometry_published_specs");
  } else if (lum.verificationStatus == "manufacturer_file") {
    warnings.add("warn_manufacturer_file");
  }

  const verdictText = {
    "pass": "PASS - the design meets Eavg, U0, UGR and Ra requirements.",
    "need_more":
        "NEED MORE - average illuminance is below target; add luminaires (see suggestion).",
    "uniformity_fail":
        "UNIFORMITY FAIL - U0 is below requirement; closer spacing (see suggestion).",
    "glare_fail":
        "GLARE FAIL - UGR exceeds the limit; swap to a lower-luminance/shielded model (see suggestion).",
    "ra_fail":
        "COLOUR RENDERING FAIL - Ra is below requirement; swap model (see suggestion).",
    "overlit":
        "OVERLIT - average illuminance exceeds 1.3x target; fewer units save energy (see suggestion).",
  };
  final steps = <String>[
    "Room ${_g(length)} x ${_g(width)} m (A = ${area.toStringAsFixed(2)} m2), hm = ${_g(hm)} m, K = ${roomIndexReport.toStringAsFixed(3)}; reflectances $reflLabel, MF = ${_g(mf)}.",
    "Lumen method: N = E*A/(Phi*UF*MF) = ${_g(target)} x ${area.toStringAsFixed(2)} / (${_g(lum.lumens)} x ${cur.uf.toStringAsFixed(3)} x ${_g(mf)}) = ${nExact.toStringAsFixed(2)}.",
    "Current design: ${cur.cols} cols x ${cur.rows} rows = ${cur.count} x ${lum.nameEn} (${_g(lum.lumens)} lm, ${_g(lum.watts)} W).",
    "Point-by-point: Eavg = ${cur.eAvgLux.toStringAsFixed(1)} lx (target ${_g(target)}), Emin = ${cur.eMinLux.toStringAsFixed(1)}, U0 = ${cur.u0.toStringAsFixed(3)} (required ${_g(u0Req)})"
        "${cur.ugr != null && ugrReq != null ? ", UGR = ${cur.ugr!.toStringAsFixed(1)} (limit ${_g(ugrReq)})" : ""}"
        "${raReq != null ? ", Ra = ${_g(lum.cri)} (required ${_g(raReq)})" : ""}.",
    "Power ${_g(cur.totalPowerW)} W, LPD ${cur.lpdWPerM2.toStringAsFixed(2)} W/m2, simplified LENI ${cur.leniKwhM2Year.toStringAsFixed(2)} kWh/m2/yr (${_g(hours)} h, Fo ${_g(fo)}, Fd ${_g(fd)}).",
    "Verdict: ${verdictText[verdict]}",
    for (final s in suggestions)
      "Suggestion [${s["kind"]}]: ${s["count"]} x ${s["luminaire_id"]} (${s["cols"]}x${s["rows"]}) -> Eavg ${(s["e_avg_lux"] as double).toStringAsFixed(1)} lx, U0 ${(s["u0"] as double).toStringAsFixed(3)}"
          "${s["ugr"] != null ? ", UGR ${(s["ugr"] as double).toStringAsFixed(1)}" : ""}"
          ", ${_g(s["total_power_w"] as double)} W"
          "${(s["saving_w"] as double) > 0 ? " (saves ${_g(s["saving_w"] as double)} W)" : ""}"
          " - computed by re-running the grid + UGR engine on the candidate.",
  ];

  return CalcResult(
    calculator: "lighting_advisor",
    inputs: {
      "Room": "${_g(length)} x ${_g(width)} m",
      if (polygon != null) "Room shape": "polygon (${polygon.length} corners)",
      "Ceiling": "${_g(ceiling)} m",
      "Workplane": "${_g(workplane)} m",
      "Luminaire":
          "${lum.nameEn} (${_g(lum.lumens)} lm, ${_g(lum.watts)} W)",
      if (alts.isNotEmpty)
        "Alternatives": alts.map((a) => a.id).join(", "),
      if (space != null) "Space type": space.nameEn,
      "E target": "${_g(target)} lx",
      "U0 target": _g(u0Req),
      if (ugrReq != null) "UGR limit": _g(ugrReq),
      if (raReq != null) "Ra min": _g(raReq),
      "Layout": "${cur.cols} cols x ${cur.rows} rows",
      "MF": _g(mf),
      "Reflectances": reflLabel,
      "Operating hours": "${_g(hours)} h/yr",
    },
    values: {
      "e_avg_lux": cur.eAvgLux,
      "e_min_lux": cur.eMinLux,
      "e_max_lux": cur.eMaxLux,
      "u0": cur.u0,
      "ugr": cur.ugr ?? 0,
      "target_lux": target,
      "u0_required": u0Req,
      "ugr_limit": ugrReq ?? 0,
      "ra_required": raReq ?? 0,
      "ra_luminaire": lum.cri,
      "e_margin_pct": (cur.eAvgLux / target - 1.0) * 100.0,
      "u0_margin": cur.u0 - u0Req,
      "ugr_margin":
          (ugrReq != null && cur.ugr != null) ? ugrReq - cur.ugr! : 0,
      "pass_eavg": passE ? 1 : 0,
      "pass_u0": passU0 ? 1 : 0,
      "pass_ugr": passUgr ? 1 : 0,
      "pass_ra": passRa ? 1 : 0,
      "overall_pass": overallPass ? 1 : 0,
      "rows": cur.rows.toDouble(),
      "cols": cur.cols.toDouble(),
      "n_installed": cur.count.toDouble(),
      "n_exact": nExact,
      "uf_photometric": cur.uf,
      "room_index_k": roomIndexReport,
      "area_m2": area,
      "total_power_w": cur.totalPowerW,
      "lpd_w_per_m2": cur.lpdWPerM2,
      "leni_kwh_m2_year": cur.leniKwhM2Year,
      "efficacy_lm_per_w": lum.efficacyLmPerW,
      "finding_count": findings.length.toDouble(),
      "suggestion_count": suggestions.length.toDouble(),
    },
    steps: steps,
    assumptions: const [
      "Regular grid layout (wall offset = half spacing), ceiling-mounted at hm; grid verified point-by-point with the uniform interreflected component.",
      "UGR by the CIE 117 tabular method at the room-centre observer (two view directions), as in lighting_ugr.",
      "LENI is a simplified EN 15193 estimate: installed power x operating hours x Fo x Fd / area (no daylight credit unless Fd < 1 is supplied).",
      "Every suggestion was computed by re-running the grid + UGR engine on the candidate layout/model.",
      "Non-rectangular rooms: layout spans the bounding box; positions/grid points outside the polygon are excluded and the polygon area is used for flux averages.",
    ],
    warningKeys: warnings,
    references: const [
      "EN 12464-1 maintained illuminance, uniformity, UGR and Ra per task/area - verify current edition",
      "CIE 117 discomfort glare (UGR tabular method)",
      "EN 15193 LENI (simplified estimate)",
    ],
    clauseRefs: clauseRefsFor("lighting_advisor"),
    ok: overallPass,
    details: {
      "verdict": verdict,
      "findings": findings,
      "suggestions": suggestions,
      "positions": [
        for (final (x, y) in cur.positions) [x, y]
      ],
      "luminaire_id": lum.id,
      "length_m": length,
      "width_m": width,
      "area_m2": area,
      if (walls != null) "walls": walls,
      if (polygon != null)
        "points": [
          for (final (x, y) in polygon) [x, y]
        ],
    },
  );
}
