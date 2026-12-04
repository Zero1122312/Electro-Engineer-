// Regression tests for the CAD canvas zoom bug (workspace
// disappearing on pinch zoom). Mohamed's phone report 2026-12-04:
// «لما بتكبر الرسم أو تصغره الورك سبيس بتختفي».
import "package:material_ui/material_ui.dart";
import "package:flutter/gestures.dart" show PointerScrollEvent;
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";

import "package:electro_engineer/core/calc/drawing.dart";
import "package:electro_engineer/core/drawing/plan_repository.dart";
import "package:electro_engineer/core/l10n/app_strings.dart";
import "package:electro_engineer/features/drawing/cad/cad_canvas.dart";
import "package:electro_engineer/features/drawing/cad/cad_tools.dart";
import "package:electro_engineer/features/drawing/drawing_editor_screen.dart";

FloorPlan _testPlan() => const FloorPlan(
      name: "Zoom test",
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

Future<void> _pumpEditor(WidgetTester tester,
    {Size size = const Size(1400, 900)}) async {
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
        localeCodeProvider.overrideWith((ref) => "en"),
      ],
      child: MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: DrawingEditorScreen(stored: stored),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Global rect of the transformed scene content.
Rect _contentRect(WidgetTester tester) {
  final box = tester
      .renderObject<RenderBox>(find.byKey(const Key("cad_canvas_gestures")));
  final paint =
      tester.widget<CustomPaint>(find.byKey(const Key("cad_canvas_paint")));
  final (sw, sh) = (paint.painter! as CadPainter).scene.sceneSize;
  final tl = box.localToGlobal(Offset.zero);
  final br = box.localToGlobal(Offset(sw, sh));
  return Rect.fromPoints(tl, br);
}

/// Global rect of the InteractiveViewer viewport.
Rect _viewportRect(WidgetTester tester) {
  final box = tester.renderObject<RenderBox>(find.byType(InteractiveViewer));
  return box.localToGlobal(Offset.zero) & box.size;
}

double _currentScale(WidgetTester tester) {
  final paint =
      tester.widget<CustomPaint>(find.byKey(const Key("cad_canvas_paint")));
  final (sw, _) = (paint.painter! as CadPainter).scene.sceneSize;
  return _contentRect(tester).width / sw;
}

/// Two-finger pinch around [center]: fingers move from ±[startHalf]
/// to ±[endHalf] horizontally, pumping a frame between steps so any
/// rebuilds land mid-gesture exactly as on a real phone.
Future<void> _pinch(
  WidgetTester tester,
  Offset center,
  double startHalf,
  double endHalf, {
  int steps = 6,
  Offset centerDrift = Offset.zero,
}) async {
  final g1 = await tester.createGesture();
  final g2 = await tester.createGesture();
  await g1.down(center + Offset(-startHalf, 0));
  await tester.pump();
  await g2.down(center + Offset(startHalf, 0));
  await tester.pump();
  for (var i = 1; i <= steps; i++) {
    final half = startHalf + (endHalf - startHalf) * i / steps;
    final c = center + centerDrift * (i / steps);
    await g1.moveTo(c + Offset(-half, 0));
    await g2.moveTo(c + Offset(half, 0));
    await tester.pump();
  }
  await g1.up();
  await g2.up();
  await tester.pump();
}

void _expectWorkspaceVisible(WidgetTester tester, String label) {
  final content = _contentRect(tester);
  final viewport = _viewportRect(tester);
  final overlap = content.intersect(viewport);
  expect(overlap.width, greaterThan(40),
      reason:
          "$label: workspace width visible (content=$content viewport=$viewport)");
  expect(overlap.height, greaterThan(40),
      reason:
          "$label: workspace height visible (content=$content viewport=$viewport)");
}

void main() {
  group("CAD canvas zoom regression", () {
    testWidgets("pinch zoom in keeps workspace visible and scales ~2x",
        (tester) async {
      await _pumpEditor(tester);
      _expectWorkspaceVisible(tester, "before zoom");
      final center = _viewportRect(tester).center;
      await _pinch(tester, center, 60, 120);
      _expectWorkspaceVisible(tester, "after zoom in");
      // The scale recognizer measures its initial span after slop,
      // so the achieved ratio is below the raw finger ratio (2.0).
      expect(_currentScale(tester), inInclusiveRange(1.3, 2.2),
          reason: "pinch 60->120 should substantially zoom in");
    });

    testWidgets("pinch zoom out keeps workspace visible", (tester) async {
      await _pumpEditor(tester);
      final center = _viewportRect(tester).center;
      await _pinch(tester, center, 120, 45);
      _expectWorkspaceVisible(tester, "after zoom out");
      expect(_currentScale(tester), lessThan(0.6));
    });

    testWidgets("pinch with drifting focal keeps workspace visible",
        (tester) async {
      await _pumpEditor(tester);
      final center = _viewportRect(tester).center;
      await _pinch(tester, center, 60, 130, centerDrift: const Offset(50, 30));
      _expectWorkspaceVisible(tester, "after drifting pinch");
    });

    testWidgets("repeated pinch zoom in/out cycles keep workspace visible",
        (tester) async {
      await _pumpEditor(tester);
      final center = _viewportRect(tester).center;
      for (var cycle = 0; cycle < 3; cycle++) {
        await _pinch(tester, center, 50, 140);
        _expectWorkspaceVisible(tester, "cycle $cycle zoom in");
        await _pinch(tester, center, 140, 50);
        _expectWorkspaceVisible(tester, "cycle $cycle zoom out");
      }
    });

    testWidgets("phone size: repeated zoom-in pinches keep workspace visible",
        (tester) async {
      await _pumpEditor(tester, size: const Size(390, 844));
      final viewport = _viewportRect(tester);
      final center = viewport.center;
      for (var i = 0; i < 4; i++) {
        await _pinch(tester, center, 45, 120);
        _expectWorkspaceVisible(tester, "phone zoom-in #$i");
      }
      expect(_currentScale(tester), greaterThan(3.0),
          reason: "four zoom-in pinches should reach a large scale");
    });

    testWidgets("phone size: focal scene point stays put across zoom-ins",
        (tester) async {
      await _pumpEditor(tester, size: const Size(390, 844));
      final center = _viewportRect(tester).center;
      final box = tester.renderObject<RenderBox>(
          find.byKey(const Key("cad_canvas_gestures")));
      final scene0 = box.globalToLocal(center);
      for (var i = 0; i < 3; i++) {
        await _pinch(tester, center, 45, 120);
      }
      final boxAfter = tester.renderObject<RenderBox>(
          find.byKey(const Key("cad_canvas_gestures")));
      final sceneAfter = boxAfter.globalToLocal(center);
      expect((sceneAfter - scene0).distance, lessThan(25),
          reason: "focal scene point drifted from $scene0 to $sceneAfter");
      _expectWorkspaceVisible(tester, "phone focal zoom-ins");
    });

    testWidgets("zoom at off-center focal keeps workspace visible",
        (tester) async {
      await _pumpEditor(tester, size: const Size(390, 844));
      final viewport = _viewportRect(tester);
      final focal = viewport.topLeft + const Offset(70, 90);
      await _pinch(tester, focal, 40, 110);
      await _pinch(tester, focal, 40, 110);
      _expectWorkspaceVisible(tester, "off-center zoom");
    });

    testWidgets("extreme pan drag cannot push workspace off screen",
        (tester) async {
      await _pumpEditor(tester, size: const Size(390, 844));
      final viewport = _viewportRect(tester);
      final start = viewport.center;
      // Drag far to the left/up in steps (pan mode on empty canvas).
      final g = await tester.createGesture();
      await g.down(start);
      await tester.pump();
      for (var i = 1; i <= 8; i++) {
        await g.moveTo(start + Offset(-160.0 * i, -90.0 * i));
        await tester.pump();
      }
      await g.up();
      await tester.pump();
      _expectWorkspaceVisible(tester, "after extreme pan");
    });

    testWidgets("repeated zoom-out stops at the minimum scale", (tester) async {
      await _pumpEditor(tester, size: const Size(390, 844));
      final viewport = _viewportRect(tester);
      final center = viewport.center;
      for (var i = 0; i < 6; i++) {
        await _pinch(tester, center, 140, 40);
      }
      final paint =
          tester.widget<CustomPaint>(find.byKey(const Key("cad_canvas_paint")));
      final scene = (paint.painter! as CadPainter).scene;
      final minScale = cadMinScaleFor(scene, viewport.size);
      expect(_currentScale(tester), greaterThanOrEqualTo(minScale - 0.01),
          reason: "zoom-out must clamp at $minScale, not shrink to nothing");
      _expectWorkspaceVisible(tester, "after repeated zoom-out");
      final content = _contentRect(tester);
      expect(content.width, greaterThan(150),
          reason: "workspace should still be a usable size, got $content");
    });

    testWidgets("pinch starting outside the content still zooms",
        (tester) async {
      await _pumpEditor(tester, size: const Size(390, 844));
      final viewport = _viewportRect(tester);
      // Zoom out first so the workspace shrinks to part of the screen.
      await _pinch(tester, viewport.center, 130, 45);
      _expectWorkspaceVisible(tester, "after zoom out");
      final scaleOut = _currentScale(tester);
      // Pinch in a corner far from the shrunken workspace.
      // Bottom-left area: away from the content (centered) and from
      // editor chrome (panel toggles sit at the top corners).
      final corner = viewport.bottomLeft + const Offset(70, -70);
      await _pinch(tester, corner, 25, 55);
      expect(_currentScale(tester), greaterThan(scaleOut * 1.3),
          reason: "pinch outside content should still zoom");
      _expectWorkspaceVisible(tester, "after outside-content pinch");
    });

    testWidgets("mouse wheel zooms around the pointer", (tester) async {
      await _pumpEditor(tester);
      final center = _viewportRect(tester).center;
      final before = _currentScale(tester);
      await tester.sendEventToBinding(PointerScrollEvent(
        position: center,
        scrollDelta: const Offset(0, -240),
      ));
      await tester.pump();
      expect(_currentScale(tester), greaterThan(before * 1.2),
          reason: "wheel up should zoom in");
      _expectWorkspaceVisible(tester, "after wheel zoom");
    });

    testWidgets("objects remain hit-testable after zooming", (tester) async {
      await _pumpEditor(tester, size: const Size(390, 844));
      // Zoom in around luminaire L1 (plan 2,2) so it stays on screen.
      Offset l1Screen() {
        final box = tester.renderObject<RenderBox>(
            find.byKey(const Key("cad_canvas_gestures")));
        final paint = tester
            .widget<CustomPaint>(find.byKey(const Key("cad_canvas_paint")));
        final scene = (paint.painter! as CadPainter).scene;
        final (sx, sy) = scene.toSceneXY(2, 2);
        return box.localToGlobal(Offset(sx, sy));
      }

      await _pinch(tester, l1Screen(), 40, 110);
      await _pinch(tester, l1Screen(), 40, 110);
      final screenPt = l1Screen();
      // Select tool is not the default; switch first.
      final selectTool = find.byKey(const Key("cad_tool_select"));
      await tester.ensureVisible(selectTool);
      await tester.pumpAndSettle();
      await tester.tap(selectTool);
      await tester.pumpAndSettle();
      await tester.tapAt(screenPt);
      await tester.pumpAndSettle();
      final painterAfter = tester
          .widget<CustomPaint>(find.byKey(const Key("cad_canvas_paint")))
          .painter! as CadPainter;
      expect(painterAfter.selection, contains("device:L1"),
          reason: "tapping L1 after zoom should select it");
    });
    testWidgets("single-finger drag moves a selected device 1:1",
        (tester) async {
      await _pumpEditor(tester);
      // Select tool, then drag L1 (plan 2,2) by +60 scene px in x
      // (identity transform: 60 viewport px = 1 m).
      final selectTool = find.byKey(const Key("cad_tool_select"));
      await tester.ensureVisible(selectTool);
      await tester.pumpAndSettle();
      await tester.tap(selectTool);
      await tester.pumpAndSettle();
      final box = tester.renderObject<RenderBox>(
          find.byKey(const Key("cad_canvas_gestures")));
      final paint =
          tester.widget<CustomPaint>(find.byKey(const Key("cad_canvas_paint")));
      final scene = (paint.painter! as CadPainter).scene;
      final (sx, sy) = scene.toSceneXY(2, 2);
      final start = box.localToGlobal(Offset(sx, sy));
      double deviceX() {
        final painter = tester
            .widget<CustomPaint>(find.byKey(const Key("cad_canvas_paint")))
            .painter! as CadPainter;
        return painter.state.plan.devices.single.x;
      }

      final g = await tester.createGesture();
      await g.down(start);
      await tester.pump();
      // Move past the recognizer slop, record, then move a known
      // extra 60 px (= 1 m at scale 1) and check 1:1 tracking.
      // 60 px first: past recognizer slop and the 0.3 m snap
      // stickiness around the device's own center.
      for (var i = 1; i <= 6; i++) {
        await g.moveTo(start + Offset(10.0 * i, 0));
        await tester.pump();
      }
      final midX = deviceX();
      expect(midX, greaterThan(2.0), reason: "drag should have started");
      for (var i = 7; i <= 12; i++) {
        await g.moveTo(start + Offset(10.0 * i, 0));
        await tester.pump();
      }
      await g.up();
      await tester.pumpAndSettle();
      expect(deviceX() - midX, closeTo(1.0, 0.3),
          reason: "device should track the finger 1:1 after slop");
    });

    testWidgets("pan drag moves workspace 1:1 with the finger", (tester) async {
      await _pumpEditor(tester, size: const Size(390, 844));
      final viewport = _viewportRect(tester);
      final before = _contentRect(tester);
      // Default tool is a placement tool: dragging empty canvas pans.
      final start = viewport.center;
      final g = await tester.createGesture();
      await g.down(start);
      await tester.pump();
      // Past the recognizer slop first, then measure a known delta.
      for (var i = 1; i <= 3; i++) {
        await g.moveTo(start + Offset(-10.0 * i, 6.0 * i));
        await tester.pump();
      }
      final mid = _contentRect(tester);
      expect(mid.left, lessThan(before.left),
          reason: "pan should have started");
      for (var i = 4; i <= 9; i++) {
        await g.moveTo(start + Offset(-10.0 * i, 6.0 * i));
        await tester.pump();
      }
      await g.up();
      await tester.pump();
      final after = _contentRect(tester);
      expect(after.left - mid.left, closeTo(-60, 8),
          reason: "pan should track the finger 1:1 in x after slop");
      expect(after.top - mid.top, closeTo(36, 8),
          reason: "pan should track the finger 1:1 in y after slop");
    });
  });

  group("cad transform helpers", () {
    final scene = cadSceneFor(CadState.fromPlan(_testPlan()));

    test("cadClampMatrix keeps workspace overlapping the viewport", () {
      const viewport = Size(390, 500);
      final far = Matrix4.identity()
        ..translateByDouble(-5000, -5000, 0, 1)
        ..scaleByDouble(2, 2, 1, 1);
      final clamped = cadClampMatrix(far, scene, viewport);
      final (sw, sh) = scene.sceneSize;
      final k = cadScaleOf(clamped);
      final t = clamped.getTranslation();
      final content = Rect.fromLTWH(t.x, t.y, sw * k, sh * k);
      final overlap = content.intersect(Offset.zero & viewport);
      expect(overlap.width, greaterThanOrEqualTo(72));
      expect(overlap.height, greaterThanOrEqualTo(72));
    });

    test("cadClampMatrix centers workspace smaller than the window", () {
      const viewport = Size(1400, 900);
      final m = Matrix4.identity()
        ..translateByDouble(-500, -500, 0, 1)
        ..scaleByDouble(0.1, 0.1, 1, 1);
      final clamped = cadClampMatrix(m, scene, viewport);
      final (sw, sh) = scene.sceneSize;
      final t = clamped.getTranslation();
      // Content 68x56 px: clamped so it is fully inside the viewport
      // (left/top at the minVisible edge since it is smaller than 72).
      final content = Rect.fromLTWH(t.x, t.y, sw * 0.1, sh * 0.1);
      expect(content.left, greaterThanOrEqualTo(0));
      expect(content.top, greaterThanOrEqualTo(0));
      expect(content.right, lessThanOrEqualTo(1400));
      expect(content.bottom, lessThanOrEqualTo(900));
    });

    test("cadMinScaleFor allows fitting large plans", () {
      const bigScene = CadScene((0, 0, 40, 30)); // 2480x1880 scene px
      final minScale = cadMinScaleFor(bigScene, const Size(390, 500));
      expect(minScale, lessThan(0.3));
      expect(minScale, greaterThanOrEqualTo(0.05));
    });

    test("cadZoomFit centers the scene in the viewport", () {
      final controller = TransformationController();
      const viewport = Size(390, 500);
      cadZoomFit(controller, scene, viewport);
      final (sw, sh) = scene.sceneSize;
      final k = cadScaleOf(controller.value);
      final t = controller.value.getTranslation();
      expect(t.x + sw * k / 2, closeTo(viewport.width / 2, 1));
      expect(t.y + sh * k / 2, closeTo(viewport.height / 2, 1));
      controller.dispose();
    });
  });
}
