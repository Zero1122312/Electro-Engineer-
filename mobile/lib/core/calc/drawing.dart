/// Drawing Studio mirror (Phase 9, extended by Phase 14 Drawing
/// Studio Pro) — Dart counterpart of calculation_engine/drawing.py.
/// Plan model, Manhattan routing, validation rules, CAD calculators
/// (snap/dimension/walls/layers/transforms) and SVG/DXF generation
/// are kept identical so the shared reference vectors (cases AS-BZ in
/// calculation_engine/reference_vectors.json) reproduce in both
/// engines.
///
/// Plans are design-assist layouts, not issued-for-construction
/// drawings — see docs/TABLE_VERIFICATION.md §2.33.
library;

import "dart:math";

import "../drawing/model3d_models.dart";
import "../lighting/lighting_design.dart";
import "../lighting/luminaire_models.dart";
import "../lighting/luminaire_seed.dart";
import "calc_result.dart";
import "clause_links.dart";
import "fire_elv.dart";
import "models3d.dart";
import "panel_design.dart";

export "../drawing/model3d_models.dart";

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
  "A-WALL",
  "A-DOOR",
  "A-WINDOW",
  "A-ROOM",
  "A-DIMS",
  "A-LABEL",
  "E-LITE",
  "E-FIRE",
  "E-POWER",
  "E-ELV",
  "E-CIRCUIT",
  "E-TEXT",
];
const Map<String, String> kindLayer = {
  "luminaire": "E-LITE",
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

/// Phase 15B2 socket/switch mounting-height presets (metres,
/// plate-centre heights). A device without an explicit
/// `mounting_height_m` falls back to these defaults; the
/// inspector offers the socket presets as one-tap chips.
const double socketMountGeneralM = 0.30;
const double socketMountKitchenM = 1.10;
const double socketMountBathroomM = 1.20;
const double switchMountDefaultM = 1.20;

/// (labelKey, heightM) socket presets: عام / مطبخ / حمام.
const List<(String, double)> socketMountPresets = [
  ("cad_mount_preset_general", socketMountGeneralM),
  ("cad_mount_preset_kitchen", socketMountKitchenM),
  ("cad_mount_preset_bathroom", socketMountBathroomM),
];

const Map<String, double> _deviceHeights = {
  "socket": socketMountGeneralM,
  "switch": switchMountDefaultM,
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
String _fmt(double v) => v == v.roundToDouble() ? "${v.toInt()}" : "$v";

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

  /// Door hinge side along the opening span (Phase 14): "start" or "end".
  final String hinge;

  /// Door swing angle in degrees, 0..180 (Phase 14).
  final double swingDeg;
  const PlanOpening({
    this.wall = "south",
    this.offsetM = 0,
    this.widthM = 0.9,
    this.kind = "door",
    this.hinge = "start",
    this.swingDeg = 90,
  });
  PlanOpening copyWith({
    String? wall,
    double? offsetM,
    double? widthM,
    String? kind,
    String? hinge,
    double? swingDeg,
  }) =>
      PlanOpening(
        wall: wall ?? this.wall,
        offsetM: offsetM ?? this.offsetM,
        widthM: widthM ?? this.widthM,
        kind: kind ?? this.kind,
        hinge: hinge ?? this.hinge,
        swingDeg: swingDeg ?? this.swingDeg,
      );
  Map<String, dynamic> toJson() => {
        "wall": wall,
        "offset_m": offsetM,
        "width_m": widthM,
        "kind": kind,
        "hinge": hinge,
        "swing_deg": swingDeg,
      };
  factory PlanOpening.fromJson(Map<String, dynamic> j) => PlanOpening(
        wall: "${j["wall"] ?? "south"}",
        offsetM: (j["offset_m"] as num?)?.toDouble() ?? 0,
        widthM: (j["width_m"] as num?)?.toDouble() ?? 0.9,
        kind: "${j["kind"] ?? "door"}",
        hinge: "${j["hinge"] ?? "start"}",
        swingDeg: (j["swing_deg"] as num?)?.toDouble() ?? 90,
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

  /// Wall thickness for derived walls / window lines (Phase 14).
  final double wallThicknessM;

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
    this.wallThicknessM = 0.2,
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
    double? workingPlaneHeightM,
    String? useType,
    double? targetLux,
    double? u0Target,
    double? wallMarginM,
    List<PlanOpening>? openings,
    double? wallThicknessM,
  }) =>
      PlanRoom(
        id: id,
        name: name ?? this.name,
        x: x ?? this.x,
        y: y ?? this.y,
        lengthM: lengthM ?? this.lengthM,
        widthM: widthM ?? this.widthM,
        ceilingHeightM: ceilingHeightM ?? this.ceilingHeightM,
        workingPlaneHeightM: workingPlaneHeightM ?? this.workingPlaneHeightM,
        useType: useType ?? this.useType,
        targetLux: targetLux ?? this.targetLux,
        u0Target: u0Target ?? this.u0Target,
        wallMarginM: wallMarginM ?? this.wallMarginM,
        polygon: polygon,
        openings: openings ?? this.openings,
        wallThicknessM: wallThicknessM ?? this.wallThicknessM,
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
          "polygon": [
            for (final p in polygon!) [p.$1, p.$2]
          ],
        "openings": openings.map((o) => o.toJson()).toList(),
        "wall_thickness_m": wallThicknessM,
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
      // Phase 15C round-trip fix: an explicit null target_lux (room
      // saved with no lux target) must survive reopening; the space
      // default applies only to legacy JSON missing the key entirely.
      targetLux: j.containsKey("target_lux")
          ? (j["target_lux"] as num?)?.toDouble()
          : space?.targetLux,
      u0Target: (j["u0_target"] as num?)?.toDouble() ?? space?.u0Target ?? 0.6,
      wallMarginM: (j["wall_margin_m"] as num?)?.toDouble() ?? 0.5,
      polygon: poly,
      openings: [
        for (final o in (j["openings"] as List? ?? const []))
          PlanOpening.fromJson(Map<String, dynamic>.from(o as Map))
      ],
      wallThicknessM: (j["wall_thickness_m"] as num?)?.toDouble() ?? 0.2,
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

  /// Symbol rotation in degrees, CCW positive (Phase 14).
  final double rotationDeg;

  /// Symbol scale factor, positive (Phase 14).
  final double scale;
  const PlanPanel({
    required this.id,
    required this.name,
    required this.x,
    required this.y,
    this.mountingHeightM = defaultPanelHeightM,
    this.ikKa = defaultPanelIkKa,
    this.phases = 3,
    this.rotationDeg = 0,
    this.scale = 1.0,
  });
  PlanPanel copyWith({
    double? x,
    double? y,
    String? name,
    double? mountingHeightM,
    double? ikKa,
    int? phases,
    double? rotationDeg,
    double? scale,
  }) =>
      PlanPanel(
        id: id,
        name: name ?? this.name,
        x: x ?? this.x,
        y: y ?? this.y,
        mountingHeightM: mountingHeightM ?? this.mountingHeightM,
        ikKa: ikKa ?? this.ikKa,
        phases: phases ?? this.phases,
        rotationDeg: rotationDeg ?? this.rotationDeg,
        scale: scale ?? this.scale,
      );
  Map<String, dynamic> toJson() => {
        "id": id,
        "name": name,
        "x": x,
        "y": y,
        "mounting_height_m": mountingHeightM,
        "ik_ka": ikKa,
        "phases": phases,
        "rotation_deg": rotationDeg,
        "scale": scale,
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
        rotationDeg: (j["rotation_deg"] as num?)?.toDouble() ?? 0,
        scale: (j["scale"] as num?)?.toDouble() ?? 1.0,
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

  /// Symbol rotation in degrees, CCW positive (Phase 14).
  final double rotationDeg;

  /// Symbol scale factor, positive (Phase 14).
  final double scale;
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
    this.rotationDeg = 0,
    this.scale = 1.0,
  });
  PlanDevice copyWith(
          {double? x,
          double? y,
          String? circuitId,
          String? roomId,
          Luminaire? luminaire,
          double? loadW,
          double? pf,
          double? mountingHeightM,
          String? detectorType,
          double? rotationDeg,
          double? scale}) =>
      PlanDevice(
        id: id,
        kind: kind,
        roomId: roomId ?? this.roomId,
        circuitId: circuitId ?? this.circuitId,
        x: x ?? this.x,
        y: y ?? this.y,
        loadW: loadW ?? this.loadW,
        pf: pf ?? this.pf,
        mountingHeightM: mountingHeightM ?? this.mountingHeightM,
        luminaireId: luminaire?.id ?? luminaireId,
        detectorType: detectorType ?? this.detectorType,
        luminaire: luminaire ?? this.luminaire,
        rotationDeg: rotationDeg ?? this.rotationDeg,
        scale: scale ?? this.scale,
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
        "rotation_deg": rotationDeg,
        "scale": scale,
        if (kind == "luminaire") "luminaire_id": luminaire?.id ?? luminaireId,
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
      rotationDeg: (j["rotation_deg"] as num?)?.toDouble() ?? 0,
      scale: (j["scale"] as num?)?.toDouble() ?? 1.0,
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
              (throw CalcValidationException("plan.background.segments[$i][0]",
                  "err_required", "x1 is required")),
          y1: (seg["y1"] as num?)?.toDouble() ??
              (throw CalcValidationException("plan.background.segments[$i][1]",
                  "err_required", "y1 is required")),
          x2: (seg["x2"] as num?)?.toDouble() ??
              (throw CalcValidationException("plan.background.segments[$i][2]",
                  "err_required", "x2 is required")),
          y2: (seg["y2"] as num?)?.toDouble() ??
              (throw CalcValidationException("plan.background.segments[$i][3]",
                  "err_required", "y2 is required")),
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

/// One CAD layer (Phase 14). [color] is a `#rrggbb` hex string.
class PlanLayer {
  final String id;
  final String name;
  final String color;
  final bool visible;
  final bool locked;
  const PlanLayer({
    required this.id,
    required this.name,
    required this.color,
    this.visible = true,
    this.locked = false,
  });
  PlanLayer copyWith({
    String? name,
    String? color,
    bool? visible,
    bool? locked,
  }) =>
      PlanLayer(
        id: id,
        name: name ?? this.name,
        color: color ?? this.color,
        visible: visible ?? this.visible,
        locked: locked ?? this.locked,
      );
  Map<String, dynamic> toJson() => {
        "id": id,
        "name": name,
        "color": color,
        "visible": visible,
        "locked": locked,
      };
  factory PlanLayer.fromJson(Map<String, dynamic> j) => PlanLayer(
        id: "${j["id"] ?? ""}",
        name: "${j["name"] ?? j["id"] ?? ""}",
        color: "${j["color"] ?? "#212121"}",
        visible: j["visible"] as bool? ?? true,
        locked: j["locked"] as bool? ?? false,
      );
}

/// Default CAD layers injected when a plan carries no `layers` (Phase 14).
const List<PlanLayer> defaultLayers = [
  PlanLayer(id: "walls", name: "Walls", color: "#212121"),
  PlanLayer(id: "openings", name: "Openings", color: "#6d4c00"),
  PlanLayer(id: "lighting", name: "Lighting", color: "#f2b705"),
  PlanLayer(id: "fire", name: "Fire", color: "#d64541"),
  PlanLayer(id: "power", name: "Power", color: "#2471a3"),
  PlanLayer(id: "elv", name: "ELV", color: "#148f77"),
  PlanLayer(id: "dimensions", name: "Dimensions", color: "#00838f"),
  PlanLayer(id: "labels", name: "Labels", color: "#4a148c"),
  PlanLayer(id: "circuits", name: "Circuits", color: "#7d3c98"),
  PlanLayer(id: "background", name: "Background", color: "#b0b7bd"),
  // Phase 15B parametric 3D library layers.
  PlanLayer(id: "furniture", name: "Furniture", color: "#8D6E63"),
  PlanLayer(id: "equipment", name: "Equipment", color: "#455A64"),
];

/// Effective plan layer of a placed 3D-library object (Phase 15B).
String placedObjectLayerId(PlacedObject obj) {
  final def = model3dDefById(obj.modelId);
  if (def != null) return def.layer;
  final rawLayer = obj.raw?["layer"];
  return rawLayer is String && rawLayer.isNotEmpty ? rawLayer : "furniture";
}

/// One explicit wall segment, centreline + thickness (Phase 14).
class PlanWall {
  final String id;
  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final double thicknessM;
  final double heightM;
  final String layer;
  final String? roomId;
  const PlanWall({
    required this.id,
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    this.thicknessM = 0.2,
    this.heightM = 3.0,
    this.layer = "walls",
    this.roomId,
  });

  double get lengthM => sqrt(pow(x2 - x1, 2) + pow(y2 - y1, 2));

  PlanWall copyWith({
    double? x1,
    double? y1,
    double? x2,
    double? y2,
    double? thicknessM,
    double? heightM,
    String? layer,
    String? roomId,
  }) =>
      PlanWall(
        id: id,
        x1: x1 ?? this.x1,
        y1: y1 ?? this.y1,
        x2: x2 ?? this.x2,
        y2: y2 ?? this.y2,
        thicknessM: thicknessM ?? this.thicknessM,
        heightM: heightM ?? this.heightM,
        layer: layer ?? this.layer,
        roomId: roomId ?? this.roomId,
      );
  Map<String, dynamic> toJson() => {
        "id": id,
        "x1": x1,
        "y1": y1,
        "x2": x2,
        "y2": y2,
        "thickness_m": thicknessM,
        "height_m": heightM,
        "layer": layer,
        "room_id": roomId,
      };
  factory PlanWall.fromJson(Map<String, dynamic> j) => PlanWall(
        id: "${j["id"] ?? ""}",
        x1: (j["x1"] as num?)?.toDouble() ?? 0,
        y1: (j["y1"] as num?)?.toDouble() ?? 0,
        x2: (j["x2"] as num?)?.toDouble() ?? 0,
        y2: (j["y2"] as num?)?.toDouble() ?? 0,
        thicknessM: (j["thickness_m"] as num?)?.toDouble() ?? 0.2,
        heightM: (j["height_m"] as num?)?.toDouble() ?? 3.0,
        layer: "${j["layer"] ?? "walls"}",
        roomId: j["room_id"] as String?,
      );
}

/// One dimension annotation (Phase 14): aligned (true distance) or
/// linear (projected on [axis]).
class PlanDimension {
  final String id;
  final String kind;
  final String axis;
  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final double offsetM;
  final String layer;
  const PlanDimension({
    required this.id,
    this.kind = "aligned",
    this.axis = "x",
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    this.offsetM = 0.5,
    this.layer = "dimensions",
  });
  PlanDimension copyWith({
    String? kind,
    String? axis,
    double? x1,
    double? y1,
    double? x2,
    double? y2,
    double? offsetM,
    String? layer,
  }) =>
      PlanDimension(
        id: id,
        kind: kind ?? this.kind,
        axis: axis ?? this.axis,
        x1: x1 ?? this.x1,
        y1: y1 ?? this.y1,
        x2: x2 ?? this.x2,
        y2: y2 ?? this.y2,
        offsetM: offsetM ?? this.offsetM,
        layer: layer ?? this.layer,
      );
  Map<String, dynamic> toJson() => {
        "id": id,
        "kind": kind,
        "axis": axis,
        "x1": x1,
        "y1": y1,
        "x2": x2,
        "y2": y2,
        "offset_m": offsetM,
        "layer": layer,
      };
  factory PlanDimension.fromJson(Map<String, dynamic> j) => PlanDimension(
        id: "${j["id"] ?? ""}",
        kind: "${j["kind"] ?? "aligned"}",
        axis: "${j["axis"] ?? "x"}",
        x1: (j["x1"] as num?)?.toDouble() ?? 0,
        y1: (j["y1"] as num?)?.toDouble() ?? 0,
        x2: (j["x2"] as num?)?.toDouble() ?? 0,
        y2: (j["y2"] as num?)?.toDouble() ?? 0,
        offsetM: (j["offset_m"] as num?)?.toDouble() ?? 0.5,
        layer: "${j["layer"] ?? "dimensions"}",
      );
}

/// One free-text label on the plan (Phase 14).
class PlanLabel {
  final String id;
  final double x;
  final double y;
  final String text;
  final double rotationDeg;
  final String layer;
  const PlanLabel({
    required this.id,
    required this.x,
    required this.y,
    required this.text,
    this.rotationDeg = 0,
    this.layer = "labels",
  });
  PlanLabel copyWith({
    double? x,
    double? y,
    String? text,
    double? rotationDeg,
    String? layer,
  }) =>
      PlanLabel(
        id: id,
        x: x ?? this.x,
        y: y ?? this.y,
        text: text ?? this.text,
        rotationDeg: rotationDeg ?? this.rotationDeg,
        layer: layer ?? this.layer,
      );
  Map<String, dynamic> toJson() => {
        "id": id,
        "x": x,
        "y": y,
        "text": text,
        "rotation_deg": rotationDeg,
        "layer": layer,
      };
  factory PlanLabel.fromJson(Map<String, dynamic> j) => PlanLabel(
        id: "${j["id"] ?? ""}",
        x: (j["x"] as num?)?.toDouble() ?? 0,
        y: (j["y"] as num?)?.toDouble() ?? 0,
        text: "${j["text"] ?? ""}",
        rotationDeg: (j["rotation_deg"] as num?)?.toDouble() ?? 0,
        layer: "${j["layer"] ?? "labels"}",
      );
}

/// Effective CAD layer id for a device kind (Phase 14 object_layer map).
String deviceLayerId(String kind) => switch (kind) {
      "luminaire" => "lighting",
      "detector" || "sounder" => "fire",
      "socket" || "switch" => "power",
      "camera" => "elv",
      _ => "power",
    };

class FloorPlan {
  final String name;
  final List<PlanRoom> rooms;
  final List<PlanPanel> panels;
  final List<PlanCircuit> circuits;
  final List<PlanDevice> devices;

  /// Optional DXF tracing background (Phase 13).
  final PlanBackground? background;

  /// CAD layers (Phase 14); defaults to [defaultLayers].
  final List<PlanLayer> layers;

  /// Explicit wall segments (Phase 14); when empty, walls are derived
  /// from room polygons for export.
  final List<PlanWall> walls;

  /// Dimension annotations (Phase 14).
  final List<PlanDimension> dimensions;

  /// Free-text labels (Phase 14).
  final List<PlanLabel> labels;

  /// Placed parametric 3D-library objects (Phase 15B, schema v2).
  final List<PlacedObject> placedObjects;

  /// Plan JSON schema version read from disk (1 = pre-15B). Writing
  /// emits 2 whenever placed objects exist or the input was v2.
  final int schemaVersion;
  const FloorPlan({
    required this.name,
    required this.rooms,
    this.panels = const [],
    this.circuits = const [],
    this.devices = const [],
    this.background,
    this.layers = defaultLayers,
    this.walls = const [],
    this.dimensions = const [],
    this.labels = const [],
    this.placedObjects = const [],
    this.schemaVersion = 1,
  });
  FloorPlan copyWith({
    String? name,
    List<PlanRoom>? rooms,
    List<PlanPanel>? panels,
    List<PlanCircuit>? circuits,
    List<PlanDevice>? devices,
    Object? background = _unset,
    List<PlanLayer>? layers,
    List<PlanWall>? walls,
    List<PlanDimension>? dimensions,
    List<PlanLabel>? labels,
    List<PlacedObject>? placedObjects,
    int? schemaVersion,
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
        layers: layers ?? this.layers,
        walls: walls ?? this.walls,
        dimensions: dimensions ?? this.dimensions,
        labels: labels ?? this.labels,
        placedObjects: placedObjects ?? this.placedObjects,
        schemaVersion: schemaVersion ?? this.schemaVersion,
      );
  static const Object _unset = Object();
  Map<String, dynamic> toJson() => {
        "name": name,
        "rooms": rooms.map((r) => r.toJson()).toList(),
        "panels": panels.map((p) => p.toJson()).toList(),
        "circuits": circuits.map((c) => c.toJson()).toList(),
        "devices": devices.map((d) => d.toJson()).toList(),
        if (background != null) "background": background!.toJson(),
        "layers": layers.map((l) => l.toJson()).toList(),
        "walls": walls.map((w) => w.toJson()).toList(),
        "dimensions": dimensions.map((d) => d.toJson()).toList(),
        "labels": labels.map((l) => l.toJson()).toList(),
        "placed_objects": placedObjects.map((o) => o.toJson()).toList(),
        if (placedObjects.isNotEmpty || schemaVersion >= 2)
          "schema_version": 2,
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
        layers: j["layers"] is List
            ? [
                for (final l in (j["layers"] as List))
                  PlanLayer.fromJson(Map<String, dynamic>.from(l as Map))
              ]
            : defaultLayers,
        walls: [
          for (final w in (j["walls"] as List? ?? const []))
            PlanWall.fromJson(Map<String, dynamic>.from(w as Map))
        ],
        dimensions: [
          for (final d in (j["dimensions"] as List? ?? const []))
            PlanDimension.fromJson(Map<String, dynamic>.from(d as Map))
        ],
        labels: [
          for (final l in (j["labels"] as List? ?? const []))
            PlanLabel.fromJson(Map<String, dynamic>.from(l as Map))
        ],
        placedObjects: [
          for (final o in (j["placed_objects"] as List? ?? const []))
            () {
              final m = Map<String, dynamic>.from(o as Map);
              final def = model3dDefById("${m["model_id"] ?? ""}");
              return PlacedObject.fromJson(m,
                  knownModel: def != null,
                  defaultMountHeightM: def?.defaultMountHeightM ?? 0);
            }()
        ],
        schemaVersion: (j["schema_version"] as num?)?.toInt() ?? 1,
      );
}

// ---------------------------------------------------------------------------
// Validation helpers
// ---------------------------------------------------------------------------

Never _fail(String field, String message) =>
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
    if (r.useType != "custom" && !spaceTypes.any((s) => s.id == r.useType)) {
      _fail("use_type", "Unknown use type ${r.useType}");
    }
    if (r.wallMarginM < 0 || r.wallMarginM >= min(r.lengthM, r.widthM) / 2) {
      _fail("wall_margin_m", "Wall margin out of range");
    }
    if (r.wallThicknessM <= 0) {
      _fail("wall_thickness_m", "Wall thickness must be > 0");
    }
    for (final op in r.openings) {
      if (!const ["north", "south", "east", "west"].contains(op.wall)) {
        _fail("plan.rooms.${r.id}.openings.wall",
            "Opening wall must be north, south, east or west");
      }
      if (op.offsetM < 0) _fail("offset_m", "Opening offset must be >= 0");
      if (op.widthM <= 0) _fail("width_m", "Opening width must be > 0");
      if (op.hinge != "start" && op.hinge != "end") {
        _fail("hinge", "Opening hinge must be start or end");
      }
      if (op.swingDeg < 0 || op.swingDeg > 180) {
        _fail("swing_deg", "Opening swing must be 0..180");
      }
    }
  }
  final panelIds = <String>{};
  for (final p in plan.panels) {
    if (!panelIds.add(p.id)) _fail("plan.panels", "Panel ids must be unique");
    if (p.ikKa <= 0) _fail("ik_ka", "Ik must be > 0");
    if (p.phases != 1 && p.phases != 3)
      _fail("phases", "Phases must be 1 or 3");
    if (p.scale <= 0) _fail("plan.panels.${p.id}.scale", "Scale must be > 0");
  }
  final circuitIds = <String>{};
  for (final c in plan.circuits) {
    if (!circuitIds.add(c.id))
      _fail("plan.circuits", "Circuit ids must be unique");
    if (!panelIds.contains(c.panelId)) {
      _fail("plan.circuits.panel_id", "Unknown panel ${c.panelId}");
    }
    if (c.breakerInA <= 0) _fail("breaker_in_a", "Breaker rating > 0");
    if (c.pf <= 0 || c.pf > 1) _fail("pf", "pf must be in (0,1]");
  }
  final deviceIds = <String>{};
  for (final d in plan.devices) {
    if (!deviceIds.add(d.id))
      _fail("plan.devices", "Device ids must be unique");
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
    if (d.scale <= 0) _fail("plan.devices.${d.id}.scale", "Scale must be > 0");
  }
  final layerColor = RegExp(r"^#[0-9a-fA-F]{6}$");
  final layerIds = <String>{};
  for (final l in plan.layers) {
    if (l.id.trim().isEmpty) _fail("plan.layers.id", "Layer id is required");
    if (!layerIds.add(l.id)) _fail("plan.layers", "Layer ids must be unique");
    if (!layerColor.hasMatch(l.color)) {
      _fail("plan.layers.${l.id}.color", "Layer color must match #rrggbb");
    }
  }
  final wallIds = <String>{};
  for (final w in plan.walls) {
    if (w.id.trim().isEmpty) _fail("plan.walls.id", "Wall id is required");
    if (!wallIds.add(w.id)) _fail("plan.walls", "Wall ids must be unique");
    if (w.lengthM <= 0) {
      _fail("plan.walls.${w.id}", "Wall length must be > 0");
    }
    if (w.thicknessM <= 0) {
      _fail("plan.walls.${w.id}.thickness_m", "Wall thickness must be > 0");
    }
    if (w.heightM <= 0) {
      _fail("plan.walls.${w.id}.height_m", "Wall height must be > 0");
    }
    if (w.roomId != null && !roomIds.contains(w.roomId)) {
      _fail("plan.walls.${w.id}.room_id", "Unknown room ${w.roomId}");
    }
  }
  final dimensionIds = <String>{};
  for (final d in plan.dimensions) {
    if (d.id.trim().isEmpty) {
      _fail("plan.dimensions.id", "Dimension id is required");
    }
    if (!dimensionIds.add(d.id)) {
      _fail("plan.dimensions", "Dimension ids must be unique");
    }
    if (d.kind != "aligned" && d.kind != "linear") {
      _fail("plan.dimensions.${d.id}.kind",
          "Dimension kind must be aligned or linear");
    }
    if (d.axis != "x" && d.axis != "y") {
      _fail("plan.dimensions.${d.id}.axis", "Dimension axis must be x or y");
    }
  }
  final labelIds = <String>{};
  for (final l in plan.labels) {
    if (l.id.trim().isEmpty) _fail("plan.labels.id", "Label id is required");
    if (!labelIds.add(l.id)) _fail("plan.labels", "Label ids must be unique");
    if (l.text.trim().isEmpty) {
      _fail("plan.labels.${l.id}.text", "Label text must be non-empty");
    }
  }
  final placedIds = <String>{};
  for (var i = 0; i < plan.placedObjects.length; i++) {
    final o = plan.placedObjects[i];
    final prefix = "plan.placed_objects[$i]";
    if (o.id.trim().isEmpty) _fail("$prefix.id", "Placed object id is required");
    if (!placedIds.add(o.id)) {
      _fail("plan.placed_objects", "Placed object ids must be unique");
    }
    if (o.raw != null) continue; // unknown model/source: preserved verbatim
    resolveModelParams(o.modelId, o.params, prefix: "$prefix.params");
    validateModelMaterials(o.modelId, o.materialOverrides,
        prefix: "$prefix.material_overrides");
    if (o.mountHeightM < 0 || !o.mountHeightM.isFinite) {
      _fail("$prefix.mount_height_m", "Mount height must be >= 0");
    }
    // Phase 15B2: run models (cable tray) are placed by points;
    // every other model rejects them (mirror of Python validation).
    final def = model3dDefById(o.modelId);
    if (def != null && def.mount == "run") {
      try {
        validateRunPoints(o.points, "$prefix.points");
      } on CalcValidationException catch (e) {
        _fail(e.field, e.message);
      }
    } else if (o.points != null) {
      _fail("$prefix.points",
          "Model ${o.modelId} is not a run model; place it with x/y/rotation_deg");
    }
    if (o.panelId != null && !panelIds.contains(o.panelId)) {
      _fail("$prefix.panel_id", "Unknown panel ${o.panelId}");
    }
    if (o.circuitId != null && !circuitIds.contains(o.circuitId)) {
      _fail("$prefix.circuit_id", "Unknown circuit ${o.circuitId}");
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

/// Effective mounting height of a device (Phase 15B2): the
/// explicit `mounting_height_m` when set, else the kind default
/// (socket 0.30 m, switch 1.20 m, ceiling kinds at the ceiling).
/// Shared by cable routing and the 3D wall plates.
double deviceMountHeightM(PlanDevice d, PlanRoom room) =>
    _deviceHeight(d, room);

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
  if (gridSnapM > 0)
    steps.add("Positions snapped to a ${_fmt(gridSnapM)} m grid.");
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

({
  List<_RoutedCircuit> circuits,
  double total,
  double horizontal,
  double vertical,
  int bends,
  List<String> unrouted
}) _routePlan(FloorPlan plan, double routeHeight) {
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
    final devices =
        plan.devices.where((d) => d.circuitId == circuit.id).toList()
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
        "from_x": cx,
        "from_y": cy,
        "to_x": d.x,
        "to_y": d.y,
        "length_m": _round3(leg),
        "device_id": d.id,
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
    out.add(_RoutedCircuit(circuit, panel, devices, horizontal, drops, riser,
        length, bends, segments));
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

String _conduitCode(int deviceCount) => deviceCount <= 4
    ? "CONDUIT-20"
    : deviceCount <= 8
        ? "CONDUIT-25"
        : "CONDUIT-32";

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
      add(
          "CAB-${_fmt(size)}-${cores}C",
          c.lengthM * (1 + wastePct / 100),
          "cables",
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
  add("SKT-13A", p.devices.where((d) => d.kind == "socket").length.toDouble(),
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

Map<String, dynamic> _detectorCoverage(
    PlanRoom room, List<PlanDevice> detectors) {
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

  if (p.placedObjects.isNotEmpty) {
    issue("warning", "model3d_layout_only",
        "${p.placedObjects.length} placed 3D-library object(s): $model3dCaveatEn");
    // Phase 15B2 (plan §5.4): layout-collision findings merge as
    // warnings — advisory only, never blocking (mirror of Python
    // drawing_validate_plan).
    for (final f in collisionFindingsForPlan(p)) {
      issue("warning", "model3d_${f.kind}", collisionFindingMessage(f),
          deviceId: f.aId);
    }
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
            "${room.name}: unknown luminaire $mainId",
            roomId: room.id);
      } else {
        try {
          final grid = calculatePointGrid(
            lengthM: room.lengthM,
            widthM: room.widthM,
            ceilingM: room.ceilingHeightM,
            workplaneM: room.workingPlaneHeightM,
            luminaire: lum,
            positions: [
              for (final d in byLuminaire[mainId]!) (d.x - room.x, d.y - room.y)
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
  if (issues.any((i) => i["code"] == "model3d_layout_only")) {
    warningKeys.add("warn_model3d_layout_only");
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
// CAD geometry helpers + Phase 14 calculators
// ---------------------------------------------------------------------------

double _dist(double x1, double y1, double x2, double y2) =>
    sqrt(pow(x2 - x1, 2) + pow(y2 - y1, 2));

/// Rotate (x, y) about (cx, cy) by [angleDeg] (CCW positive).
(double, double) rotatePoint(
    double x, double y, double cx, double cy, double angleDeg) {
  final rad = angleDeg * pi / 180;
  final dx = x - cx, dy = y - cy;
  return (
    cx + dx * cos(rad) - dy * sin(rad),
    cy + dx * sin(rad) + dy * cos(rad)
  );
}

/// Mirror (x, y): axis "vertical" reflects across x = [at],
/// "horizontal" across y = [at].
(double, double) mirrorPoint(double x, double y, String axis, double at) =>
    axis == "vertical" ? (2 * at - x, y) : (x, 2 * at - y);

/// Row-major rectangular array positions starting at (x, y).
List<(double, double)> arrayPositions(
    double x, double y, int rows, int cols, double dxM, double dyM) {
  return [
    for (var r = 0; r < rows; r++)
      for (var c = 0; c < cols; c++) (x + c * dxM, y + r * dyM)
  ];
}

/// Measured value of a dimension in metres (Phase 14).
double dimensionValueOf(PlanDimension d) {
  final dx = d.x2 - d.x1, dy = d.y2 - d.y1;
  if (d.kind == "linear") return d.axis == "y" ? dy.abs() : dx.abs();
  return sqrt(dx * dx + dy * dy);
}

/// Dimension value formatted with 2 decimals (e.g. "5.00").
String dimensionTextOf(PlanDimension d) =>
    dimensionValueOf(d).toStringAsFixed(2);

/// Walls derived from a room polygon: one wall per edge (Phase 14).
List<PlanWall> roomWalls(PlanRoom room, {double? thicknessM}) {
  final t = thicknessM ?? room.wallThicknessM;
  final pts = room.points;
  return [
    for (var i = 0; i < pts.length; i++)
      PlanWall(
        id: "${room.id}-W${i + 1}",
        x1: pts[i].$1,
        y1: pts[i].$2,
        x2: pts[(i + 1) % pts.length].$1,
        y2: pts[(i + 1) % pts.length].$2,
        thicknessM: t,
        heightM: room.ceilingHeightM,
        roomId: room.id,
      )
  ];
}

/// Effective walls for drawing/export: explicit plan walls when present,
/// else walls derived per room (Phase 14).
List<PlanWall> planWalls(FloorPlan plan) => plan.walls.isNotEmpty
    ? plan.walls
    : [for (final room in plan.rooms) ...roomWalls(room)];

typedef _DimGeom = ({
  (double, double) q1,
  (double, double) q2,
  (double, double) ext1End,
  (double, double) ext2End,
  (double, double) tickDir,
  (double, double) textPos,
  double value,
});

/// Dimension-line geometry shared by the DXF/SVG writers (Phase 14 §3).
_DimGeom _dimensionGeometry(PlanDimension d) {
  final dx = d.x2 - d.x1, dy = d.y2 - d.y1;
  final len = sqrt(dx * dx + dy * dy);
  final off = d.offsetM;
  (double, double) q1, q2, nHat;
  if (d.kind == "linear" && d.axis == "x") {
    q1 = (d.x1, d.y1 + off);
    q2 = (d.x2, d.y1 + off);
    nHat = (0, off < 0 ? -1 : 1);
  } else if (d.kind == "linear") {
    q1 = (d.x1 + off, d.y1);
    q2 = (d.x1 + off, d.y2);
    nHat = (off < 0 ? -1 : 1, 0);
  } else {
    final n = len > _eps ? (-dy / len, dx / len) : (0.0, 1.0);
    q1 = (d.x1 + n.$1 * off, d.y1 + n.$2 * off);
    q2 = (d.x2 + n.$1 * off, d.y2 + n.$2 * off);
    nHat = off < 0 ? (-n.$1, -n.$2) : n;
  }
  (double, double) extEnd((double, double) q, (double, double) p) {
    final ex = q.$1 - p.$1, ey = q.$2 - p.$2;
    final el = sqrt(ex * ex + ey * ey);
    final u = el > _eps ? (ex / el, ey / el) : nHat;
    return (q.$1 + u.$1 * 0.2, q.$2 + u.$2 * 0.2);
  }

  final ux = q2.$1 - q1.$1, uy = q2.$2 - q1.$2;
  final ul = sqrt(ux * ux + uy * uy);
  final u = ul > _eps ? (ux / ul, uy / ul) : (1.0, 0.0);
  final tick = ((u.$1 - u.$2) / _sqrt2, (u.$2 + u.$1) / _sqrt2);
  final mid = ((q1.$1 + q2.$1) / 2, (q1.$2 + q2.$2) / 2);
  return (
    q1: q1,
    q2: q2,
    ext1End: extEnd(q1, (d.x1, d.y1)),
    ext2End: extEnd(q2, (d.x2, d.y2)),
    tickDir: tick,
    textPos: (mid.$1 + nHat.$1 * 0.1, mid.$2 + nHat.$2 * 0.1),
    value: dimensionValueOf(d),
  );
}

double _normDeg360(double deg) {
  var d = deg % 360;
  if (d < 0) d += 360;
  return d;
}

typedef _OpeningGeom = ({
  (double, double) spanStart,
  (double, double) spanEnd,
  (double, double) hinge,
  (double, double) leafEnd,
  (double, double) swingEnd,
  double arcStartDeg,
  double arcEndDeg,
  double sweepSign,
  (double, double) inward,
});

/// Opening geometry on a rectangular room edge (Phase 14 §3). Edge
/// starts: south (x,y) eastward, north (x,y+W) eastward, west (x,y)
/// northward, east (x+L,y) northward; offsets run from the start corner.
_OpeningGeom _openingGeometry(PlanRoom room, PlanOpening op) {
  final (start, u, v) = switch (op.wall) {
    "north" => ((room.x, room.y + room.widthM), (1.0, 0.0), (0.0, -1.0)),
    "west" => ((room.x, room.y), (0.0, 1.0), (1.0, 0.0)),
    "east" => ((room.x + room.lengthM, room.y), (0.0, 1.0), (-1.0, 0.0)),
    _ => ((room.x, room.y), (1.0, 0.0), (0.0, 1.0)),
  };
  final spanStart =
      (start.$1 + u.$1 * op.offsetM, start.$2 + u.$2 * op.offsetM);
  final spanEnd = (
    start.$1 + u.$1 * (op.offsetM + op.widthM),
    start.$2 + u.$2 * (op.offsetM + op.widthM)
  );
  final hinge = op.hinge == "end" ? spanEnd : spanStart;
  final leafEnd = (hinge.$1 + v.$1 * op.widthM, hinge.$2 + v.$2 * op.widthM);
  final closedDir = op.hinge == "end" ? (-u.$1, -u.$2) : u;
  final leafAngle = atan2(v.$2, v.$1);
  final closedAngle = atan2(closedDir.$2, closedDir.$1);
  var delta = closedAngle - leafAngle;
  while (delta > pi) {
    delta -= 2 * pi;
  }
  while (delta <= -pi) {
    delta += 2 * pi;
  }
  final sign = delta < 0 ? -1.0 : 1.0;
  final swingRad = sign * op.swingDeg * pi / 180;
  final swingDir = (
    v.$1 * cos(swingRad) - v.$2 * sin(swingRad),
    v.$1 * sin(swingRad) + v.$2 * cos(swingRad)
  );
  final swingEnd =
      (hinge.$1 + swingDir.$1 * op.widthM, hinge.$2 + swingDir.$2 * op.widthM);
  final a1 = leafAngle * 180 / pi;
  final a2 = a1 + sign * op.swingDeg;
  return (
    spanStart: spanStart,
    spanEnd: spanEnd,
    hinge: hinge,
    leafEnd: leafEnd,
    swingEnd: swingEnd,
    arcStartDeg: _normDeg360(sign > 0 ? a1 : a2),
    arcEndDeg: _normDeg360(sign > 0 ? a2 : a1),
    sweepSign: sign,
    inward: v,
  );
}

/// The two face lines of a wall, offset ±thickness/2 along the unit
/// normal (-dy, dx)/len (Phase 14 §3).
List<((double, double), (double, double))> _wallFaceLines(PlanWall w) {
  final dx = w.x2 - w.x1, dy = w.y2 - w.y1;
  final len = sqrt(dx * dx + dy * dy);
  if (len <= _eps) return const [];
  final nx = -dy / len * w.thicknessM / 2;
  final ny = dx / len * w.thicknessM / 2;
  return [
    ((w.x1 + nx, w.y1 + ny), (w.x2 + nx, w.y2 + ny)),
    ((w.x1 - nx, w.y1 - ny), (w.x2 - nx, w.y2 - ny)),
  ];
}

/// Object ids grouped by effective layer, in spec §2 order: rooms,
/// walls, openings, panels, devices, dimensions, labels, circuits,
/// background.
Map<String, List<String>> _layerObjectIds(FloorPlan plan) {
  final out = <String, List<String>>{};
  void add(String layer, String id) => out.putIfAbsent(layer, () => []).add(id);
  for (final room in plan.rooms) {
    add("walls", room.id);
  }
  for (final wall in plan.walls) {
    add(wall.layer, wall.id);
  }
  for (final room in plan.rooms) {
    for (var j = 0; j < room.openings.length; j++) {
      add("openings", "${room.id}:op$j");
    }
  }
  for (final panel in plan.panels) {
    add("power", panel.id);
  }
  for (final d in plan.devices) {
    add(deviceLayerId(d.kind), d.id);
  }
  for (final d in plan.dimensions) {
    add(d.layer, d.id);
  }
  for (final l in plan.labels) {
    add(l.layer, l.id);
  }
  for (final c in plan.circuits) {
    add("circuits", c.id);
  }
  for (final o in plan.placedObjects) {
    add(placedObjectLayerId(o), o.id);
  }
  if (plan.background != null) add("background", "background");
  return out;
}

double _pointSegmentDistance(
    double px, double py, double x1, double y1, double x2, double y2) {
  final dx = x2 - x1, dy = y2 - y1;
  final len2 = dx * dx + dy * dy;
  var t = len2 <= _eps ? 0.0 : ((px - x1) * dx + (py - y1) * dy) / len2;
  t = t.clamp(0.0, 1.0);
  return _dist(px, py, x1 + t * dx, y1 + t * dy);
}

const List<String> _cadReferences = [
  "Phase 14 Drawing Studio Pro CAD conventions (snap priority, dimension geometry, wall closure)",
  "DXF R12 ASCII subset; SVG 1.1",
];

/// Prepared collision inputs for a validated plan (Phase 15B2):
/// known parametric objects, room polygons, walls and door-swing
/// sectors. Unknown/non-parametric objects are counted as skipped.
({
  List<CollisionObject> objects,
  List<CollisionRoom> rooms,
  List<CollisionWall> walls,
  List<CollisionDoor> doors,
  int skipped,
}) collisionInputsForPlan(FloorPlan p) {
  final objects = <CollisionObject>[];
  var skipped = 0;
  for (final o in p.placedObjects) {
    final prepared = prepareCollisionObject(o);
    if (prepared == null) {
      skipped++;
    } else {
      objects.add(prepared);
    }
  }
  final rooms = [
    for (final room in p.rooms)
      CollisionRoom(
          id: room.id,
          polygon: room.points,
          ceilingHeightM: room.ceilingHeightM)
  ];
  final walls = [
    for (final wall in planWalls(p))
      CollisionWall(
          id: wall.id,
          x1: wall.x1,
          y1: wall.y1,
          x2: wall.x2,
          y2: wall.y2,
          heightM: wall.heightM)
  ];
  final doors = <CollisionDoor>[];
  for (final room in p.rooms) {
    for (var j = 0; j < room.openings.length; j++) {
      final op = room.openings[j];
      if (op.kind == "window" || op.swingDeg <= _eps) continue;
      final g = _openingGeometry(room, op);
      doors.add(CollisionDoor(
        ref: "${room.id}:opening$j",
        sector: sectorPolygon(g.hinge, op.widthM, g.arcStartDeg, op.swingDeg),
      ));
    }
  }
  return (
    objects: objects,
    rooms: rooms,
    walls: walls,
    doors: doors,
    skipped: skipped
  );
}

/// All §5.4 layout-collision findings for a validated plan.
List<CollisionFinding> collisionFindingsForPlan(FloorPlan p) {
  final inputs = collisionInputsForPlan(p);
  return computeCollisionFindings(
      inputs.objects, inputs.rooms, inputs.walls, inputs.doors);
}

/// Layout-collision findings for a plan's placed objects (plan
/// §5.4; mirror of Python model3d_collisions). Findings are
/// advisory: ok stays true and nothing blocks saving or export.
CalcResult model3dCollisionsCalc({required FloorPlan plan}) {
  final p = validatePlan(plan);
  final inputs = collisionInputsForPlan(p);
  final findings = computeCollisionFindings(
      inputs.objects, inputs.rooms, inputs.walls, inputs.doors);
  final counts = {for (final k in collisionKinds) k: 0};
  for (final f in findings) {
    counts[f.kind] = counts[f.kind]! + 1;
  }
  final overlaps = [
    for (final f in findings)
      if (f.overlapM2 != null) f.overlapM2!
  ];
  final clearances = [
    for (final f in findings)
      if (f.clearanceM != null) f.clearanceM!
  ];
  final hardCount = findings.where((f) => f.severity == "hard").length;
  return CalcResult(
    calculator: "model3d_collisions",
    inputs: {"plan": p.name},
    values: {
      "finding_count": findings.length.toDouble(),
      "hard_count": hardCount.toDouble(),
      "warning_count": (findings.length - hardCount).toDouble(),
      "max_overlap_m2": overlaps.isEmpty ? 0 : overlaps.reduce(max),
      if (clearances.isNotEmpty) "min_clearance_m": clearances.reduce(min),
      "object_count": inputs.objects.length.toDouble(),
      "skipped_count": inputs.skipped.toDouble(),
      for (final k in collisionKinds) "${k}_count": counts[k]!.toDouble(),
    },
    steps: [
      "Checked ${inputs.objects.length} placed object(s) against "
          "${inputs.rooms.length} room(s), ${inputs.walls.length} "
          "wall(s) and ${inputs.doors.length} door swing(s): "
          "${findings.length} finding(s) ($hardCount hard, "
          "${findings.length - hardCount} warning).",
      if (inputs.skipped > 0)
        "${inputs.skipped} unknown/non-parametric object(s) skipped "
            "(no computable footprint).",
    ],
    assumptions: [
      model3dCaveatEn,
      "Collision findings are advisory layout warnings (plan §5.4): "
          "overlap needs footprint intersection > 0.01 m² with "
          "overlapping z-ranges; touching edges are clean. "
          "Door-swing checks apply below a 2.10 m door leaf; tray "
          "runs skip room containment (they span rooms) and report "
          "wall penetrations instead. Wall distances measure to "
          "the wall segment line (room edges are wall faces).",
    ],
    warningKeys: const [],
    references: const [
      "Parametric 3D library layout warnings, Phase 15B plan §5.4"
    ],
    ok: true,
    details: {
      "findings": [for (final f in findings) f.toJson()],
    },
  );
}

/// Snap a point to plan geometry (endpoint > midpoint > center on
/// ties), else to the grid (Phase 14 §2, mirror of
/// drawing_snap_point).
CalcResult snapPointCalc({
  required double x,
  required double y,
  required FloorPlan plan,
  double gridM = 0.25,
  double toleranceM = 0.3,
}) {
  if (gridM < 0) _fail("grid_m", "Grid must be >= 0");
  if (toleranceM < 0) _fail("tolerance_m", "Tolerance must be >= 0");
  final candidates =
      <({double x, double y, String type, String targetId, int order})>[];
  var order = 0;
  void add(double cx, double cy, String type, String targetId) => candidates
      .add((x: cx, y: cy, type: type, targetId: targetId, order: order++));
  for (final room in plan.rooms) {
    final pts = room.points;
    for (final p in pts) {
      add(p.$1, p.$2, "endpoint", room.id);
    }
    for (var i = 0; i < pts.length; i++) {
      final a = pts[i], b = pts[(i + 1) % pts.length];
      add((a.$1 + b.$1) / 2, (a.$2 + b.$2) / 2, "midpoint", room.id);
    }
    final xs = pts.map((p) => p.$1), ys = pts.map((p) => p.$2);
    add((xs.reduce(min) + xs.reduce(max)) / 2,
        (ys.reduce(min) + ys.reduce(max)) / 2, "center", room.id);
  }
  for (final wall in plan.walls) {
    add(wall.x1, wall.y1, "endpoint", wall.id);
    add(wall.x2, wall.y2, "endpoint", wall.id);
    add((wall.x1 + wall.x2) / 2, (wall.y1 + wall.y2) / 2, "midpoint", wall.id);
  }
  for (final d in plan.dimensions) {
    add(d.x1, d.y1, "endpoint", d.id);
    add(d.x2, d.y2, "endpoint", d.id);
  }
  for (final d in plan.devices) {
    add(d.x, d.y, "center", d.id);
  }
  for (final p in plan.panels) {
    add(p.x, p.y, "center", p.id);
  }

  const priority = {"endpoint": 0, "midpoint": 1, "center": 2};
  ({double x, double y, String type, String targetId, int order})? best;
  var bestDist = double.infinity;
  for (final c in candidates) {
    final dist = _dist(x, y, c.x, c.y);
    if (dist > toleranceM) continue;
    if (best == null || dist < bestDist - 1e-9) {
      best = c;
      bestDist = dist;
    } else if (dist <= bestDist + 1e-9) {
      final pNew = priority[c.type]!, pBest = priority[best.type]!;
      if (pNew < pBest || (pNew == pBest && c.order < best.order)) {
        best = c;
        bestDist = dist;
      }
    }
  }

  double outX = x, outY = y, distance = 0;
  var snapped = false;
  var snapType = "none";
  String? targetId;
  if (best != null) {
    outX = best.x;
    outY = best.y;
    distance = bestDist;
    snapped = true;
    snapType = best.type;
    targetId = best.targetId;
  } else if (gridM > 0) {
    final gx = snapToGrid(x, gridM), gy = snapToGrid(y, gridM);
    if (gx != x || gy != y) {
      outX = gx;
      outY = gy;
      distance = _dist(x, y, gx, gy);
      snapped = true;
      snapType = "grid";
    }
  }

  return CalcResult(
    calculator: "drawing_snap_point",
    inputs: {
      "Point": "(${_fmt(x)}, ${_fmt(y)}) m",
      "Grid": "${_fmt(gridM)} m",
      "Tolerance": "${_fmt(toleranceM)} m",
    },
    values: {
      "x": outX,
      "y": outY,
      "snapped": snapped ? 1 : 0,
      "distance_m": distance,
    },
    steps: [
      snapped
          ? "Snapped to $snapType${targetId != null ? " of $targetId" : ""} at (${_fmt(outX)}, ${_fmt(outY)}) m, ${distance.toStringAsFixed(3)} m away."
          : "No candidate within ${_fmt(toleranceM)} m and the grid snap does not move the point.",
    ],
    assumptions: const [
      "Snap priority on ties (within 1e-9 m): endpoint > midpoint > center, then generation order (rooms, walls, dimensions, devices, panels).",
      "Grid snap rounds half up to the nearest grid multiple (existing snap_to_grid).",
    ],
    warningKeys: const ["warn_drawing_assist"],
    references: _cadReferences,
    clauseRefs: clauseRefsFor("drawing_snap_point"),
    ok: true,
    details: {
      "x": outX,
      "y": outY,
      "snapped": snapped,
      "distance_m": distance,
      "snap_type": snapType,
      "target_id": targetId,
    },
  );
}

/// Value of one dimension (Phase 14 §2, mirror of
/// drawing_dimension_value).
CalcResult dimensionValueCalc(PlanDimension dimension) {
  if (dimension.kind != "aligned" && dimension.kind != "linear") {
    _fail("dimension.kind", "Dimension kind must be aligned or linear");
  }
  if (dimension.axis != "x" && dimension.axis != "y") {
    _fail("dimension.axis", "Dimension axis must be x or y");
  }
  final dx = dimension.x2 - dimension.x1;
  final dy = dimension.y2 - dimension.y1;
  final value = dimensionValueOf(dimension);
  final text = value.toStringAsFixed(2);
  return CalcResult(
    calculator: "drawing_dimension_value",
    inputs: {
      "Dimension": dimension.id,
      "Kind":
          dimension.kind == "linear" ? "linear (${dimension.axis})" : "aligned",
      "Endpoints":
          "(${_fmt(dimension.x1)}, ${_fmt(dimension.y1)}) -> (${_fmt(dimension.x2)}, ${_fmt(dimension.y2)}) m",
    },
    values: {
      "value_m": value,
      "dx_m": dx,
      "dy_m": dy,
    },
    steps: [
      dimension.kind == "linear"
          ? "Linear ${dimension.axis}: |${dimension.axis == "x" ? "dx" : "dy"}| = $text m (dx ${_fmt(dx)} m, dy ${_fmt(dy)} m)."
          : "Aligned: hypot(${_fmt(dx)}, ${_fmt(dy)}) = $text m.",
    ],
    assumptions: const [
      "Aligned dimensions measure the true endpoint distance; linear dimensions measure the axis projection.",
      "Dimension text is the value formatted with 2 decimals.",
    ],
    warningKeys: const ["warn_drawing_assist"],
    references: _cadReferences,
    clauseRefs: clauseRefsFor("drawing_dimension_value"),
    ok: true,
    details: {
      "text": text,
      "kind": dimension.kind,
      "axis": dimension.axis,
    },
  );
}

/// Check whether a wall list forms one closed loop (Phase 14 §2,
/// mirror of drawing_close_walls).
CalcResult closeWallsCalc(List<PlanWall> walls) {
  for (final w in walls) {
    if (w.lengthM <= 0) _fail("walls.${w.id}", "Wall length must be > 0");
  }
  (int, int) nodeKey(double x, double y) =>
      ((x * 1000 + 1e-7).round(), (y * 1000 + 1e-7).round());
  final nodePoints = <(int, int), (double, double)>{};
  final degree = <(int, int), int>{};
  var perimeter = 0.0;
  for (final w in walls) {
    perimeter += w.lengthM;
    for (final (px, py) in [(w.x1, w.y1), (w.x2, w.y2)]) {
      final key = nodeKey(px, py);
      nodePoints.putIfAbsent(key, () => (px, py));
      degree[key] = (degree[key] ?? 0) + 1;
    }
  }
  var closed = walls.length >= 3 && degree.values.every((d) => d == 2);
  final points = <(double, double)>[];
  var area = 0.0;
  if (closed) {
    final start = nodeKey(walls.first.x1, walls.first.y1);
    final used = <int>{};
    var current = start;
    points.add(nodePoints[start]!);
    while (used.length < walls.length) {
      var advanced = false;
      for (var i = 0; i < walls.length; i++) {
        if (used.contains(i)) continue;
        final w = walls[i];
        final k1 = nodeKey(w.x1, w.y1), k2 = nodeKey(w.x2, w.y2);
        if (k1 == current || k2 == current) {
          final next = k1 == current ? k2 : k1;
          used.add(i);
          advanced = true;
          if (next == start) {
            current = next;
          } else {
            points.add(nodePoints[next]!);
            current = next;
          }
          break;
        }
      }
      if (!advanced) break;
    }
    closed = used.length == walls.length && current == start;
    if (closed) {
      var shoelace = 0.0;
      for (var i = 0; i < points.length; i++) {
        final (x1, y1) = points[i];
        final (x2, y2) = points[(i + 1) % points.length];
        shoelace += x1 * y2 - x2 * y1;
      }
      area = shoelace.abs() / 2;
    } else {
      points.clear();
    }
  }
  return CalcResult(
    calculator: "drawing_close_walls",
    inputs: {"Walls": "${walls.length}"},
    values: {
      "closed": closed ? 1 : 0,
      "area_m2": closed ? area : 0,
      "perimeter_m": perimeter,
      "point_count": closed ? points.length.toDouble() : 0,
      "wall_count": walls.length.toDouble(),
    },
    steps: [
      closed
          ? "Closed loop of ${walls.length} wall(s): area ${area.toStringAsFixed(2)} m2, perimeter ${perimeter.toStringAsFixed(2)} m, ${points.length} corner(s)."
          : "Open chain: ${walls.length} wall(s), perimeter ${perimeter.toStringAsFixed(2)} m; every node must have degree 2 in a single cycle to close.",
    ],
    assumptions: const [
      "Nodes are endpoints rounded to 3 decimals; closed iff at least 3 walls, every node degree is 2, and one cycle covers all walls.",
      "Area is the shoelace absolute value of the ordered cycle points.",
    ],
    warningKeys: const ["warn_drawing_assist"],
    references: _cadReferences,
    clauseRefs: clauseRefsFor("drawing_close_walls"),
    ok: closed,
    details: {
      "closed": closed,
      "points": [
        for (final p in points) [p.$1, p.$2]
      ],
    },
  );
}

/// Derive the walls of one room (Phase 14 §2, mirror of
/// drawing_room_walls).
CalcResult roomWallsCalc(PlanRoom room, {double? thicknessM}) {
  if (room.lengthM <= 0 || room.widthM <= 0) {
    _fail("room", "Room dimensions must be > 0");
  }
  final t = thicknessM ?? room.wallThicknessM;
  if (t <= 0) _fail("thickness_m", "Wall thickness must be > 0");
  final walls = roomWalls(room, thicknessM: t);
  final total = walls.fold(0.0, (a, w) => a + w.lengthM);
  return CalcResult(
    calculator: "drawing_room_walls",
    inputs: {
      "Room": "${room.name} ${_fmt(room.lengthM)} x ${_fmt(room.widthM)} m",
      "Thickness": "${_fmt(t)} m",
    },
    values: {
      "wall_count": walls.length.toDouble(),
      "total_length_m": total,
      "thickness_m": t,
    },
    steps: [
      "${walls.length} wall(s) derived from the room polygon edges, total length ${total.toStringAsFixed(2)} m at ${_fmt(t)} m thickness, height ${_fmt(room.ceilingHeightM)} m.",
    ],
    assumptions: const [
      "One wall per polygon edge, ids \"{room_id}-W{i+1}\", height = ceiling height.",
      "Thickness defaults to the room wall_thickness_m (0.2 m).",
    ],
    warningKeys: const ["warn_drawing_assist"],
    references: _cadReferences,
    clauseRefs: clauseRefsFor("drawing_room_walls"),
    ok: true,
    details: {
      "walls": walls.map((w) => w.toJson()).toList(),
      "room_id": room.id,
    },
  );
}

/// Objects on one CAD layer by effective-layer mapping (Phase 14 §2,
/// mirror of drawing_layer_objects).
CalcResult layerObjectsCalc({
  required FloorPlan plan,
  required String layerId,
}) {
  PlanLayer? layer;
  for (final l in plan.layers) {
    if (l.id == layerId) layer = l;
  }
  if (layer == null) {
    throw CalcValidationException(
        "layer_id", "err_choice", "Unknown layer $layerId");
  }
  final ids = _layerObjectIds(plan)[layerId] ?? const <String>[];
  return CalcResult(
    calculator: "drawing_layer_objects",
    inputs: {"Plan": plan.name, "Layer": layerId},
    values: {
      "object_count": ids.length.toDouble(),
      "visible": layer.visible ? 1 : 0,
      "locked": layer.locked ? 1 : 0,
    },
    steps: [
      "Layer ${layer.name} ($layerId): ${ids.length} object(s), ${layer.visible ? "visible" : "hidden"}, ${layer.locked ? "locked" : "unlocked"}.",
    ],
    assumptions: const [
      "Effective layers: rooms->walls, openings->openings, luminaires->lighting, detectors/sounders->fire, sockets/switches/panels->power, cameras->elv, circuits->circuits, 3D-library furniture->furniture, equipment->equipment, background->background; walls/dimensions/labels use their own layer.",
      "Object id order: rooms, walls, openings, panels, devices, dimensions, labels, circuits, placed objects, background.",
    ],
    warningKeys: const ["warn_drawing_assist"],
    references: _cadReferences,
    clauseRefs: clauseRefsFor("drawing_layer_objects"),
    ok: true,
    details: {
      "layer_id": layerId,
      "object_ids": ids,
      "visible": layer.visible,
      "locked": layer.locked,
    },
  );
}

/// Point transforms: rotate / mirror / rectangular array (Phase 14 §2,
/// mirror of drawing_transform).
CalcResult transformCalc({
  required String op,
  required double x,
  required double y,
  double cx = 0,
  double cy = 0,
  double angleDeg = 0,
  String axis = "vertical",
  double at = 0,
  int rows = 1,
  int cols = 1,
  double dxM = 0,
  double dyM = 0,
}) {
  switch (op) {
    case "rotate":
      final (rx, ry) = rotatePoint(x, y, cx, cy, angleDeg);
      return CalcResult(
        calculator: "drawing_transform",
        inputs: {
          "Op": "rotate",
          "Point": "(${_fmt(x)}, ${_fmt(y)}) m",
          "Centre": "(${_fmt(cx)}, ${_fmt(cy)}) m",
          "Angle": "${_fmt(angleDeg)} deg",
        },
        values: {"x": rx, "y": ry},
        steps: [
          "Rotate (${_fmt(x)}, ${_fmt(y)}) about (${_fmt(cx)}, ${_fmt(cy)}) by ${_fmt(angleDeg)} deg CCW -> (${rx.toStringAsFixed(3)}, ${ry.toStringAsFixed(3)}) m.",
        ],
        assumptions: const ["Rotation is counter-clockwise positive."],
        warningKeys: const ["warn_drawing_assist"],
        references: _cadReferences,
        clauseRefs: clauseRefsFor("drawing_transform"),
        ok: true,
        details: const {"op": "rotate"},
      );
    case "mirror":
      if (axis != "vertical" && axis != "horizontal") {
        _fail("axis", "Mirror axis must be vertical or horizontal");
      }
      final (mx, my) = mirrorPoint(x, y, axis, at);
      return CalcResult(
        calculator: "drawing_transform",
        inputs: {
          "Op": "mirror",
          "Point": "(${_fmt(x)}, ${_fmt(y)}) m",
          "Axis": "$axis at ${_fmt(at)} m",
        },
        values: {"x": mx, "y": my},
        steps: [
          axis == "vertical"
              ? "Mirror across x = ${_fmt(at)}: x' = 2*${_fmt(at)} - ${_fmt(x)} = ${_fmt(mx)} m."
              : "Mirror across y = ${_fmt(at)}: y' = 2*${_fmt(at)} - ${_fmt(y)} = ${_fmt(my)} m.",
        ],
        assumptions: const [
          "Vertical mirrors across the line x = at; horizontal across y = at."
        ],
        warningKeys: const ["warn_drawing_assist"],
        references: _cadReferences,
        clauseRefs: clauseRefsFor("drawing_transform"),
        ok: true,
        details: const {"op": "mirror"},
      );
    case "array":
      if (rows <= 0) _fail("rows", "Rows must be a positive int");
      if (cols <= 0) _fail("cols", "Cols must be a positive int");
      final positions = arrayPositions(x, y, rows, cols, dxM, dyM);
      final first = positions.first, last = positions.last;
      return CalcResult(
        calculator: "drawing_transform",
        inputs: {
          "Op": "array",
          "Origin": "(${_fmt(x)}, ${_fmt(y)}) m",
          "Grid": "$rows rows x $cols cols",
          "Spacing": "${_fmt(dxM)} x ${_fmt(dyM)} m",
        },
        values: {
          "count": positions.length.toDouble(),
          "first_x": first.$1,
          "first_y": first.$2,
          "last_x": last.$1,
          "last_y": last.$2,
        },
        steps: [
          "Array $rows x $cols from (${_fmt(x)}, ${_fmt(y)}) m: ${positions.length} position(s), last at (${_fmt(last.$1)}, ${_fmt(last.$2)}) m.",
        ],
        assumptions: const ["Positions are row-major: (x + c*dx, y + r*dy)."],
        warningKeys: const ["warn_drawing_assist"],
        references: _cadReferences,
        clauseRefs: clauseRefsFor("drawing_transform"),
        ok: true,
        details: {
          "op": "array",
          "positions": [
            for (final p in positions) [p.$1, p.$2]
          ],
        },
      );
    default:
      _fail("op", "Transform op must be rotate, mirror or array");
  }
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
  for (final seg
      in plan.background?.segments ?? const <PlanBackgroundSegment>[]) {
    add(seg.x1, seg.y1);
    add(seg.x2, seg.y2);
  }
  for (final wall in planWalls(plan)) {
    add(wall.x1, wall.y1);
    add(wall.x2, wall.y2);
  }
  for (final d in plan.dimensions) {
    final g = _dimensionGeometry(d);
    add(d.x1, d.y1);
    add(d.x2, d.y2);
    add(g.q1.$1, g.q1.$2);
    add(g.q2.$1, g.q2.$2);
    add(g.ext1End.$1, g.ext1End.$2);
    add(g.ext2End.$1, g.ext2End.$2);
    add(g.textPos.$1, g.textPos.$2);
  }
  for (final l in plan.labels) {
    add(l.x, l.y);
  }
  for (final room in plan.rooms) {
    if (room.polygon != null) continue;
    for (final op in room.openings) {
      final g = _openingGeometry(room, op);
      add(g.spanStart.$1, g.spanStart.$2);
      add(g.spanEnd.$1, g.spanEnd.$2);
      add(g.leafEnd.$1, g.leafEnd.$2);
      add(g.swingEnd.$1, g.swingEnd.$2);
    }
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
    final pts = room.points
        .map((pt) =>
            "${sx(pt.$1).toStringAsFixed(1)},${sy(pt.$2).toStringAsFixed(1)}")
        .join(" ");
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
  String svgLine((double, double) a, (double, double) b, String stroke,
          [double width = 1.4]) =>
      '<line x1="${sx(a.$1).toStringAsFixed(1)}" y1="${sy(a.$2).toStringAsFixed(1)}" x2="${sx(b.$1).toStringAsFixed(1)}" y2="${sy(b.$2).toStringAsFixed(1)}" stroke="$stroke" stroke-width="$width"/>';
  // Phase 15B2 (plan §5.6): placed-object footprints + detail
  // lines + labels, same geometry as the PDF plan.
  for (final obj in p.placedObjects) {
    if (obj.raw != null) continue;
    ModelGeometry geo;
    try {
      geo = placedObjectGeometry(obj);
    } on CalcValidationException {
      continue;
    }
    final pts = geo.footprint
        .map((pt) =>
            "${sx(pt.$1).toStringAsFixed(1)},${sy(pt.$2).toStringAsFixed(1)}")
        .join(" ");
    parts.add(
        '<polygon points="$pts" fill="#e8e2d8" stroke="#8d6e63" stroke-width="1.2"/>');
    for (final (a, b) in geo.detailLines) {
      parts.add(svgLine(a, b, "#8d6e63", 0.7));
    }
    final def = model3dDefById(obj.modelId);
    if (def != null) {
      final boq = resolvedBoqCode(
          obj.modelId, resolveModelParams(obj.modelId, obj.params));
      final label = obj.label ??
          (ar ? def.nameAr : def.nameEn) + (boq != null ? " · $boq" : "");
      final lp = footprintCentroid(geo.footprint);
      parts.add(
          '<text x="${sx(lp.$1).toStringAsFixed(0)}" y="${sy(lp.$2).toStringAsFixed(0)}" font-size="8" text-anchor="middle" fill="#5d4037">${_xmlEscape(label)}</text>');
    }
  }
  for (final wall in planWalls(p)) {
    for (final (a, b) in _wallFaceLines(wall)) {
      parts.add(svgLine(a, b, "#212121", 1.6));
    }
  }
  for (final room in p.rooms) {
    if (room.polygon != null) continue;
    for (final op in room.openings) {
      final g = _openingGeometry(room, op);
      if (op.kind == "window") {
        final t = room.wallThicknessM;
        for (final k in [-t / 2, 0.0, t / 2]) {
          parts.add(svgLine((
            g.spanStart.$1 + g.inward.$1 * k,
            g.spanStart.$2 + g.inward.$2 * k
          ), (
            g.spanEnd.$1 + g.inward.$1 * k,
            g.spanEnd.$2 + g.inward.$2 * k
          ), "#00838f"));
        }
      } else {
        parts.add(svgLine(g.hinge, g.leafEnd, "#6d4c00"));
        final rPx = (op.widthM * scalePxPerM).toStringAsFixed(1);
        final sweep = g.sweepSign > 0 ? 1 : 0;
        parts.add(
            '<path d="M ${sx(g.leafEnd.$1).toStringAsFixed(1)} ${sy(g.leafEnd.$2).toStringAsFixed(1)} A $rPx $rPx 0 0 $sweep ${sx(g.swingEnd.$1).toStringAsFixed(1)} ${sy(g.swingEnd.$2).toStringAsFixed(1)}" fill="none" stroke="#6d4c00" stroke-width="1.2"/>');
      }
    }
  }
  for (final d in p.dimensions) {
    final g = _dimensionGeometry(d);
    parts.add(svgLine((d.x1, d.y1), g.ext1End, "#00838f", 0.8));
    parts.add(svgLine((d.x2, d.y2), g.ext2End, "#00838f", 0.8));
    parts.add(svgLine(g.q1, g.q2, "#00838f", 1.2));
    for (final q in [g.q1, g.q2]) {
      parts.add(svgLine(
          (q.$1 - g.tickDir.$1 * 0.075, q.$2 - g.tickDir.$2 * 0.075),
          (q.$1 + g.tickDir.$1 * 0.075, q.$2 + g.tickDir.$2 * 0.075),
          "#00838f",
          1.2));
    }
    parts.add(
        '<text x="${sx(g.textPos.$1).toStringAsFixed(0)}" y="${sy(g.textPos.$2).toStringAsFixed(0)}" font-size="10" text-anchor="middle" fill="#00838f">${g.value.toStringAsFixed(2)}</text>');
  }
  for (final l in p.labels) {
    final lx = sx(l.x), ly = sy(l.y);
    final rotate = l.rotationDeg == 0
        ? ""
        : ' transform="rotate(${(-l.rotationDeg).toStringAsFixed(1)} ${lx.toStringAsFixed(1)} ${ly.toStringAsFixed(1)})"';
    parts.add(
        '<text x="${lx.toStringAsFixed(0)}" y="${ly.toStringAsFixed(0)}" font-size="11" fill="#4a148c"$rotate>${_xmlEscape(l.text)}</text>');
  }
  for (final panel in p.panels) {
    final halfPx = 9 * panel.scale;
    final rotate = panel.rotationDeg == 0
        ? ""
        : ' transform="rotate(${(-panel.rotationDeg).toStringAsFixed(1)} ${sx(panel.x).toStringAsFixed(1)} ${sy(panel.y).toStringAsFixed(1)})"';
    parts.add(
        '<rect x="${(sx(panel.x) - halfPx).toStringAsFixed(0)}" y="${(sy(panel.y) - halfPx).toStringAsFixed(0)}" width="${(2 * halfPx).toStringAsFixed(0)}" height="${(2 * halfPx).toStringAsFixed(0)}" fill="#1a1a2e"$rotate/>');
    parts.add(
        '<text x="${(sx(panel.x) + 12).toStringAsFixed(0)}" y="${(sy(panel.y) + 4).toStringAsFixed(0)}" font-size="11" font-weight="bold" fill="#1a1a2e">${_xmlEscape(panel.name)}</text>');
  }
  for (final d in p.devices) {
    final color = kindColors[d.kind]!;
    parts.add(
        '<circle cx="${sx(d.x).toStringAsFixed(1)}" cy="${sy(d.y).toStringAsFixed(1)}" r="${(8 * d.scale).toStringAsFixed(1)}" fill="$color" fill-opacity="0.25" stroke="$color" stroke-width="1.6"/>');
    final rotate = d.rotationDeg == 0
        ? ""
        : ' transform="rotate(${(-d.rotationDeg).toStringAsFixed(1)} ${sx(d.x).toStringAsFixed(1)} ${sy(d.y).toStringAsFixed(1)})"';
    parts.add(
        '<text x="${sx(d.x).toStringAsFixed(0)}" y="${(sy(d.y) + 3).toStringAsFixed(0)}" font-size="8" text-anchor="middle" fill="$color"$rotate>${kindSymbol[d.kind]}</text>');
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

  void text(String layer, double x, double y, double height, String value,
      {double? rotation}) {
    pair(0, "TEXT");
    pair(8, layer);
    pair(10, f3(x));
    pair(20, f3(y));
    pair(30, "0.0");
    pair(40, f3(height));
    if (rotation != null) pair(50, f3(rotation));
    pair(1, value.replaceAll("\n", " "));
  }

  void arc(String layer, double x, double y, double r, double startDeg,
      double endDeg) {
    pair(0, "ARC");
    pair(8, layer);
    pair(10, f3(x));
    pair(20, f3(y));
    pair(30, "0.0");
    pair(40, f3(r));
    pair(50, f3(startDeg));
    pair(51, f3(endDeg));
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
  for (final wall in planWalls(p)) {
    for (final (a, b) in _wallFaceLines(wall)) {
      line("A-WALL", a.$1, a.$2, b.$1, b.$2);
    }
  }
  for (final room in p.rooms) {
    for (final op in room.openings) {
      if (room.polygon != null) {
        text("E-TEXT", room.x + op.offsetM, room.y, 0.15,
            "${op.kind} ${_fmt(op.widthM)} m");
        continue;
      }
      final g = _openingGeometry(room, op);
      if (op.kind == "window") {
        final t = room.wallThicknessM;
        for (final k in [-t / 2, 0.0, t / 2]) {
          line(
              "A-WINDOW",
              g.spanStart.$1 + g.inward.$1 * k,
              g.spanStart.$2 + g.inward.$2 * k,
              g.spanEnd.$1 + g.inward.$1 * k,
              g.spanEnd.$2 + g.inward.$2 * k);
        }
      } else {
        line("A-DOOR", g.hinge.$1, g.hinge.$2, g.leafEnd.$1, g.leafEnd.$2);
        arc("A-DOOR", g.hinge.$1, g.hinge.$2, op.widthM, g.arcStartDeg,
            g.arcEndDeg);
      }
    }
  }
  for (final d in p.dimensions) {
    final g = _dimensionGeometry(d);
    line("A-DIMS", d.x1, d.y1, g.ext1End.$1, g.ext1End.$2);
    line("A-DIMS", d.x2, d.y2, g.ext2End.$1, g.ext2End.$2);
    line("A-DIMS", g.q1.$1, g.q1.$2, g.q2.$1, g.q2.$2);
    for (final q in [g.q1, g.q2]) {
      line("A-DIMS", q.$1 - g.tickDir.$1 * 0.075, q.$2 - g.tickDir.$2 * 0.075,
          q.$1 + g.tickDir.$1 * 0.075, q.$2 + g.tickDir.$2 * 0.075);
    }
    text("A-DIMS", g.textPos.$1, g.textPos.$2, 0.2, g.value.toStringAsFixed(2));
  }
  for (final l in p.labels) {
    text("A-LABEL", l.x, l.y, 0.25, l.text, rotation: l.rotationDeg);
  }
  for (final panel in p.panels) {
    final half = 0.25 * panel.scale;
    final corners = [
      for (final (ox, oy) in [
        (-half, -half),
        (half, -half),
        (half, half),
        (-half, half)
      ])
        rotatePoint(
            panel.x + ox, panel.y + oy, panel.x, panel.y, panel.rotationDeg)
    ];
    for (var i = 0; i < corners.length; i++) {
      final a = corners[i], b = corners[(i + 1) % corners.length];
      line("E-POWER", a.$1, a.$2, b.$1, b.$2);
    }
    text("E-TEXT", panel.x + 0.3, panel.y, 0.2, panel.name);
  }
  for (final d in p.devices) {
    final layer = kindLayer[d.kind]!;
    circle(layer, d.x, d.y, 0.15 * d.scale);
    text(layer, d.x - 0.08, d.y - 0.06, 0.12, kindSymbol[d.kind]!,
        rotation: d.rotationDeg);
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
  final entityCount =
      count("LINE") + count("CIRCLE") + count("TEXT") + count("ARC");
  final walls = planWalls(p);
  final openingCount = p.rooms.fold(0, (a, r) => a + r.openings.length);
  return CalcResult(
    calculator: "drawing_export",
    inputs: {"Plan": p.name, "Language": language},
    values: {
      "room_count": p.rooms.length.toDouble(),
      "device_count": p.devices.length.toDouble(),
      "panel_count": p.panels.length.toDouble(),
      "circuit_count": p.circuits.length.toDouble(),
      "wall_count": walls.length.toDouble(),
      "dimension_count": p.dimensions.length.toDouble(),
      "label_count": p.labels.length.toDouble(),
      "opening_count": openingCount.toDouble(),
      "placed_object_count": p.placedObjects.length.toDouble(),
      "furniture_count": p.placedObjects
          .where((o) => placedObjectLayerId(o) == "furniture")
          .length
          .toDouble(),
      "equipment_count": p.placedObjects
          .where((o) => placedObjectLayerId(o) == "equipment")
          .length
          .toDouble(),
      "svg_bytes": svg.length.toDouble(),
      "dxf_bytes": dxf.length.toDouble(),
      "dxf_entity_count": entityCount.toDouble(),
      "layer_count": dxfLayers.length.toDouble(),
    },
    steps: [
      "SVG plan rendered: rooms, walls, openings, dimensions, labels, device symbols, circuit labels, legend and title block.",
      "DXF rendered ($entityCount entities on ${dxfLayers.length} layers, units metres) for AutoCAD handoff.",
      "The A3/A4 PDF plan is rendered by the app from the same plan model.",
    ],
    assumptions: const [
      "DXF is a minimal R12 subset (LINE/CIRCLE/TEXT/ARC) — symbols are circles with text tags, not CAD blocks; refine in AutoCAD for issued drawings.",
      "Walls export as double face lines (explicit plan walls, else derived per room); doors as leaf + swing arc, windows as triple lines, dimensions with extension lines, ticks and value text.",
      "Placed 3D-library objects (Phase 15B) are counted in the export summary; their footprints join the SVG/PDF in 15B2 and DXF BLOCK/INSERT in 15B3.",
    ],
    warningKeys: const ["warn_drawing_assist"],
    references: const ["DXF R12 ASCII subset; SVG 1.1"],
    clauseRefs: clauseRefsFor("drawing_export"),
    ok: true,
    details: {
      "svg": svg,
      "dxf": dxf,
      "dxf_layers": dxfLayers,
      "plan": p.toJson()
    },
  );
}

/// Lux grid for the editor heatmap overlay (Phase 3 engine on placed
/// luminaires of one room). Returns null when the room has no usable
/// luminaires.
LightingOutcome? roomLuxGrid(PlanRoom room, List<PlanDevice> devices,
    {double maintenanceFactor = 0.8, String reflectanceSet = "70/50/20"}) {
  final luminaires = devices
      .where((d) => d.kind == "luminaire" && d.roomId == room.id)
      .toList();
  if (luminaires.isEmpty) return null;
  final byId = <String, List<PlanDevice>>{};
  for (final d in luminaires) {
    byId.putIfAbsent(d.luminaire?.id ?? d.luminaireId ?? "", () => []).add(d);
  }
  final mainId = byId.entries
      .reduce((a, b) => b.value.length > a.value.length ? b : a)
      .key;
  Luminaire? inlineLum;
  for (final d in byId[mainId]!) {
    if (d.luminaire != null) {
      inlineLum = d.luminaire;
      break;
    }
  }
  final lum = inlineLum ?? seedLuminaireById[mainId];
  if (lum == null) return null;
  final positions = <(double, double)>[
    for (final d in byId[mainId]!)
      if (d.x - room.x >= 0 &&
          d.x - room.x <= room.lengthM &&
          d.y - room.y >= 0 &&
          d.y - room.y <= room.widthM)
        (d.x - room.x, d.y - room.y),
  ];
  if (positions.isEmpty) return null;
  return calculatePointGrid(
    lengthM: room.lengthM,
    widthM: room.widthM,
    ceilingM: room.ceilingHeightM,
    workplaneM: room.workingPlaneHeightM,
    luminaire: lum,
    positions: positions,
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

typedef DxfSegment = ({
  double x1,
  double y1,
  double x2,
  double y2,
  String layer
});
typedef DxfPolyline = ({
  List<(double, double)> points,
  bool closed,
  String layer
});
typedef DxfCircle = ({double x, double y, double r, String layer});
typedef DxfText = ({
  double x,
  double y,
  String text,
  String layer,
  double rotation
});
typedef DxfArc = ({
  double x,
  double y,
  double r,
  double startDeg,
  double endDeg,
  String layer
});
typedef DxfEntities = ({
  List<DxfSegment> segments,
  List<DxfPolyline> polylines,
  List<DxfCircle> circles,
  List<DxfText> texts,
  List<DxfArc> arcs,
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
/// TEXT/ARC + legacy POLYLINE/VERTEX/SEQEND). Returns raw entities in
/// file units plus the $INSUNITS scale to metres (1.0 when absent).
/// Arcs are also approximated as 8 segments appended to `segments`;
/// TEXT rotation (code 50) is captured.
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
    "ARC",
    "POLYLINE",
    "VERTEX",
    "SEQEND",
  };
  var insunits = 0;
  final entities =
      <({String type, String layer, List<(String, String)> codes})>[];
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
  final arcs = <DxfArc>[];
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
        final xs = [
          for (final v in m["10"] ?? const <String>[]) double.tryParse(v) ?? 0.0
        ];
        final ys = [
          for (final v in m["20"] ?? const <String>[]) double.tryParse(v) ?? 0.0
        ];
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
        circles.add((
          x: fval(m, "10"),
          y: fval(m, "20"),
          r: fval(m, "40"),
          layer: layer
        ));
      case "TEXT":
        texts.add((
          x: fval(m, "10"),
          y: fval(m, "20"),
          text: (m["1"] ?? const [""]).first,
          layer: layer,
          rotation: fval(m, "50"),
        ));
      case "ARC":
        final arc = (
          x: fval(m, "10"),
          y: fval(m, "20"),
          r: fval(m, "40"),
          startDeg: fval(m, "50"),
          endDeg: fval(m, "51"),
          layer: layer,
        );
        arcs.add(arc);
        var sweep = arc.endDeg - arc.startDeg;
        while (sweep <= 0) {
          sweep += 360;
        }
        (double, double) arcPoint(int i) {
          final rad = (arc.startDeg + sweep * i / 8) * pi / 180;
          return (arc.x + arc.r * cos(rad), arc.y + arc.r * sin(rad));
        }

        for (var i = 0; i < 8; i++) {
          final a = arcPoint(i), b = arcPoint(i + 1);
          segments.add((x1: a.$1, y1: a.$2, x2: b.$1, y2: b.$2, layer: layer));
        }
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
    arcs: arcs,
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

  String keyOf(double x, double y) =>
      "${(x * 1000).round()},${(y * 1000).round()}";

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
    final key = "${keyOf(minX, minY)}|${keyOf(maxX, maxY)}";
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

/// Reconstruct walls from A-WALL segment pairs (Phase 14 §3): parallel
/// segments (direction cosine > 0.999, projected overlap > 50% of the
/// shorter, perpendicular distance 0.05-0.6 m) pair greedily in segment
/// order into a centreline wall; unpaired segments become 0.2 m walls.
List<Map<String, dynamic>> _reconstructWalls(List<DxfSegment> segments) {
  final segs = [
    for (final s in segments)
      if (s.layer.toUpperCase() == "A-WALL") s
  ];
  final used = List<bool>.filled(segs.length, false);
  final walls = <Map<String, dynamic>>[];
  void addWall(double x1, double y1, double x2, double y2, double thickness) {
    walls.add({
      "id": "W${walls.length + 1}",
      "x1": _round3(x1),
      "y1": _round3(y1),
      "x2": _round3(x2),
      "y2": _round3(y2),
      "thickness_m": _round3(thickness),
      "height_m": 3.0,
      "layer": "walls",
      "room_id": null,
    });
  }

  for (var i = 0; i < segs.length; i++) {
    if (used[i]) continue;
    final a = segs[i];
    final la = _dist(a.x1, a.y1, a.x2, a.y2);
    var paired = false;
    if (la > _eps) {
      final ux = (a.x2 - a.x1) / la, uy = (a.y2 - a.y1) / la;
      for (var j = i + 1; j < segs.length; j++) {
        if (used[j]) continue;
        final b = segs[j];
        final lb = _dist(b.x1, b.y1, b.x2, b.y2);
        if (lb <= _eps) continue;
        final vx = (b.x2 - b.x1) / lb, vy = (b.y2 - b.y1) / lb;
        final dot = ux * vx + uy * vy;
        if (dot.abs() <= 0.999) continue;
        final perp = ((b.x1 - a.x1) * uy - (b.y1 - a.y1) * ux).abs();
        if (perp < 0.05 - 1e-9 || perp > 0.6 + 1e-9) continue;
        final t1 = (b.x1 - a.x1) * ux + (b.y1 - a.y1) * uy;
        final t2 = (b.x2 - a.x1) * ux + (b.y2 - a.y1) * uy;
        final overlap = min(la, max(t1, t2)) - max(0.0, min(t1, t2));
        if (overlap <= 0.5 * min(la, lb)) continue;
        final (bx1, by1, bx2, by2) =
            dot < 0 ? (b.x2, b.y2, b.x1, b.y1) : (b.x1, b.y1, b.x2, b.y2);
        addWall((a.x1 + bx1) / 2, (a.y1 + by1) / 2, (a.x2 + bx2) / 2,
            (a.y2 + by2) / 2, perp);
        used[i] = true;
        used[j] = true;
        paired = true;
        break;
      }
    }
    if (!paired) {
      addWall(a.x1, a.y1, a.x2, a.y2, 0.2);
      used[i] = true;
    }
  }
  return walls;
}

/// Rectangular edges of a detected room map: (wall name, start corner,
/// unit direction, length).
List<(String, (double, double), (double, double), double)> _roomEdges(
    Map<String, dynamic> room) {
  final x = (room["x"] as num).toDouble();
  final y = (room["y"] as num).toDouble();
  final l = (room["length_m"] as num).toDouble();
  final w = (room["width_m"] as num).toDouble();
  return [
    ("south", (x, y), (1.0, 0.0), l),
    ("north", (x, y + w), (1.0, 0.0), l),
    ("west", (x, y), (0.0, 1.0), w),
    ("east", (x + l, y), (0.0, 1.0), w),
  ];
}

/// Attach an opening at [point] to the nearest room edge within 1.0 m
/// (Phase 14 §3). For doors [point] is the hinge (offset = hinge
/// projection); for windows it is the span centre (offset = projection
/// minus half the width). Attached openings merge into the room map.
Map<String, dynamic> _attachOpening(
  List<Map<String, dynamic>> rooms,
  (double, double) point,
  double width,
  String kind,
) {
  Map<String, dynamic>? bestRoom;
  String? bestWall;
  var bestDist = double.infinity;
  var bestOffset = 0.0;
  for (final room in rooms) {
    for (final (name, start, u, len) in _roomEdges(room)) {
      final end = (start.$1 + u.$1 * len, start.$2 + u.$2 * len);
      final dist = _pointSegmentDistance(
          point.$1, point.$2, start.$1, start.$2, end.$1, end.$2);
      if (dist < bestDist) {
        final t = ((point.$1 - start.$1) * u.$1 + (point.$2 - start.$2) * u.$2)
            .clamp(0.0, len);
        bestDist = dist;
        bestRoom = room;
        bestWall = name;
        bestOffset = kind == "window" ? max(0.0, t - width / 2) : t;
      }
    }
  }
  if (bestRoom == null || bestDist > 1.0) {
    return {
      "wall": null,
      "offset_m": null,
      "width_m": _round3(width),
      "kind": kind,
      "hinge": "start",
      "room_id": null,
    };
  }
  final opening = <String, dynamic>{
    "wall": bestWall,
    "offset_m": _round3(bestOffset),
    "width_m": _round3(width),
    "kind": kind,
    "hinge": "start",
  };
  final roomOpenings =
      (bestRoom["openings"] as List?) ?? <Map<String, dynamic>>[];
  roomOpenings.add(opening);
  bestRoom["openings"] = roomOpenings;
  return {...opening, "room_id": bestRoom["id"]};
}

/// Reconstruct door openings from A-DOOR arcs and window openings from
/// A-WINDOW segment clusters (Phase 14 §3).
List<Map<String, dynamic>> _reconstructOpenings(
  List<DxfSegment> segments,
  List<DxfArc> arcs,
  List<Map<String, dynamic>> rooms,
) {
  final openings = <Map<String, dynamic>>[];
  for (final arc in arcs) {
    if (arc.layer.toUpperCase() != "A-DOOR") continue;
    openings.add(_attachOpening(rooms, (arc.x, arc.y), arc.r, "door"));
  }
  final winSegs = [
    for (final s in segments)
      if (s.layer.toUpperCase() == "A-WINDOW") s
  ];
  (double, double) mid(DxfSegment s) => ((s.x1 + s.x2) / 2, (s.y1 + s.y2) / 2);
  final clusters = <List<DxfSegment>>[];
  for (final s in winSegs) {
    final m = mid(s);
    List<DxfSegment>? home;
    for (final cluster in clusters) {
      if (cluster.any((o) {
        final om = mid(o);
        return _dist(m.$1, m.$2, om.$1, om.$2) <= 0.3;
      })) {
        home = cluster;
        break;
      }
    }
    if (home != null) {
      home.add(s);
    } else {
      clusters.add([s]);
    }
  }
  for (final cluster in clusters) {
    final width = cluster.map((s) => _dist(s.x1, s.y1, s.x2, s.y2)).reduce(max);
    var cx = 0.0, cy = 0.0;
    for (final s in cluster) {
      final m = mid(s);
      cx += m.$1;
      cy += m.$2;
    }
    openings.add(_attachOpening(
        rooms, (cx / cluster.length, cy / cluster.length), width, "window"));
  }
  return openings;
}

/// Reconstruct dimensions from A-DIMS numeric texts paired with the
/// nearest matching-length LINE (Phase 14 §3).
List<Map<String, dynamic>> _reconstructDimensions(
  List<DxfSegment> segments,
  List<DxfText> texts,
) {
  final lines = [
    for (final s in segments)
      if (s.layer.toUpperCase() == "A-DIMS") s
  ];
  final used = List<bool>.filled(lines.length, false);
  final dimensions = <Map<String, dynamic>>[];
  for (final t in texts) {
    if (t.layer.toUpperCase() != "A-DIMS") continue;
    final value = double.tryParse(t.text.trim());
    if (value == null) continue;
    var best = -1;
    var bestLenDiff = double.infinity;
    var bestDist = double.infinity;
    for (var j = 0; j < lines.length; j++) {
      if (used[j]) continue;
      final s = lines[j];
      final lenDiff = (_dist(s.x1, s.y1, s.x2, s.y2) - value).abs();
      if (lenDiff > 0.05) continue;
      final dist = _pointSegmentDistance(t.x, t.y, s.x1, s.y1, s.x2, s.y2);
      if (dist > 1.0) continue;
      if (lenDiff < bestLenDiff - 1e-12 ||
          ((lenDiff - bestLenDiff).abs() <= 1e-12 && dist < bestDist)) {
        best = j;
        bestLenDiff = lenDiff;
        bestDist = dist;
      }
    }
    if (best < 0) continue;
    used[best] = true;
    final s = lines[best];
    final dx = (s.x2 - s.x1).abs(), dy = (s.y2 - s.y1).abs();
    final (kind, axis) = dy <= 1e-6 && dx > 1e-6
        ? ("linear", "x")
        : dx <= 1e-6 && dy > 1e-6
            ? ("linear", "y")
            : ("aligned", "x");
    dimensions.add({
      "id": "DM${dimensions.length + 1}",
      "kind": kind,
      "axis": axis,
      "x1": _round3(s.x1),
      "y1": _round3(s.y1),
      "x2": _round3(s.x2),
      "y2": _round3(s.y2),
      "offset_m": 0.5,
      "layer": "dimensions",
    });
  }
  return dimensions;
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
  final scaledArcs = <DxfArc>[
    for (final a in parsed.arcs)
      (
        x: sx(a.x),
        y: sx(a.y),
        r: _round4(a.r * scale),
        startDeg: a.startDeg,
        endDeg: a.endDeg,
        layer: a.layer
      )
  ];
  final scaledTexts = <DxfText>[
    for (final t in parsed.texts)
      (
        x: sx(t.x),
        y: sx(t.y),
        text: t.text,
        layer: t.layer,
        rotation: t.rotation
      )
  ];
  final walls = _reconstructWalls(segments);
  final openings = _reconstructOpenings(segments, scaledArcs, rooms);
  final dimensions = _reconstructDimensions(segments, scaledTexts);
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
      "wall_count": walls.length.toDouble(),
      "dimension_count": dimensions.length.toDouble(),
      "opening_count": openings.length.toDouble(),
      "arc_count": parsed.arcs.length.toDouble(),
      "scale": scale,
      "insunits": parsed.insunits.toDouble(),
    },
    steps: [
      "Parsed ${parsed.entityCount} entit(ies): ${segments.length} segment(s), ${parsed.circles.length} circle(s), ${parsed.texts.length} text(s), ${parsed.arcs.length} arc(s) on ${layers.length} layer(s).",
      "Scale to metres: x${_fmt(scale)} ($scaleSource).",
      "Plan bounds: x ${_fmt(bounds["min_x"]!)}..${_fmt(bounds["max_x"]!)} m, y ${_fmt(bounds["min_y"]!)}..${_fmt(bounds["max_y"]!)} m.",
      "Detected ${rooms.length} room(s) from closed geometry; the full linework is returned as a background tracing layer for the plan editor.",
      "Reconstructed ${walls.length} wall(s) from A-WALL pairs, ${dimensions.length} dimension(s) from A-DIMS, ${openings.length} opening(s) from A-DOOR/A-WINDOW (attached openings merged into their rooms).",
    ],
    assumptions: const [
      "DXF subset: LINE/LWPOLYLINE/POLYLINE/CIRCLE/TEXT/ARC entities; blocks, splines and hatches are not imported — explode blocks in CAD before import if walls are missing.",
      "Room detection: closed polylines and axis-aligned A-ROOM line rectangles (round-trips with the app's own DXF export); detected rooms default to 3.0 m ceilings and custom use — edit after import.",
      "CAD reconstruction: A-WALL parallel pairs become centreline walls; A-DOOR arcs become door openings at the arc centre; A-WINDOW clusters become windows; A-DIMS numeric texts pair with matching-length lines. Openings attach to the nearest room edge within 1.0 m.",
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
      "walls": walls,
      "dimensions": dimensions,
      "openings": openings,
    },
  );
}
