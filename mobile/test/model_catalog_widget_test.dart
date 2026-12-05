// Phase 15B1 widget tests: 3D-library catalog, placement in the
// CAD editor, inspector edits, painter/hit-test integration and the
// realistic 3D object quads.
import "dart:ui" as ui;

import "package:flutter/services.dart" show LogicalKeyboardKey;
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
import "package:electro_engineer/features/lighting/widgets/room3d_view.dart";

const _en = AppStrings(AppStrings.en);

FloorPlan _testPlan({List<PlacedObject> placed = const []}) => FloorPlan(
      name: "15B1 widget",
      rooms: const [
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
      panels: const [PlanPanel(id: "P1", name: "DB-1", x: 0.5, y: 0.5)],
      circuits: const [
        PlanCircuit(id: "C1", panelId: "P1", name: "Lighting", breakerInA: 10),
      ],
      devices: const [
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
      placedObjects: placed,
    );

Future<void> _pumpEditor(WidgetTester tester, {FloorPlan? plan}) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final repo = InMemoryPlanRepository();
  final stored = StoredPlan(
      id: "t15b1", plan: plan ?? _testPlan(), updatedAt: DateTime(2026, 12, 5));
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

Future<void> _openModelCatalog(WidgetTester tester) async {
  final btn = find.byKey(const Key("cad_model_catalog_btn"));
  await tester.ensureVisible(btn);
  await tester.pumpAndSettle();
  await tester.tap(btn);
  await tester.pumpAndSettle();
  expect(find.byKey(const Key("cad_model_grid")), findsOneWidget);
}

void main() {
  group("Model catalog sheet", () {
    testWidgets("lists five models, filters, and returns the pick",
        (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      Model3DDef? picked;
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
                    onPick: (def) => picked = def,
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

      // Phase 15B2 grew the catalog to 25 models; the sheet list is
      // lazy, so scroll each original 15B1 model into view.
      for (final id in [
        "desk",
        "office_chair",
        "bed_double",
        "panel_surface",
        "ac_indoor",
      ]) {
        await tester.scrollUntilVisible(
          find.byKey(Key("cad_model_$id")),
          120,
          scrollable: find.descendant(
            of: find.byKey(const Key("cad_model_grid")),
            matching: find.byType(Scrollable),
          ),
        );
        expect(find.byKey(Key("cad_model_$id")), findsOneWidget, reason: id);
      }
      expect(find.byKey(const Key("cad_model_caveat")), findsOneWidget);
      expect(find.text(model3dCaveatEn), findsOneWidget);

      await tester.tap(find.byKey(const Key("cad_model_chip_equipment")));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("cad_model_desk")), findsNothing);
      expect(find.byKey(const Key("cad_model_panel_surface")), findsOneWidget);
      expect(find.byKey(const Key("cad_model_ac_indoor")), findsOneWidget);

      await tester.tap(find.byKey(const Key("cad_model_chip_all")));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key("cad_model_search")), "bed");
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("cad_model_bed_double")), findsOneWidget);
      expect(find.byKey(const Key("cad_model_desk")), findsNothing);

      await tester.enterText(find.byKey(const Key("cad_model_search")), "");
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key("cad_model_desk")));
      await tester.pumpAndSettle();
      expect(picked?.id, "desk");
      expect(find.byKey(const Key("cad_model_grid")), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group("Editor placement flow", () {
    testWidgets("catalog pick + tap places a desk; undo/redo work",
        (tester) async {
      await _pumpEditor(tester);
      await _openModelCatalog(tester);
      await tester.tap(find.byKey(const Key("cad_model_desk")));
      await tester.pumpAndSettle();
      expect(find.textContaining("R rotates"), findsWidgets);

      await _tapPlan(tester, 3, 2);
      var painter = _painter(tester);
      expect(painter.state.plan.placedObjects, hasLength(1));
      final obj = painter.state.plan.placedObjects.single;
      expect(obj.modelId, "desk");
      expect(obj.x, 3);
      expect(obj.y, 2);
      expect(painter.selection, contains(selObject(obj.id)));
      expect(find.byKey(Key("cad_tree_object:${obj.id}")), findsOneWidget);
      expect(find.byKey(const Key("cad_insp_model_width_m")), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("cad_model_caveat_strip")), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key("cad_undo_btn")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key("cad_undo_btn")));
      await tester.pumpAndSettle();
      expect(_painter(tester).state.plan.placedObjects, isEmpty);
      await tester.ensureVisible(find.byKey(const Key("cad_redo_btn")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key("cad_redo_btn")));
      await tester.pumpAndSettle();
      painter = _painter(tester);
      expect(painter.state.plan.placedObjects, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets("inspector width edit updates area; invalid range rejected",
        (tester) async {
      await _pumpEditor(tester);
      await _openModelCatalog(tester);
      await tester.tap(find.byKey(const Key("cad_model_desk")));
      await tester.pumpAndSettle();
      await _tapPlan(tester, 3, 2);

      final widthField = find.byKey(const Key("cad_insp_model_width_m"));
      await tester.ensureVisible(widthField);
      await tester.pumpAndSettle();
      await tester.enterText(widthField, "1.6");
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      var obj = _painter(tester).state.plan.placedObjects.single;
      expect(obj.params["width_m"], 1.6);
      expect(placedObjectGeometry(obj).footprintAreaM2, closeTo(0.96, 1e-9));
      expect(find.textContaining("0.96"), findsWidgets);

      await tester.enterText(widthField, "3.0");
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining("Outside the allowed range"), findsWidgets);
      obj = _painter(tester).state.plan.placedObjects.single;
      expect(obj.params["width_m"], 1.6);
      await tester.pump(const Duration(seconds: 5));

      final rot90 = find.byKey(const Key("cad_insp_rot_90"));
      await tester.ensureVisible(rot90);
      await tester.pumpAndSettle();
      await tester.tap(rot90);
      await tester.pumpAndSettle();
      obj = _painter(tester).state.plan.placedObjects.single;
      expect(obj.rotationDeg, 90);
      final geo = placedObjectGeometry(obj);
      expect(geo.bboxWM, closeTo(0.6, 1e-9));
      expect(geo.bboxDM, closeTo(1.6, 1e-9));
      expect(tester.takeException(), isNull);
    });

    testWidgets("panel ways change applies preset and clears size overrides",
        (tester) async {
      await _pumpEditor(tester);
      await _openModelCatalog(tester);
      await tester.tap(find.byKey(const Key("cad_model_panel_surface")));
      await tester.pumpAndSettle();
      await _tapPlan(tester, 1, 3.75);
      var obj = _painter(tester).state.plan.placedObjects.single;
      expect(obj.modelId, "panel_surface");
      expect(obj.mountHeightM, 0.8);

      final widthField = find.byKey(const Key("cad_insp_model_width_m"));
      await tester.ensureVisible(widthField);
      await tester.pumpAndSettle();
      await tester.enterText(widthField, "0.7");
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      obj = _painter(tester).state.plan.placedObjects.single;
      expect(obj.params["width_m"], 0.7);

      final waysField = find.byKey(const Key("cad_insp_model_ways"));
      await tester.ensureVisible(waysField);
      await tester.pumpAndSettle();
      await tester.tap(waysField);
      await tester.pumpAndSettle();
      await tester.tap(find.text("12").last);
      await tester.pumpAndSettle();
      obj = _painter(tester).state.plan.placedObjects.single;
      expect(obj.params["ways"], 12);
      expect(obj.params, isNot(contains("width_m")));
      final resolved = resolveModelParams(obj.modelId, obj.params);
      expect(resolved["width_m"], 0.40);
      expect(resolved["height_m"], 0.60);
      expect(tester.takeException(), isNull);
    });

    testWidgets("R rotates the placement ghost before placing", (tester) async {
      await _pumpEditor(tester);
      await _openModelCatalog(tester);
      await tester.tap(find.byKey(const Key("cad_model_desk")));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.pumpAndSettle();
      await _tapPlan(tester, 3, 2);
      final obj = _painter(tester).state.plan.placedObjects.single;
      expect(obj.rotationDeg, 90);
    });
  });

  group("Painter and hit testing", () {
    test("placed footprint hit-tests and respects layer visibility", () {
      final st = CadState.fromPlan(_testPlan(placed: const [
        PlacedObject(id: "OBJ1", modelId: "desk", x: 3, y: 2),
      ]));
      expect(cadHitTest(st, 3, 2), selObject("OBJ1"));
      expect(objectBBox(st, selObject("OBJ1")), isNotNull);
      expect(cadLayerObjectIds(st, "furniture"), contains("OBJ1"));
      st.layers = [
        for (final l in st.layers)
          if (l.id == "furniture") l.copyWith(visible: false) else l
      ];
      expect(cadHitTest(st, 3, 2), isNot(selObject("OBJ1")));
    });

    test("painter renders placed objects, selection and ghost", () {
      final st = CadState.fromPlan(_testPlan(placed: const [
        PlacedObject(id: "OBJ1", modelId: "desk", x: 3, y: 2),
        PlacedObject(
            id: "OBJ2",
            modelId: "ac_indoor",
            x: 3,
            y: 3.8,
            rotationDeg: 180,
            mountHeightM: 2.4),
      ]));
      CadPainter make({PlacedObject? ghost}) => CadPainter(
            state: st,
            scene: cadSceneFor(st),
            selection: {selObject("OBJ1")},
            snap: null,
            wallPoints: const [],
            wallCursor: null,
            dimStart: null,
            dimCursor: null,
            dragBox: null,
            roomRect: null,
            modelGhost: ghost,
            heatmap: false,
            isolux: false,
            printFrame: false,
            route: null,
            gridM: 0.25,
            textColor: Colors.black,
            gridColor: Colors.grey,
            accentColor: Colors.blue,
            roomFill: Colors.white,
            isDark: false,
          );
      void render(CadPainter painter) {
        final recorder = ui.PictureRecorder();
        painter.paint(Canvas(recorder), const Size(900, 700));
        recorder.endRecording().dispose();
      }

      final plain = make();
      render(plain);
      final ghosted = make(
          ghost: const PlacedObject(
              id: "__ghost", modelId: "bed_double", x: 2, y: 2));
      render(ghosted);
      expect(ghosted.shouldRepaint(plain), isTrue);
      final scene = cadSceneFor(st);
      expect(scene.bounds.$3, greaterThanOrEqualTo(8));
    });
  });

  group("Realistic 3D object quads", () {
    test("desk produces culled, sorted, shaded quads", () {
      final quads = buildModelObjectQuads(
        placedObjects: const [
          PlacedObject(id: "OBJ1", modelId: "desk", x: 3, y: 2),
        ],
        floorMeanLux: 500,
        roomLengthM: 6,
        roomWidthM: 4,
        ceilingM: 3.2,
        azimuthDeg: 35,
        elevationDeg: 35,
      );
      expect(quads, isNotEmpty);
      expect(quads.length, lessThan(18)); // backfaces culled
      expect(quads.every((q) => q.kind == "model:desk"), isTrue);
      for (var i = 1; i < quads.length; i++) {
        expect(quads[i - 1].depth, greaterThanOrEqualTo(quads[i].depth));
      }
      final maxZ = quads
          .expand((q) => q.points)
          .map((p) => p.$3)
          .fold<double>(0, (a, b) => a > b ? a : b);
      expect(maxZ, closeTo(0.75, 1e-9));
    });

    test("section cut drops the wall-mounted AC above 1.2 m", () {
      const ac = PlacedObject(
          id: "OBJ2",
          modelId: "ac_indoor",
          x: 3,
          y: 3.8,
          rotationDeg: 180,
          mountHeightM: 2.4);
      final visible = buildModelObjectQuads(
        placedObjects: const [ac],
        floorMeanLux: 500,
        roomLengthM: 6,
        roomWidthM: 4,
        ceilingM: 3.2,
        azimuthDeg: 35,
        elevationDeg: 35,
      );
      expect(visible, isNotEmpty);
      final sectioned = buildModelObjectQuads(
        placedObjects: const [ac],
        floorMeanLux: 500,
        roomLengthM: 6,
        roomWidthM: 4,
        ceilingM: 3.2,
        azimuthDeg: 35,
        elevationDeg: 35,
        section: true,
      );
      expect(sectioned, isEmpty);
    });

    testWidgets("Room3DView shows the caveat with placed objects",
        (tester) async {
      tester.view.physicalSize = const Size(900, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final lum = seedLuminaireById["led_panel_600x600_36w"]!;
      final outcome = calculatePointGrid(
        lengthM: 6,
        widthM: 4,
        ceilingM: 3.2,
        workplaneM: 0.8,
        luminaire: lum,
        rows: 2,
        cols: 3,
        maintenanceFactor: 0.8,
        reflectanceSet: "70/50/20",
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Room3DView(
                outcome: outcome,
                luminaire: lum,
                ceilingM: 3.2,
                workplaneM: 0.8,
                strings: _en,
                initialMode: Room3DMode.realistic,
                showControls: false,
                placedObjects: const [
                  PlacedObject(id: "OBJ1", modelId: "desk", x: 3, y: 2),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("room3d_model_caveat")), findsOneWidget);
      expect(find.text(model3dCaveatEn), findsOneWidget);
      final paint =
          tester.widget<CustomPaint>(find.byKey(const Key("room3d_canvas")));
      final painter = paint.painter! as Room3DPainter;
      expect(painter.placedObjects, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  });
}
