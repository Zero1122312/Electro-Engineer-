/// Phase 14 Drawing Studio Pro tests — Dart parity for reference
/// vectors BM-BZ (PHASE14_NOTES.md) plus DXF round-trip, snap
/// tie-breaks, validation and model JSON coverage.
library;

import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/calc/drawing.dart";
import "package:flutter_test/flutter_test.dart";

FloorPlan bmPlan() => const FloorPlan(
      name: "BM",
      rooms: [
        PlanRoom(
          id: "R1",
          name: "Office",
          lengthM: 6,
          widthM: 4,
          ceilingHeightM: 3.0,
          useType: "office",
          targetLux: 500,
        ),
      ],
    );

FloorPlan awPlan() => FloorPlan.fromJson({
      "name": "Sample",
      "rooms": [
        {
          "id": "R1",
          "name": "Office",
          "x": 0,
          "y": 0,
          "length_m": 6,
          "width_m": 4,
          "ceiling_height_m": 3.0,
          "use_type": "retail"
        }
      ],
      "panels": [
        {
          "id": "P1",
          "name": "DB-1",
          "x": 0.5,
          "y": 0.5,
          "mounting_height_m": 1.6,
          "ik_ka": 6
        }
      ],
      "circuits": [
        {
          "id": "C1",
          "panel_id": "P1",
          "name": "Lighting R1",
          "breaker_in_a": 10,
          "phases": 1,
          "pf": 0.9,
          "cable_size_mm2": 1.5
        },
        {
          "id": "C2",
          "panel_id": "P1",
          "name": "Sockets R1",
          "breaker_in_a": 16,
          "phases": 1,
          "pf": 0.9,
          "cable_size_mm2": 2.5
        },
      ],
      "devices": [
        {
          "id": "L1",
          "kind": "luminaire",
          "room_id": "R1",
          "circuit_id": "C1",
          "x": 2,
          "y": 2,
          "luminaire_id": "led_panel_600x600_36w"
        },
        {
          "id": "L2",
          "kind": "luminaire",
          "room_id": "R1",
          "circuit_id": "C1",
          "x": 4,
          "y": 2,
          "luminaire_id": "led_panel_600x600_36w"
        },
        {
          "id": "S1",
          "kind": "socket",
          "room_id": "R1",
          "circuit_id": "C2",
          "x": 5.5,
          "y": 0.3
        },
        {
          "id": "D1",
          "kind": "detector",
          "room_id": "R1",
          "circuit_id": "C1",
          "x": 1.5,
          "y": 2,
          "detector_type": "smoke"
        },
        {
          "id": "D2",
          "kind": "detector",
          "room_id": "R1",
          "circuit_id": "C1",
          "x": 4.5,
          "y": 2,
          "detector_type": "smoke"
        },
      ],
    });

FloorPlan byPlan() => FloorPlan.fromJson({
      "name": "BY",
      "rooms": [
        {
          "id": "R1",
          "name": "Office",
          "x": 0,
          "y": 0,
          "length_m": 6,
          "width_m": 4,
          "ceiling_height_m": 3.0,
          "use_type": "office",
          "openings": [
            {
              "wall": "south",
              "offset_m": 1.0,
              "width_m": 0.9,
              "kind": "door",
              "hinge": "start"
            },
            {
              "wall": "north",
              "offset_m": 2.0,
              "width_m": 1.2,
              "kind": "window"
            },
          ],
        }
      ],
      "dimensions": [
        {
          "id": "DM1",
          "kind": "aligned",
          "x1": 0,
          "y1": 0,
          "x2": 6,
          "y2": 0,
          "offset_m": 0.6
        }
      ],
      "labels": [
        {"id": "T1", "x": 3, "y": 2, "text": "Office"}
      ],
      "panels": [
        {"id": "P1", "name": "DB-1", "x": 0.5, "y": 0.5}
      ],
      "circuits": [
        {
          "id": "C1",
          "panel_id": "P1",
          "name": "Lighting R1",
          "breaker_in_a": 10,
          "phases": 1,
          "pf": 0.9
        }
      ],
      "devices": [
        {
          "id": "L1",
          "kind": "luminaire",
          "room_id": "R1",
          "circuit_id": "C1",
          "x": 2,
          "y": 2,
          "luminaire_id": "led_panel_600x600_36w"
        }
      ],
    });

String bzDxf() {
  final b = StringBuffer();
  void pair(int code, Object value) => b.write("$code\n$value\n");
  void line(String layer, num x1, num y1, num x2, num y2) {
    pair(0, "LINE");
    pair(8, layer);
    pair(10, x1);
    pair(20, y1);
    pair(30, 0);
    pair(11, x2);
    pair(21, y2);
    pair(31, 0);
  }

  pair(0, "SECTION");
  pair(2, "HEADER");
  pair(9, "\$INSUNITS");
  pair(70, 6);
  pair(0, "ENDSEC");
  pair(0, "SECTION");
  pair(2, "ENTITIES");
  line("A-ROOM", 0, 0, 6, 0);
  line("A-ROOM", 6, 0, 6, 4);
  line("A-ROOM", 6, 4, 0, 4);
  line("A-ROOM", 0, 4, 0, 0);
  line("A-WALL", 0, -0.1, 6, -0.1);
  line("A-WALL", 0, 0.1, 6, 0.1);
  pair(0, "ARC");
  pair(8, "A-DOOR");
  pair(10, 1);
  pair(20, 0);
  pair(30, 0);
  pair(40, 0.9);
  pair(50, 0);
  pair(51, 90);
  line("A-DIMS", 0, -0.6, 6, -0.6);
  pair(0, "TEXT");
  pair(8, "A-DIMS");
  pair(10, 3);
  pair(20, -0.5);
  pair(30, 0);
  pair(40, 0.2);
  pair(1, "6.00");
  pair(0, "ENDSEC");
  pair(0, "EOF");
  return b.toString();
}

void main() {
  test("BM snap endpoint (vector parity)", () {
    final r = snapPointCalc(x: 6.1, y: 4.05, plan: bmPlan());
    expect(r.values["x"], closeTo(6, 1e-6));
    expect(r.values["y"], closeTo(4, 1e-6));
    expect(r.values["snapped"], 1);
    expect(r.values["distance_m"], closeTo(0.1118033989, 1e-6));
    expect(r.details["snap_type"], "endpoint");
    expect(r.details["target_id"], "R1");
    expect(r.details["snapped"], isTrue);
  });

  test("BN snap grid (vector parity)", () {
    final r = snapPointCalc(x: 2.13, y: 1.87, plan: bmPlan());
    expect(r.values["x"], closeTo(2.25, 1e-6));
    expect(r.values["y"], closeTo(1.75, 1e-6));
    expect(r.values["snapped"], 1);
    expect(r.values["distance_m"], closeTo(0.1697056275, 1e-6));
    expect(r.details["snap_type"], "grid");
  });

  test("snap tie-breaks: endpoint beats midpoint, generation order wins", () {
    // (6,3) is 1 m from both vertex (6,4) and edge midpoint (6,2).
    final tie = snapPointCalc(x: 6, y: 3, plan: bmPlan(), toleranceM: 1.5);
    expect(tie.details["snap_type"], "endpoint");
    expect(tie.values["y"], 4);
    // Two rooms share vertex (6,4): the first room in generation order wins.
    const twoRooms = FloorPlan(
      name: "Two",
      rooms: [
        PlanRoom(id: "R1", name: "A", lengthM: 6, widthM: 4),
        PlanRoom(id: "R2", name: "B", x: 6, lengthM: 4, widthM: 4),
      ],
    );
    final gen = snapPointCalc(x: 6.1, y: 4.05, plan: twoRooms);
    expect(gen.details["target_id"], "R1");
    // Centre snap.
    final centre = snapPointCalc(x: 3.1, y: 2.05, plan: bmPlan());
    expect(centre.details["snap_type"], "center");
    expect(centre.values["x"], 3);
    expect(centre.values["y"], 2);
    // Grid snap that does not move the point -> none.
    final none = snapPointCalc(x: 2.0, y: 1.0, plan: bmPlan());
    expect(none.details["snap_type"], "none");
    expect(none.details["snapped"], isFalse);
    expect(none.values["distance_m"], 0);
  });

  test("BO dimension aligned (vector parity)", () {
    final r = dimensionValueCalc(
        const PlanDimension(id: "DM1", x1: 0, y1: 0, x2: 3, y2: 4));
    expect(r.values["value_m"], closeTo(5, 1e-6));
    expect(r.values["dx_m"], closeTo(3, 1e-6));
    expect(r.values["dy_m"], closeTo(4, 1e-6));
    expect(r.details["text"], "5.00");
    expect(r.ok, isTrue);
  });

  test("BP dimension linear x (vector parity)", () {
    final r = dimensionValueCalc(const PlanDimension(
        id: "DM1", kind: "linear", axis: "x", x1: 1, y1: 1, x2: 4, y2: 3));
    expect(r.values["value_m"], closeTo(3, 1e-6));
    expect(r.values["dx_m"], closeTo(3, 1e-6));
    expect(r.values["dy_m"], closeTo(2, 1e-6));
    final ry = dimensionValueCalc(const PlanDimension(
        id: "DM1", kind: "linear", axis: "y", x1: 1, y1: 1, x2: 4, y2: 3));
    expect(ry.values["value_m"], closeTo(2, 1e-6));
  });

  const bqWalls = [
    PlanWall(id: "W1", x1: 0, y1: 0, x2: 6, y2: 0),
    PlanWall(id: "W2", x1: 6, y1: 0, x2: 6, y2: 4),
    PlanWall(id: "W3", x1: 6, y1: 4, x2: 0, y2: 4),
    PlanWall(id: "W4", x1: 0, y1: 4, x2: 0, y2: 0),
  ];

  test("BQ close walls (vector parity)", () {
    final r = closeWallsCalc(bqWalls);
    expect(r.details["closed"], isTrue);
    expect(r.values["area_m2"], closeTo(24, 1e-6));
    expect(r.values["perimeter_m"], closeTo(20, 1e-6));
    expect(r.values["point_count"], 4);
    expect(r.values["wall_count"], 4);
    expect(r.ok, isTrue);
    final points = r.details["points"] as List;
    expect(points.first, [0.0, 0.0]);
    expect(points.length, 4);
  });

  test("BR close walls open (vector parity)", () {
    final r = closeWallsCalc(bqWalls.sublist(0, 3));
    expect(r.details["closed"], isFalse);
    expect(r.values["area_m2"], 0);
    expect(r.values["point_count"], 0);
    expect(r.values["perimeter_m"], closeTo(16, 1e-6));
    expect(r.ok, isFalse);
  });

  test("close walls tolerates shuffled wall order and direction", () {
    final r = closeWallsCalc(const [
      PlanWall(id: "W2", x1: 6, y1: 4, x2: 6, y2: 0),
      PlanWall(id: "W4", x1: 0, y1: 0, x2: 0, y2: 4),
      PlanWall(id: "W3", x1: 0, y1: 4, x2: 6, y2: 4),
      PlanWall(id: "W1", x1: 6, y1: 0, x2: 0, y2: 0),
    ]);
    expect(r.details["closed"], isTrue);
    expect(r.values["area_m2"], closeTo(24, 1e-6));
  });

  test("BS room walls (vector parity)", () {
    final r = roomWallsCalc(bmPlan().rooms.single, thicknessM: 0.2);
    expect(r.values["wall_count"], 4);
    expect(r.values["total_length_m"], closeTo(20, 1e-6));
    expect(r.values["thickness_m"], closeTo(0.2, 1e-6));
    final walls = (r.details["walls"] as List)
        .map((e) => PlanWall.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    expect(walls.map((w) => w.id), ["R1-W1", "R1-W2", "R1-W3", "R1-W4"]);
    expect(walls.every((w) => w.roomId == "R1" && w.heightM == 3.0), isTrue);
  });

  test("BT layer objects lighting (vector parity)", () {
    final r = layerObjectsCalc(plan: awPlan(), layerId: "lighting");
    expect(r.values["object_count"], 2);
    expect(r.details["visible"], isTrue);
    expect(r.details["locked"], isFalse);
    expect(r.details["object_ids"], ["L1", "L2"]);
  });

  test("BU layer objects power (vector parity)", () {
    final r = layerObjectsCalc(plan: awPlan(), layerId: "power");
    expect(r.values["object_count"], 2);
    expect(r.details["object_ids"], ["P1", "S1"]);
  });

  test("layer objects counts walls/circuits/openings/background", () {
    final aw = awPlan();
    expect(
        layerObjectsCalc(plan: aw, layerId: "walls").values["object_count"], 1);
    expect(
        layerObjectsCalc(plan: aw, layerId: "circuits").values["object_count"],
        2);
    expect(
        layerObjectsCalc(plan: aw, layerId: "fire").values["object_count"], 2);
    expect(
        layerObjectsCalc(plan: aw, layerId: "background")
            .values["object_count"],
        0);
    final by = layerObjectsCalc(plan: byPlan(), layerId: "openings");
    expect(by.values["object_count"], 2);
    expect(by.details["object_ids"], ["R1:op0", "R1:op1"]);
    expect(
      () => layerObjectsCalc(plan: aw, layerId: "nope"),
      throwsA(isA<CalcValidationException>()),
    );
  });

  test("BV transform rotate (vector parity)", () {
    final r = transformCalc(op: "rotate", x: 2, y: 0, angleDeg: 90);
    expect(r.values["x"], closeTo(0, 1e-6));
    expect(r.values["y"], closeTo(2, 1e-6));
  });

  test("BW transform mirror (vector parity)", () {
    final r = transformCalc(op: "mirror", x: 3, y: 1, axis: "vertical", at: 1);
    expect(r.values["x"], closeTo(-1, 1e-6));
    expect(r.values["y"], closeTo(1, 1e-6));
    final h =
        transformCalc(op: "mirror", x: 3, y: 1, axis: "horizontal", at: 2);
    expect(h.values["y"], closeTo(3, 1e-6));
  });

  test("BX transform array (vector parity)", () {
    final r = transformCalc(
        op: "array", x: 1, y: 1, rows: 2, cols: 3, dxM: 2, dyM: 1.5);
    expect(r.values["count"], 6);
    expect(r.values["first_x"], closeTo(1, 1e-6));
    expect(r.values["first_y"], closeTo(1, 1e-6));
    expect(r.values["last_x"], closeTo(5, 1e-6));
    expect(r.values["last_y"], closeTo(2.5, 1e-6));
    final positions = r.details["positions"] as List;
    expect(positions.length, 6);
    expect(positions[1], [3.0, 1.0]);
    expect(positions[3], [1.0, 2.5]);
    expect(() => transformCalc(op: "array", x: 0, y: 0, rows: 0),
        throwsA(isA<CalcValidationException>()));
    expect(() => transformCalc(op: "mirror", x: 0, y: 0, axis: "diagonal"),
        throwsA(isA<CalcValidationException>()));
  });

  test("BY export CAD (vector parity)", () {
    final e = exportPlan(byPlan());
    expect(e.values["dxf_entity_count"], 36);
    expect(e.values["layer_count"], 12);
    expect(e.values["wall_count"], 4);
    expect(e.values["dimension_count"], 1);
    expect(e.values["label_count"], 1);
    expect(e.values["opening_count"], 2);
    expect(e.values["room_count"], 1);
    expect(e.values["device_count"], 1);
    expect(e.values["panel_count"], 1);
    expect(e.values["circuit_count"], 1);
    expect(e.ok, isTrue);
    final dxf = e.details["dxf"] as String;
    for (final token in [
      "A-WALL",
      "A-DOOR",
      "A-WINDOW",
      "A-DIMS",
      "A-LABEL",
      "E-LITE",
      "ARC"
    ]) {
      expect(dxf.contains(token), isTrue, reason: token);
    }
    final svg = e.details["svg"] as String;
    expect(svg.contains("6.00"), isTrue);
    expect(svg.contains("#212121"), isTrue);
    expect(svg.contains("Office"), isTrue);
  });

  test("BZ DXF import CAD (vector parity)", () {
    final r = calculateDxfImport(dxfText: bzDxf());
    expect(r.values["room_count"], 1);
    expect(r.values["wall_count"], 1);
    expect(r.values["dimension_count"], 1);
    expect(r.values["opening_count"], 1);
    expect(r.values["arc_count"], 1);
    expect(r.ok, isTrue);
    final walls = r.details["walls"] as List;
    expect((walls.single as Map)["thickness_m"], closeTo(0.2, 1e-6));
    final dims = (r.details["dimensions"] as List)
        .map((e) => PlanDimension.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    expect(dimensionValueOf(dims.single), closeTo(6.0, 1e-6));
    final openings = r.details["openings"] as List;
    final door = openings.single as Map;
    expect(door["kind"], "door");
    expect(door["wall"], "south");
    expect((door["offset_m"] as num).toDouble(), closeTo(1.0, 1e-6));
    expect((door["width_m"] as num).toDouble(), closeTo(0.9, 1e-6));
    final room = (r.details["rooms"] as List).single as Map;
    expect((room["openings"] as List).length, 1);
  });

  test("DXF round-trip: BY export re-imports walls/dimension/openings", () {
    final dxf = planToDxf(byPlan());
    final r = calculateDxfImport(dxfText: dxf);
    expect(r.values["room_count"], 1);
    expect(r.values["wall_count"], 4);
    expect(r.values["dimension_count"], 1);
    expect(r.values["opening_count"], 2);
    final dims = (r.details["dimensions"] as List)
        .map((e) => PlanDimension.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    expect(dimensionValueOf(dims.single), closeTo(6.0, 1e-6));
    final openings = (r.details["openings"] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final door = openings.firstWhere((o) => o["kind"] == "door");
    expect(door["wall"], "south");
    expect((door["offset_m"] as num).toDouble(), closeTo(1.0, 1e-6));
    expect((door["width_m"] as num).toDouble(), closeTo(0.9, 1e-6));
    final window = openings.firstWhere((o) => o["kind"] == "window");
    expect(window["wall"], "north");
    expect((window["offset_m"] as num).toDouble(), closeTo(2.0, 1e-6));
    expect((window["width_m"] as num).toDouble(), closeTo(1.2, 1e-6));
    final walls = (r.details["walls"] as List)
        .map((e) => PlanWall.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    expect(walls.every((w) => (w.thicknessM - 0.2).abs() < 1e-6), isTrue);
    expect(closeWallsCalc(walls).details["closed"], isTrue);
  });

  test("parser captures ARC segments and TEXT rotation", () {
    final parsed = parseDxfEntities(bzDxf());
    expect(parsed.arcs.length, 1);
    expect(parsed.arcs.single.r, closeTo(0.9, 1e-9));
    expect(parsed.arcs.single.startDeg, 0);
    expect(parsed.arcs.single.endDeg, 90);
    expect(parsed.segments.where((s) => s.layer == "A-DOOR").length, 8);
    final plan = byPlan().copyWith(labels: const [
      PlanLabel(id: "T1", x: 3, y: 2, text: "Office", rotationDeg: 30),
    ]);
    final reparsed = parseDxfEntities(planToDxf(plan));
    final label = reparsed.texts.firstWhere((t) => t.layer == "A-LABEL");
    expect(label.rotation, closeTo(30, 1e-9));
    expect(label.text, "Office");
  });

  test("model JSON round-trip carries the Phase 14 fields", () {
    final plan = FloorPlan.fromJson({
      "name": "RT",
      "layers": [
        {"id": "walls", "name": "Walls", "color": "#212121"},
        {
          "id": "notes",
          "name": "Notes",
          "color": "#A0B0C0",
          "visible": false,
          "locked": true
        },
      ],
      "rooms": [
        {
          "id": "R1",
          "name": "Office",
          "x": 0,
          "y": 0,
          "length_m": 6,
          "width_m": 4,
          "wall_thickness_m": 0.3,
          "openings": [
            {
              "wall": "east",
              "offset_m": 0.5,
              "width_m": 1.0,
              "kind": "door",
              "hinge": "end",
              "swing_deg": 120
            }
          ],
        }
      ],
      "walls": [
        {
          "id": "W1",
          "x1": 0,
          "y1": 0,
          "x2": 6,
          "y2": 0,
          "thickness_m": 0.3,
          "height_m": 2.8,
          "layer": "walls",
          "room_id": "R1"
        }
      ],
      "dimensions": [
        {
          "id": "DM1",
          "kind": "linear",
          "axis": "y",
          "x1": 0,
          "y1": 0,
          "x2": 0,
          "y2": 4,
          "offset_m": -0.4,
          "layer": "dimensions"
        }
      ],
      "labels": [
        {"id": "T1", "x": 1, "y": 1, "text": "DB", "rotation_deg": 45}
      ],
      "panels": [
        {
          "id": "P1",
          "name": "DB-1",
          "x": 0.5,
          "y": 0.5,
          "rotation_deg": 45,
          "scale": 1.5
        }
      ],
      "devices": [
        {
          "id": "L1",
          "kind": "luminaire",
          "room_id": "R1",
          "x": 2,
          "y": 2,
          "luminaire_id": "led_panel_600x600_36w",
          "rotation_deg": 30,
          "scale": 2.0
        }
      ],
    });
    final restored = FloorPlan.fromJson(plan.toJson());
    expect(restored.layers.length, 2);
    expect(restored.layers[1].visible, isFalse);
    expect(restored.layers[1].locked, isTrue);
    expect(restored.layers[1].color, "#A0B0C0");
    expect(restored.rooms.single.wallThicknessM, 0.3);
    expect(restored.rooms.single.openings.single.hinge, "end");
    expect(restored.rooms.single.openings.single.swingDeg, 120);
    expect(restored.walls.single.heightM, 2.8);
    expect(restored.walls.single.roomId, "R1");
    expect(restored.dimensions.single.offsetM, -0.4);
    expect(restored.dimensions.single.axis, "y");
    expect(restored.labels.single.rotationDeg, 45);
    expect(restored.panels.single.rotationDeg, 45);
    expect(restored.panels.single.scale, 1.5);
    expect(restored.devices.single.rotationDeg, 30);
    expect(restored.devices.single.scale, 2.0);
    validatePlan(restored);
  });

  test("fromJson defaults: layers injected, Phase 14 fields defaulted", () {
    final plan = FloorPlan.fromJson({
      "name": "Min",
      "rooms": [
        {
          "id": "R1",
          "name": "Office",
          "length_m": 6,
          "width_m": 4,
          "openings": [
            {"wall": "south", "offset_m": 1, "width_m": 0.9, "kind": "door"}
          ],
        }
      ],
      "devices": [
        {"id": "S1", "kind": "socket", "room_id": "R1", "x": 1, "y": 1}
      ],
    });
    expect(plan.layers.length, 12);
    expect(plan.layers.first.id, "walls");
    expect(plan.layers.first.color, "#212121");
    expect(plan.layers.map((l) => l.id), [
      "walls",
      "openings",
      "lighting",
      "fire",
      "power",
      "elv",
      "dimensions",
      "labels",
      "circuits",
      "background",
      "furniture",
      "equipment"
    ]);
    expect(plan.placedObjects, isEmpty);
    expect(plan.walls, isEmpty);
    expect(plan.dimensions, isEmpty);
    expect(plan.labels, isEmpty);
    expect(plan.rooms.single.wallThicknessM, 0.2);
    expect(plan.rooms.single.openings.single.hinge, "start");
    expect(plan.rooms.single.openings.single.swingDeg, 90);
    expect(plan.devices.single.rotationDeg, 0);
    expect(plan.devices.single.scale, 1.0);
  });

  test("validation errors surface for Phase 14 objects", () {
    FloorPlan withWalls(List<PlanWall> walls) =>
        bmPlan().copyWith(walls: walls);
    expect(
      () => validatePlan(withWalls(const [
        PlanWall(id: "W1", x1: 0, y1: 0, x2: 1, y2: 0),
        PlanWall(id: "W1", x1: 0, y1: 1, x2: 1, y2: 1),
      ])),
      throwsA(isA<CalcValidationException>()),
    );
    expect(
      () => validatePlan(
          withWalls(const [PlanWall(id: "W1", x1: 1, y1: 1, x2: 1, y2: 1)])),
      throwsA(isA<CalcValidationException>()),
    );
    expect(
      () => validatePlan(withWalls(const [
        PlanWall(id: "W1", x1: 0, y1: 0, x2: 1, y2: 0, roomId: "RX")
      ])),
      throwsA(isA<CalcValidationException>()),
    );
    expect(
      () => validatePlan(bmPlan().copyWith(
          layers: const [PlanLayer(id: "walls", name: "Walls", color: "red")])),
      throwsA(isA<CalcValidationException>()),
    );
    expect(
      () => validatePlan(bmPlan().copyWith(dimensions: const [
        PlanDimension(id: "DM1", kind: "diagonal", x1: 0, y1: 0, x2: 1, y2: 1)
      ])),
      throwsA(isA<CalcValidationException>()),
    );
    expect(
      () => validatePlan(bmPlan().copyWith(
          labels: const [PlanLabel(id: "T1", x: 0, y: 0, text: "  ")])),
      throwsA(isA<CalcValidationException>()),
    );
    expect(
      () => validatePlan(bmPlan().copyWith(devices: const [
        PlanDevice(id: "S1", kind: "socket", roomId: "R1", x: 1, y: 1, scale: 0)
      ])),
      throwsA(isA<CalcValidationException>()),
    );
    expect(
      () => validatePlan(FloorPlan(
        name: "Swing",
        rooms: [
          bmPlan().rooms.single.copyWith(openings: const [
            PlanOpening(swingDeg: 200),
          ]),
        ],
      )),
      throwsA(isA<CalcValidationException>()),
    );
  });
}
