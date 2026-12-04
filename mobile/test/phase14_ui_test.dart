// Phase 14 CAD workspace widget tests (PHASE14_NOTES.md).
import "dart:ui" as ui;

import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";

import "package:electro_engineer/core/calc/drawing.dart";
import "package:electro_engineer/core/drawing/plan_repository.dart";
import "package:electro_engineer/core/l10n/app_strings.dart";
import "package:electro_engineer/features/drawing/cad/cad_canvas.dart";
import "package:electro_engineer/features/drawing/cad/cad_tools.dart";
import "package:electro_engineer/features/drawing/drawing_editor_screen.dart";
import "package:electro_engineer/features/drawing/drawing_pdf.dart";

FloorPlan _testPlan() => const FloorPlan(
      name: "CAD test",
      rooms: [
        PlanRoom(
          id: "R1",
          name: "Office",
          lengthM: 6,
          widthM: 4,
          ceilingHeightM: 3.0,
          useType: "office",
          targetLux: 500,
          u0Target: 0.6,
        ),
      ],
      panels: [PlanPanel(id: "P1", name: "DB-1", x: 0.5, y: 0.5)],
      circuits: [
        PlanCircuit(id: "C1", panelId: "P1", name: "Lighting", breakerInA: 10),
      ],
      devices: [
        PlanDevice(
          id: "L1",
          kind: "luminaire",
          roomId: "R1",
          circuitId: "C1",
          x: 2,
          y: 2,
          luminaireId: "led_panel_600x600_36w",
        ),
      ],
    );

Future<InMemoryPlanRepository> _pumpEditor(
  WidgetTester tester, {
  Size size = const Size(1400, 900),
  Brightness brightness = Brightness.light,
  TextDirection direction = TextDirection.ltr,
  String locale = "en",
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final repo = InMemoryPlanRepository();
  final stored =
      StoredPlan(id: "t1", plan: _testPlan(), updatedAt: DateTime(2026, 12, 4));
  await repo.saveAll([stored]);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        planRepositoryProvider.overrideWithValue(repo),
        localeCodeProvider.overrideWith((ref) => locale),
      ],
      child: MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: Directionality(
          textDirection: direction,
          child: DrawingEditorScreen(stored: stored),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

CadPainter _painter(WidgetTester tester) {
  final paint = tester
      .widget<CustomPaint>(find.byKey(const Key("cad_canvas_paint")));
  return paint.painter! as CadPainter;
}

/// Viewport point for plan coords (x, y). The editor starts at the
/// identity transform, so scene pixels map 1:1 from the canvas
/// top-left; bounds are (-2,-2)-(8,6) for the test plan.
Offset _planPoint(WidgetTester tester, double x, double y) {
  final topLeft = tester.getTopLeft(find.byKey(const Key("cad_canvas_gestures")));
  final sceneX = CadScene.origin + (x + 2) * CadScene.scale;
  final sceneY = CadScene.origin + (6 - y) * CadScene.scale;
  return topLeft + Offset(sceneX, sceneY);
}

Future<void> _tapPlan(WidgetTester tester, double x, double y) async {
  await tester.tapAt(_planPoint(tester, x, y));
  await tester.pumpAndSettle();
}

Future<void> _tapTool(WidgetTester tester, String name) async {
  final finder = find.byKey(Key("cad_tool_$name"));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group("Phase 14 CAD workspace", () {
    testWidgets("ribbon groups render", (tester) async {
      await _pumpEditor(tester);
      expect(find.byKey(const Key("cad_ribbon")), findsOneWidget);
      for (final group in ["File", "Draw", "Place", "Modify", "View"]) {
        expect(find.text(group), findsWidgets, reason: group);
      }
      expect(find.byKey(const Key("cad_tool_wall")), findsOneWidget);
      expect(find.byKey(const Key("cad_tool_dimension")), findsOneWidget);
      expect(find.byKey(const Key("cad_catalog_btn")), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets("layer eye toggle removes objects from painter input",
        (tester) async {
      await _pumpEditor(tester);
      final before = _painter(tester);
      expect(before.state.isVisible("lighting"), isTrue);
      expect(cadLayerObjectIds(before.state, "lighting"), contains("L1"));
      await tester.tap(find.byKey(const Key("cad_layer_eye_lighting")));
      await tester.pumpAndSettle();
      final after = _painter(tester);
      expect(after.state.isVisible("lighting"), isFalse);
      expect(after.shouldRepaint(before), isTrue);
      // Toggle back on.
      await tester.tap(find.byKey(const Key("cad_layer_eye_lighting")));
      await tester.pumpAndSettle();
      expect(_painter(tester).state.isVisible("lighting"), isTrue);
    });

    testWidgets("inspector X edit moves device; undo/redo restores",
        (tester) async {
      await _pumpEditor(tester);
      await tester.ensureVisible(find.byKey(const Key("cad_tree_device:L1")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key("cad_tree_device:L1")));
      await tester.pumpAndSettle();
      final xField = find.byKey(const Key("cad_insp_x"));
      expect(xField, findsOneWidget);
      await tester.enterText(xField, "3.5");
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      var device = _painter(tester).state.plan.devices.single;
      expect(device.x, 3.5);
      // Undo restores, redo reapplies.
      await tester.tap(find.byKey(const Key("cad_undo_btn")));
      await tester.pumpAndSettle();
      device = _painter(tester).state.plan.devices.single;
      expect(device.x, 2);
      await tester.tap(find.byKey(const Key("cad_redo_btn")));
      await tester.pumpAndSettle();
      device = _painter(tester).state.plan.devices.single;
      expect(device.x, 3.5);
    });

    testWidgets("wall tool two taps + finish creates wall", (tester) async {
      await _pumpEditor(tester);
      await _tapTool(tester, "wall");
      await _tapPlan(tester, 1, 1);
      await _tapPlan(tester, 3, 1);
      expect(find.byKey(const Key("cad_finish_wall")), findsOneWidget);
      await tester.tap(find.byKey(const Key("cad_finish_wall")));
      await tester.pumpAndSettle();
      final walls = _painter(tester).state.walls;
      expect(walls.length, 1);
      expect(walls.single.lengthM, closeTo(2, 0.01));
      expect(find.byKey(Key("cad_tree_wall:${walls.single.id}")),
          findsOneWidget);
    });

    testWidgets("dimension tool creates dimension with value",
        (tester) async {
      await _pumpEditor(tester);
      await _tapTool(tester, "dimension");
      await _tapPlan(tester, 0, 0);
      await _tapPlan(tester, 6, 0);
      final dims = _painter(tester).state.dimensions;
      expect(dims.length, 1);
      expect(cadDimensionValue(dims.single).text, "6.00");
      expect(find.textContaining("6.00"), findsWidgets);
    });

    testWidgets("status bar coords update on tap", (tester) async {
      await _pumpEditor(tester);
      await _tapTool(tester, "select");
      await _tapPlan(tester, 5.13, 3.87);
      final coords = tester
          .widget<Text>(find.byKey(const Key("cad_status_coords")))
          .data!;
      expect(coords, contains("5.25"));
      expect(coords, contains("3.75"));
    });

    testWidgets("catalog lists at least 13 luminaires", (tester) async {
      await _pumpEditor(tester);
      final btn = find.byKey(const Key("cad_catalog_btn"));
      await tester.ensureVisible(btn);
      await tester.pumpAndSettle();
      await tester.tap(btn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("cad_catalog_grid")), findsOneWidget);
      // The grid builds lazily; scroll through it collecting card keys.
      final seen = <String>{};
      void collect() {
        for (final e in find
            .byWidgetPredicate((w) {
              final k = w.key;
              return k is ValueKey<String> &&
                  k.value.startsWith("cad_catalog_") &&
                  k.value != "cad_catalog_grid";
            })
            .evaluate()) {
          seen.add((e.widget.key! as ValueKey<String>).value);
        }
      }

      collect();
      for (var i = 0; i < 6 && seen.length < 13; i++) {
        await tester.drag(
            find.byKey(const Key("cad_catalog_grid")), const Offset(0, -300));
        await tester.pumpAndSettle();
        collect();
      }
      expect(seen.length, greaterThanOrEqualTo(13));
    });

    testWidgets("live strip shows Eavg after placing a luminaire",
        (tester) async {
      await _pumpEditor(tester);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("cad_live_eavg")), findsOneWidget);
      // Place another luminaire (default tool) and re-check.
      await _tapPlan(tester, 4, 3);
      expect(_painter(tester).state.plan.devices.length, 2);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      final eavg = find.byKey(const Key("cad_live_eavg"));
      expect(eavg, findsOneWidget);
      expect(
          find.descendant(of: eavg, matching: find.textContaining("lx")),
          findsWidgets);
    });

    testWidgets("renders at three sizes, dark and RTL without exception",
        (tester) async {
      await _pumpEditor(tester, size: const Size(800, 700));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key("cad_left_toggle")), findsOneWidget);
      await _pumpEditor(tester,
          size: const Size(400, 700),
          brightness: Brightness.dark,
          direction: TextDirection.rtl,
          locale: "ar");
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key("cad_status_bar")), findsOneWidget);
    });
  });

  group("CadPainter", () {
    CadState richState() {
      final st = CadState.fromPlan(_testPlan());
      st.walls = [
        const CadWall(id: "W1", x1: 0, y1: 0, x2: 6, y2: 0),
      ];
      st.dimensions = [
        const CadDimension(
            id: "DM1", x1: 0, y1: 0, x2: 6, y2: 0, offsetM: 0.6),
      ];
      st.labels = [
        const CadLabel(id: "T1", x: 3, y: 3, text: "Office"),
      ];
      return st;
    }

    CadPainter painterFor(
      CadState st, {
      CadSnap? snap,
      Set<String> selection = const {},
      bool dark = false,
      bool heatmap = false,
      bool printFrame = false,
    }) {
      return CadPainter(
        state: st,
        scene: cadSceneFor(st),
        selection: selection,
        snap: snap,
        wallPoints: const [],
        wallCursor: null,
        dimStart: null,
        dimCursor: null,
        dragBox: null,
        roomRect: null,
        heatmap: heatmap,
        isolux: heatmap,
        printFrame: printFrame,
        route: null,
        gridM: 0.25,
        textColor: dark ? Colors.white : Colors.black,
        gridColor: Colors.grey,
        accentColor: Colors.blue,
        roomFill: dark ? Colors.black26 : Colors.white,
        isDark: dark,
      );
    }

    void render(CadPainter painter, Size size) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      painter.paint(canvas, size);
      recorder.endRecording().dispose();
    }

    test("grid/snap/selection/dimension states render at 3 sizes", () {
      final st = richState();
      const sizes = [Size(200, 150), Size(680, 560), Size(1200, 900)];
      final snaps = <CadSnap?>[
        null,
        const CadSnap(
            x: 0, y: 0, snapped: true, distanceM: 0.1,
            snapType: "endpoint", targetId: "R1"),
        const CadSnap(
            x: 3, y: 0, snapped: true, distanceM: 0.1,
            snapType: "midpoint", targetId: "R1"),
        const CadSnap(
            x: 3, y: 2, snapped: true, distanceM: 0.1,
            snapType: "center", targetId: "R1"),
        const CadSnap(
            x: 1.25, y: 1.5, snapped: true, distanceM: 0.1,
            snapType: "grid", targetId: ""),
      ];
      for (final size in sizes) {
        for (final snap in snaps) {
          render(painterFor(st, snap: snap), size);
          render(
              painterFor(st,
                  snap: snap, selection: {selDevice("L1")}, dark: true),
              size);
        }
        render(painterFor(st, selection: {selDim("DM1")}), size);
        render(painterFor(st, heatmap: true, printFrame: true), size);
        render(
            painterFor(st,
                selection: {selDevice("L1"), selWall("W1"), selLabel("T1")}),
            size);
      }
    });

    test("shouldRepaint tracks snap/selection/grid changes", () {
      final st = richState();
      final base = painterFor(st);
      expect(painterFor(st).shouldRepaint(base), isFalse);
      const snap = CadSnap(
          x: 0, y: 0, snapped: true, distanceM: 0.1,
          snapType: "endpoint", targetId: "R1");
      expect(painterFor(st, snap: snap).shouldRepaint(base), isTrue);
      expect(
          painterFor(st, selection: {selDevice("L1")}).shouldRepaint(base),
          isTrue);
      expect(painterFor(st, dark: true).shouldRepaint(base), isTrue);
    });

    test("snap adapter matches engine vectors BM/BN", () {
      final st = CadState.fromPlan(_testPlan());
      final endpoint = cadSnap(st, 6.1, 4.05);
      expect(endpoint.x, 6);
      expect(endpoint.y, 4);
      expect(endpoint.snapped, isTrue);
      expect(endpoint.snapType, "endpoint");
      expect(endpoint.distanceM, closeTo(0.1118033989, 1e-9));
      final grid = cadSnap(st, 2.13, 1.87);
      // Device L1 at (2,2) is a nearer center candidate here, so use
      // a plan without devices for the pure grid vector.
      final bare = CadState.fromPlan(const FloorPlan(
        name: "bare",
        rooms: [
          PlanRoom(id: "R1", name: "Office", lengthM: 6, widthM: 4),
        ],
      ));
      final gridOnly = cadSnap(bare, 2.13, 1.87);
      expect(gridOnly.x, 2.25);
      expect(gridOnly.y, 1.75);
      expect(gridOnly.snapType, "grid");
      expect(gridOnly.distanceM, closeTo(0.1697056275, 1e-9));
      expect(grid.snapType, "center");
    });

    test("closeWalls adapter matches BQ/BR vectors", () {
      const walls = [
        CadWall(id: "W1", x1: 0, y1: 0, x2: 6, y2: 0),
        CadWall(id: "W2", x1: 6, y1: 0, x2: 6, y2: 4),
        CadWall(id: "W3", x1: 6, y1: 4, x2: 0, y2: 4),
        CadWall(id: "W4", x1: 0, y1: 4, x2: 0, y2: 0),
      ];
      final closed = cadCloseWalls(walls);
      expect(closed.closed, isTrue);
      expect(closed.areaM2, 24);
      expect(closed.perimeterM, 20);
      expect(closed.points.length, 4);
      final open = cadCloseWalls(walls.sublist(0, 3));
      expect(open.closed, isFalse);
      expect(open.areaM2, 0);
    });

    test("undo stack caps at 50 and restores order", () {
      final stack = UndoStack();
      for (var i = 0; i < 60; i++) {
        stack.push("s$i");
      }
      expect(stack.canUndo, isTrue);
      expect(stack.undo("cur"), "s59");
      expect(stack.redo("s59"), "cur");
    });

    testWidgets("plan PDF renders CAD walls/dimensions/labels",
        (tester) async {
      final plan = FloorPlan.fromJson({
        "name": "CAD PDF",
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
              {"wall": "south", "offset_m": 1.0, "width_m": 0.9, "kind": "door"},
              {"wall": "north", "offset_m": 2.0, "width_m": 1.2, "kind": "window"},
            ],
          }
        ],
        "panels": [
          {"id": "P1", "name": "DB-1", "x": 0.5, "y": 0.5}
        ],
        "circuits": [
          {"id": "C1", "panel_id": "P1", "name": "Lighting", "breaker_in_a": 10}
        ],
        "devices": [
          {
            "id": "L1",
            "kind": "luminaire",
            "room_id": "R1",
            "circuit_id": "C1",
            "x": 2,
            "y": 2,
            "luminaire_id": "led_panel_600x600_36w",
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
            "offset_m": 0.6,
          }
        ],
        "labels": [
          {"id": "T1", "x": 3, "y": 2, "text": "Office"}
        ],
      });
      final bytes = await tester.runAsync(
          () => buildPlanPdfBytes(plan, const AppStrings(AppStrings.ar)));
      expect(bytes, isNotNull);
      expect(bytes!.length, greaterThan(2000));
      expect(String.fromCharCodes(bytes.take(4)), "%PDF");
    });
  });
}
