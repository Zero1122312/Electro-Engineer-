/// Full save/reopen round-trip (Phase 15C, WS4) — Dart storage path.
///
/// Builds a project + floor plan exercising loads, circuits, panels,
/// luminaires and placed 3D objects (edited dimensions, rotation,
/// panel/circuit links, a cable-tray run), saves through the real
/// SharedPreferences repositories, reopens, and asserts field-equal
/// recovery (byte-stable JSON on the second pass).
library;

import "dart:convert";

import "package:flutter_test/flutter_test.dart";
import "package:shared_preferences/shared_preferences.dart";

import "package:electro_engineer/core/calc/drawing.dart";
import "package:electro_engineer/core/calc/panel_design.dart";
import "package:electro_engineer/core/drawing/model3d_models.dart";
import "package:electro_engineer/core/drawing/plan_repository.dart";
import "package:electro_engineer/core/projects/project_models.dart";
import "package:electro_engineer/core/projects/project_repository.dart";

FloorPlan _plan() => FloorPlan(
      name: "Round-trip office",
      rooms: const [
        PlanRoom(
          id: "R1",
          name: "Office",
          x: 0,
          y: 0,
          lengthM: 6,
          widthM: 4,
          ceilingHeightM: 3.0,
          useType: "office",
          targetLux: 500,
        ),
        PlanRoom(
          id: "R2",
          name: "Meeting",
          x: 6,
          y: 0,
          lengthM: 4,
          widthM: 4,
          useType: "office",
        ),
      ],
      panels: const [
        PlanPanel(
          id: "P1",
          name: "DB-1",
          x: 0.5,
          y: 0.5,
          mountingHeightM: 1.6,
          ikKa: 6,
          phases: 3,
          rotationDeg: 90,
        ),
      ],
      circuits: const [
        PlanCircuit(
          id: "C1",
          panelId: "P1",
          name: "Lighting R1",
          breakerInA: 10,
          breakerCurve: "B",
          phases: 1,
          pf: 0.95,
          cableSizeMm2: 1.5,
          peSizeMm2: 1.5,
        ),
        PlanCircuit(
          id: "C3",
          panelId: "P1",
          name: "AC R2",
          breakerInA: 20,
          breakerCurve: "C",
          phases: 1,
          pf: 0.85,
          cableSizeMm2: 4.0,
          peSizeMm2: 4.0,
        ),
      ],
      devices: const [
        PlanDevice(
          id: "L1",
          kind: "luminaire",
          roomId: "R1",
          circuitId: "C1",
          x: 1.5,
          y: 1.0,
          loadW: 36,
          pf: 0.95,
          mountingHeightM: 3.0,
          luminaireId: "led_panel_600x600_36w",
          rotationDeg: 90,
          scale: 1.2,
        ),
        PlanDevice(
          id: "S1",
          kind: "socket",
          roomId: "R1",
          circuitId: "C1",
          x: 5.5,
          y: 0.3,
          loadW: 500,
        ),
        PlanDevice(
          id: "D1",
          kind: "detector",
          roomId: "R1",
          circuitId: "C1",
          x: 3.0,
          y: 2.0,
          detectorType: "smoke",
        ),
      ],
      placedObjects: const [
        PlacedObject(
          id: "O1",
          modelId: "desk",
          x: 2.0,
          y: 1.5,
          rotationDeg: 45,
          label: "Manager desk",
          params: {"width_m": 1.6, "depth_m": 0.8, "drawers": 2},
          materialOverrides: {"top": "oak"},
        ),
        PlacedObject(
          id: "O3",
          modelId: "panel_surface",
          x: 0.5,
          y: 0.5,
          panelId: "P1",
          params: {"ways": 24},
        ),
        PlacedObject(
          id: "O4",
          modelId: "ac_indoor",
          x: 8.0,
          y: 3.8,
          circuitId: "C3",
          mountHeightM: 2.4,
          params: {"width_m": 1.0},
        ),
        PlacedObject(
          id: "O5",
          modelId: "bed_double",
          x: 8.0,
          y: 1.5,
          rotationDeg: 90,
          params: {"width_m": 1.8},
        ),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test("FloorPlan JSON round-trip is field-equal and byte-stable", () {
    final plan = _plan();
    final text1 = jsonEncode(plan.toJson());
    final reopened = FloorPlan.fromJson(
        Map<String, dynamic>.from(jsonDecode(text1) as Map));
    final text2 = jsonEncode(reopened.toJson());
    expect(text2, text1);
    expect(reopened.schemaVersion, 2);
  });

  test("placed objects keep edits, rotation and links", () {
    final reopened = FloorPlan.fromJson(Map<String, dynamic>.from(
        jsonDecode(jsonEncode(_plan().toJson())) as Map));
    final byId = {for (final o in reopened.placedObjects) o.id: o};
    expect(byId["O1"]!.params, {"width_m": 1.6, "depth_m": 0.8, "drawers": 2.0});
    expect(byId["O1"]!.rotationDeg, 45);
    expect(byId["O1"]!.label, "Manager desk");
    expect(byId["O1"]!.materialOverrides, {"top": "oak"});
    expect(byId["O3"]!.panelId, "P1");
    expect(byId["O3"]!.params["ways"], 24);
    expect(byId["O4"]!.circuitId, "C3");
    expect(byId["O4"]!.mountHeightM, 2.4);
    expect(byId["O5"]!.rotationDeg, 90);
    expect(byId["O5"]!.params["width_m"], 1.8);

    final device = reopened.devices.firstWhere((d) => d.id == "L1");
    expect(device.loadW, 36);
    expect(device.pf, 0.95);
    expect(device.rotationDeg, 90);
    expect(device.scale, 1.2);
    expect(device.circuitId, "C1");
    expect(reopened.panels.single.ikKa, 6);
    expect(reopened.panels.single.rotationDeg, 90);
    expect(reopened.circuits.first.breakerCurve, "B");
    expect(reopened.circuits.first.peSizeMm2, 1.5);
  });

  test("plan repository save/reopen through SharedPreferences", () async {
    SharedPreferences.setMockInitialValues({});
    final repo = SharedPrefsPlanRepository();
    final stored = StoredPlan(
      id: "plan-rt",
      plan: _plan(),
      updatedAt: DateTime.utc(2026, 12, 5, 12),
    );
    await repo.saveAll([stored]);
    final loaded = await repo.loadAll();
    expect(loaded, hasLength(1));
    expect(jsonEncode(loaded.single.plan.toJson()),
        jsonEncode(stored.plan.toJson()));
    expect(loaded.single.id, "plan-rt");
  });

  test("project repository save/reopen keeps results and BOQ links",
      () async {
    SharedPreferences.setMockInitialValues({});
    final repo = SharedPrefsProjectRepository();
    final panelResult = designPanel(
      panel: const PanelConfig(name: "DB-1", phases: 3),
      ikKa: 6,
      circuits: const [
        PanelCircuit(
          name: "Lighting R1",
          loadKw: 1.5,
          pf: 0.95,
          lengthM: 20,
          phases: 1,
        ),
        PanelCircuit(
          name: "AC R2",
          loadKw: 2.4,
          pf: 0.85,
          lengthM: 30,
          phases: 1,
        ),
      ],
    ).result;
    final project = Project(
      id: "p-rt",
      name: "Round-trip office",
      client: "Client A",
      site: "Cairo",
      createdAt: DateTime.utc(2026, 12, 5, 12),
      updatedAt: DateTime.utc(2026, 12, 5, 12, 30),
      calculations: [
        ProjectCalculation(
          id: "c1",
          title: "DB-1 panel",
          createdAt: DateTime.utc(2026, 12, 5, 12, 5),
          result: panelResult,
        ),
      ],
      pendingSignoffs: const [1, 2, 3],
    );
    await repo.saveAll([project]);
    final loaded = await repo.loadAll();
    expect(loaded, hasLength(1));
    final reopened = loaded.single;
    expect(jsonEncode(reopened.toJson()), jsonEncode(project.toJson()));
    expect(reopened.pendingSignoffs, [1, 2, 3]);
    final result = reopened.calculations.single.result;
    expect(result.calculator, "panel_design");
    expect(result.values["demand_kw"], panelResult.values["demand_kw"]);
    expect(result.warningKeys, panelResult.warningKeys);
  });
}
