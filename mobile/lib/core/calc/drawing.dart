/// Drawing Studio mirror (Phase 9) — Dart counterpart of
/// calculation_engine/drawing.py. Plan model, Manhattan routing,
/// validation rules and SVG/DXF generation are kept identical so the
/// shared reference vectors (cases AS-AW in
/// calculation_engine/reference_vectors.json) reproduce in both
/// engines.
///
/// Plans are design-assist layouts, not issued-for-construction
/// drawings — see docs/TABLE_VERIFICATION.md §2.33.
library;

import "dart:math";

import "../lighting/lighting_design.dart";
import "../lighting/luminaire_models.dart";
import "../lighting/luminaire_seed.dart";
import "calc_result.dart";
import "clause_links.dart";
import "fire_elv.dart";
import "panel_design.dart";

const double _eps = 1e-9;
final double _sqrt2 = sqrt(2);
final double _sqrt3 = sqrt(3);

const List<String> deviceKinds = [
  "luminaire",
  "detector",
  "sounder",
  "socket",
  "switch",
  "camera",
];
const List<String> dxfLayers = [
  "A-ROOM",
  "E-LIGHT",
  "E-FIRE",
  "E-POWER",
  "E-ELV",
  "E-CIRCUIT",
  "E-TEXT",
];
const Map<String, String> kindLayer = {
  "luminaire": "E-LIGHT",
  "detector": "E-FIRE",
  "sounder": "E-FIRE",
  "socket": "E-POWER",
  "switch": "E-POWER",
  "camera": "E-ELV",
};
const Map<String, String> kindSymbol = {
  "luminaire": "L",
  "detector": "D",
  "sounder": "S",
  "socket": "SK",
  "switch": "SW",
  "camera": "CAM",
};
const Map<String, String> kindColors = {
  "luminaire": "#f2b705",
  "detector": "#d64541",
  "sounder": "#e67e22",
  "socket": "#2471a3",
  "switch": "#7d3c98",
  "camera": "#148f77",
};

const double defaultSocketLoadW = 200;
const double defaultPanelIkKa = 6;
const double defaultPanelHeightM = 1.6;
const double trunkingDropM = 0.3;
const double minLuminaireSpacingM = 0.5;
const double coverageGridStepM = 0.5;

const Map<String, double> _deviceHeights = {
  "socket": 0.3,
  "switch": 1.2,
  "camera": 2.6,
};
const List<String> _ceilingKinds = ["luminaire", "detector", "sounder"];
const Map<String, double> _deviceLoadsW = {
  "detector": 0.5,
  "sounder": 2.0,
  "switch": 0.0,
  "camera": 15.0,
};

double _round2(double x) => (x * 100 + 1e-7).round() / 100;
double _round3(double x) => (x * 1000 + 1e-7).round() / 1000;
String _fmt(double v) =>
    v == v.roundToDouble() ? "${v.toInt()}" : "$v";

/// Snap a coordinate to the nearest grid multiple (round half up).
double snapToGrid(double value, double gridM) {
  if (gridM <= 0) return value;
  return (value / gridM + 0.5 + _eps).floor() * gridM;
}

// ---------------------------------------------------------------------------
// Plan model
// ---------------------------------------------------------------------------

class PlanOpening {
  final String wall;
  final double offsetM;
  final double widthM;
  final String kind;
  const PlanOpening({
    this.wall = "south",
    this.offsetM = 0,
    this.widthM = 0.9,
    this.kind = "door",
  });
  Map<String, dynamic> toJson() => {
        "wall": wall,
        "offset_m": offsetM,
        "width_m": widthM,
        "kind": kind,
      };
  factory PlanOpening.fromJson(Map<String, dynamic> j) => PlanOpening(
        wall: "${j["wall"] ?? "south"}",
        offsetM: (j["offset_m"] as num?)?.toDouble() ?? 0,
        widthM: (j["width_m"] as num?)?.toDouble() ?? 0.9,
        kind: "${j["kind"] ?? "door"}",
      );
}

class PlanRoom {
  final String id;
  final String name;
  final double x;
  final double y;
  final double lengthM;
  final double widthM;
  final double ceilingHeightM;
  final double workingPlaneHeightM;
  final String useType;
  final double? targetLux;
  final double u0Target;
  final double wallMarginM;
  final List<(double, double)>? polygon;
  final List<PlanOpening> openings;

  const PlanRoom({
    required this.id,
    required this.name,
    this.x = 0,
    this.y = 0,
    required this.lengthM,
    required this.widthM,
    this.ceilingHeightM = 3.0,
    this.workingPlaneHeightM = 0.75,
    this.useType = "custom",
    this.targetLux,
    this.u0Target = 0.6,
    this.wallMarginM = 0.5,
    this.polygon,
    this.openings = const [],
  });

  List<(double, double)> get points =>
      polygon ??
      [(x, y), (x + lengthM, y), (x + lengthM, y + widthM), (x, y + widthM)];

  double get areaM2 {
    final pts = points;
    var total = 0.0;
    for (var i = 0; i < pts.length; i++) {
      final (x1, y1) = pts[i];
      final (x2, y2) = pts[(i + 1) % pts.length];
      total += x1 * y2 - x2 * y1;
    }
    return total.abs() / 2;
  }

  PlanRoom copyWith({
    String? name,
    double? x,
    double? y,
    double? lengthM,
    double? widthM,
    double? ceilingHeightM,
    String? useType,
    double? targetLux,
  }) =>
      PlanRoom(
        id: id,
        name: name ?? this.name,
        x: x ?? this.x,
        y: y ?? this.y,
        lengthM: lengthM ?? this.lengthM,
        widthM: widthM ?? this.widthM,
        ceilingHeightM: ceilingHeightM ?? this.ceilingHeightM,
        workingPlaneHeightM: workingPlaneHeightM,
        useType: useType ?? this.useType,
        targetLux: targetLux ?? this.targetLux,
        u0Target: u0Target,
        wallMarginM: wallMarginM,
        polygon: polygon,
        openings: openings,
      );

  Map<String, dynamic> toJson() => {
        "id": id,
        "name": name,
        "x": x,
        "y": y,
        "length_m": lengthM,
        "width_m": widthM,
        "ceiling_height_m": ceilingHeightM,
        "working_plane_height_m": workingPlaneHeightM,
        "use_type": useType,
        "target_lux": targetLux,
        "u0_target": u0Target,
        "wall_margin_m": wallMarginM,
        if (polygon != null)
          "polygon": [for (final p in polygon!) [p.$1, p.$2]],
        "openings": openings.map((o) => o.toJson()).toList(),
      };

  factory PlanRoom.fromJson(Map<String, dynamic> j) {
    List<(double, double)>? poly;
    var x = (j["x"] as num?)?.toDouble() ?? 0;
    var y = (j["y"] as num?)?.toDouble() ?? 0;
    var length = (j["length_m"] as num?)?.toDouble() ?? 0;
    var width = (j["width_m"] as num?)?.toDouble() ?? 0;
    final rawPoly = j["polygon"];
    if (rawPoly is List && rawPoly.length >= 3) {
      poly = [
        for (final p in rawPoly)
          (((p as List)[0] as num).toDouble(), (p[1] as num).toDouble())
      ];
      final xs = poly.map((p) => p.$1);
      final ys = poly.map((p) => p.$2);
      x = xs.reduce(min);
      y = ys.reduce(min);
      length = xs.reduce(max) - x;
      width = ys.reduce(max) - y;
    }
    final useType = "${j["use_type"] ?? "custom"}";
    SpaceType? space;
    for (final s in spaceTypes) {
      if (s.id == useType) space = s;
    }
    return PlanRoom(
      id: "${j["id"] ?? ""}",
      name: "${j["name"] ?? j["id"] ?? ""}",
      x: x,
      y: y,
      lengthM: length,
      widthM: width,
      ceilingHeightM: (j["ceiling_height_m"] as num?)?.toDouble() ?? 3.0,
      workingPlaneHeightM:
          (j["working_plane_height_m"] as num?)?.toDouble() ?? 0.75,
      useType: useType,
      targetLux:
          (j["target_lux"] as num?)?.toDouble() ?? space?.targetLux,
      u0Target: (j["u0_target"] as num?)?.toDouble() ?? space?.u0Target ?? 0.6,
      wallMarginM: (j["wall_margin_m"] as num?)?.toDouble() ?? 0.5,
      polygon: poly,
      openings: [
        for (final o in (j["openings"] as List? ?? const []))
          PlanOpening.fromJson(Map<String, dynamic>.from(o as Map))
      ],
    );
  }
}

class PlanPanel {
  final String id;
  final String name;
  final double x;
  final double y;
  final double mountingHeightM;
  final double ikKa;
  final int phases;
  const PlanPanel({
    required this.id,
    required this.name,
    required this.x,
    required this.y,
    this.mountingHeightM = defaultPanelHeightM,
    this.ikKa = defaultPanelIkKa,
    this.phases = 3,
  });
  PlanPanel copyWith({double? x, double? y, String? name}) => PlanPanel(
        id: id,
        name: name ?? this.name,
        x: x ?? this.x,
        y: y ?? this.y,
        mountingHeightM: mountingHeightM,
        ikKa: ikKa,
        phases: phases,
      );
  Map<String, dynamic> toJson() => {
        "id": id,
        "name": name,
        "x": x,
        "y": y,
        "mounting_height_m": mountingHeightM,
        "ik_ka": ikKa,
        "phases": phases,
      };
  factory PlanPanel.fromJson(Map<String, dynamic> j) => PlanPanel(
        id: "${j["id"] ?? ""}",
        name: "${j["name"] ?? j["id"] ?? ""}",
        x: (j["x"] as num?)?.toDouble() ?? 0,
        y: (j["y"] as num?)?.toDouble() ?? 0,
        mountingHeightM:
            (j["mounting_height_m"] as num?)?.toDouble() ?? defaultPanelHeightM,
        ikKa: (j["ik_ka"] as num?)?.toDouble() ?? defaultPanelIkKa,
        phases: (j["phases"] as num?)?.toInt() ?? 3,
      );
}

class PlanCircuit {
  final String id;
  final String panelId;
  final String name;
  final double breakerInA;
  final String breakerCurve;
  final int phases;
  final double pf;
  final double voltageV;
  final double? cableSizeMm2;
  final double? peSizeMm2;
  const PlanCircuit({
    required this.id,
    required this.panelId,
    required this.name,
    this.breakerInA = 16,
    this.breakerCurve = "C",
    this.phases = 1,
    this.pf = 0.9,
    double? voltageV,
    this.cableSizeMm2,
    this.peSizeMm2,
  }) : voltageV = voltageV ?? (phases == 3 ? 400 : 230);
  Map<String, dynamic> toJson() => {
        "id": id,
        "panel_id": panelId,
        "name": name,
        "breaker_in_a": breakerInA,
        "breaker_curve": breakerCurve,
        "phases": phases,
        "pf": pf,
        "voltage_v": voltageV,
        "cable_size_mm2": cableSizeMm2,
        "pe_size_mm2": peSizeMm2,
      };
  factory PlanCircuit.fromJson(Map<String, dynamic> j) {
    final phases = (j["phases"] as num?)?.toInt() ?? 1;
    return PlanCircuit(
      id: "${j["id"] ?? ""}",
      panelId: "${j["panel_id"] ?? ""}",
      name: "${j["name"] ?? j["id"] ?? ""}",
      breakerInA: (j["breaker_in_a"] as num?)?.toDouble() ?? 16,
      breakerCurve: "${j["breaker_curve"] ?? "C"}",
      phases: phases,
      pf: (j["pf"] as num?)?.toDouble() ?? 0.9,
      voltageV: (j["voltage_v"] as num?)?.toDouble(),
      cableSizeMm2: (j["cable_size_mm2"] as num?)?.toDouble(),
      peSizeMm2: (j["pe_size_mm2"] as num?)?.toDouble(),
    );
  }
}

class PlanDevice {
  final String id;
  final String kind;
  final String roomId;
  final String? circuitId;
  final double x;
  final double y;
  final double? loadW;
  final double? pf;
  final double? mountingHeightM;
  final String? luminaireId;
  final String? detectorType;

  /// Inline luminaire payload (Phase 13): full luminaire JSON incl.
  /// manufacturer photometry, normalised via [Luminaire.fromJson].
  final Luminaire? luminaire;
  const PlanDevice({
    required this.id,
    required this.kind,
    required this.roomId,
    this.circuitId,
    required this.x,
    required this.y,
    this.loadW,
    this.pf,
    this.mountingHeightM,
    this.luminaireId,
    this.detectorType,
    this.luminaire,
  });
  PlanDevice copyWith(
          {double? x,
          double? y,
          String? circuitId,
          String? roomId,
          Luminaire? luminaire}) =>
      PlanDevice(
        id: id,
        kind: kind,
        roomId: roomId ?? this.roomId,
        circuitId: circuitId ?? this.circuitId,
        x: x ?? this.x,
        y: y ?? this.y,
        loadW: loadW,
        pf: pf,
        mountingHeightM: mountingHeightM,
        luminaireId: luminaire?.id ?? luminaireId,
        detectorType: detectorType,
        luminaire: luminaire ?? this.luminaire,
      );
  Map<String, dynamic> toJson() => {
        "id": id,
        "kind": kind,
        "room_id": roomId,
        "circuit_id": circuitId,
        "x": x,
        "y": y,
        "load_w": loadW,
        "pf": pf,
        "mounting_height_m": mountingHeightM,
        if (kind == "luminaire")
          "luminaire_id": luminaire?.id ?? luminaireId,
        if (kind == "luminaire" && luminaire != null)
          "luminaire": luminaire!.toJson(),
        if (kind == "detector") "detector_type": detectorType,
      };
  factory PlanDevice.fromJson(Map<String, dynamic> j) {
    final kind = "${j["kind"] ?? ""}";
    Luminaire? inline;
    var luminaireId = j["luminaire_id"] as String?;
    final rawLuminaire = j["luminaire"];
    if (kind == "luminaire" && rawLuminaire is Map) {
      inline = Luminaire.fromJson(Map<String, dynamic>.from(rawLuminaire));
      luminaireId = inline.id;
    }
    return PlanDevice(
      id: "${j["id"] ?? ""}",
      kind: kind,
      roomId: "${j["room_id"] ?? ""}",
      circuitId: j["circuit_id"] as String?,
      x: (j["x"] as num?)?.toDouble() ?? 0,
      y: (j["y"] as num?)?.toDouble() ?? 0,
      loadW: (j["load_w"] as num?)?.toDouble(),
      pf: (j["pf"] as num?)?.toDouble(),
      mountingHeightM: (j["mounting_height_m"] as num?)?.toDouble(),
      luminaireId: luminaireId,
      detectorType: j["detector_type"] as String?,
      luminaire: inline,
    );
  }
}

/// One DXF tracing-background segment (plan metres).
class PlanBackgroundSegment {
  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final String layer;
  const PlanBackgroundSegment({
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    this.layer = "A-BACK",
  });
}

/// DXF tracing background layer (Phase 13): imported architectural
/// linework kept under the plan rooms for tracing.
class PlanBackground {
  final List<PlanBackgroundSegment> segments;
  final String source;
  final double? scale;
  const PlanBackground({
    this.segments = const [],
    this.source = "dxf",
    this.scale,
  });
  Map<String, dynamic> toJson() => {
        "segments": [
          for (final s in segments) [s.x1, s.y1, s.x2, s.y2, s.layer]
        ],
        "source": source,
        "scale": scale,
      };
  factory PlanBackground.fromJson(Map<String, dynamic> j) {
    final segments = <PlanBackgroundSegment>[];
    final raw = j["segments"] as List? ?? const [];
    for (var i = 0; i < raw.length; i++) {
      final seg = raw[i];
      if (seg is Map) {
        segments.add(PlanBackgroundSegment(
          x1: (seg["x1"] as num?)?.toDouble() ??
              (throw CalcValidationException(
                  "plan.background.segments[$i][0]", "err_required", "x1 is required")),
          y1: (seg["y1"] as num?)?.toDouble() ??
              (throw CalcValidationException(
                  "plan.background.segments[$i][1]", "err_required", "y1 is required")),
          x2: (seg["x2"] as num?)?.toDouble() ??
              (throw CalcValidationException(
                  "plan.background.segments[$i][2]", "err_required", "x2 is required")),
          y2: (seg["y2"] as num?)?.toDouble() ??
              (throw CalcValidationException(
                  "plan.background.segments[$i][3]", "err_required", "y2 is required")),
          layer: "${seg["layer"] ?? "A-BACK"}",
        ));
      } else if (seg is List && seg.length >= 4) {
        segments.add(PlanBackgroundSegment(
          x1: (seg[0] as num).toDouble(),
          y1: (seg[1] as num).toDouble(),
          x2: (seg[2] as num).toDouble(),
          y2: (seg[3] as num).toDouble(),
          layer: seg.length > 4 ? "${seg[4]}" : "A-BACK",
        ));
      } else {
        throw CalcValidationException("plan.background.segments[$i]",
            "err_range", "must be [x1, y1, x2, y2, layer?]");
      }
    }
    return PlanBackground(
      segments: segments,
      source: "${j["source"] ?? "dxf"}",
      scale: (j["scale"] as num?)?.toDouble(),
    );
  }
}

class FloorPlan {
  final String name;
  final List<PlanRoom> rooms;
  final List<PlanPanel> panels;
  final List<PlanCircuit> circuits;
  final List<PlanDevice> devices;

  /// Optional DXF tracing background (Phase 13).
  final PlanBackground? background;
  const FloorPlan({
    required this.name,
    required this.rooms,
    this.panels = const [],
    this.circuits = const [],
    this.devices = const [],
    this.background,
  });
  FloorPlan copyWith({
    String? name,
    List<PlanRoom>? rooms,
    List<PlanPanel>? panels,
    List<PlanCircuit>? circuits,
    List<PlanDevice>? devices,
    Object? background = _unset,
  }) =>
      FloorPlan(
        name: name ?? this.name,
        rooms: rooms ?? this.rooms,
        panels: panels ?? this.panels,
        circuits: circuits ?? this.circuits,
        devices: devices ?? this.devices,
        background: identical(background, _unset)
            ? this.background
            : background as PlanBackground?,
      );
  static const Object _unset = Object();
  Map<String, dynamic> toJson() => {
        "name": name,
        "rooms": rooms.map((r) => r.toJson()).toList(),
        "panels": panels.map((p) => p.toJson()).toList(),
        "circuits": circuits.map((c) => c.toJson()).toList(),
        "devices": devices.map((d) => d.toJson()).toList(),
        if (background != null) "background": background!.toJson(),
      };
  factory FloorPlan.fromJson(Map<String, dynamic> j) => FloorPlan(
        name: "${j["name"] ?? "Floor plan"}",
        rooms: [
          for (final r in (j["rooms"] as List? ?? const []))
            PlanRoom.fromJson(Map<String, dynamic>.from(r as Map))
        ],
        panels: [
          for (final p in (j["panels"] as List? ?? const []))
            PlanPanel.fromJson(Map<String, dynamic>.from(p as Map))
        ],
        circuits: [
          for (final c in (j["circuits"] as List? ?? const []))
            PlanCircuit.fromJson(Map<String, dynamic>.from(c as Map))
        ],
        devices: [
          for (final d in (j["devices"] as List? ?? const []))
            PlanDevice.fromJson(Map<String, dynamic>.from(d as Map))
        ],
        background: j["background"] is Map
            ? PlanBackground.fromJson(
                Map<String, dynamic>.from(j["background"] as Map))
            : null,
      );
}

// ---------------------------------------------------------------------------
// Validation helpers
// ---------------------------------------------------------------------------

void _fail(String field, String message) =>
    throw CalcValidationException(field, "err_range", message);

FloorPlan validatePlan(FloorPlan plan) {
  if (plan.rooms.isEmpty) _fail("plan.rooms", "At least one room is required");
  final roomIds = <String>{};
  for (final r in plan.rooms) {
    if (r.id.trim().isEmpty) _fail("plan.rooms.id", "Room id is required");
    if (!roomIds.add(r.id)) _fail("plan.rooms", "Room ids must be unique");
    if (r.lengthM <= 0 || r.widthM <= 0) {
      _fail("plan.rooms.${r.id}", "Room dimensions must be > 0");
    }
    if (r.ceilingHeightM <= 0) _fail("ceiling_height_m", "Ceiling height > 0");
    if (r.workingPlaneHeightM >= r.ceilingHeightM) {
      _fail("working_plane_height_m", "Workplane must be below the ceiling");
    }
    if (r.useType != "custom" &&
        !spaceTypes.any((s) => s.id == r.useType)) {
      _fail("use_type", "Unknown use type ${r.useType}");
    }
    if (r.wallMarginM < 0 ||
        r.wallMarginM >= min(r.lengthM, r.widthM) / 2) {
      _fail("wall_margin_m", "Wall margin out of range");
    }
  }
  final panelIds = <String>{};
  for (final p in plan.panels) {
    if (!panelIds.add(p.id)) _fail("plan.panels", "Panel ids must be unique");
    if (p.ikKa <= 0) _fail("ik_ka", "Ik must be > 0");
    if (p.phases != 1 && p.phases != 3) _fail("phases", "Phases must be 1 or 3");
  }
  final circuitIds = <String>{};
  for (final c in plan.circuits) {
    if (!circuitIds.add(c.id)) _fail("plan.circuits", "Circuit ids must be unique");
    if (!panelIds.contains(c.panelId)) {
      _fail("plan.circuits.panel_id", "Unknown panel ${c.panelId}");
    }
    if (c.breakerInA <= 0) _fail("breaker_in_a", "Breaker rating > 0");
    if (c.pf <= 0 || c.pf > 1) _fail("pf", "pf must be in (0,1]");
  }
  final deviceIds = <String>{};
  for (final d in plan.devices) {
    if (!deviceIds.add(d.id)) _fail("plan.devices", "Device ids must be unique");
    if (!deviceKinds.contains(d.kind)) _fail("kind", "Unknown kind ${d.kind}");
    if (!roomIds.contains(d.roomId)) {
      _fail("plan.devices.room_id", "Unknown room ${d.roomId}");
    }
    if (d.circuitId != null && !circuitIds.contains(d.circuitId)) {
      _fail("plan.devices.circuit_id", "Unknown circuit ${d.circuitId}");
    }
    if (d.kind == "detector" &&
        !detectorGuidance.containsKey(d.detectorType ?? "smoke")) {
      _fail("detector_type", "Detector type must be smoke or heat");
    }
    if (d.luminaire != null && d.luminaire!.id.trim().isEmpty) {
      _fail("plan.devices.luminaire.id", "Inline luminaire id is required");
    }
  }
  final background = plan.background;
  if (background != null) {
    if (background.segments.length > 5000) {
      _fail("plan.background.segments", "at most 5000 segments");
    }
    for (var i = 0; i < background.segments.length; i++) {
      final s = background.segments[i];
      for (final v in [s.x1, s.y1, s.x2, s.y2]) {
        if (v.isNaN || v.isInfinite) {
          _fail("plan.background.segments[$i]", "coordinates must be numbers");
        }
      }
    }
  }
  return plan;
}

bool pointInPolygon(double x, double y, List<(double, double)> points) {
  var inside = false;
  final n = points.length;
  for (var i = 0; i < n; i++) {
    final (x1, y1) = points[i];
    final (x2, y2) = points[(i + 1) % n];
    if ((y1 > y) != (y2 > y)) {
      final xCross = x1 + (y - y1) * (x2 - x1) / (y2 - y1);
      if (x < xCross) inside = !inside;
    }
  }
  if (!inside) {
    for (var i = 0; i < n; i++) {
      final (x1, y1) = points[i];
      final (x2, y2) = points[(i + 1) % n];
      if (x >= min(x1, x2) - _eps &&
          x <= max(x1, x2) + _eps &&
          y >= min(y1, y2) - _eps &&
          y <= max(y1, y2) + _eps) {
        final cross = (x - x1) * (y2 - y1) - (y - y1) * (x2 - x1);
        if (cross.abs() <= 1e-7) return true;
      }
    }
  }
  return inside;
}

double _deviceHeight(PlanDevice d, PlanRoom room) {
  if (d.mountingHeightM != null) return d.mountingHeightM!;
  if (_ceilingKinds.contains(d.kind)) return room.ceilingHeightM;
  return _deviceHeights[d.kind]!;
}

double _deviceLoadW(PlanDevice d, double socketLoadW) {
  if (d.loadW != null) return d.loadW!;
  if (d.kind == "luminaire") {
    if (d.luminaire != null) return d.luminaire!.watts;
    return seedLuminaireById[d.luminaireId ?? ""]?.watts ?? 0;
  }
  if (d.kind == "socket") return socketLoadW;
  return _deviceLoadsW[d.kind]!;
}

double _routeHeight(FloorPlan plan, double? routeHeightM) {
  if (routeHeightM != null) {
    if (routeHeightM <= 0) _fail("route_height_m", "Route height > 0");
    return routeHeightM;
  }
  return plan.rooms.map((r) => r.ceilingHeightM).reduce(max) - trunkingDropM;
}

// ---------------------------------------------------------------------------
// Auto-layout assist
// ---------------------------------------------------------------------------

CalcResult suggestLayout({
  required PlanRoom room,
  Luminaire? luminaire,
  String? luminaireId,
  double? targetLux,
  String? spaceType,
  bool includeDetectors = true,
  String detectorType = "smoke",
  double gridSnapM = 0.25,
  double maintenanceFactor = 0.8,
  String reflectanceSet = "70/50/20",
}) {
  final r = room;
  if (r.lengthM <= 0 || r.widthM <= 0) _fail("room", "Room dimensions > 0");
  if (gridSnapM < 0) _fail("grid_snap_m", "Snap grid >= 0");
  final dtype = detectorType.trim().toLowerCase();
  if (!detectorGuidance.containsKey(dtype)) {
    _fail("detector_type", "Detector type must be smoke or heat");
  }
  final lum = luminaire ??
      seedLuminaireById[luminaireId ?? "led_panel_600x600_36w"] ??
      (throw const CalcValidationException(
          "luminaire_id", "err_choice", "Unknown luminaire"));
  final space = spaceType ??
      (spaceTypes.any((s) => s.id == r.useType) ? r.useType : null);
  final target = targetLux ?? r.targetLux;
  final layout = calculateLayout(
    lengthM: r.lengthM,
    widthM: r.widthM,
    ceilingM: r.ceilingHeightM,
    workplaneM: r.workingPlaneHeightM,
    luminaire: lum,
    spaceTypeId: space,
    targetLux: target,
    maintenanceFactor: maintenanceFactor,
    reflectanceSet: reflectanceSet,
    wallMarginM: r.wallMarginM,
  );
  final lv = layout.result.values;
  final devices = <PlanDevice>[];
  for (var i = 0; i < layout.positions.length; i++) {
    final (px, py) = layout.positions[i];
    devices.add(PlanDevice(
      id: "${r.id}-L${i + 1}",
      kind: "luminaire",
      roomId: r.id,
      x: _round3(snapToGrid(r.x + px, gridSnapM)),
      y: _round3(snapToGrid(r.y + py, gridSnapM)),
      luminaireId: lum.id,
    ));
  }
  var detectorCount = 0;
  var detRows = 0, detCols = 0;
  var detSpacing = 0.0;
  final warnings = <String>[...layout.result.warningKeys];
  final steps = <String>[
    "Room ${r.name} ${_fmt(r.lengthM)} x ${_fmt(r.widthM)} m (${r.areaM2.toStringAsFixed(1)} m2), ceiling ${_fmt(r.ceilingHeightM)} m.",
    "Lighting layout: ${lv["cols"]!.round()} cols x ${lv["rows"]!.round()} rows = ${lv["n_installed"]!.round()} x ${lum.id} -> Eavg ${lv["e_avg_lux"]!.toStringAsFixed(0)} lx, U0 ${lv["u0"]!.toStringAsFixed(2)}.",
  ];
  if (includeDetectors) {
    final det = calculateDetectorLayout(
      lengthM: r.lengthM,
      widthM: r.widthM,
      ceilingHeightM: r.ceilingHeightM,
      detectorType: dtype,
    );
    final outcome = DetectorLayoutOutcome.fromResult(det);
    detectorCount = det.values["n_detectors"]!.round();
    detRows = det.values["rows"]!.round();
    detCols = det.values["cols"]!.round();
    detSpacing = det.values["spacing_x_m"]!;
    for (var i = 0; i < outcome.positions.length; i++) {
      final (px, py) = outcome.positions[i];
      devices.add(PlanDevice(
        id: "${r.id}-D${i + 1}",
        kind: "detector",
        roomId: r.id,
        x: _round3(snapToGrid(r.x + px, gridSnapM)),
        y: _round3(snapToGrid(r.y + py, gridSnapM)),
        detectorType: dtype,
      ));
    }
    steps.add(
        "Detector layout: $detCols cols x $detRows rows = $detectorCount $dtype detector(s), spacing ${det.values["spacing_x_m"]!.toStringAsFixed(2)} x ${det.values["spacing_y_m"]!.toStringAsFixed(2)} m.");
    warnings.addAll(det.warningKeys);
  }
  if (gridSnapM > 0) steps.add("Positions snapped to a ${_fmt(gridSnapM)} m grid.");
  warnings.add("warn_drawing_assist");

  return CalcResult(
    calculator: "drawing_suggest_layout",
    inputs: {
      "Room": "${r.name} ${_fmt(r.lengthM)} x ${_fmt(r.widthM)} m",
      "Luminaire": lum.id,
      "Target": "${target ?? lv["target_lux"] ?? ""} lx",
    },
    values: {
      "luminaire_count": lv["n_installed"]!,
      "detector_count": detectorCount.toDouble(),
      "rows": lv["rows"]!,
      "cols": lv["cols"]!,
      "detector_rows": detRows.toDouble(),
      "detector_cols": detCols.toDouble(),
      "detector_spacing_m": detSpacing,
      "e_avg_lux": lv["e_avg_lux"]!,
      "e_min_lux": lv["e_min_lux"]!,
      "u0": lv["u0"]!,
      "target_lux": target ?? 0,
      "total_power_w": lv["total_power_w"]!,
      "device_count": devices.length.toDouble(),
    },
    steps: steps,
    assumptions: const [
      "Luminaire grid: Phase 3 layout assistant verified by the point-by-point lux grid.",
      "Detector grid: Phase 6 EN 54-14 guidance bands; coverage is re-checked by plan validation.",
      "Suggested devices carry no circuit assignment — assign circuits, then route and validate.",
    ],
    warningKeys: warnings,
    references: const [
      "EN 12464-1 lighting guidance (metadata level, Phase 3)",
      "EN 54-14 detector spacing guidance (metadata level, Phase 6)",
    ],
    clauseRefs: clauseRefsFor("drawing_suggest_layout"),
    ok: layout.result.ok,
    details: {
      "devices": devices.map((d) => d.toJson()).toList(),
      "room": r.toJson(),
    },
  );
}

// ---------------------------------------------------------------------------
// Cable routing
// ---------------------------------------------------------------------------

class _RoutedCircuit {
  final PlanCircuit circuit;
  final PlanPanel panel;
  final List<PlanDevice> devices;
  final double horizontalM;
  final double dropsM;
  final double riserM;
  final double lengthM;
  final int bends;
  final List<Map<String, dynamic>> segments;
  const _RoutedCircuit(this.circuit, this.panel, this.devices, this.horizontalM,
      this.dropsM, this.riserM, this.lengthM, this.bends, this.segments);
  Map<String, dynamic> toJson() => {
        "circuit_id": circuit.id,
        "circuit_name": circuit.name,
        "panel_id": panel.id,
        "panel_name": panel.name,
        "device_count": devices.length,
        "device_ids": devices.map((d) => d.id).toList(),
        "horizontal_m": _round3(horizontalM),
        "drops_m": _round3(dropsM),
        "riser_m": _round3(riserM),
        "length_m": _round3(lengthM),
        "bends": bends,
        "segments": segments,
        "phases": circuit.phases,
        "cable_size_mm2": circuit.cableSizeMm2,
        "pe_size_mm2": circuit.peSizeMm2,
      };
}

({List<_RoutedCircuit> circuits, double total, double horizontal, double vertical, int bends, List<String> unrouted})
    _routePlan(FloorPlan plan, double routeHeight) {
  final rooms = {for (final r in plan.rooms) r.id: r};
  final panels = {for (final p in plan.panels) p.id: p};
  final out = <_RoutedCircuit>[];
  var total = 0.0, totalH = 0.0, totalV = 0.0;
  var totalBends = 0;
  final unrouted = [
    for (final d in plan.devices)
      if (d.circuitId == null) d.id
  ];
  for (final circuit in plan.circuits) {
    final panel = panels[circuit.panelId]!;
    final devices = plan.devices.where((d) => d.circuitId == circuit.id).toList()
      ..sort((a, b) {
        final da = (a.x - panel.x).abs() + (a.y - panel.y).abs();
        final db = (b.x - panel.x).abs() + (b.y - panel.y).abs();
        final c = da.compareTo(db);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    var horizontal = 0.0;
    var bends = 0;
    final segments = <Map<String, dynamic>>[];
    var cx = panel.x, cy = panel.y;
    for (final d in devices) {
      final dx = (d.x - cx).abs(), dy = (d.y - cy).abs();
      final leg = dx + dy;
      horizontal += leg;
      if (dx > _eps && dy > _eps) bends++;
      segments.add({
        "from_x": cx, "from_y": cy, "to_x": d.x, "to_y": d.y,
        "length_m": _round3(leg), "device_id": d.id,
      });
      cx = d.x;
      cy = d.y;
    }
    var drops = 0.0;
    for (final d in devices) {
      final drop = (routeHeight - _deviceHeight(d, rooms[d.roomId]!)).abs();
      drops += drop;
      if (drop > _eps) bends++;
    }
    final riser =
        devices.isEmpty ? 0.0 : (routeHeight - panel.mountingHeightM).abs();
    if (devices.isNotEmpty) bends++;
    final length = horizontal + drops + riser;
    total += length;
    totalH += horizontal;
    totalV += drops + riser;
    totalBends += bends;
    out.add(_RoutedCircuit(
        circuit, panel, devices, horizontal, drops, riser, length, bends, segments));
  }
  return (
    circuits: out,
    total: total,
    horizontal: totalH,
    vertical: totalV,
    bends: totalBends,
    unrouted: unrouted
  );
}

String _conduitCode(int deviceCount) =>
    deviceCount <= 4 ? "CONDUIT-20" : deviceCount <= 8 ? "CONDUIT-25" : "CONDUIT-32";

CalcResult routeCables(FloorPlan plan,
    {double? routeHeightM, double wastePct = 10}) {
  final p = validatePlan(plan);
  if (wastePct < 0 || wastePct > 50) _fail("waste_pct", "Waste must be 0-50%");
  final routeH = _routeHeight(p, routeHeightM);
  final routed = _routePlan(p, routeH);
  final warnings = <String>["warn_drawing_assist"];
  if (routed.unrouted.isNotEmpty) warnings.add("warn_drawing_unrouted");
  if (routed.circuits.any((c) => c.devices.isEmpty)) {
    warnings.add("warn_drawing_empty_circuit");
  }

  final items = <Map<String, dynamic>>[];
  void add(String code, double qty, String section, String source,
      [String note = ""]) {
    if (qty > 0) {
      items.add({
        "code": code,
        "qty": _round2(qty),
        "section": section,
        "source": source,
        "note": note,
      });
    }
  }

  var trunking = 0.0;
  final conduitByCode = <String, double>{};
  for (final c in routed.circuits) {
    trunking += c.horizontalM;
    final code = _conduitCode(c.devices.length);
    conduitByCode[code] = (conduitByCode[code] ?? 0) + c.dropsM + c.riserM;
    final size = c.circuit.cableSizeMm2;
    if (size != null) {
      final cores = c.circuit.phases == 3 ? 5 : 3;
      add("CAB-${_fmt(size)}-${cores}C",
          c.lengthM * (1 + wastePct / 100), "cables",
          "${c.panel.name} / ${c.circuit.name}",
          "routed ${_fmt(_round3(c.lengthM))} m + ${_fmt(wastePct)}% waste (drawing plan)");
    }
  }
  add("TRUNK-50", trunking * (1 + wastePct / 100), "cables", "drawing plan",
      "horizontal trunking runs ${trunking.toStringAsFixed(1)} m + ${_fmt(wastePct)}% waste");
  for (final code in conduitByCode.keys.toList()..sort()) {
    add(code, conduitByCode[code]! * (1 + wastePct / 100), "cables",
        "drawing plan", "drops + risers + ${_fmt(wastePct)}% waste");
  }
  add("JBOX", routed.bends.toDouble(), "cables", "drawing plan",
      "one junction box per bend / drop top / panel exit");
  add("SKT-13A",
      p.devices.where((d) => d.kind == "socket").length.toDouble(),
      "panels", "drawing plan", "placed socket outlets");
  add("SW-1G", p.devices.where((d) => d.kind == "switch").length.toDouble(),
      "panels", "drawing plan", "placed switches");

  final deviceCounts = <String, int>{};
  for (final d in p.devices) {
    deviceCounts[d.kind] = (deviceCounts[d.kind] ?? 0) + 1;
  }

  final steps = <String>[
    "Route height ${routeH.toStringAsFixed(2)} m; ${routed.circuits.length} circuit(s), ${routed.circuits.fold(0, (a, c) => a + c.devices.length)} routed device(s).",
    for (final c in routed.circuits)
      "${c.panel.name} / ${c.circuit.name}: horizontal ${c.horizontalM.toStringAsFixed(2)} m + drops ${c.dropsM.toStringAsFixed(2)} m + riser ${c.riserM.toStringAsFixed(2)} m = ${c.lengthM.toStringAsFixed(2)} m (${c.bends} bends).",
    "Total routed cable ${routed.total.toStringAsFixed(2)} m; trunking ${trunking.toStringAsFixed(2)} m; junction boxes ${routed.bends}.",
  ];

  return CalcResult(
    calculator: "drawing_route",
    inputs: {
      "Plan": p.name,
      "Route height": "${routeH.toStringAsFixed(2)} m",
      "Waste": "${_fmt(wastePct)} %",
    },
    values: {
      "circuit_count": routed.circuits.length.toDouble(),
      "total_length_m": _round3(routed.total),
      "horizontal_m": _round3(routed.horizontal),
      "vertical_m": _round3(routed.vertical),
      "trunking_m": _round3(trunking),
      "total_bends": routed.bends.toDouble(),
      "junction_boxes": routed.bends.toDouble(),
      "unrouted_device_count": routed.unrouted.length.toDouble(),
      "item_count": items.length.toDouble(),
      "route_height_m": routeH,
    },
    steps: steps,
    assumptions: const [
      "Routing: Manhattan chain panel -> devices ordered by Manhattan distance from the panel; horizontal runs at the route height in trunking, vertical drops/risers in conduit.",
      "Conduit size class by circuit device count (<=4: 20 mm, <=8: 25 mm, else 32 mm) — verify fill against the selected cable sizes.",
      "Routed lengths replace panel-design length estimates in the BOQ takeoff for circuits with matching names.",
    ],
    warningKeys: warnings,
    references: const [
      "Manhattan routing estimate from placed plan coordinates (Phase 9)",
      "Phase 8 BOQ takeoff consumes these routed lengths and accessories",
    ],
    clauseRefs: clauseRefsFor("drawing_route"),
    ok: routed.total > 0 && routed.unrouted.isEmpty,
    details: {
      "circuits": routed.circuits.map((c) => c.toJson()).toList(),
      "device_counts": deviceCounts,
      "takeoff_items": items,
      "plan": p.toJson(),
    },
  );
}

// ---------------------------------------------------------------------------
// Plan validation
// ---------------------------------------------------------------------------

(double, double, bool) _detectorBand(String type, double ceilingM) {
  final bands = detectorGuidance[type]!;
  for (final (maxH, a, s) in bands) {
    if (ceilingM <= maxH + _eps) return (a, s, true);
  }
  return (bands.last.$2, bands.last.$3, false);
}

Map<String, dynamic> _detectorCoverage(PlanRoom room, List<PlanDevice> detectors) {
  final points = room.points;
  final margin = room.wallMarginM;
  final x0 = room.x + margin, y0 = room.y + margin;
  final x1 = room.x + room.lengthM - margin;
  final y1 = room.y + room.widthM - margin;
  var worst = 0.0;
  var worstX = x0, worstY = y0;
  var checked = 0, uncovered = 0;
  var radius = 0.0;
  if (detectors.isNotEmpty) {
    final band = _detectorBand(
        detectors.first.detectorType ?? "smoke", room.ceilingHeightM);
    radius = band.$2 / _sqrt2;
  }
  final nx = max(2, ((x1 - x0) / coverageGridStepM).round() + 1);
  final ny = max(2, ((y1 - y0) / coverageGridStepM).round() + 1);
  for (var iy = 0; iy < ny; iy++) {
    for (var ix = 0; ix < nx; ix++) {
      final gx = x0 + (x1 - x0) * ix / (nx - 1);
      final gy = y0 + (y1 - y0) * iy / (ny - 1);
      if (!pointInPolygon(gx, gy, points)) continue;
      checked++;
      if (detectors.isEmpty) {
        uncovered++;
        continue;
      }
      var dist = double.infinity;
      for (final d in detectors) {
        dist = min(dist, sqrt(pow(gx - d.x, 2) + pow(gy - d.y, 2)));
      }
      if (dist > worst) {
        worst = dist;
        worstX = gx;
        worstY = gy;
      }
      if (dist > radius + _eps) uncovered++;
    }
  }
  return {
    "worst_distance_m": _round3(worst),
    "worst_x": _round2(worstX),
    "worst_y": _round2(worstY),
    "coverage_radius_m": _round3(radius),
    "points_checked": checked,
    "uncovered_points": uncovered,
    "ok": detectors.isNotEmpty && uncovered == 0,
  };
}

CalcResult validatePlanCalc(
  FloorPlan plan, {
  double? routeHeightM,
  double socketLoadW = defaultSocketLoadW,
  double maintenanceFactor = 0.8,
  String reflectanceSet = "70/50/20",
  bool runPanelChecks = true,
}) {
  final p = validatePlan(plan);
  if (socketLoadW < 0) _fail("socket_load_w", "Socket load >= 0");
  final routeH = _routeHeight(p, routeHeightM);
  final routed = _routePlan(p, routeH);
  final routedByCircuit = {for (final c in routed.circuits) c.circuit.id: c};
  final rooms = {for (final r in p.rooms) r.id: r};
  final issues = <Map<String, dynamic>>[];

  void issue(String severity, String code, String message,
      {String? deviceId, String? roomId, String? circuitId}) {
    issues.add({
      "severity": severity,
      "code": code,
      "message": message,
      if (deviceId != null) "device_id": deviceId,
      if (roomId != null) "room_id": roomId,
      if (circuitId != null) "circuit_id": circuitId,
    });
  }

  for (final d in p.devices) {
    final room = rooms[d.roomId]!;
    if (!pointInPolygon(d.x, d.y, room.points)) {
      issue("error", "device_outside_room",
          "${d.id} (${d.kind}) at (${_fmt(d.x)}, ${_fmt(d.y)}) is outside room ${room.name}",
          deviceId: d.id, roomId: room.id);
    }
    if (d.circuitId == null) {
      issue("warning", "device_no_circuit",
          "${d.id} (${d.kind}) has no circuit assignment",
          deviceId: d.id, roomId: room.id);
    }
  }

  final roomReports = <Map<String, dynamic>>[];
  var luxOk = 0, luxChecked = 0, covOk = 0, covChecked = 0;
  for (final room in p.rooms) {
    final devices = p.devices.where((d) => d.roomId == room.id).toList();
    final luminaires = devices.where((d) => d.kind == "luminaire").toList();
    final detectors = devices.where((d) => d.kind == "detector").toList();
    final report = <String, dynamic>{
      "room_id": room.id,
      "room_name": room.name,
      "area_m2": _round2(room.areaM2),
      "luminaire_count": luminaires.length,
      "detector_count": detectors.length,
      "device_count": devices.length,
    };
    for (var i = 0; i < luminaires.length; i++) {
      for (var j = i + 1; j < luminaires.length; j++) {
        final dist = sqrt(pow(luminaires[i].x - luminaires[j].x, 2) +
            pow(luminaires[i].y - luminaires[j].y, 2));
        if (dist < minLuminaireSpacingM - _eps) {
          issue("warning", "luminaire_spacing",
              "${luminaires[i].id} and ${luminaires[j].id} are ${dist.toStringAsFixed(2)} m apart (< ${_fmt(minLuminaireSpacingM)} m minimum spacing guidance)",
              roomId: room.id, deviceId: luminaires[j].id);
        }
      }
    }
    if (detectors.isNotEmpty) {
      covChecked++;
      final (bandArea, bandSpacing, heightOk) = _detectorBand(
          detectors.first.detectorType ?? "smoke", room.ceilingHeightM);
      if (!heightOk) {
        issue("warning", "detector_ceiling_height",
            "${room.name}: ceiling ${_fmt(room.ceilingHeightM)} m exceeds point-detector guidance",
            roomId: room.id);
      }
      final areaPer = room.areaM2 / detectors.length;
      if (areaPer > bandArea + _eps) {
        issue("error", "detector_area",
            "${room.name}: ${areaPer.toStringAsFixed(1)} m2/detector exceeds the ${_fmt(bandArea)} m2 guidance",
            roomId: room.id);
      }
      for (final d in detectors) {
        final wallDist = [
          d.x - room.x,
          room.x + room.lengthM - d.x,
          d.y - room.y,
          room.y + room.widthM - d.y,
        ].reduce(min);
        if (wallDist < minWallDistanceM - _eps) {
          issue("warning", "detector_wall_distance",
              "${d.id} is ${wallDist.toStringAsFixed(2)} m from a wall (< ${_fmt(minWallDistanceM)} m)",
              roomId: room.id, deviceId: d.id);
        }
        if (wallDist > bandSpacing / 2 + _eps) {
          issue("error", "detector_wall_distance_max",
              "${d.id} is ${wallDist.toStringAsFixed(2)} m from the nearest wall (> ${_fmt(bandSpacing / 2)} m guidance)",
              roomId: room.id, deviceId: d.id);
        }
      }
      for (var i = 0; i < detectors.length; i++) {
        for (var j = i + 1; j < detectors.length; j++) {
          final dist = sqrt(pow(detectors[i].x - detectors[j].x, 2) +
              pow(detectors[i].y - detectors[j].y, 2));
          if (dist > bandSpacing + _eps) {
            issue("error", "detector_spacing",
                "${detectors[i].id} to ${detectors[j].id} spacing ${dist.toStringAsFixed(2)} m exceeds the ${_fmt(bandSpacing)} m guidance",
                roomId: room.id, deviceId: detectors[j].id);
          }
        }
      }
      final coverage = _detectorCoverage(room, detectors);
      report.addAll({
        "detector_area_per_m2": _round2(areaPer),
        "detector_spacing_limit_m": bandSpacing,
        "coverage_worst_distance_m": coverage["worst_distance_m"],
        "coverage_radius_m": coverage["coverage_radius_m"],
        "coverage_uncovered_points": coverage["uncovered_points"],
        "coverage_ok": (coverage["ok"] as bool) ? 1 : 0,
      });
      if (coverage["ok"] as bool) {
        covOk++;
      } else {
        issue("error", "detector_coverage",
            "${room.name}: worst point (${coverage["worst_x"]}, ${coverage["worst_y"]}) is ${(coverage["worst_distance_m"] as double).toStringAsFixed(2)} m from the nearest detector (coverage radius ${(coverage["coverage_radius_m"] as double).toStringAsFixed(2)} m); ${coverage["uncovered_points"]} grid point(s) uncovered",
            roomId: room.id);
      }
    }
    if (luminaires.isNotEmpty && room.targetLux != null) {
      luxChecked++;
      final byLuminaire = <String, List<PlanDevice>>{};
      for (final d in luminaires) {
        byLuminaire
            .putIfAbsent(d.luminaire?.id ?? d.luminaireId ?? "", () => [])
            .add(d);
      }
      if (byLuminaire.length > 1) {
        issue("warning", "mixed_luminaires",
            "${room.name}: mixed luminaire types — lux grid uses the majority type only",
            roomId: room.id);
      }
      final mainId = byLuminaire.entries
          .reduce((a, b) => b.value.length > a.value.length ? b : a)
          .key;
      Luminaire? inlineLum;
      for (final d in byLuminaire[mainId]!) {
        if (d.luminaire != null) {
          inlineLum = d.luminaire;
          break;
        }
      }
      final lum = inlineLum ?? seedLuminaireById[mainId];
      if (lum == null) {
        issue("error", "lux_check_failed",
            "${room.name}: unknown luminaire $mainId", roomId: room.id);
      } else {
        try {
          final grid = calculatePointGrid(
            lengthM: room.lengthM,
            widthM: room.widthM,
            ceilingM: room.ceilingHeightM,
            workplaneM: room.workingPlaneHeightM,
            luminaire: lum,
            positions: [
              for (final d in byLuminaire[mainId]!)
                (d.x - room.x, d.y - room.y)
            ],
            maintenanceFactor: maintenanceFactor,
            reflectanceSet: reflectanceSet,
            targetLux: room.targetLux,
            u0Target: room.u0Target,
            wallMarginM: room.wallMarginM,
          );
          final gv = grid.result.values;
          report.addAll({
            "e_avg_lux": _round2(gv["e_avg_lux"]!),
            "e_min_lux": _round2(gv["e_min_lux"]!),
            "u0": (gv["u0"]! * 10000).round() / 10000,
            "target_lux": room.targetLux,
            "lux_ok": grid.result.ok ? 1 : 0,
          });
          if (grid.result.ok) {
            luxOk++;
          } else {
            issue("error", "lux_below_target",
                "${room.name}: Eavg ${gv["e_avg_lux"]!.toStringAsFixed(0)} lx / U0 ${gv["u0"]!.toStringAsFixed(2)} against target ${_fmt(room.targetLux!)} lx / U0 ${_fmt(room.u0Target)}",
                roomId: room.id);
          }
        } on CalcValidationException catch (e) {
          issue("error", "lux_check_failed",
              "${room.name}: lux recomputation failed (${e.field}: ${e.message})",
              roomId: room.id);
        }
      }
    }
    roomReports.add(report);
  }

  final circuitReports = <Map<String, dynamic>>[];
  var overloaded = 0;
  for (final circuit in p.circuits) {
    final devices = p.devices.where((d) => d.circuitId == circuit.id).toList();
    final loadW = devices.fold(0.0, (a, d) => a + _deviceLoadW(d, socketLoadW));
    final ib = loadW <= 0
        ? 0.0
        : circuit.phases == 3
            ? loadW / (_sqrt3 * circuit.voltageV * circuit.pf)
            : loadW / (circuit.voltageV * circuit.pf);
    final loadOk = ib <= circuit.breakerInA + _eps;
    if (!loadOk) {
      overloaded++;
      issue("error", "circuit_overload",
          "${circuit.name}: Ib ${ib.toStringAsFixed(2)} A exceeds breaker In ${_fmt(circuit.breakerInA)} A (${loadW.toStringAsFixed(0)} W placed load)",
          circuitId: circuit.id);
    } else if (ib > 0.8 * circuit.breakerInA && devices.isNotEmpty) {
      issue("warning", "circuit_loaded",
          "${circuit.name}: Ib ${ib.toStringAsFixed(2)} A is above 80% of In ${_fmt(circuit.breakerInA)} A — check continuous-load and spare-capacity practice",
          circuitId: circuit.id);
    }
    circuitReports.add({
      "circuit_id": circuit.id,
      "circuit_name": circuit.name,
      "panel_id": circuit.panelId,
      "device_count": devices.length,
      "load_w": _round2(loadW),
      "ib_a": _round3(ib),
      "breaker_in_a": circuit.breakerInA,
      "load_ok": loadOk ? 1 : 0,
      "routed_length_m": _round3(routedByCircuit[circuit.id]!.lengthM),
      "panel_check_ok": null,
    });
  }

  var panelChecksRun = 0, panelChecksFailed = 0;
  if (runPanelChecks) {
    for (final panel in p.panels) {
      final entries = <(PlanCircuit, PanelCircuit)>[];
      for (final circuit in p.circuits) {
        if (circuit.panelId != panel.id) continue;
        final devices =
            p.devices.where((d) => d.circuitId == circuit.id).toList();
        final loadW =
            devices.fold(0.0, (a, d) => a + _deviceLoadW(d, socketLoadW));
        if (loadW <= 0) continue;
        final length = routedByCircuit[circuit.id]!.lengthM;
        if (length <= 0) continue;
        entries.add((
          circuit,
          PanelCircuit(
            name: circuit.name,
            loadKw: loadW / 1000,
            pf: circuit.pf,
            phases: circuit.phases,
            lengthM: length,
            breakerInA: circuit.breakerInA,
            breakerCurve: circuit.breakerCurve,
            cableSizeMm2: circuit.cableSizeMm2,
            peSizeMm2: circuit.peSizeMm2,
          )
        ));
      }
      if (entries.isEmpty) continue;
      try {
        final outcome = designPanel(
          panel: PanelConfig(
            name: panel.name,
            phases: panel.phases,
            voltageV: panel.phases == 3 ? 400 : 230,
          ),
          circuits: entries.map((e) => e.$2).toList(),
          ikKa: panel.ikKa,
        );
        panelChecksRun++;
        final byName = {for (final c in outcome.circuits) c.name: c};
        for (final (circuit, _) in entries) {
          final o = byName[circuit.name];
          final okC = o?.ok ?? false;
          for (final rep in circuitReports) {
            if (rep["circuit_id"] == circuit.id) {
              rep["panel_check_ok"] = okC ? 1 : 0;
              if (o != null) {
                rep["cable_size_mm2"] = o.cableSizeMm2;
                rep["vd_pct"] = o.vdPct;
              }
            }
          }
          if (!okC) {
            panelChecksFailed++;
            issue("error", "panel_check_failed",
                "${circuit.name}: Phase 4 protection checks failed (routed length ${routedByCircuit[circuit.id]!.lengthM.toStringAsFixed(2)} m, Ik ${_fmt(panel.ikKa)} kA) — see panel design for detail",
                circuitId: circuit.id);
          }
        }
      } on CalcValidationException catch (e) {
        issue("warning", "panel_check_skipped",
            "${panel.name}: Phase 4 checks skipped (${e.field}: ${e.message})");
      }
    }
  }

  final errors = issues.where((i) => i["severity"] == "error").length;
  final warningsCount = issues.length - errors;
  final warningKeys = <String>["warn_drawing_assist"];
  if (issues.any((i) => i["code"] == "device_no_circuit")) {
    warningKeys.add("warn_drawing_unrouted");
  }
  if (issues.any((i) => i["code"] == "circuit_loaded")) {
    warningKeys.add("warn_drawing_circuit_loaded");
  }

  return CalcResult(
    calculator: "drawing_validate",
    inputs: {
      "Plan": p.name,
      "Route height": "${routeH.toStringAsFixed(2)} m",
      "Socket load": "${_fmt(socketLoadW)} W",
    },
    values: {
      "issue_count": issues.length.toDouble(),
      "error_count": errors.toDouble(),
      "warning_count": warningsCount.toDouble(),
      "rooms_checked": p.rooms.length.toDouble(),
      "circuits_checked": p.circuits.length.toDouble(),
      "devices_checked": p.devices.length.toDouble(),
      "overloaded_circuits": overloaded.toDouble(),
      "coverage_rooms_ok": covOk.toDouble(),
      "coverage_rooms_checked": covChecked.toDouble(),
      "lux_rooms_ok": luxOk.toDouble(),
      "lux_rooms_checked": luxChecked.toDouble(),
      "panel_checks_run": panelChecksRun.toDouble(),
      "panel_checks_failed": panelChecksFailed.toDouble(),
      "total_routed_length_m": _round3(routed.total),
    },
    steps: [
      "Plan ${p.name}: ${p.rooms.length} room(s), ${p.devices.length} device(s), ${p.circuits.length} circuit(s), ${p.panels.length} panel(s).",
      "Detector coverage: $covOk/$covChecked room(s) fully covered.",
      "Lux recomputation: $luxOk/$luxChecked room(s) meet target + uniformity.",
      "Circuit loading: ${p.circuits.length - overloaded}/${p.circuits.length} circuit(s) within breaker rating; Phase 4 panel checks run on $panelChecksRun panel(s), $panelChecksFailed circuit failure(s).",
      "Issues: $errors error(s), $warningsCount warning(s).",
    ],
    assumptions: [
      "Socket connected load assumed ${_fmt(socketLoadW)} W each unless a device states load_w; luminaire load from the seed luminaire watts.",
      "Detector coverage: every 0.5 m grid point (wall-margin inset) must lie within spacing/sqrt(2) of a detector (Phase 6 bands).",
      "Lux grids recomputed with the Phase 3 point-by-point engine from placed luminaire positions (majority type when mixed).",
      "Phase 4 panel checks use routed lengths and each panel's Ik (default ${_fmt(defaultPanelIkKa)} kA).",
    ],
    warningKeys: warningKeys,
    references: const [
      "EN 12464-1 task-area illuminance/uniformity (Phase 3)",
      "EN 54-14 detector spacing/coverage guidance (Phase 6)",
      "IEC 60364-4-41/-4-43/-5-52 circuit protection checks (Phase 4)",
    ],
    clauseRefs: clauseRefsFor("drawing_validate"),
    ok: errors == 0,
    details: {
      "issues": issues,
      "room_reports": roomReports,
      "circuit_reports": circuitReports,
      "plan": p.toJson(),
    },
  );
}

// ---------------------------------------------------------------------------
// SVG / DXF export
// ---------------------------------------------------------------------------

(double, double, double, double) _planBounds(FloorPlan plan) {
  var minX = double.infinity, minY = double.infinity;
  var maxX = -double.infinity, maxY = -double.infinity;
  void add(double x, double y) {
    minX = min(minX, x);
    minY = min(minY, y);
    maxX = max(maxX, x);
    maxY = max(maxY, y);
  }

  for (final room in plan.rooms) {
    for (final pt in room.points) {
      add(pt.$1, pt.$2);
    }
  }
  for (final d in plan.devices) {
    add(d.x, d.y);
  }
  for (final panel in plan.panels) {
    add(panel.x, panel.y);
  }
  for (final seg in plan.background?.segments ?? const <PlanBackgroundSegment>[]) {
    add(seg.x1, seg.y1);
    add(seg.x2, seg.y2);
  }
  return (minX, minY, maxX, maxY);
}

String _xmlEscape(String s) => s
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");

String planToSvg(FloorPlan plan,
    {String language = "en", String? title, double scalePxPerM = 40}) {
  final p = validatePlan(plan);
  final ar = language.toLowerCase().startsWith("ar");
  if (scalePxPerM <= 0) _fail("scale_px_per_m", "Scale > 0");
  final (minX, minY, maxX, maxY) = _planBounds(p);
  const pad = 1.0;
  final widthM = (maxX - minX) + 2 * pad;
  final heightM = (maxY - minY) + 2 * pad + 3.2;
  final widthPx = (widthM * scalePxPerM).round();
  final heightPx = (heightM * scalePxPerM).round();
  double sx(double x) => (x - minX + pad) * scalePxPerM;
  double sy(double y) => (maxY - y + pad) * scalePxPerM;
  final titleText = title ?? p.name;
  final parts = <String>[
    '<svg xmlns="http://www.w3.org/2000/svg" width="$widthPx" height="$heightPx" viewBox="0 0 $widthPx $heightPx">',
    '<rect width="100%" height="100%" fill="#ffffff"/>',
    '<text x="${(widthPx / 2).toStringAsFixed(0)}" y="22" font-size="16" font-weight="bold" text-anchor="middle" fill="#1a1a2e">${_xmlEscape(titleText)}</text>',
  ];
  final circuits = {for (final c in p.circuits) c.id: c};
  for (final seg in p.background?.segments ?? const <PlanBackgroundSegment>[]) {
    parts.add(
        '<line x1="${sx(seg.x1).toStringAsFixed(1)}" y1="${sy(seg.y1).toStringAsFixed(1)}" x2="${sx(seg.x2).toStringAsFixed(1)}" y2="${sy(seg.y2).toStringAsFixed(1)}" stroke="#b0b7bd" stroke-width="1"/>');
  }
  for (final room in p.rooms) {
    final pts =
        room.points.map((pt) => "${sx(pt.$1).toStringAsFixed(1)},${sy(pt.$2).toStringAsFixed(1)}").join(" ");
    parts.add(
        '<polygon points="$pts" fill="#f4f6f8" stroke="#1a1a2e" stroke-width="2"/>');
    final cx = sx(room.x + room.lengthM / 2);
    final cy = sy(room.y + room.widthM / 2);
    parts.add(
        '<text x="${cx.toStringAsFixed(0)}" y="${(cy - 6).toStringAsFixed(0)}" font-size="12" font-weight="bold" text-anchor="middle" fill="#1a1a2e">${_xmlEscape(room.name)}</text>');
    parts.add(
        '<text x="${cx.toStringAsFixed(0)}" y="${(cy + 10).toStringAsFixed(0)}" font-size="10" text-anchor="middle" fill="#555">${_fmt(room.lengthM)} x ${_fmt(room.widthM)} m · ${room.areaM2.toStringAsFixed(1)} m²</text>');
    for (final op in room.openings) {
      parts.add(
          '<text x="${sx(room.x + op.offsetM).toStringAsFixed(0)}" y="${(sy(room.y) + 14).toStringAsFixed(0)}" font-size="9" fill="#888">${_xmlEscape(op.kind)} ${_fmt(op.widthM)} m</text>');
    }
  }
  for (final panel in p.panels) {
    parts.add(
        '<rect x="${(sx(panel.x) - 9).toStringAsFixed(0)}" y="${(sy(panel.y) - 9).toStringAsFixed(0)}" width="18" height="18" fill="#1a1a2e"/>');
    parts.add(
        '<text x="${(sx(panel.x) + 12).toStringAsFixed(0)}" y="${(sy(panel.y) + 4).toStringAsFixed(0)}" font-size="11" font-weight="bold" fill="#1a1a2e">${_xmlEscape(panel.name)}</text>');
  }
  for (final d in p.devices) {
    final color = kindColors[d.kind]!;
    parts.add(
        '<circle cx="${sx(d.x).toStringAsFixed(1)}" cy="${sy(d.y).toStringAsFixed(1)}" r="8" fill="$color" fill-opacity="0.25" stroke="$color" stroke-width="1.6"/>');
    parts.add(
        '<text x="${sx(d.x).toStringAsFixed(0)}" y="${(sy(d.y) + 3).toStringAsFixed(0)}" font-size="8" text-anchor="middle" fill="$color">${kindSymbol[d.kind]}</text>');
    var label = d.id;
    if (d.circuitId != null && circuits.containsKey(d.circuitId)) {
      label += " · ${circuits[d.circuitId]!.name}";
    }
    parts.add(
        '<text x="${(sx(d.x) + 10).toStringAsFixed(0)}" y="${(sy(d.y) + 3).toStringAsFixed(0)}" font-size="8" fill="#333">${_xmlEscape(label)}</text>');
  }
  final legendY = (maxY - minY + 2 * pad) * scalePxPerM + 16;
  parts.add(
      '<text x="12" y="${legendY.toStringAsFixed(0)}" font-size="11" font-weight="bold" fill="#1a1a2e">${ar ? "الدليل" : "Legend"}</text>');
  var lx = 12.0;
  var ly = legendY + 8;
  for (final kind in deviceKinds) {
    final color = kindColors[kind]!;
    parts.add(
        '<circle cx="${(lx + 7).toStringAsFixed(0)}" cy="${ly.toStringAsFixed(0)}" r="6" fill="$color" fill-opacity="0.25" stroke="$color"/>');
    parts.add(
        '<text x="${(lx + 17).toStringAsFixed(0)}" y="${(ly + 3).toStringAsFixed(0)}" font-size="9" fill="#333">$kind</text>');
    lx += 110;
    if (lx > widthPx - 110) {
      lx = 12.0;
      ly += 18;
    }
  }
  parts.add(
      '<text x="12" y="${heightPx - 28}" font-size="9" fill="#555">${ar ? "مخطط تصميم مساعد — ليست رسومات تنفيذية. الأبعاد بالمتر." : "Design-assist plan — not issued for construction. Dimensions in metres."}</text>');
  parts.add(
      '<text x="12" y="${heightPx - 12}" font-size="9" fill="#555">Electro Engineer · Drawing Studio · engine $engineVersion</text>');
  parts.add("</svg>");
  return parts.join("\n");
}

String planToDxf(FloorPlan plan) {
  final p = validatePlan(plan);
  final b = StringBuffer();
  void pair(int code, Object value) => b.write("$code\n$value\n");
  pair(0, "SECTION");
  pair(2, "HEADER");
  pair(9, "\$ACADVER");
  pair(1, "AC1009");
  pair(9, "\$INSUNITS");
  pair(70, 6);
  pair(0, "ENDSEC");
  pair(0, "SECTION");
  pair(2, "TABLES");
  pair(0, "TABLE");
  pair(2, "LAYER");
  pair(70, dxfLayers.length);
  for (var i = 0; i < dxfLayers.length; i++) {
    pair(0, "LAYER");
    pair(2, dxfLayers[i]);
    pair(70, 0);
    pair(62, i + 1);
    pair(6, "CONTINUOUS");
  }
  pair(0, "ENDTAB");
  pair(0, "ENDSEC");
  pair(0, "SECTION");
  pair(2, "ENTITIES");

  String f3(double v) => v.toStringAsFixed(3);
  void line(String layer, double x1, double y1, double x2, double y2) {
    pair(0, "LINE");
    pair(8, layer);
    pair(10, f3(x1));
    pair(20, f3(y1));
    pair(30, "0.0");
    pair(11, f3(x2));
    pair(21, f3(y2));
    pair(31, "0.0");
  }

  void circle(String layer, double x, double y, double r) {
    pair(0, "CIRCLE");
    pair(8, layer);
    pair(10, f3(x));
    pair(20, f3(y));
    pair(30, "0.0");
    pair(40, f3(r));
  }

  void text(String layer, double x, double y, double height, String value) {
    pair(0, "TEXT");
    pair(8, layer);
    pair(10, f3(x));
    pair(20, f3(y));
    pair(30, "0.0");
    pair(40, f3(height));
    pair(1, value.replaceAll("\n", " "));
  }

  final circuits = {for (final c in p.circuits) c.id: c};
  for (final room in p.rooms) {
    final pts = room.points;
    for (var i = 0; i < pts.length; i++) {
      final (x1, y1) = pts[i];
      final (x2, y2) = pts[(i + 1) % pts.length];
      line("A-ROOM", x1, y1, x2, y2);
    }
    final cx = room.x + room.lengthM / 2;
    final cy = room.y + room.widthM / 2;
    text("E-TEXT", cx, cy, 0.25, room.name);
    text("E-TEXT", cx, cy - 0.35, 0.18,
        "${_fmt(room.lengthM)} x ${_fmt(room.widthM)} m");
  }
  for (final panel in p.panels) {
    const half = 0.25;
    line("E-POWER", panel.x - half, panel.y - half, panel.x + half, panel.y - half);
    line("E-POWER", panel.x + half, panel.y - half, panel.x + half, panel.y + half);
    line("E-POWER", panel.x + half, panel.y + half, panel.x - half, panel.y + half);
    line("E-POWER", panel.x - half, panel.y + half, panel.x - half, panel.y - half);
    text("E-TEXT", panel.x + 0.3, panel.y, 0.2, panel.name);
  }
  for (final d in p.devices) {
    final layer = kindLayer[d.kind]!;
    circle(layer, d.x, d.y, 0.15);
    text(layer, d.x - 0.08, d.y - 0.06, 0.12, kindSymbol[d.kind]!);
    var label = d.id;
    if (d.circuitId != null && circuits.containsKey(d.circuitId)) {
      label += " ${circuits[d.circuitId]!.name}";
      text("E-CIRCUIT", d.x + 0.2, d.y + 0.15, 0.12, label);
    } else {
      text("E-TEXT", d.x + 0.2, d.y + 0.15, 0.12, label);
    }
  }
  final (minX, minY, _, _) = _planBounds(p);
  text("E-TEXT", minX, minY - 0.8, 0.3, p.name);
  text("E-TEXT", minX, minY - 1.2, 0.18,
      "Electro Engineer Drawing Studio engine $engineVersion - units metres - not for construction");
  pair(0, "ENDSEC");
  pair(0, "EOF");
  return b.toString();
}

CalcResult exportPlan(FloorPlan plan, {String language = "en", String? title}) {
  final p = validatePlan(plan);
  final svg = planToSvg(p, language: language, title: title);
  final dxf = planToDxf(p);
  int count(String token) => "\n$token\n".allMatches(dxf).length;
  final entityCount = count("LINE") + count("CIRCLE") + count("TEXT");
  return CalcResult(
    calculator: "drawing_export",
    inputs: {"Plan": p.name, "Language": language},
    values: {
      "room_count": p.rooms.length.toDouble(),
      "device_count": p.devices.length.toDouble(),
      "panel_count": p.panels.length.toDouble(),
      "circuit_count": p.circuits.length.toDouble(),
      "svg_bytes": svg.length.toDouble(),
      "dxf_bytes": dxf.length.toDouble(),
      "dxf_entity_count": entityCount.toDouble(),
      "layer_count": dxfLayers.length.toDouble(),
    },
    steps: [
      "SVG plan rendered: rooms, device symbols, circuit labels, legend and title block.",
      "DXF rendered ($entityCount entities on ${dxfLayers.length} layers, units metres) for AutoCAD handoff.",
      "The A3/A4 PDF plan is rendered by the app from the same plan model.",
    ],
    assumptions: const [
      "DXF is a minimal R12 subset (LINE/CIRCLE/TEXT) — symbols are circles with text tags, not CAD blocks; refine in AutoCAD for issued drawings.",
    ],
    warningKeys: const ["warn_drawing_assist"],
    references: const ["DXF R12 ASCII subset; SVG 1.1"],
    clauseRefs: clauseRefsFor("drawing_export"),
    ok: true,
    details: {"svg": svg, "dxf": dxf, "dxf_layers": dxfLayers, "plan": p.toJson()},
  );
}

/// Lux grid for the editor heatmap overlay (Phase 3 engine on placed
/// luminaires of one room). Returns null when the room has no usable
/// luminaires.
LightingOutcome? roomLuxGrid(PlanRoom room, List<PlanDevice> devices,
    {double maintenanceFactor = 0.8, String reflectanceSet = "70/50/20"}) {
  final luminaires = devices.where((d) => d.kind == "luminaire").toList();
  if (luminaires.isEmpty) return null;
  final byId = <String, List<PlanDevice>>{};
  for (final d in luminaires) {
    byId.putIfAbsent(d.luminaire?.id ?? d.luminaireId ?? "", () => []).add(d);
  }
  final mainId =
      byId.entries.reduce((a, b) => b.value.length > a.value.length ? b : a).key;
  Luminaire? inlineLum;
  for (final d in byId[mainId]!) {
    if (d.luminaire != null) {
      inlineLum = d.luminaire;
      break;
    }
  }
  final lum = inlineLum ?? seedLuminaireById[mainId];
  if (lum == null) return null;
  return calculatePointGrid(
    lengthM: room.lengthM,
    widthM: room.widthM,
    ceilingM: room.ceilingHeightM,
    workplaneM: room.workingPlaneHeightM,
    luminaire: lum,
    positions: [
      for (final d in byId[mainId]!) (d.x - room.x, d.y - room.y)
    ],
    maintenanceFactor: maintenanceFactor,
    reflectanceSet: reflectanceSet,
    targetLux: room.targetLux,
    u0Target: room.u0Target,
    wallMarginM: room.wallMarginM,
  );
}

// ---------------------------------------------------------------------------
// DXF import (Phase 13): architectural tracing background + room detection
// ---------------------------------------------------------------------------

typedef DxfSegment = ({double x1, double y1, double x2, double y2, String layer});
typedef DxfPolyline = ({List<(double, double)> points, bool closed, String layer});
typedef DxfCircle = ({double x, double y, double r, String layer});
typedef DxfText = ({double x, double y, String text, String layer});
typedef DxfEntities = ({
  List<DxfSegment> segments,
  List<DxfPolyline> polylines,
  List<DxfCircle> circles,
  List<DxfText> texts,
  int insunits,
  double unitScaleToM,
  int entityCount,
});

const Map<int, double> _dxfUnitScales = {
  1: 0.0254,
  2: 0.3048,
  4: 0.001,
  5: 0.01,
  6: 1.0,
};

double _round4(double x) => (x * 10000 + 1e-7).round() / 10000;

/// Parse the DXF subset we export/consume (LINE/LWPOLYLINE/CIRCLE/
/// TEXT + legacy POLYLINE/VERTEX/SEQEND). Returns raw entities in
/// file units plus the $INSUNITS scale to metres (1.0 when absent).
DxfEntities parseDxfEntities(String dxfText) {
  if (!dxfText.contains("SECTION")) {
    throw const CalcValidationException(
        "dxf_text", "err_range", "not an ASCII DXF file");
  }
  final lines = [
    for (final ln
        in dxfText.replaceAll("\r\n", "\n").replaceAll("\r", "\n").split("\n"))
      ln.trim()
  ];
  final pairs = <(String, String)>[];
  for (var i = 0; i + 1 < lines.length; i += 2) {
    pairs.add((lines[i], lines[i + 1]));
  }

  const knownTypes = {
    "LINE",
    "LWPOLYLINE",
    "CIRCLE",
    "TEXT",
    "POLYLINE",
    "VERTEX",
    "SEQEND",
  };
  var insunits = 0;
  final entities = <({String type, String layer, List<(String, String)> codes})>[];
  ({String type, String layer, List<(String, String)> codes})? current;
  var pendingInsunits = false;
  for (final (code, value) in pairs) {
    if (code == "9" && value == "\$INSUNITS") {
      pendingInsunits = true;
      continue;
    }
    if (pendingInsunits && code == "70") {
      insunits = (double.tryParse(value) ?? 0).toInt();
      pendingInsunits = false;
      continue;
    }
    if (code == "0") {
      if (current != null) entities.add(current);
      current = knownTypes.contains(value)
          ? (type: value, layer: "0", codes: <(String, String)>[])
          : null;
      continue;
    }
    if (current != null) {
      if (code == "8") {
        current = (type: current.type, layer: value, codes: current.codes);
      }
      current.codes.add((code, value));
    }
  }
  if (current != null) entities.add(current);

  Map<String, List<String>> codeMap(
      ({String type, String layer, List<(String, String)> codes}) ent) {
    final out = <String, List<String>>{};
    for (final (c, v) in ent.codes) {
      out.putIfAbsent(c, () => []).add(v);
    }
    return out;
  }

  double fval(Map<String, List<String>> m, String code,
      [double fallback = 0.0]) {
    final values = m[code];
    if (values == null || values.isEmpty) return fallback;
    return double.tryParse(values.first) ?? fallback;
  }

  final segments = <DxfSegment>[];
  final polylines = <DxfPolyline>[];
  final circles = <DxfCircle>[];
  final texts = <DxfText>[];
  List<(double, double)>? polylineVertices;
  var polylineLayer = "0";
  var polylineClosed = false;

  void addPolylineSegments(
      List<(double, double)> pts, bool closed, String layer) {
    for (var i = 0; i < pts.length - 1; i++) {
      segments.add((
        x1: pts[i].$1,
        y1: pts[i].$2,
        x2: pts[i + 1].$1,
        y2: pts[i + 1].$2,
        layer: layer
      ));
    }
    if (closed && pts.length > 2) {
      segments.add((
        x1: pts.last.$1,
        y1: pts.last.$2,
        x2: pts.first.$1,
        y2: pts.first.$2,
        layer: layer
      ));
    }
  }

  for (final ent in entities) {
    final m = codeMap(ent);
    final layer = ent.layer;
    switch (ent.type) {
      case "LINE":
        segments.add((
          x1: fval(m, "10"),
          y1: fval(m, "20"),
          x2: fval(m, "11"),
          y2: fval(m, "21"),
          layer: layer
        ));
      case "LWPOLYLINE":
        final xs = [for (final v in m["10"] ?? const <String>[]) double.tryParse(v) ?? 0.0];
        final ys = [for (final v in m["20"] ?? const <String>[]) double.tryParse(v) ?? 0.0];
        final pts = [
          for (var i = 0; i < min(xs.length, ys.length); i++) (xs[i], ys[i])
        ];
        final closed = (fval(m, "70").toInt() & 1) != 0;
        polylines.add((points: pts, closed: closed, layer: layer));
        addPolylineSegments(pts, closed, layer);
      case "POLYLINE":
        polylineVertices = [];
        polylineLayer = layer;
        polylineClosed = (fval(m, "70").toInt() & 1) != 0;
      case "VERTEX":
        polylineVertices?.add((fval(m, "10"), fval(m, "20")));
      case "CIRCLE":
        circles.add(
            (x: fval(m, "10"), y: fval(m, "20"), r: fval(m, "40"), layer: layer));
      case "TEXT":
        texts.add((
          x: fval(m, "10"),
          y: fval(m, "20"),
          text: (m["1"] ?? const [""]).first,
          layer: layer
        ));
      case "SEQEND":
        final pts = polylineVertices;
        if (pts != null && pts.isNotEmpty) {
          polylines
              .add((points: pts, closed: polylineClosed, layer: polylineLayer));
          addPolylineSegments(pts, polylineClosed, polylineLayer);
        }
        polylineVertices = null;
    }
  }

  return (
    segments: segments,
    polylines: polylines,
    circles: circles,
    texts: texts,
    insunits: insunits,
    unitScaleToM: _dxfUnitScales[insunits] ?? 1.0,
    entityCount: entities.length,
  );
}

List<Map<String, dynamic>> _detectRooms(
  List<DxfSegment> segments,
  List<DxfPolyline> polylines,
) {
  final rooms = <Map<String, dynamic>>[];
  final seen = <String>{};

  String keyOf(double x, double y) => "${(x * 1000).round()},${(y * 1000).round()}";

  void addRoom(List<(double, double)> points, String source) {
    if (points.length < 3) return;
    var minX = double.infinity, minY = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity;
    for (final (x, y) in points) {
      minX = min(minX, x);
      minY = min(minY, y);
      maxX = max(maxX, x);
      maxY = max(maxY, y);
    }
    final key =
        "${keyOf(minX, minY)}|${keyOf(maxX, maxY)}";
    if (seen.contains(key) || maxX - minX <= 0 || maxY - minY <= 0) return;
    seen.add(key);
    final room = <String, dynamic>{
      "id": "DXF-R${rooms.length + 1}",
      "name": "DXF room ${rooms.length + 1}",
      "x": _round3(minX),
      "y": _round3(minY),
      "length_m": _round3(maxX - minX),
      "width_m": _round3(maxY - minY),
      "ceiling_height_m": 3.0,
      "use_type": "custom",
      "source": source,
    };
    final corners = {
      keyOf(minX, minY),
      keyOf(maxX, minY),
      keyOf(maxX, maxY),
      keyOf(minX, maxY),
    };
    final rounded = {for (final (x, y) in points) keyOf(x, y)};
    if (rounded.length != corners.length || !rounded.containsAll(corners)) {
      room["polygon"] = [
        for (final (x, y) in points) [_round3(x), _round3(y)]
      ];
    }
    rooms.add(room);
  }

  for (final poly in polylines) {
    if (poly.closed) addRoom(poly.points, "closed_polyline");
  }

  // A-ROOM axis-aligned rectangles from LINE segments (our own
  // export): two horizontal segments share an x-range at different y
  // and vertical segments cover both sides.
  final roomSegs = [
    for (final s in segments)
      if (s.layer.toUpperCase() == "A-ROOM") s
  ];
  const tol = 0.01;
  final horizontals = <(double, double), List<double>>{};
  final verticals = <double, List<(double, double)>>{};
  for (final s in roomSegs) {
    if ((s.y1 - s.y2).abs() <= tol && (s.x2 - s.x1).abs() > tol) {
      final key = (_round3(min(s.x1, s.x2)), _round3(max(s.x1, s.x2)));
      horizontals.putIfAbsent(key, () => []).add(_round3(s.y1));
    } else if ((s.x1 - s.x2).abs() <= tol && (s.y2 - s.y1).abs() > tol) {
      verticals
          .putIfAbsent(_round3(s.x1), () => [])
          .add((_round3(min(s.y1, s.y2)), _round3(max(s.y1, s.y2))));
    }
  }

  bool covered(double x, double yLo, double yHi) {
    final intervals = [...(verticals[x] ?? const <(double, double)>[])]
      ..sort((a, b) => a.$1.compareTo(b.$1));
    var reach = yLo;
    for (final (a, b) in intervals) {
      if (a <= reach + tol) reach = max(reach, b);
    }
    return reach >= yHi - tol;
  }

  final hKeys = horizontals.keys.toList()
    ..sort((a, b) {
      final c = a.$1.compareTo(b.$1);
      return c != 0 ? c : a.$2.compareTo(b.$2);
    });
  for (final (xLo, xHi) in hKeys) {
    final ysSorted = horizontals[(xLo, xHi)]!.toSet().toList()..sort();
    for (var i = 0; i < ysSorted.length; i++) {
      for (var j = i + 1; j < ysSorted.length; j++) {
        final yLo = ysSorted[i];
        final yHi = ysSorted[j];
        if (covered(xLo, yLo, yHi) && covered(xHi, yLo, yHi)) {
          addRoom(
            [(xLo, yLo), (xHi, yLo), (xHi, yHi), (xLo, yHi)],
            "a_room_lines",
          );
        }
      }
    }
  }
  return rooms;
}

/// Import a DXF floor plan as a tracing background + detected rooms.
/// Scale: explicit [scaleFactor], else two-point [calibration]
/// {p1: [x, y], p2: [x, y], distance_m: D} in file units, else the
/// header $INSUNITS scale.
CalcResult calculateDxfImport({
  required String dxfText,
  double? scaleFactor,
  Map<String, dynamic>? calibration,
  String filename = "",
}) {
  if (dxfText.isEmpty) {
    throw const CalcValidationException(
        "dxf_text", "err_required", "DXF text is required");
  }
  final parsed = parseDxfEntities(dxfText);

  final double scale;
  final String scaleSource;
  if (scaleFactor != null) {
    if (scaleFactor <= 0 || scaleFactor.isNaN || scaleFactor.isInfinite) {
      _fail("scale_factor", "scale_factor must be > 0");
    }
    scale = scaleFactor;
    scaleSource = "explicit scale_factor";
  } else if (calibration != null) {
    List<double> point(String key) {
      final raw = calibration[key];
      if (raw is! List || raw.length != 2) {
        _fail("calibration.$key", "p1/p2 must be [x, y] in file units");
      }
      return [(raw[0] as num).toDouble(), (raw[1] as num).toDouble()];
    }

    final p1 = point("p1");
    final p2 = point("p2");
    final distanceRaw = calibration["distance_m"];
    if (distanceRaw is! num || distanceRaw <= 0) {
      _fail("calibration.distance_m", "distance_m must be > 0");
    }
    final distance = distanceRaw.toDouble();
    final fileDist = sqrt(pow(p2[0] - p1[0], 2) + pow(p2[1] - p1[1], 2));
    if (fileDist <= _eps) {
      _fail("calibration.p2", "calibration points coincide");
    }
    scale = distance / fileDist;
    scaleSource =
        "two-point calibration (${fileDist.toStringAsFixed(3)} file units = ${_fmt(distance)} m)";
  } else {
    scale = parsed.unitScaleToM;
    scaleSource = "\$INSUNITS=${parsed.insunits} header scale";
  }

  double sx(double v) => _round4(v * scale);
  final segments = <DxfSegment>[
    for (final s in parsed.segments)
      (x1: sx(s.x1), y1: sx(s.y1), x2: sx(s.x2), y2: sx(s.y2), layer: s.layer)
  ];
  final polylines = <DxfPolyline>[
    for (final p in parsed.polylines)
      (
        points: [for (final (x, y) in p.points) (sx(x), sx(y))],
        closed: p.closed,
        layer: p.layer
      )
  ];
  final rooms = _detectRooms(segments, polylines);
  final layers = <String, int>{};
  for (final s in segments) {
    layers[s.layer] = (layers[s.layer] ?? 0) + 1;
  }
  final Map<String, double> bounds;
  if (segments.isNotEmpty) {
    bounds = {
      "min_x": segments.map((s) => min(s.x1, s.x2)).reduce(min),
      "min_y": segments.map((s) => min(s.y1, s.y2)).reduce(min),
      "max_x": segments.map((s) => max(s.x1, s.x2)).reduce(max),
      "max_y": segments.map((s) => max(s.y1, s.y2)).reduce(max),
    };
  } else {
    bounds = {"min_x": 0.0, "min_y": 0.0, "max_x": 0.0, "max_y": 0.0};
  }
  final background = {
    "segments": [
      for (final s in segments) [s.x1, s.y1, s.x2, s.y2, s.layer]
    ],
    "source": filename.isEmpty ? "dxf" : filename,
    "scale": scale,
  };
  final warnings = <String>["warn_drawing_assist"];
  if (segments.isEmpty) warnings.add("warn_dxf_no_geometry");
  if (rooms.isEmpty) warnings.add("warn_dxf_no_rooms");
  if (scaleSource.startsWith("\$INSUNITS=0")) {
    warnings.add("warn_dxf_no_units");
  }
  return CalcResult(
    calculator: "drawing_dxf_import",
    inputs: {
      "Filename": filename.isEmpty ? "(pasted text)" : filename,
      "Scale": "x${_fmt(scale)} ($scaleSource)",
    },
    values: {
      "room_count": rooms.length.toDouble(),
      "segment_count": segments.length.toDouble(),
      "circle_count": parsed.circles.length.toDouble(),
      "text_count": parsed.texts.length.toDouble(),
      "entity_count": parsed.entityCount.toDouble(),
      "scale": scale,
      "insunits": parsed.insunits.toDouble(),
    },
    steps: [
      "Parsed ${parsed.entityCount} entit(ies): ${segments.length} segment(s), ${parsed.circles.length} circle(s), ${parsed.texts.length} text(s) on ${layers.length} layer(s).",
      "Scale to metres: x${_fmt(scale)} ($scaleSource).",
      "Plan bounds: x ${_fmt(bounds["min_x"]!)}..${_fmt(bounds["max_x"]!)} m, y ${_fmt(bounds["min_y"]!)}..${_fmt(bounds["max_y"]!)} m.",
      "Detected ${rooms.length} room(s) from closed geometry; the full linework is returned as a background tracing layer for the plan editor.",
    ],
    assumptions: const [
      "DXF subset: LINE/LWPOLYLINE/POLYLINE/CIRCLE/TEXT entities; blocks, splines and hatches are not imported — explode blocks in CAD before import if walls are missing.",
      "Room detection: closed polylines and axis-aligned A-ROOM line rectangles (round-trips with the app's own DXF export); detected rooms default to 3.0 m ceilings and custom use — edit after import.",
      "Two-point calibration points are given in raw file units (before scaling).",
    ],
    warningKeys: warnings,
    references: const ["DXF ASCII (R12+) subset; \$INSUNITS header units"],
    clauseRefs: clauseRefsFor("drawing_dxf_import"),
    ok: segments.isNotEmpty,
    details: {
      "background": background,
      "rooms": rooms,
      "layers": layers,
      "bounds": bounds,
    },
  );
}
