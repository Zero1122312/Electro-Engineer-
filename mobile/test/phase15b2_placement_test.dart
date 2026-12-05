// Phase 15B2 placement tests: wall/flush snap, ghost collision
// tint severity, cable-tray run placement, inspector collision
// list + load display, catalog kitchen/bathroom/points chips,
// SVG/PDF footprints and the false-colour furniture toggle.
import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";

import "package:electro_engineer/core/calc/drawing.dart";
import "package:electro_engineer/core/calc/models3d.dart";
import "package:electro_engineer/core/drawing/plan_repository.dart";
import "package:electro_engineer/core/l10n/app_strings.dart";
import "package:electro_engineer/core/lighting/lighting_design.dart";
import "package:electro_engineer/core/lighting/luminaire_seed.dart";
import "package:electro_engineer/features/drawing/cad/cad_canvas.dart";
import "package:electro_engineer/features/drawing/cad/cad_tools.dart";
import "package:electro_engineer/features/drawing/cad/model_catalog.dart";
import "package:electro_engineer/features/drawing/drawing_editor_screen.dart";
import "package:electro_engineer/features/drawing/drawing_pdf.dart";
import "package:electro_engineer/features/lighting/widgets/room3d_view.dart";

const _en = AppStrings(AppStrings.en);

FloorPlan _plan({List<PlacedObject> placed = const []}) => FloorPlan(
      name: "15B2 placement",
      rooms: const [
        PlanRoom(
          id: "R1",
          name: "Room",
          lengthM: 6,
          widthM: 4,
          ceilingHeightM: 3.0,
          useType: "office",
          targetLux: 500,
          u0Target: 0.6,
        ),
      ],
      panels: const [PlanPanel(id: "P1", name: "DB-1", x: 0.5, y: 0.5)],
      circuits: const [
        PlanCircuit(id: "C1", panelId: "P1", name: "Power", breakerInA: 16),
      ],
      placedObjects: placed,
    );

Future<void> _pumpEditor(WidgetTester tester, FloorPlan plan) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final repo = InMemoryPlanRepository();
  final stored =
      StoredPlan(id: "t15b2", plan: plan, updatedAt: DateTime(2026, 12, 5));
  await repo.saveAll([stored]);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        planRepositoryProvider.overrideWithValue(repo),
        localeCodeProvider.overrideWith((ref) => "en"),
      ],
      child: MaterialApp(
        theme: ThemeData(brightness: Brightness.light),
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: DrawingEditorScreen(stored: stored),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

CadPainter _painter(WidgetTester tester) {
  final paint =
      tester.widget<CustomPaint>(find.byKey(const Key("cad_canvas_paint")));
  return paint.painter! as CadPainter;
}

Offset _planPoint(WidgetTester tester, double x, double y) {
  final topLeft =
      tester.getTopLeft(find.byKey(const Key("cad_canvas_gestures")));
  final sceneX = CadScene.origin + (x + 2) * CadScene.scale;
  final sceneY = CadScene.origin + (6 - y) * CadScene.scale;
  return topLeft + Offset(sceneX, sceneY);
}

Future<void> _tapPlan(WidgetTester tester, double x, double y) async {
  await tester.tapAt(_planPoint(tester, x, y));
  await tester.pumpAndSettle();
}

Future<void> _selectTool(WidgetTester tester) async {
  final btn = find.byKey(const Key("cad_tool_select"));
  await tester.ensureVisible(btn);
  await tester.pumpAndSettle();
  await tester.tap(btn);
  await tester.pumpAndSettle();
}

Future<void> _openCatalog(WidgetTester tester) async {
  final btn = find.byKey(const Key("cad_model_catalog_btn"));
  await tester.ensureVisible(btn);
  await tester.pumpAndSettle();
  await tester.tap(btn);
  await tester.pumpAndSettle();
  expect(find.byKey(const Key("cad_model_grid")), findsOneWidget);
}

Future<void> _tapModelTile(WidgetTester tester, String id) async {
  final tile = find.byKey(Key("cad_model_$id"));
  await tester.scrollUntilVisible(
    tile,
    120,
    scrollable: find.descendant(
      of: find.byKey(const Key("cad_model_grid")),
      matching: find.byType(Scrollable),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

void main() {
  group("Placement snap (plan §5.3)", () {
    test("wall cabinet snaps back face to the south wall", () {
      final def = model3dDefById("kitchen_wall_cabinet")!;
      final r = snapModelPlacement(_plan(), def, (3, 0.3), 0);
      expect(r.wallSnapped, isTrue);
      expect(r.center.$1, closeTo(3, 1e-9));
      expect(r.center.$2, closeTo(0.175, 1e-9));
      expect(r.rotationDeg, closeTo(0, 1e-9));
    });

    test("AC near the east wall auto-rotates to face into the room", () {
      final def = model3dDefById("ac_indoor")!;
      final r = snapModelPlacement(_plan(), def, (5.8, 2), 0);
      expect(r.wallSnapped, isTrue);
      expect(r.center.$1, closeTo(5.89, 1e-9));
      expect(r.rotationDeg, closeTo(90, 1e-9));
    });

    test("water heater snaps by its radius", () {
      final def = model3dDefById("water_heater")!;
      final r = snapModelPlacement(_plan(), def, (3, 0.35), 0);
      expect(r.wallSnapped, isTrue);
      expect(r.center.$2, closeTo(0.22, 1e-9));
    });

    test("wall model far from every wall does not snap", () {
      final def = model3dDefById("kitchen_wall_cabinet")!;
      final r = snapModelPlacement(_plan(), def, (3, 2), 0);
      expect(r.wallSnapped, isFalse);
      expect(r.center, (3.0, 2.0));
    });

    test("floor model edge within 0.10 m flush-snaps", () {
      final def = model3dDefById("desk")!;
      final r = snapModelPlacement(_plan(), def, (3, 0.35), 0);
      expect(r.flushSnapped, isTrue);
      expect(r.center.$2, closeTo(0.3, 1e-9));
      expect(r.rotationDeg, 0);
    });

    test("floor model edge at 0.12 m does not flush-snap", () {
      final def = model3dDefById("desk")!;
      final r = snapModelPlacement(_plan(), def, (3, 0.42), 0);
      expect(r.flushSnapped, isFalse);
    });

    test("rotated floor model with a parallel edge flush-snaps", () {
      final def = model3dDefById("desk")!;
      final r = snapModelPlacement(_plan(), def, (0.35, 2), 90);
      expect(r.flushSnapped, isTrue);
      expect(r.center.$1, closeTo(0.3, 1e-9));
      expect(r.rotationDeg, 90);
    });

    test("non-parallel edge does not flush-snap", () {
      final def = model3dDefById("desk")!;
      final r = snapModelPlacement(_plan(), def, (3, 0.6), 45);
      expect(r.flushSnapped, isFalse);
    });

    test("run models pass through unchanged", () {
      final def = model3dDefById("cable_tray")!;
      final r = snapModelPlacement(_plan(), def, (3, 0.3), 0);
      expect(r.wallSnapped, isFalse);
      expect(r.flushSnapped, isFalse);
      expect(r.center, (3.0, 0.3));
    });
  });

  group("Ghost collision severity", () {
    final plan = _plan(placed: const [
      PlacedObject(id: "OBJ1", modelId: "desk", x: 3, y: 2),
    ]);

    test("overlapping ghost is hard", () {
      expect(
          ghostCollisionSeverity(
              plan,
              const PlacedObject(
                  id: "__ghost", modelId: "desk", x: 3, y: 2)),
          2);
    });

    test("outside-room ghost is a warning", () {
      expect(
          ghostCollisionSeverity(
              plan,
              const PlacedObject(
                  id: "__ghost", modelId: "desk", x: 10, y: 10)),
          1);
    });

    test("wall model off the wall is a warning", () {
      expect(
          ghostCollisionSeverity(
              plan,
              const PlacedObject(
                  id: "__ghost",
                  modelId: "kitchen_wall_cabinet",
                  x: 3,
                  y: 2,
                  mountHeightM: 1.5)),
          1);
    });

    test("clean ghost inside the room is green", () {
      expect(
          ghostCollisionSeverity(
              plan,
              const PlacedObject(
                  id: "__ghost", modelId: "desk", x: 3, y: 1)),
          0);
    });
  });

  group("Tray run placement", () {
    testWidgets("tap-tap-finish places a cable tray run", (tester) async {
      await _pumpEditor(tester, _plan());
      await _openCatalog(tester);
      await tester.tap(find.byKey(const Key("cad_model_chip_equipment")));
      await tester.pumpAndSettle();
      await _tapModelTile(tester, "cable_tray");
      expect(find.textContaining("tray points"), findsWidgets);

      await _tapPlan(tester, 1, 3.5);
      expect(find.byKey(const Key("cad_finish_tray")), findsOneWidget);
      expect(_painter(tester).state.plan.placedObjects, isEmpty);

      await _tapPlan(tester, 3, 3.5);
      await _tapPlan(tester, 3, 2);
      expect(find.byKey(const Key("cad_tray_length_chip")), findsOneWidget);
      expect(find.textContaining("3.50 m"), findsWidgets);

      await tester.tap(find.byKey(const Key("cad_finish_tray")));
      await tester.pumpAndSettle();
      final objs = _painter(tester).state.plan.placedObjects;
      expect(objs, hasLength(1));
      expect(objs.single.modelId, "cable_tray");
      expect(objs.single.points, hasLength(3));
      expect(objs.single.mountHeightM, 2.6);
      expect(_painter(tester).selection, contains(selObject(objs.single.id)));
      expect(find.byKey(const Key("cad_finish_tray")), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets("cancel clears tray points without placing", (tester) async {
      await _pumpEditor(tester, _plan());
      await _openCatalog(tester);
      await tester.tap(find.byKey(const Key("cad_model_chip_equipment")));
      await tester.pumpAndSettle();
      await _tapModelTile(tester, "cable_tray");
      await _tapPlan(tester, 1, 3.5);
      await _tapPlan(tester, 3, 3.5);
      await tester.tap(find.byKey(const Key("cad_cancel_tray")));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("cad_finish_tray")), findsNothing);
      expect(_painter(tester).state.plan.placedObjects, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets("wall cabinet tap near a wall snaps flush", (tester) async {
      await _pumpEditor(tester, _plan());
      await _openCatalog(tester);
      await tester.tap(find.byKey(const Key("cad_model_chip_kitchen")));
      await tester.pumpAndSettle();
      await _tapModelTile(tester, "kitchen_wall_cabinet");
      await _tapPlan(tester, 3, 0.3);
      final obj = _painter(tester).state.plan.placedObjects.single;
      expect(obj.modelId, "kitchen_wall_cabinet");
      expect(obj.y, closeTo(0.175, 0.03));
      expect(obj.mountHeightM, 1.5);
      expect(tester.takeException(), isNull);
    });
  });

  group("Inspector collisions and loads", () {
    testWidgets("overlapping desks show findings; tap selects the other",
        (tester) async {
      await _pumpEditor(
          tester,
          _plan(placed: const [
            PlacedObject(id: "OBJ1", modelId: "desk", x: 3, y: 2),
            PlacedObject(id: "OBJ2", modelId: "desk", x: 3, y: 2),
          ]));
      expect(find.byKey(const Key("cad_collision_status")), findsOneWidget);
      await _selectTool(tester);
      await _tapPlan(tester, 3, 2);
      expect(
          find.byKey(const Key("cad_insp_collision_badge")), findsOneWidget);
      final tile = find.byKey(const Key("cad_insp_collision_0"));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      expect(tile, findsOneWidget);
      final before = _painter(tester).selection.single;
      await tester.tap(tile);
      await tester.pumpAndSettle();
      final after = _painter(tester).selection.single;
      expect(after, isNot(before));
      expect({selObject("OBJ1"), selObject("OBJ2")}, contains(after));
      expect(tester.takeException(), isNull);
    });

    testWidgets("fridge shows load, BOQ code and circuit link",
        (tester) async {
      await _pumpEditor(
          tester,
          _plan(placed: const [
            PlacedObject(id: "OBJ1", modelId: "fridge", x: 1, y: 1),
          ]));
      await _selectTool(tester);
      await _tapPlan(tester, 1, 1);
      expect(find.text("150 W"), findsOneWidget);
      expect(find.text("ELEC-APP-FRIDGE"), findsOneWidget);
      expect(find.byKey(const Key("cad_insp_model_circuit_link")),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets("tray inspector shows run length, not X/Y fields",
        (tester) async {
      await _pumpEditor(
          tester,
          _plan(placed: const [
            PlacedObject(
              id: "OBJ1",
              modelId: "cable_tray",
              mountHeightM: 2.6,
              points: [(1, 3), (4, 3)],
            ),
          ]));
      await _selectTool(tester);
      await _tapPlan(tester, 2.5, 3);
      expect(find.text("3.00 m"), findsWidgets);
      expect(find.byKey(const Key("cad_insp_x")), findsNothing);
      expect(find.byKey(const Key("cad_insp_mount")), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group("Catalog categories", () {
    testWidgets("kitchen, bathroom and points chips work", (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      String? pickedPoint;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  key: const Key("open_models"),
                  onPressed: () => showModelCatalogSheet(
                    context,
                    strings: _en,
                    onPick: (_) {},
                    onPickPoint: (kind) => pickedPoint = kind,
                  ),
                  child: const Text("Open"),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key("open_models")));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key("cad_model_chip_kitchen")));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("cad_model_fridge")), findsOneWidget);
      expect(find.byKey(const Key("cad_model_desk")), findsNothing);

      await tester.tap(find.byKey(const Key("cad_model_chip_bathroom")));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key("cad_model_wc")),
        120,
        scrollable: find.descendant(
          of: find.byKey(const Key("cad_model_grid")),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.byKey(const Key("cad_model_wc")), findsOneWidget);

      await tester.tap(find.byKey(const Key("cad_model_chip_points")));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("cad_point_list")), findsOneWidget);
      expect(find.byKey(const Key("cad_point_luminaire")), findsOneWidget);
      await tester.tap(find.byKey(const Key("cad_point_socket")));
      await tester.pumpAndSettle();
      expect(pickedPoint, "socket");
      expect(tester.takeException(), isNull);
    });
  });

  group("SVG and PDF footprints", () {
    test("SVG tray label sits on the run with its BOQ code", () {
      final svg = planToSvg(_plan(placed: const [
        PlacedObject(
          id: "OBJ1",
          modelId: "cable_tray",
          mountHeightM: 2.6,
          points: [(1, 1), (4, 1), (4, 3)],
        ),
      ]));
      expect(svg, contains("TRAY-300"));
      final match =
          RegExp(r'<text x="(\d+)"[^>]*>[^<]*TRAY-300').firstMatch(svg);
      expect(match, isNotNull);
      expect(int.parse(match!.group(1)!), greaterThan(100));
    });

    testWidgets("PDF bytes differ with furniture on/off", (tester) async {
      final plan = _plan(placed: const [
        PlacedObject(id: "OBJ1", modelId: "fridge", x: 1, y: 1),
      ]);
      final on = await tester
          .runAsync(() => buildPlanPdfBytes(plan, _en, showFurniture: true));
      final off = await tester
          .runAsync(() => buildPlanPdfBytes(plan, _en, showFurniture: false));
      expect(on, isNotNull);
      expect(off, isNotNull);
      expect(String.fromCharCodes(on!.take(4)), "%PDF");
      expect(on.length, isNot(off!.length));
    });
  });

  group("False-colour furniture toggle", () {
    testWidgets("toggle appears with placed objects and flips the painter",
        (tester) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final panel = seedLuminaireById["led_panel_600x600_36w"]!;
      final outcome = calculatePointGrid(
        lengthM: 6,
        widthM: 4,
        ceilingM: 3.2,
        workplaneM: 0.8,
        luminaire: panel,
        rows: 2,
        cols: 3,
        maintenanceFactor: 0.8,
        reflectanceSet: "70/50/20",
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Material(
                child: Room3DView(
              outcome: outcome,
              luminaire: panel,
              ceilingM: 3.2,
              strings: _en,
              placedObjects: const [
                PlacedObject(id: "OBJ1", modelId: "desk", x: 3, y: 2),
              ],
                )),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final toggle = find.byKey(const Key("room3d_show_furniture"));
      expect(toggle, findsOneWidget);
      Room3DPainter painter() => tester
          .widget<CustomPaint>(find.byKey(const Key("room3d_canvas")))
          .painter! as Room3DPainter;
      expect(painter().showFurniture, isTrue);
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(painter().showFurniture, isFalse);
      expect(tester.takeException(), isNull);
    });
  });
}
