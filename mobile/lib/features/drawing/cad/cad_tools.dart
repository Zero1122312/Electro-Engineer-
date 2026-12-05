/// Phase 14 CAD workspace core: tool enum, selection model, undo
/// stack, CAD plan extensions (layers / walls / dimensions / labels)
/// and the geometry + calculator adapter seam.
///
/// The Phase 14 engine calculators (snapPointCalc, dimensionValueCalc,
/// closeWallsCalc, roomWallsCalc, layerObjectsCalc, transformCalc in
/// core/calc/drawing.dart) are the source of truth for the numbers
/// below; the adapter functions delegate to them and translate
/// between the engine model classes and the UI's Cad* shapes.
library;

import "dart:convert";
import "dart:math";

import "../../../core/calc/calc_result.dart";
import "../../../core/calc/drawing.dart";
import "../../../core/calc/models3d.dart";

// ---------------------------------------------------------------------------
// Tools
// ---------------------------------------------------------------------------

enum CadTool {
  select,
  move,
  wall,
  room,

  /// Phase 16: tap-to-trace room polygon over the DXF background.
  traceRoom,
  door,
  window,
  dimension,
  label,
  placeLuminaire,
  placeDetector,
  placeSounder,
  placeSocket,
  placeSwitch,
  placeCamera,
  placePanel,
  placeModel,
  array,
  copy,
  rotate,
  mirror,
  delete,
}

extension CadToolInfo on CadTool {
  String get hintKey => switch (this) {
        CadTool.select => "cad_hint_select",
        CadTool.move => "cad_hint_move",
        CadTool.wall => "cad_hint_wall",
        CadTool.room => "cad_hint_room",
        CadTool.traceRoom => "cad_hint_trace_room",
        CadTool.door => "cad_hint_door",
        CadTool.window => "cad_hint_window",
        CadTool.dimension => "cad_hint_dimension",
        CadTool.label => "cad_hint_label",
        CadTool.placePanel => "cad_hint_place_panel",
        CadTool.placeModel => "cad_hint_place_model",
        CadTool.array => "cad_hint_array",
        CadTool.copy => "cad_hint_copy",
        CadTool.rotate => "cad_hint_rotate",
        CadTool.mirror => "cad_hint_mirror",
        CadTool.delete => "cad_hint_delete",
        _ => "cad_hint_place",
      };

  /// Device kind for placement tools, null otherwise.
  String? get deviceKind => switch (this) {
        CadTool.placeLuminaire => "luminaire",
        CadTool.placeDetector => "detector",
        CadTool.placeSounder => "sounder",
        CadTool.placeSocket => "socket",
        CadTool.placeSwitch => "switch",
        CadTool.placeCamera => "camera",
        _ => null,
      };

  bool get isPlacement =>
      deviceKind != null ||
      this == CadTool.placePanel ||
      this == CadTool.placeModel;
}

// ---------------------------------------------------------------------------
// Selection keys: "device:L1", "panel:P1", "room:R1", "wall:W1",
// "dim:DM1", "label:T1".
// ---------------------------------------------------------------------------

String selDevice(String id) => "device:$id";
String selPanel(String id) => "panel:$id";
String selRoom(String id) => "room:$id";
String selWall(String id) => "wall:$id";
String selDim(String id) => "dim:$id";
String selLabel(String id) => "label:$id";
String selObject(String id) => "object:$id";

(String, String) parseSel(String key) {
  final i = key.indexOf(":");
  return (key.substring(0, i), key.substring(i + 1));
}

// ---------------------------------------------------------------------------
// Undo/redo: plan-JSON snapshot stack, cap 50.
// ---------------------------------------------------------------------------

class UndoStack {
  static const int cap = 50;
  final List<String> _undo = [];
  final List<String> _redo = [];

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// Push the snapshot taken BEFORE a mutation.
  void push(String snapshotBefore) {
    _undo.add(snapshotBefore);
    if (_undo.length > cap) _undo.removeAt(0);
    _redo.clear();
  }

  String? undo(String currentSnapshot) {
    if (_undo.isEmpty) return null;
    _redo.add(currentSnapshot);
    return _undo.removeLast();
  }

  String? redo(String currentSnapshot) {
    if (_redo.isEmpty) return null;
    _undo.add(currentSnapshot);
    return _redo.removeLast();
  }

  void clear() {
    _undo.clear();
    _redo.clear();
  }
}

// ---------------------------------------------------------------------------
// CAD model extensions (Phase 14 §1 JSON shapes)
// ---------------------------------------------------------------------------

class CadLayer {
  final String id;
  final String name;
  final String color; // "#RRGGBB"
  final bool visible;
  final bool locked;
  const CadLayer({
    required this.id,
    required this.name,
    required this.color,
    this.visible = true,
    this.locked = false,
  });
  CadLayer copyWith({bool? visible, bool? locked, String? name}) => CadLayer(
        id: id,
        name: name ?? this.name,
        color: color,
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
  factory CadLayer.fromJson(Map<String, dynamic> j) => CadLayer(
        id: "${j["id"] ?? ""}",
        name: "${j["name"] ?? j["id"] ?? ""}",
        color: "${j["color"] ?? "#212121"}",
        visible: j["visible"] as bool? ?? true,
        locked: j["locked"] as bool? ?? false,
      );
}

const List<CadLayer> defaultCadLayers = [
  CadLayer(id: "walls", name: "Walls", color: "#212121"),
  CadLayer(id: "openings", name: "Openings", color: "#6d4c00"),
  CadLayer(id: "lighting", name: "Lighting", color: "#f2b705"),
  CadLayer(id: "fire", name: "Fire", color: "#d64541"),
  CadLayer(id: "power", name: "Power", color: "#2471a3"),
  CadLayer(id: "elv", name: "ELV", color: "#148f77"),
  CadLayer(id: "dimensions", name: "Dimensions", color: "#00838f"),
  CadLayer(id: "labels", name: "Labels", color: "#4a148c"),
  CadLayer(id: "circuits", name: "Circuits", color: "#7d3c98"),
  CadLayer(id: "background", name: "Background", color: "#b0b7bd"),
  // Phase 15B parametric 3D library layers.
  CadLayer(id: "furniture", name: "Furniture", color: "#8D6E63"),
  CadLayer(id: "equipment", name: "Equipment", color: "#455A64"),
];

class CadWall {
  final String id;
  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final double thicknessM;
  final double heightM;
  final String layer;
  final String? roomId;
  const CadWall({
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
  (double, double) get center => ((x1 + x2) / 2, (y1 + y2) / 2);
  CadWall copyWith({
    double? x1,
    double? y1,
    double? x2,
    double? y2,
    double? thicknessM,
    double? heightM,
    String? layer,
    String? roomId,
  }) =>
      CadWall(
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
        if (roomId != null) "room_id": roomId,
      };
  factory CadWall.fromJson(Map<String, dynamic> j) => CadWall(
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

class CadDimension {
  final String id;
  final String kind; // aligned | linear
  final String axis; // x | y (linear only)
  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final double offsetM;
  final String layer;
  const CadDimension({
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
  CadDimension copyWith({
    String? kind,
    String? axis,
    double? x1,
    double? y1,
    double? x2,
    double? y2,
    double? offsetM,
    String? layer,
  }) =>
      CadDimension(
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
  factory CadDimension.fromJson(Map<String, dynamic> j) => CadDimension(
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

class CadLabel {
  final String id;
  final double x;
  final double y;
  final String text;
  final double rotationDeg;
  final String layer;
  const CadLabel({
    required this.id,
    required this.x,
    required this.y,
    required this.text,
    this.rotationDeg = 0,
    this.layer = "labels",
  });
  CadLabel copyWith(
          {double? x, double? y, String? text, double? rotationDeg, String? layer}) =>
      CadLabel(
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
  factory CadLabel.fromJson(Map<String, dynamic> j) => CadLabel(
        id: "${j["id"] ?? ""}",
        x: (j["x"] as num?)?.toDouble() ?? 0,
        y: (j["y"] as num?)?.toDouble() ?? 0,
        text: "${j["text"] ?? ""}",
        rotationDeg: (j["rotation_deg"] as num?)?.toDouble() ?? 0,
        layer: "${j["layer"] ?? "labels"}",
      );
}

typedef CadXform = ({double rotationDeg, double scale});
typedef CadOpeningExtra = ({String hinge, double swingDeg});

const CadXform identityXform = (rotationDeg: 0, scale: 1);

// ---------------------------------------------------------------------------
// CadState: FloorPlan + Phase 14 extensions. The extensions are read
// from / merged into the plan JSON, so they persist through the
// Phase 14 FloorPlan model and survive every edit (DXF background
// included, via the JSON rebuild pattern).
// ---------------------------------------------------------------------------

class CadState {
  FloorPlan plan;
  List<CadLayer> layers;
  List<CadWall> walls;
  List<CadDimension> dimensions;
  List<CadLabel> labels;
  Map<String, CadXform> deviceXform;
  Map<String, CadXform> panelXform;
  Map<String, double> roomWallThickness;
  Map<String, CadOpeningExtra> openingExtras; // "roomId#index"

  CadState({
    required this.plan,
    List<CadLayer>? layers,
    List<CadWall>? walls,
    List<CadDimension>? dimensions,
    List<CadLabel>? labels,
    Map<String, CadXform>? deviceXform,
    Map<String, CadXform>? panelXform,
    Map<String, double>? roomWallThickness,
    Map<String, CadOpeningExtra>? openingExtras,
  })  : layers = layers ?? List.of(defaultCadLayers),
        walls = walls ?? [],
        dimensions = dimensions ?? [],
        labels = labels ?? [],
        deviceXform = deviceXform ?? {},
        panelXform = panelXform ?? {},
        roomWallThickness = roomWallThickness ?? {},
        openingExtras = openingExtras ?? {};

  factory CadState.fromPlan(FloorPlan plan) => CadState.fromJson(plan.toJson());

  factory CadState.fromJson(Map<String, dynamic> j) {
    final layers = <CadLayer>[
      for (final e in (j["layers"] as List? ?? const []))
        CadLayer.fromJson(Map<String, dynamic>.from(e as Map))
    ];
    final deviceXform = <String, CadXform>{};
    for (final e in (j["devices"] as List? ?? const [])) {
      final m = Map<String, dynamic>.from(e as Map);
      final rot = (m["rotation_deg"] as num?)?.toDouble();
      final sc = (m["scale"] as num?)?.toDouble();
      if (rot != null || sc != null) {
        deviceXform["${m["id"]}"] =
            (rotationDeg: rot ?? 0, scale: sc ?? 1);
      }
    }
    final panelXform = <String, CadXform>{};
    for (final e in (j["panels"] as List? ?? const [])) {
      final m = Map<String, dynamic>.from(e as Map);
      final rot = (m["rotation_deg"] as num?)?.toDouble();
      final sc = (m["scale"] as num?)?.toDouble();
      if (rot != null || sc != null) {
        panelXform["${m["id"]}"] = (rotationDeg: rot ?? 0, scale: sc ?? 1);
      }
    }
    final roomWallThickness = <String, double>{};
    final openingExtras = <String, CadOpeningExtra>{};
    for (final e in (j["rooms"] as List? ?? const [])) {
      final m = Map<String, dynamic>.from(e as Map);
      final rid = "${m["id"]}";
      final wt = (m["wall_thickness_m"] as num?)?.toDouble();
      if (wt != null) roomWallThickness[rid] = wt;
      final ops = m["openings"] as List? ?? const [];
      for (var i = 0; i < ops.length; i++) {
        final o = Map<String, dynamic>.from(ops[i] as Map);
        if (o["hinge"] != null || o["swing_deg"] != null) {
          openingExtras["$rid#$i"] = (
            hinge: "${o["hinge"] ?? "start"}",
            swingDeg: (o["swing_deg"] as num?)?.toDouble() ?? 90,
          );
        }
      }
    }
    // Phase 15B: plans with custom layer lists gain the furniture /
    // equipment layers once, appended (existing layers untouched).
    final mergedLayers = layers.isEmpty
        ? List.of(defaultCadLayers)
        : [
            ...layers,
            for (final extra in defaultCadLayers)
              if ((extra.id == "furniture" || extra.id == "equipment") &&
                  !layers.any((l) => l.id == extra.id))
                extra,
          ];
    return CadState(
      plan: FloorPlan.fromJson(j),
      layers: mergedLayers,
      walls: [
        for (final e in (j["walls"] as List? ?? const []))
          CadWall.fromJson(Map<String, dynamic>.from(e as Map))
      ],
      dimensions: [
        for (final e in (j["dimensions"] as List? ?? const []))
          CadDimension.fromJson(Map<String, dynamic>.from(e as Map))
      ],
      labels: [
        for (final e in (j["labels"] as List? ?? const []))
          CadLabel.fromJson(Map<String, dynamic>.from(e as Map))
      ],
      deviceXform: deviceXform,
      panelXform: panelXform,
      roomWallThickness: roomWallThickness,
      openingExtras: openingExtras,
    );
  }

  /// Plan JSON with every Phase 14 extension merged in.
  Map<String, dynamic> mergedJson() {
    final j = plan.toJson();
    j["layers"] = layers.map((l) => l.toJson()).toList();
    j["walls"] = walls.map((w) => w.toJson()).toList();
    j["dimensions"] = dimensions.map((d) => d.toJson()).toList();
    j["labels"] = labels.map((l) => l.toJson()).toList();
    j["devices"] = [
      for (final d in plan.devices)
        {
          ...d.toJson(),
          "rotation_deg": xformOfDevice(d.id).rotationDeg,
          "scale": xformOfDevice(d.id).scale,
        }
    ];
    j["panels"] = [
      for (final p in plan.panels)
        {
          ...p.toJson(),
          "rotation_deg": xformOfPanel(p.id).rotationDeg,
          "scale": xformOfPanel(p.id).scale,
        }
    ];
    j["rooms"] = [
      for (final r in plan.rooms)
        {
          ...r.toJson(),
          "wall_thickness_m": wallThicknessOf(r),
          "openings": [
            for (var i = 0; i < r.openings.length; i++)
              {
                ...r.openings[i].toJson(),
                "hinge": openingExtraOf(r.id, i).hinge,
                "swing_deg": openingExtraOf(r.id, i).swingDeg,
              }
          ],
        }
    ];
    return j;
  }

  String snapshot() => jsonEncode(mergedJson());

  /// Rebuild the FloorPlan through the merged JSON (keeps background
  /// and Phase 14 fields) and adopt it as the current plan.
  void commitPlan() {
    plan = FloorPlan.fromJson(mergedJson());
  }

  CadLayer layerById(String id) {
    for (final l in layers) {
      if (l.id == id) return l;
    }
    return CadLayer(id: id, name: id, color: "#212121");
  }

  bool isVisible(String layerId) => layerById(layerId).visible;
  bool isLocked(String layerId) => layerById(layerId).locked;

  CadXform xformOfDevice(String id) => deviceXform[id] ?? identityXform;
  CadXform xformOfPanel(String id) => panelXform[id] ?? identityXform;
  double wallThicknessOf(PlanRoom room) => roomWallThickness[room.id] ?? 0.2;
  CadOpeningExtra openingExtraOf(String roomId, int index) =>
      openingExtras["$roomId#$index"] ?? (hinge: "start", swingDeg: 90);

  int get objectCount =>
      plan.rooms.length +
      plan.panels.length +
      plan.circuits.length +
      plan.devices.length +
      plan.placedObjects.length +
      walls.length +
      dimensions.length +
      labels.length +
      plan.rooms.fold<int>(0, (a, r) => a + r.openings.length) +
      (plan.background != null ? 1 : 0);
}

/// Effective layer of an object (Phase 14 §1 object_layer mapping).
String effectiveLayerOfDeviceKind(String kind) => switch (kind) {
      "luminaire" => "lighting",
      "detector" || "sounder" => "fire",
      "camera" => "elv",
      _ => "power", // socket, switch
    };

String effectiveLayerOfSel(CadState st, String selKey) {
  final (kind, id) = parseSel(selKey);
  return switch (kind) {
    "room" => "walls",
    "panel" => "power",
    "device" => effectiveLayerOfDeviceKind(
        st.plan.devices.where((d) => d.id == id).firstOrNull?.kind ?? ""),
    "wall" => st.walls.where((w) => w.id == id).firstOrNull?.layer ?? "walls",
    "dim" =>
      st.dimensions.where((d) => d.id == id).firstOrNull?.layer ?? "dimensions",
    "label" => st.labels.where((l) => l.id == id).firstOrNull?.layer ?? "labels",
    "object" => () {
        final obj = st.plan.placedObjects.where((o) => o.id == id).firstOrNull;
        return obj == null ? "furniture" : placedObjectLayerId(obj);
      }(),
    _ => "walls",
  };
}

/// Object ids on a layer, via the engine layerObjectsCalc
/// (effective-layer mapping, rooms/walls/openings/panels/devices/
/// dimensions/labels/circuits/background order). Falls back to the
/// local mapping for layer ids the plan does not declare.
List<String> cadLayerObjectIds(CadState st, String layerId) {
  try {
    final result = layerObjectsCalc(
        plan: FloorPlan.fromJson(st.mergedJson()), layerId: layerId);
    return [
      for (final e in (result.details["object_ids"] as List? ?? const []))
        "$e"
    ];
  } on CalcValidationException {
    final ids = <String>[];
    if (layerId == "walls") ids.addAll(st.plan.rooms.map((r) => r.id));
    ids.addAll(st.walls.where((w) => w.layer == layerId).map((w) => w.id));
    if (layerId == "openings") {
      for (final r in st.plan.rooms) {
        for (var j = 0; j < r.openings.length; j++) {
          ids.add("${r.id}:op$j");
        }
      }
    }
    if (layerId == "power") ids.addAll(st.plan.panels.map((p) => p.id));
    ids.addAll(st.plan.devices
        .where((d) => effectiveLayerOfDeviceKind(d.kind) == layerId)
        .map((d) => d.id));
    ids.addAll(
        st.dimensions.where((d) => d.layer == layerId).map((d) => d.id));
    ids.addAll(st.labels.where((l) => l.layer == layerId).map((l) => l.id));
    if (layerId == "circuits") ids.addAll(st.plan.circuits.map((c) => c.id));
    ids.addAll(st.plan.placedObjects
        .where((o) => placedObjectLayerId(o) == layerId)
        .map((o) => o.id));
    if (layerId == "background" && st.plan.background != null) {
      ids.add("background");
    }
    return ids;
  }
}

// ---------------------------------------------------------------------------
// Calculator adapter seam (mirrors Phase 14 §2 engine calculators)
// ---------------------------------------------------------------------------

class CadSnap {
  final double x;
  final double y;
  final bool snapped;
  final double distanceM;
  final String snapType; // endpoint | midpoint | center | grid | none
  final String targetId;
  const CadSnap({
    required this.x,
    required this.y,
    required this.snapped,
    required this.distanceM,
    required this.snapType,
    required this.targetId,
  });
}

/// Engine snap (snapPointCalc): candidates in generation order
/// rooms, walls, dimensions, devices, panels; nearest within
/// tolerance wins; ties prefer endpoint > midpoint > center; else
/// grid snap (a grid snap that does not move the point is "none").
CadSnap cadSnap(CadState st, double x, double y,
    {double gridM = 0.25, double toleranceM = 0.3, bool enabled = true}) {
  if (!enabled) {
    return CadSnap(
        x: x, y: y, snapped: false, distanceM: 0, snapType: "none", targetId: "");
  }
  final result = snapPointCalc(
    x: x,
    y: y,
    plan: FloorPlan.fromJson(st.mergedJson()),
    gridM: gridM,
    toleranceM: toleranceM,
  );
  return CadSnap(
    x: result.values["x"] ?? x,
    y: result.values["y"] ?? y,
    snapped: result.details["snapped"] as bool? ?? false,
    distanceM: result.values["distance_m"] ?? 0,
    snapType: "${result.details["snap_type"] ?? "none"}",
    targetId: "${result.details["target_id"] ?? ""}",
  );
}

/// Engine dimension value (dimensionValueCalc).
({double valueM, double dxM, double dyM, String text}) cadDimensionValue(
    CadDimension d) {
  final result = dimensionValueCalc(PlanDimension.fromJson(d.toJson()));
  return (
    valueM: result.values["value_m"] ?? 0,
    dxM: result.values["dx_m"] ?? 0,
    dyM: result.values["dy_m"] ?? 0,
    text: "${result.details["text"] ?? ""}",
  );
}

/// Dimension-line endpoints (Phase 14 §3 geometry).
((double, double), (double, double)) cadDimLinePoints(CadDimension d) {
  if (d.kind == "linear") {
    if (d.axis == "y") {
      return ((d.x1 + d.offsetM, d.y1), (d.x1 + d.offsetM, d.y2));
    }
    return ((d.x1, d.y1 + d.offsetM), (d.x2, d.y1 + d.offsetM));
  }
  final dx = d.x2 - d.x1;
  final dy = d.y2 - d.y1;
  final len = sqrt(dx * dx + dy * dy);
  if (len <= 1e-12) return ((d.x1, d.y1), (d.x2, d.y2));
  final nx = -dy / len * d.offsetM;
  final ny = dx / len * d.offsetM;
  return ((d.x1 + nx, d.y1 + ny), (d.x2 + nx, d.y2 + ny));
}

/// Engine wall closure (closeWallsCalc).
({bool closed, double areaM2, double perimeterM, List<(double, double)> points})
    cadCloseWalls(List<CadWall> walls) {
  final result = closeWallsCalc(
      [for (final w in walls) PlanWall.fromJson(w.toJson())]);
  return (
    closed: result.details["closed"] as bool? ?? false,
    areaM2: result.values["area_m2"] ?? 0,
    perimeterM: result.values["perimeter_m"] ?? 0,
    points: [
      for (final e in (result.details["points"] as List? ?? const []))
        (((e as List)[0] as num).toDouble(), (e[1] as num).toDouble())
    ],
  );
}

/// Engine room walls (roomWallsCalc).
List<CadWall> cadRoomWalls(PlanRoom room, {double thicknessM = 0.2}) {
  final result = roomWallsCalc(room, thicknessM: thicknessM);
  return [
    for (final e in (result.details["walls"] as List? ?? const []))
      CadWall.fromJson(Map<String, dynamic>.from(e as Map))
  ];
}

/// Engine point transforms (transformCalc: rotate / mirror / array).
(double, double) cadRotatePoint(
    double x, double y, double cx, double cy, double angleDeg) {
  final result = transformCalc(
      op: "rotate", x: x, y: y, cx: cx, cy: cy, angleDeg: angleDeg);
  return (result.values["x"] ?? x, result.values["y"] ?? y);
}

(double, double) cadMirrorPoint(double x, double y, String axis, double at) {
  final result =
      transformCalc(op: "mirror", x: x, y: y, axis: axis, at: at);
  return (result.values["x"] ?? x, result.values["y"] ?? y);
}

List<(double, double)> cadArrayPositions(
    double x, double y, int rows, int cols, double dxM, double dyM) {
  final result = transformCalc(
      op: "array", x: x, y: y, rows: rows, cols: cols, dxM: dxM, dyM: dyM);
  return [
    for (final e in (result.details["positions"] as List? ?? const []))
      (((e as List)[0] as num).toDouble(), (e[1] as num).toDouble())
  ];
}

// ---------------------------------------------------------------------------
// Geometry helpers
// ---------------------------------------------------------------------------

double distToSegment(double px, double py, double x1, double y1, double x2, double y2) {
  final dx = x2 - x1;
  final dy = y2 - y1;
  final len2 = dx * dx + dy * dy;
  if (len2 <= 1e-12) return sqrt(pow(px - x1, 2) + pow(py - y1, 2));
  var t = ((px - x1) * dx + (py - y1) * dy) / len2;
  t = t.clamp(0.0, 1.0).toDouble();
  final qx = x1 + t * dx;
  final qy = y1 + t * dy;
  return sqrt(pow(px - qx, 2) + pow(py - qy, 2));
}

/// Nearest rectangular-room edge for door/window placement (Phase 14
/// §3 edge geometry): south from (x,y) eastward, north from (x,y+W)
/// eastward, west from (x,y) northward, east from (x+L,y) northward.
/// Returns (wall name, offset from edge start corner, distance).
(String, double, double)? nearestRectEdge(PlanRoom room, double x, double y) {
  if (room.polygon != null) return null;
  final edges = <(String, double, double, double, double)>[
    ("south", room.x, room.y, room.x + room.lengthM, room.y),
    ("north", room.x, room.y + room.widthM, room.x + room.lengthM,
        room.y + room.widthM),
    ("west", room.x, room.y, room.x, room.y + room.widthM),
    ("east", room.x + room.lengthM, room.y, room.x + room.lengthM,
        room.y + room.widthM),
  ];
  (String, double, double)? best;
  for (final e in edges) {
    final d = distToSegment(x, y, e.$2, e.$3, e.$4, e.$5);
    final dx = e.$4 - e.$2;
    final dy = e.$5 - e.$3;
    final len = sqrt(dx * dx + dy * dy);
    var t = len <= 0 ? 0.0 : ((x - e.$2) * dx + (y - e.$3) * dy) / (len * len);
    t = t.clamp(0.0, 1.0).toDouble();
    final offset = t * len;
    if (best == null || d < best.$3) best = (e.$1, offset, d);
  }
  return best;
}

/// Opening span geometry for drawing: (start, end, inward normal).
((double, double), (double, double), (double, double)) openingSpan(
    PlanRoom room, PlanOpening o) {
  switch (o.wall) {
    case "north":
      return (
        (room.x + o.offsetM, room.y + room.widthM),
        (room.x + o.offsetM + o.widthM, room.y + room.widthM),
        (0, -1),
      );
    case "west":
      return (
        (room.x, room.y + o.offsetM),
        (room.x, room.y + o.offsetM + o.widthM),
        (1, 0),
      );
    case "east":
      return (
        (room.x + room.lengthM, room.y + o.offsetM),
        (room.x + room.lengthM, room.y + o.offsetM + o.widthM),
        (-1, 0),
      );
    default: // south
      return (
        (room.x + o.offsetM, room.y),
        (room.x + o.offsetM + o.widthM, room.y),
        (0, 1),
      );
  }
}

/// Hit-test the plan at (x, y). Hidden layers never hit; locked
/// layers hit only when [includeLocked] (for the locked hint).
String? cadHitTest(CadState st, double x, double y,
    {bool includeLocked = false}) {
  bool okLayer(String layerId) =>
      st.isVisible(layerId) && (includeLocked || !st.isLocked(layerId));
  // Labels first (small targets on top).
  if (okLayer("labels")) {
    for (final l in st.labels) {
      if (!okLayer(l.layer)) continue;
      if (sqrt(pow(l.x - x, 2) + pow(l.y - y, 2)) < 0.5) return selLabel(l.id);
    }
  }
  String? bestDevice;
  var bestDeviceDist = 0.45;
  for (final d in st.plan.devices) {
    if (!okLayer(effectiveLayerOfDeviceKind(d.kind))) continue;
    final dist = sqrt(pow(d.x - x, 2) + pow(d.y - y, 2));
    if (dist < bestDeviceDist) {
      bestDeviceDist = dist;
      bestDevice = selDevice(d.id);
    }
  }
  if (bestDevice != null) return bestDevice;
  if (okLayer("power")) {
    for (final p in st.plan.panels) {
      if (sqrt(pow(p.x - x, 2) + pow(p.y - y, 2)) < 0.45) {
        return selPanel(p.id);
      }
    }
  }
  // Phase 15B placed objects: footprint containment (topmost last).
  for (final obj in st.plan.placedObjects.reversed) {
    if (!okLayer(placedObjectLayerId(obj))) continue;
    if (placedObjectHit(obj, x, y)) return selObject(obj.id);
  }
  for (final d in st.dimensions) {
    if (!okLayer(d.layer)) continue;
    final (a, b) = cadDimLinePoints(d);
    if (distToSegment(x, y, a.$1, a.$2, b.$1, b.$2) < 0.3) {
      return selDim(d.id);
    }
  }
  for (final w in st.walls) {
    if (!okLayer(w.layer)) continue;
    if (distToSegment(x, y, w.x1, w.y1, w.x2, w.y2) < 0.3) {
      return selWall(w.id);
    }
  }
  if (okLayer("walls")) {
    for (final r in st.plan.rooms) {
      if (pointInPolygon(x, y, r.points)) return selRoom(r.id);
    }
  }
  return null;
}

/// Footprint hit test for one placed 3D-library object (Phase 15B).
/// Unknown (raw) objects hit-test against their stored bbox when
/// present, else never hit.
bool placedObjectHit(PlacedObject obj, double x, double y) {
  if (obj.raw != null) {
    final bbox = obj.raw!["bbox"];
    final ox = (obj.raw!["x"] as num?)?.toDouble();
    final oy = (obj.raw!["y"] as num?)?.toDouble();
    if (bbox is Map && ox != null && oy != null) {
      final w = (bbox["w"] as num?)?.toDouble() ?? 0;
      final d = (bbox["d"] as num?)?.toDouble() ?? 0;
      return (x - ox).abs() <= w / 2 && (y - oy).abs() <= d / 2;
    }
    return false;
  }
  try {
    final geo = placedObjectGeometry(obj);
    return pointInPolygon(x, y, geo.footprint);
  } on CalcValidationException {
    return false;
  }
}

/// Phase 15B2 placement snap result: snapped centre + rotation.
typedef ModelPlacementSnap = ({
  (double, double) center,
  double rotationDeg,
  bool wallSnapped,
  bool flushSnapped,
});

const double wallSnapMaxM = 0.30;
const double flushSnapMaxM = 0.10;

double _normDeg(double deg) {
  var d = deg % 360.0;
  if (d < 0) d += 360.0;
  return d;
}

(double, double) _closestOnSegment(
    (double, double) p, (double, double) a, (double, double) b) {
  final dx = b.$1 - a.$1, dy = b.$2 - a.$2;
  final len2 = dx * dx + dy * dy;
  if (len2 <= 0) return a;
  var t = ((p.$1 - a.$1) * dx + (p.$2 - a.$2) * dy) / len2;
  t = t.clamp(0.0, 1.0);
  return (a.$1 + dx * t, a.$2 + dy * t);
}

/// Phase 15B2 placement snap (plan §5.3):
/// - wall models: back face snaps to the nearest wall within
///   [wallSnapMaxM] and the model auto-rotates to face into the room;
/// - floor models: a footprint edge parallel to a wall within
///   [flushSnapMaxM] slides flush against it (rotation unchanged);
/// - run models and everything else pass through unchanged.
ModelPlacementSnap snapModelPlacement(FloorPlan plan, Model3DDef def,
    (double, double) candidate, double rotationDeg) {
  final unchanged = (
    center: candidate,
    rotationDeg: rotationDeg,
    wallSnapped: false,
    flushSnapped: false,
  );
  if (def.mount == "run") return unchanged;
  final walls = planWalls(plan);
  if (walls.isEmpty) return unchanged;
  final params = resolveModelParams(def.id, const {});
  if (def.mount == "wall") {
    double backOffset;
    if (params.containsKey("radius_m")) {
      backOffset = params["radius_m"]!;
    } else if (params.containsKey("depth_m")) {
      backOffset = params["depth_m"]! / 2;
    } else {
      final local = modelGeometry(def.id, params, 0, 0, 0, 0);
      var minY = 0.0;
      for (final p in local.footprint) {
        minY = min(minY, p.$2);
      }
      backOffset = -minY;
    }
    final theta = rotationDeg * pi / 180;
    final backCenter = (
      candidate.$1 + backOffset * sin(theta),
      candidate.$2 - backOffset * cos(theta),
    );
    PlanWall? bestWall;
    (double, double)? bestClosest;
    var bestDist = double.infinity;
    for (final w in walls) {
      final closest = _closestOnSegment(backCenter, (w.x1, w.y1), (w.x2, w.y2));
      final d = sqrt(pow(backCenter.$1 - closest.$1, 2) +
          pow(backCenter.$2 - closest.$2, 2));
      if (d < bestDist) {
        bestDist = d;
        bestWall = w;
        bestClosest = closest;
      }
    }
    if (bestWall == null || bestDist > wallSnapMaxM) return unchanged;
    final w = bestWall;
    final closest = bestClosest!;
    final len = w.lengthM;
    if (len <= 0) return unchanged;
    final ux = (w.x2 - w.x1) / len, uy = (w.y2 - w.y1) / len;
    var nx = -uy, ny = ux;
    final side = (candidate.$1 - closest.$1) * nx +
        (candidate.$2 - closest.$2) * ny;
    if (side.abs() < 1e-9) {
      // Candidate centre on the wall line: prefer the room side,
      // else keep the current facing.
      final room =
          plan.rooms.where((r) => r.id == w.roomId).firstOrNull;
      if (room != null && room.points.isNotEmpty) {
        var cx = 0.0, cy = 0.0;
        for (final p in room.points) {
          cx += p.$1;
          cy += p.$2;
        }
        cx /= room.points.length;
        cy /= room.points.length;
        if ((cx - closest.$1) * nx + (cy - closest.$2) * ny < 0) {
          nx = -nx;
          ny = -ny;
        }
      } else if (-sin(theta) * nx + cos(theta) * ny < 0) {
        nx = -nx;
        ny = -ny;
      }
    } else if (side < 0) {
      nx = -nx;
      ny = -ny;
    }
    return (
      center: (closest.$1 + nx * backOffset, closest.$2 + ny * backOffset),
      rotationDeg: _normDeg(atan2(-nx, ny) * 180 / pi),
      wallSnapped: true,
      flushSnapped: false,
    );
  }
  if (def.mount == "floor") {
    ModelGeometry geo;
    try {
      geo = modelGeometry(def.id, params, candidate.$1, candidate.$2,
          rotationDeg, def.defaultMountHeightM);
    } on CalcValidationException {
      return unchanged;
    }
    const parallelTol = 0.0872; // sin(5°)
    (double, double)? bestShift;
    var bestAbs = double.infinity;
    final fp = geo.footprint;
    for (var i = 0; i < fp.length; i++) {
      final a = fp[i];
      final b = fp[(i + 1) % fp.length];
      final ex = b.$1 - a.$1, ey = b.$2 - a.$2;
      final eLen = sqrt(ex * ex + ey * ey);
      if (eLen <= 0) continue;
      final mid = ((a.$1 + b.$1) / 2, (a.$2 + b.$2) / 2);
      for (final w in walls) {
        final wLen = w.lengthM;
        if (wLen <= 0) continue;
        final ux = (w.x2 - w.x1) / wLen, uy = (w.y2 - w.y1) / wLen;
        final cross = (ex / eLen) * uy - (ey / eLen) * ux;
        if (cross.abs() > parallelTol) continue;
        final nx = -uy, ny = ux;
        final signed = (mid.$1 - w.x1) * nx + (mid.$2 - w.y1) * ny;
        if (signed.abs() > flushSnapMaxM || signed.abs() >= bestAbs) {
          continue;
        }
        final pa = (a.$1 - w.x1) * ux + (a.$2 - w.y1) * uy;
        final pb = (b.$1 - w.x1) * ux + (b.$2 - w.y1) * uy;
        final lo = min(pa, pb), hi = max(pa, pb);
        if (hi < -0.05 || lo > wLen + 0.05) continue;
        bestAbs = signed.abs();
        bestShift = (-signed * nx, -signed * ny);
      }
    }
    if (bestShift == null) return unchanged;
    return (
      center: (candidate.$1 + bestShift.$1, candidate.$2 + bestShift.$2),
      rotationDeg: rotationDeg,
      wallSnapped: false,
      flushSnapped: true,
    );
  }
  return unchanged;
}

/// Worst collision severity a placement ghost would introduce:
/// 0 clean, 1 warning, 2 hard. Drives the ghost tint (plan §5.3).
int ghostCollisionSeverity(FloorPlan plan, PlacedObject ghost) {
  final candidate = prepareCollisionObject(ghost);
  if (candidate == null) return 0;
  final inputs = collisionInputsForPlan(plan);
  final findings = computeCollisionFindings(
      [...inputs.objects, candidate], inputs.rooms, inputs.walls,
      inputs.doors);
  var worst = 0;
  for (final f in findings) {
    if (f.aId != ghost.id && f.bId != ghost.id) continue;
    worst = max(worst, f.severity == "hard" ? 2 : 1);
  }
  return worst;
}

(double, double)? objectCenter(CadState st, String selKey) {
  final (kind, id) = parseSel(selKey);
  return switch (kind) {
    "device" => st.plan.devices
        .where((d) => d.id == id)
        .map((d) => (d.x, d.y))
        .firstOrNull,
    "panel" => st.plan.panels
        .where((p) => p.id == id)
        .map((p) => (p.x, p.y))
        .firstOrNull,
    "room" => st.plan.rooms
        .where((r) => r.id == id)
        .map((r) => (r.x + r.lengthM / 2, r.y + r.widthM / 2))
        .firstOrNull,
    "wall" => st.walls.where((w) => w.id == id).map((w) => w.center).firstOrNull,
    "dim" => st.dimensions
        .where((d) => d.id == id)
        .map((d) => ((d.x1 + d.x2) / 2, (d.y1 + d.y2) / 2))
        .firstOrNull,
    "label" =>
      st.labels.where((l) => l.id == id).map((l) => (l.x, l.y)).firstOrNull,
    "object" => st.plan.placedObjects
        .where((o) => o.id == id)
        .map(placedObjectCenter)
        .firstOrNull,
    _ => null,
  };
}

/// (minX, minY, maxX, maxY) of one object, for selection handles.
(double, double, double, double)? objectBBox(CadState st, String selKey) {
  final (kind, id) = parseSel(selKey);
  switch (kind) {
    case "device":
      final d = st.plan.devices.where((e) => e.id == id).firstOrNull;
      if (d == null) return null;
      final r = 0.3 * st.xformOfDevice(id).scale;
      return (d.x - r, d.y - r, d.x + r, d.y + r);
    case "panel":
      final p = st.plan.panels.where((e) => e.id == id).firstOrNull;
      if (p == null) return null;
      final r = 0.35 * st.xformOfPanel(id).scale;
      return (p.x - r, p.y - r, p.x + r, p.y + r);
    case "room":
      final r = st.plan.rooms.where((e) => e.id == id).firstOrNull;
      if (r == null) return null;
      return (r.x, r.y, r.x + r.lengthM, r.y + r.widthM);
    case "wall":
      final w = st.walls.where((e) => e.id == id).firstOrNull;
      if (w == null) return null;
      return (min(w.x1, w.x2), min(w.y1, w.y2), max(w.x1, w.x2), max(w.y1, w.y2));
    case "dim":
      final d = st.dimensions.where((e) => e.id == id).firstOrNull;
      if (d == null) return null;
      final (a, b) = cadDimLinePoints(d);
      return (
        min(min(d.x1, d.x2), min(a.$1, b.$1)),
        min(min(d.y1, d.y2), min(a.$2, b.$2)),
        max(max(d.x1, d.x2), max(a.$1, b.$1)),
        max(max(d.y1, d.y2), max(a.$2, b.$2)),
      );
    case "label":
      final l = st.labels.where((e) => e.id == id).firstOrNull;
      if (l == null) return null;
      final w = max(0.6, l.text.length * 0.18);
      return (l.x - w / 2, l.y - 0.25, l.x + w / 2, l.y + 0.25);
    case "object":
      final obj = st.plan.placedObjects.where((e) => e.id == id).firstOrNull;
      if (obj == null) return null;
      if (obj.raw != null) {
        final bbox = obj.raw!["bbox"];
        if (bbox is Map) {
          final w = (bbox["w"] as num?)?.toDouble() ?? 0.6;
          final d = (bbox["d"] as num?)?.toDouble() ?? 0.6;
          return (obj.x - w / 2, obj.y - d / 2, obj.x + w / 2, obj.y + d / 2);
        }
        return null;
      }
      try {
        final b = placedObjectGeometry(obj).bbox;
        return (b[0].$1, b[0].$2, b[2].$1, b[2].$2);
      } on CalcValidationException {
        return null;
      }
  }
  return null;
}

// ---------------------------------------------------------------------------
// Scene mapping: 60 px/m, origin 40, y-flip via plan bounds
// (rooms + walls + dimensions + labels + devices + panels +
// background, + 2 m margin).
// ---------------------------------------------------------------------------

class CadScene {
  static const double scale = 60;
  static const double origin = 40;
  final (double, double, double, double) bounds; // minX, minY, maxX, maxY
  const CadScene(this.bounds);

  double get widthM => bounds.$3 - bounds.$1;
  double get heightM => bounds.$4 - bounds.$2;
  (double, double) get sceneSize =>
      (origin * 2 + widthM * scale, origin * 2 + heightM * scale);

  (double, double) toSceneXY(double x, double y) => (
        origin + (x - bounds.$1) * scale,
        origin + (bounds.$4 - y) * scale,
      );

  (double, double) toPlanXY(double sx, double sy) => (
        bounds.$1 + (sx - origin) / scale,
        bounds.$4 - (sy - origin) / scale,
      );

  @override
  bool operator ==(Object other) =>
      other is CadScene && other.bounds == bounds;

  @override
  int get hashCode => bounds.hashCode;
}

CadScene cadSceneFor(CadState st) {
  var minX = 0.0, minY = 0.0, maxX = 0.0, maxY = 0.0;
  var seen = false;
  void include(double x, double y) {
    if (!seen) {
      minX = x;
      minY = y;
      maxX = x;
      maxY = y;
      seen = true;
      return;
    }
    minX = min(minX, x);
    minY = min(minY, y);
    maxX = max(maxX, x);
    maxY = max(maxY, y);
  }

  for (final room in st.plan.rooms) {
    for (final pt in room.points) {
      include(pt.$1, pt.$2);
    }
  }
  for (final w in st.walls) {
    include(w.x1, w.y1);
    include(w.x2, w.y2);
  }
  for (final d in st.dimensions) {
    include(d.x1, d.y1);
    include(d.x2, d.y2);
    final (a, b) = cadDimLinePoints(d);
    include(a.$1, a.$2);
    include(b.$1, b.$2);
  }
  for (final l in st.labels) {
    include(l.x, l.y);
  }
  for (final d in st.plan.devices) {
    include(d.x, d.y);
  }
  for (final p in st.plan.panels) {
    include(p.x, p.y);
  }
  for (final o in st.plan.placedObjects) {
    final bbox = objectBBox(st, selObject(o.id));
    if (bbox != null) {
      include(bbox.$1, bbox.$2);
      include(bbox.$3, bbox.$4);
    } else {
      include(o.x, o.y);
    }
  }
  final bg = st.plan.background;
  if (bg != null) {
    for (final s in bg.segments) {
      include(s.x1, s.y1);
      include(s.x2, s.y2);
    }
  }
  if (!seen) return const CadScene((0, 0, 1, 1));
  return CadScene((minX - 2, minY - 2, maxX + 2, maxY + 2));
}

// ---------------------------------------------------------------------------
// Room templates (add-room dialog)
// ---------------------------------------------------------------------------

class CadRoomTemplate {
  final String id;
  final String labelKey;
  final double lengthM;
  final double widthM;
  final String useType;
  final double targetLux;
  const CadRoomTemplate({
    required this.id,
    required this.labelKey,
    required this.lengthM,
    required this.widthM,
    required this.useType,
    required this.targetLux,
  });
}

const List<CadRoomTemplate> cadRoomTemplates = [
  CadRoomTemplate(
      id: "office",
      labelKey: "cad_template_office",
      lengthM: 6,
      widthM: 4,
      useType: "office",
      targetLux: 500),
  CadRoomTemplate(
      id: "classroom",
      labelKey: "cad_template_classroom",
      lengthM: 8,
      widthM: 6,
      useType: "classroom",
      targetLux: 300),
  CadRoomTemplate(
      id: "shop",
      labelKey: "cad_template_shop",
      lengthM: 10,
      widthM: 6,
      useType: "retail",
      targetLux: 300),
  CadRoomTemplate(
      id: "corridor",
      labelKey: "cad_template_corridor",
      lengthM: 10,
      widthM: 2,
      useType: "corridor",
      targetLux: 100),
  CadRoomTemplate(
      id: "warehouse",
      labelKey: "cad_template_warehouse",
      lengthM: 12,
      widthM: 8,
      useType: "warehouse",
      targetLux: 200),
  // Phase 15B2 wet-room templates. Targets follow EN 12464-1
  // guidance (kitchen 300 lx task, bathroom 200 lx); kitchen and
  // bathroom are not SPACE_TYPES keys, so both stay "custom" with
  // an explicit target lux.
  CadRoomTemplate(
      id: "kitchen",
      labelKey: "cad_template_kitchen",
      lengthM: 3.6,
      widthM: 3,
      useType: "custom",
      targetLux: 300),
  CadRoomTemplate(
      id: "bathroom",
      labelKey: "cad_template_bathroom",
      lengthM: 2.4,
      widthM: 1.8,
      useType: "custom",
      targetLux: 200),
];

/// Parse a "#RRGGBB" layer color into an ARGB int.
int cadColorValue(String hex) {
  final h = hex.replaceAll("#", "");
  final v = int.tryParse(h, radix: 16) ?? 0x212121;
  return 0xFF000000 | v;
}

// ---------------------------------------------------------------------------
// Phase 16 — Lighting Studio Pro: DWG detection, room-trace snap and
// drawing-scale calibration helpers (pure, unit-testable).
// ---------------------------------------------------------------------------

/// Known DWG version codes (first 6 header bytes) and their
/// AutoCAD releases.
const Map<String, String> dwgVersionNames = {
  "AC1006": "AutoCAD R10",
  "AC1009": "AutoCAD R11/R12",
  "AC1012": "AutoCAD R13",
  "AC1014": "AutoCAD R14",
  "AC1015": "AutoCAD 2000",
  "AC1018": "AutoCAD 2004",
  "AC1021": "AutoCAD 2007",
  "AC1024": "AutoCAD 2010",
  "AC1027": "AutoCAD 2013",
  "AC1032": "AutoCAD 2018",
};

/// Detect a DWG file from its header bytes: returns a version label
/// like "AC1032 · AutoCAD 2018" when the first six bytes are a DWG
/// `AC####` version code, else null (DXF text, empty input, ...).
String? dwgVersionLabel(List<int> bytes) {
  if (bytes.length < 6) return null;
  final head = String.fromCharCodes(bytes.take(6));
  if (!RegExp(r"^AC\d{4}$").hasMatch(head)) return null;
  final name = dwgVersionNames[head];
  return name == null ? head : "$head · $name";
}

/// Trace/calibration snap radius against the DXF background (m).
const double traceSnapToleranceM = 0.15;

/// Intersection of segments ab and cd, or null when parallel or the
/// crossing lies outside either segment.
(double, double)? _segmentIntersection(
    (double, double) a, (double, double) b, (double, double) c, (double, double) d) {
  final r = (b.$1 - a.$1, b.$2 - a.$2);
  final s = (d.$1 - c.$1, d.$2 - c.$2);
  final denom = r.$1 * s.$2 - r.$2 * s.$1;
  if (denom.abs() <= 1e-12) return null;
  final qp = (c.$1 - a.$1, c.$2 - a.$2);
  final t = (qp.$1 * s.$2 - qp.$2 * s.$1) / denom;
  final u = (qp.$1 * r.$2 - qp.$2 * r.$1) / denom;
  if (t < 0 || t > 1 || u < 0 || u > 1) return null;
  return (a.$1 + t * r.$1, a.$2 + t * r.$2);
}

/// Snap a room-trace / calibration tap: DXF background segment
/// endpoints and segment intersections within [traceSnapToleranceM]
/// win (nearest candidate); otherwise the engine snap (grid/free)
/// applies. Returns the snapped plan point.
(double, double) traceSnapPoint(CadState st, double x, double y,
    {double gridM = 0.25, bool snapEnabled = true}) {
  final bg = st.plan.background;
  if (bg != null && bg.segments.isNotEmpty) {
    (double, double)? best;
    var bestDist = traceSnapToleranceM;
    void consider((double, double) p) {
      final d = sqrt(pow(p.$1 - x, 2) + pow(p.$2 - y, 2));
      if (d <= bestDist) {
        bestDist = d;
        best = p;
      }
    }

    // Endpoints near the tap, plus the nearest few segments for the
    // intersection pass (bounded work even on 5000-segment imports).
    final near = <PlanBackgroundSegment>[];
    for (final seg in bg.segments) {
      consider((seg.x1, seg.y1));
      consider((seg.x2, seg.y2));
      if (distToSegment(x, y, seg.x1, seg.y1, seg.x2, seg.y2) <= 1.0) {
        near.add(seg);
      }
    }
    near.sort((a, b) => distToSegment(x, y, a.x1, a.y1, a.x2, a.y2)
        .compareTo(distToSegment(x, y, b.x1, b.y1, b.x2, b.y2)));
    final pool = near.take(12).toList();
    for (var i = 0; i < pool.length; i++) {
      for (var j = i + 1; j < pool.length; j++) {
        final a = pool[i], b = pool[j];
        final hit = _segmentIntersection(
            (a.x1, a.y1), (a.x2, a.y2), (b.x1, b.y1), (b.x2, b.y2));
        if (hit != null) consider(hit);
      }
    }
    if (best != null) return best!;
  }
  final snap = cadSnap(st, x, y, gridM: gridM, enabled: snapEnabled);
  return (snap.x, snap.y);
}

/// Rescale every plan-space coordinate by [factor] (Phase 16 scale
/// calibration): DXF background segments, rooms (polygon points and
/// rect x/y/length/width), devices, panels, placed objects (points
/// and x/y), CAD walls, dimensions and labels. Vertical/spec values
/// (ceiling heights, mounting heights, wall thicknesses, opening
/// widths) are real-world quantities and stay unchanged. Mutates
/// [st] in place; call inside the editor's _mutate.
void rescaleCadState(CadState st, double factor) {
  double sc(double v) => v * factor;
  final plan = st.plan;
  final bg = plan.background;
  st.plan = plan.copyWith(
    background: bg == null
        ? null
        : PlanBackground(
            segments: [
              for (final s in bg.segments)
                PlanBackgroundSegment(
                  x1: sc(s.x1),
                  y1: sc(s.y1),
                  x2: sc(s.x2),
                  y2: sc(s.y2),
                  layer: s.layer,
                )
            ],
            source: bg.source,
            scale: (bg.scale ?? 1) * factor,
          ),
    rooms: [
      for (final r in plan.rooms)
        PlanRoom.fromJson({
          ...r.toJson(),
          "x": sc(r.x),
          "y": sc(r.y),
          "length_m": sc(r.lengthM),
          "width_m": sc(r.widthM),
          if (r.polygon != null)
            "polygon": [
              for (final p in r.polygon!) [sc(p.$1), sc(p.$2)]
            ],
          // Opening positions ride the wall (scale); door/window
          // widths are spec values and stay.
          "openings": [
            for (final o in r.openings)
              {...o.toJson(), "offset_m": sc(o.offsetM)}
          ],
        })
    ],
    panels: [
      for (final p in plan.panels) p.copyWith(x: sc(p.x), y: sc(p.y))
    ],
    devices: [
      for (final d in plan.devices) d.copyWith(x: sc(d.x), y: sc(d.y))
    ],
    placedObjects: [
      for (final o in plan.placedObjects)
        o.raw != null
            ? o
            : o.copyWith(
                x: sc(o.x),
                y: sc(o.y),
                points: o.points == null
                    ? null
                    : [for (final p in o.points!) (sc(p.$1), sc(p.$2))],
              )
    ],
  );
  st.walls = [
    for (final w in st.walls)
      w.copyWith(x1: sc(w.x1), y1: sc(w.y1), x2: sc(w.x2), y2: sc(w.y2))
  ];
  st.dimensions = [
    for (final d in st.dimensions)
      d.copyWith(
          x1: sc(d.x1), y1: sc(d.y1), x2: sc(d.x2), y2: sc(d.y2),
          offsetM: sc(d.offsetM))
  ];
  st.labels = [
    for (final l in st.labels) l.copyWith(x: sc(l.x), y: sc(l.y))
  ];
}
