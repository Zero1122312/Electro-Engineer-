/// Phase 9 Drawing Studio tests — mirror of tests/test_drawing.py,
/// anchored on the shared reference vectors AS-AW.
library;

import "package:electro_engineer/core/calc/boq.dart";
import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/calc/drawing.dart";
import "package:electro_engineer/core/drawing/plan_repository.dart";
import "package:flutter_test/flutter_test.dart";

const officeRoom = PlanRoom(
  id: "R1",
  name: "Office",
  lengthM: 6,
  widthM: 4,
  ceilingHeightM: 3.0,
  useType: "office",
  targetLux: 500,
  u0Target: 0.6,
);

FloorPlan samplePlan() => FloorPlan.fromJson({
      "name": "Sample",
      "rooms": [
        {
          "id": "R1", "name": "Office", "x": 0, "y": 0, "length_m": 6,
          "width_m": 4, "ceiling_height_m": 3.0, "use_type": "retail"
        }
      ],
      "panels": [
        {
          "id": "P1", "name": "DB-1", "x": 0.5, "y": 0.5,
          "mounting_height_m": 1.6, "ik_ka": 6
        }
      ],
      "circuits": [
        {
          "id": "C1", "panel_id": "P1", "name": "Lighting R1",
          "breaker_in_a": 10, "phases": 1, "pf": 0.9, "cable_size_mm2": 1.5
        },
        {
          "id": "C2", "panel_id": "P1", "name": "Sockets R1",
          "breaker_in_a": 16, "phases": 1, "pf": 0.9, "cable_size_mm2": 2.5
        },
      ],
      "devices": [
        {
          "id": "L1", "kind": "luminaire", "room_id": "R1", "circuit_id": "C1",
          "x": 2, "y": 2, "luminaire_id": "led_panel_600x600_36w"
        },
        {
          "id": "L2", "kind": "luminaire", "room_id": "R1", "circuit_id": "C1",
          "x": 4, "y": 2, "luminaire_id": "led_panel_600x600_36w"
        },
        {
          "id": "S1", "kind": "socket", "room_id": "R1", "circuit_id": "C2",
          "x": 5.5, "y": 0.3
        },
        {
          "id": "D1", "kind": "detector", "room_id": "R1", "circuit_id": "C1",
          "x": 1.5, "y": 2, "detector_type": "smoke"
        },
        {
          "id": "D2", "kind": "detector", "room_id": "R1", "circuit_id": "C1",
          "x": 4.5, "y": 2, "detector_type": "smoke"
        },
      ],
    });

FloorPlan passPlan() {
  const positions = [
    (0.75, 1.0), (2.25, 1.0), (3.75, 1.0), (5.25, 1.0),
    (0.75, 3.0), (2.25, 3.0), (3.75, 3.0), (5.25, 3.0),
  ];
  return FloorPlan(
    name: "Pass",
    rooms: const [officeRoom],
    panels: const [PlanPanel(id: "P1", name: "DB-1", x: 0.5, y: 0.5)],
    circuits: const [
      PlanCircuit(
          id: "C1", panelId: "P1", name: "Lighting R1", breakerInA: 10),
    ],
    devices: [
      for (var i = 0; i < positions.length; i++)
        PlanDevice(
          id: "L${i + 1}",
          kind: "luminaire",
          roomId: "R1",
          circuitId: "C1",
          x: positions[i].$1,
          y: positions[i].$2,
          luminaireId: "led_panel_600x600_36w",
        ),
      const PlanDevice(
          id: "D1", kind: "detector", roomId: "R1", circuitId: "C1",
          x: 1.5, y: 2, detectorType: "smoke"),
      const PlanDevice(
          id: "D2", kind: "detector", roomId: "R1", circuitId: "C1",
          x: 4.5, y: 2, detectorType: "smoke"),
    ],
  );
}

FloorPlan failPlan() => FloorPlan(
      name: "Fail",
      rooms: const [
        PlanRoom(
            id: "R1", name: "Hall", lengthM: 12, widthM: 8,
            ceilingHeightM: 3.0, useType: "custom"),
      ],
      panels: const [PlanPanel(id: "P1", name: "DB-1", x: 0.5, y: 0.5)],
      circuits: const [
        PlanCircuit(id: "C1", panelId: "P1", name: "Sockets", breakerInA: 10),
      ],
      devices: [
        for (var i = 0; i < 16; i++)
          PlanDevice(
              id: "S$i", kind: "socket", roomId: "R1", circuitId: "C1",
              x: 1 + i * 0.6, y: 0.3),
        const PlanDevice(
            id: "D1", kind: "detector", roomId: "R1", circuitId: "C1",
            x: 0.6, y: 0.6, detectorType: "smoke"),
      ],
    );

void main() {
  test("engine version is 1.13.1", () {
    expect(engineVersion, "1.13.1");
  });

  test("snapToGrid rounds half up", () {
    expect(snapToGrid(1.13, 0.25), 1.25);
    expect(snapToGrid(1.12, 0.25), 1.0);
    expect(snapToGrid(1.13, 0), 1.13);
  });

  test("AS suggest layout office (vector parity)", () {
    final r = suggestLayout(
        room: officeRoom, luminaireId: "led_panel_600x600_36w");
    expect(r.values["luminaire_count"], 8);
    expect(r.values["rows"], 2);
    expect(r.values["cols"], 4);
    expect(r.values["detector_count"], 2);
    expect(r.values["e_avg_lux"], closeTo(663.066, 0.01));
    expect(r.values["u0"], closeTo(0.8193, 0.001));
    expect(r.values["total_power_w"], 288);
    expect(r.ok, isTrue);
    final devices = (r.details["devices"] as List)
        .map((e) => PlanDevice.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    expect(devices.first.x, 0.75);
    expect(devices.first.y, 1.0);
    expect(devices.every((d) => d.circuitId == null), isTrue);
  });

  test("AT routing hand-computed (vector parity)", () {
    final r = routeCables(samplePlan(), routeHeightM: 3.0);
    expect(r.values["total_length_m"], closeTo(16.2, 1e-9));
    expect(r.values["horizontal_m"], closeTo(10.7, 1e-9));
    expect(r.values["vertical_m"], closeTo(5.5, 1e-9));
    expect(r.values["total_bends"], 5);
    expect(r.values["item_count"], 6);
    expect(r.ok, isTrue);
    final circuits = (r.details["circuits"] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    expect(circuits[0]["device_ids"], ["D1", "L1", "L2", "D2"]);
    expect(circuits[0]["length_m"], closeTo(6.9, 1e-9));
    expect(circuits[1]["length_m"], closeTo(9.3, 1e-9));
    final items = {
      for (final e in (r.details["takeoff_items"] as List))
        (e as Map)["code"]: (e["qty"] as num).toDouble()
    };
    expect(items["CAB-1.5-3C"], closeTo(7.59, 1e-9));
    expect(items["TRUNK-50"], closeTo(11.77, 1e-9));
    expect(items["JBOX"], 5);
  });

  test("AU validate pass (vector parity)", () {
    final v = validatePlanCalc(passPlan());
    expect(v.ok, isTrue);
    expect(v.values["error_count"], 0);
    expect(v.values["total_routed_length_m"], closeTo(28.35, 1e-9));
    expect(v.values["coverage_rooms_ok"], 1);
    expect(v.values["lux_rooms_ok"], 1);
    final room = (v.details["room_reports"] as List).first as Map;
    expect(room["coverage_worst_distance_m"], closeTo(2.121, 0.01));
    expect(room["e_avg_lux"], closeTo(663.07, 0.5));
    final circuit = (v.details["circuit_reports"] as List).first as Map;
    expect(circuit["load_w"], closeTo(289, 1e-9));
    expect(circuit["ib_a"], closeTo(1.396, 0.01));
    expect(circuit["panel_check_ok"], 1);
  });

  test("AV validate fail (vector parity)", () {
    final v = validatePlanCalc(failPlan());
    expect(v.ok, isFalse);
    expect(v.values["error_count"], 4);
    expect(v.values["overloaded_circuits"], 1);
    expect(v.values["panel_checks_failed"], 1);
    final codes = (v.details["issues"] as List)
        .map((e) => (e as Map)["code"])
        .toSet();
    expect(codes,
        containsAll(["detector_area", "detector_coverage", "circuit_overload", "panel_check_failed"]));
  });

  test("AW export structure (vector parity)", () {
    final e = exportPlan(samplePlan());
    expect(e.values["room_count"], 1);
    expect(e.values["device_count"], 5);
    expect(e.values["dxf_entity_count"], 36);
    expect(e.values["layer_count"], 12);
    expect(e.values["wall_count"], 4);
    expect(e.values["dimension_count"], 0);
    expect(e.values["label_count"], 0);
    expect(e.values["opening_count"], 0);
    final svg = e.details["svg"] as String;
    expect(svg.startsWith("<svg"), isTrue);
    expect(svg.contains("Office"), isTrue);
    expect(svg.contains("Legend"), isTrue);
    final dxf = e.details["dxf"] as String;
    expect(dxf.contains("ENTITIES"), isTrue);
    expect(dxf.contains("E-LITE"), isTrue);
    expect(dxf.contains("E-LIGHT"), isFalse);
    expect(dxf.trimRight().endsWith("EOF"), isTrue);
    expect(planToDxf(samplePlan()), dxf);
  });

  test("plan JSON round-trip", () {
    final plan = samplePlan();
    final restored = FloorPlan.fromJson(plan.toJson());
    expect(restored.rooms.single.areaM2, closeTo(24, 1e-9));
    expect(restored.devices.length, 5);
    expect(restored.circuits.first.cableSizeMm2, 1.5);
    final r1 = routeCables(plan, routeHeightM: 3.0);
    final r2 = routeCables(restored, routeHeightM: 3.0);
    expect(r2.values["total_length_m"], r1.values["total_length_m"]);
  });

  test("BOQ takeoff replaces panel lengths with routed", () {
    final route = routeCables(samplePlan(), routeHeightM: 3.0);
    final panelResult = CalcResult(
      calculator: "panel_design",
      inputs: const {"Panel": "DB-1"},
      values: const {
        "enclosure_rows": 1,
        "incoming_in_a": 40,
        "incoming_icu_ka": 6,
      },
      steps: const [],
      assumptions: const [],
      warningKeys: const [],
      references: const [],
      ok: true,
      details: const {
        "incoming_device_type": "MCB",
        "circuits": [
          {
            "name": "Lighting R1", "phases": 1, "breaker_in_a": 10,
            "breaker_curve": "C", "cable_size_mm2": 1.5,
            "pe_size_mm2": 1.5, "length_m": 99.0,
          },
          {
            "name": "Other", "phases": 1, "breaker_in_a": 16,
            "breaker_curve": "C", "cable_size_mm2": 2.5,
            "pe_size_mm2": 2.5, "length_m": 10.0,
          },
        ],
      },
    );
    final sources = [
      BoqSource("DB-1 panel", panelResult),
      BoqSource("Plan route", route),
    ];
    final t = quantityTakeoff(sources, wastePct: 10);
    final items = (t.details["items"] as List)
        .map((e) => BoqItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    final byCode = {for (final i in items) i.code: i};
    expect(byCode["CAB-1.5-3C"]!.qty, closeTo(7.59, 1e-9));
    expect(byCode["CAB-2.5-3C"]!.qty, closeTo(21.23, 1e-9));
    expect(byCode["TRUNK-50"]!.qty, closeTo(11.77, 1e-9));
    expect(byCode["JBOX"]!.qty, 5);

    final sched = cableSchedule(sources, wastePct: 10);
    final cables = (sched.details["cables"] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final byTo = {for (final c in cables) "${c["to"]}": c};
    expect(byTo["Lighting R1"]!["length_m"], closeTo(6.9, 1e-9));
    expect("${byTo["Lighting R1"]!["route_note"]}",
        contains("routed on drawing plan"));
    expect(byTo["Other"]!["length_m"], closeTo(10.0, 1e-9));
  });

  test("sample plan validates and repository round-trips", () async {
    final plan = samplePlanFromRepo();
    final v = validatePlanCalc(plan);
    expect(v.values["devices_checked"], greaterThan(0));
    final repo = InMemoryPlanRepository();
    final notifier = PlansNotifier(repo);
    final stored = await notifier.create(plan);
    expect(notifier.state.length, 1);
    await notifier.update(stored.id, plan);
    expect(notifier.state.single.plan.name, plan.name);
    await notifier.delete(stored.id);
    expect(notifier.state, isEmpty);
  });

  test("validation errors surface", () {
    expect(
      () => routeCables(const FloorPlan(name: "x", rooms: [])),
      throwsA(isA<CalcValidationException>()),
    );
    expect(
      () => validatePlanCalc(FloorPlan(
        name: "x",
        rooms: const [officeRoom],
        devices: const [
          PlanDevice(id: "Z", kind: "widget", roomId: "R1", x: 1, y: 1),
        ],
      )),
      throwsA(isA<CalcValidationException>()),
    );
  });
}

FloorPlan samplePlanFromRepo() => samplePlan();
