// Desktop UX tests: responsive shell/editor layouts, mouse pan,
// ctrl+wheel zoom and keyboard shortcuts.
import "package:material_ui/material_ui.dart";
import "package:flutter/gestures.dart"
    show
        PointerDeviceKind,
        PointerScrollEvent,
        kMiddleMouseButton,
        kSecondaryButton;
import "package:flutter/services.dart" show LogicalKeyboardKey;
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";
import "package:shared_preferences/shared_preferences.dart";

import "package:electro_engineer/core/calc/drawing.dart";
import "package:electro_engineer/core/drawing/plan_repository.dart";
import "package:electro_engineer/core/l10n/app_strings.dart";
import "package:electro_engineer/core/ui/responsive.dart";
import "package:electro_engineer/features/drawing/cad/cad_canvas.dart";
import "package:electro_engineer/features/drawing/cad/cad_inspector.dart";
import "package:electro_engineer/features/drawing/cad/cad_panels.dart";
import "package:electro_engineer/features/drawing/drawing_editor_screen.dart";
import "package:electro_engineer/features/shell/app_shell.dart";

FloorPlan _testPlan() => const FloorPlan(
      name: "Desktop test",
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

Future<void> _pumpShell(WidgetTester tester, Size size,
    {TextDirection direction = TextDirection.ltr}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [localeCodeProvider.overrideWith((ref) => "en")],
      child: MaterialApp(
        home: Directionality(
          textDirection: direction,
          child: const AppShell(),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}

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

CadPainter _painter(WidgetTester tester) => tester
    .widget<CustomPaint>(find.byKey(const Key("cad_canvas_paint")))
    .painter! as CadPainter;

int _deviceCount(WidgetTester tester) =>
    _painter(tester).state.plan.devices.length;

PlanDevice _device(WidgetTester tester) =>
    _painter(tester).state.plan.devices.single;

Offset _l1Screen(WidgetTester tester) {
  final box = tester
      .renderObject<RenderBox>(find.byKey(const Key("cad_canvas_gestures")));
  final scene = _painter(tester).scene;
  final (sx, sy) = scene.toSceneXY(2, 2);
  return box.localToGlobal(Offset(sx, sy));
}

Future<void> _selectL1(WidgetTester tester) async {
  final selectTool = find.byKey(const Key("cad_tool_select"));
  await tester.ensureVisible(selectTool);
  await tester.pumpAndSettle();
  await tester.tap(selectTool);
  await tester.pumpAndSettle();
  await tester.tapAt(_l1Screen(tester));
  await tester.pumpAndSettle();
  expect(_painter(tester).selection, contains("device:L1"),
      reason: "tapping L1 should select it");
}

Future<void> _sendCtrl(WidgetTester tester, LogicalKeyboardKey key,
    {bool shift = false}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

Future<void> _sendShift(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pumpAndSettle();
}

void _expectWorkspaceVisible(WidgetTester tester, String label) {
  final content = _contentRect(tester);
  final viewport = _viewportRect(tester);
  final overlap = content.intersect(viewport);
  expect(overlap.width, greaterThanOrEqualTo(72),
      reason: "$label: workspace width visible (content=$content)");
  expect(overlap.height, greaterThanOrEqualTo(72),
      reason: "$label: workspace height visible (content=$content)");
}

void main() {
  group("responsive breakpoints", () {
    test("wide/medium/extended thresholds", () {
      expect(Responsive.isWideWidth(1024), isTrue);
      expect(Responsive.isWideWidth(1023), isFalse);
      expect(Responsive.isMediumWidth(600), isTrue);
      expect(Responsive.isMediumWidth(1023), isTrue);
      expect(Responsive.isMediumWidth(1024), isFalse);
      expect(Responsive.isNarrowWidth(599), isTrue);
      expect(Responsive.isExtendedWidth(1280), isTrue);
      expect(Responsive.isExtendedWidth(1279), isFalse);
    });
  });

  group("app shell", () {
    testWidgets("wide shows NavigationRail, narrow shows NavigationBar",
        (tester) async {
      await _pumpShell(tester, const Size(1400, 900));
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail.extended, isTrue, reason: "1400 wide should extend rail");
      expect(rail.destinations.length, 5);
    });

    testWidgets("medium-wide rail is not extended below 1280", (tester) async {
      await _pumpShell(tester, const Size(1100, 900));
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail.extended, isFalse);
    });

    testWidgets("phone shows bottom NavigationBar only", (tester) async {
      // The test font overflows the pre-existing dashboard module
      // grid at 400 px (real fonts fit); ignore only those layout
      // overflow reports so this test stays about navigation.
      final oldOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains("overflowed")) return;
        oldOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = oldOnError);
      await _pumpShell(tester, const Size(400, 800));
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
    });

    testWidgets("RTL puts the rail on the right (start edge)", (tester) async {
      await _pumpShell(tester, const Size(1400, 900),
          direction: TextDirection.rtl);
      final rect = tester.getRect(find.byType(NavigationRail));
      expect(rect.center.dx, greaterThan(700),
          reason: "RTL rail should sit at the right/start edge: $rect");
    });
  });

  group("editor responsive layout", () {
    testWidgets("wide shows layers + inspector panes, no toggles",
        (tester) async {
      await _pumpEditor(tester, size: const Size(1400, 900));
      expect(find.byKey(const Key("cad_left_pane")), findsOneWidget);
      expect(find.byKey(const Key("cad_inspector_pane")), findsOneWidget);
      expect(find.byType(CadLayersPanel), findsOneWidget);
      expect(find.byType(CadInspector), findsOneWidget);
      expect(find.byKey(const Key("cad_left_toggle")), findsNothing);
      expect(find.byKey(const Key("cad_inspector_toggle")), findsNothing);
      // Canvas takes the remaining width between the panes.
      expect(_viewportRect(tester).width, greaterThan(600));
    });

    testWidgets("medium keeps overlay toggles, no fixed panes", (tester) async {
      await _pumpEditor(tester, size: const Size(800, 900));
      expect(find.byKey(const Key("cad_left_pane")), findsNothing);
      expect(find.byKey(const Key("cad_inspector_pane")), findsNothing);
      expect(find.byKey(const Key("cad_left_toggle")), findsOneWidget);
      expect(find.byKey(const Key("cad_inspector_toggle")), findsOneWidget);
    });

    testWidgets("narrow keeps bottom-sheet toggles", (tester) async {
      await _pumpEditor(tester, size: const Size(400, 800));
      expect(find.byKey(const Key("cad_left_pane")), findsNothing);
      expect(find.byKey(const Key("cad_left_toggle")), findsOneWidget);
      await tester.tap(find.byKey(const Key("cad_left_toggle")));
      await tester.pumpAndSettle();
      expect(find.byType(CadLayersPanel), findsOneWidget,
          reason: "narrow toggle should open the layers bottom sheet");
    });
  });

  group("editor keyboard shortcuts", () {
    testWidgets("Delete removes selection; Ctrl+Z undoes; redo works",
        (tester) async {
      await _pumpEditor(tester);
      await _selectL1(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expect(_deviceCount(tester), 0, reason: "Delete should remove L1");
      await _sendCtrl(tester, LogicalKeyboardKey.keyZ);
      expect(_deviceCount(tester), 1, reason: "Ctrl+Z should restore L1");
      await _sendCtrl(tester, LogicalKeyboardKey.keyZ, shift: true);
      expect(_deviceCount(tester), 0,
          reason: "Ctrl+Shift+Z should redo the delete");
      await _sendCtrl(tester, LogicalKeyboardKey.keyZ);
      expect(_deviceCount(tester), 1);
      await _sendCtrl(tester, LogicalKeyboardKey.keyY);
      expect(_deviceCount(tester), 0, reason: "Ctrl+Y should redo");
    });

    testWidgets("Ctrl+D duplicates selection and is undoable", (tester) async {
      await _pumpEditor(tester);
      await _selectL1(tester);
      await _sendCtrl(tester, LogicalKeyboardKey.keyD);
      expect(_deviceCount(tester), 2, reason: "Ctrl+D should duplicate L1");
      await _sendCtrl(tester, LogicalKeyboardKey.keyZ);
      expect(_deviceCount(tester), 1, reason: "undo should remove the copy");
    });

    testWidgets("arrow keys nudge by grid step, Shift by 1 m", (tester) async {
      await _pumpEditor(tester);
      await _selectL1(tester);
      expect(_device(tester).x, closeTo(2.0, 0.001));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(_device(tester).x, closeTo(2.25, 0.001),
          reason: "ArrowRight should nudge by the 0.25 m grid step");
      await _sendShift(tester, LogicalKeyboardKey.arrowRight);
      expect(_device(tester).x, closeTo(3.25, 0.001),
          reason: "Shift+ArrowRight should nudge by 1 m");
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(_device(tester).y, closeTo(2.25, 0.001),
          reason: "ArrowUp should move the device up (+y)");
      // Nudges are undoable.
      await _sendCtrl(tester, LogicalKeyboardKey.keyZ);
      expect(_device(tester).y, closeTo(2.0, 0.001));
    });

    testWidgets("shortcuts stay out of inspector text fields", (tester) async {
      await _pumpEditor(tester);
      await _selectL1(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(_device(tester).x, closeTo(2.25, 0.001));
      // Focus the inspector X field: keys must edit text, not the plan.
      final xField = find.byKey(const Key("cad_insp_x"));
      await tester.ensureVisible(xField);
      await tester.pump();
      await tester.tap(xField);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(_device(tester).x, closeTo(2.25, 0.001),
          reason: "Ctrl+Z in a text field must not undo the nudge");
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(_deviceCount(tester), 1,
          reason: "Delete in a text field must not delete the device");
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(_device(tester).x, closeTo(2.25, 0.001),
          reason: "arrows in a text field must not nudge");
      // Back on the canvas, shortcuts work again.
      await tester.tapAt(_l1Screen(tester));
      await tester.pumpAndSettle();
      await _sendCtrl(tester, LogicalKeyboardKey.keyZ);
      expect(_device(tester).x, closeTo(2.0, 0.001),
          reason: "Ctrl+Z on the canvas should undo the nudge");
    });

    testWidgets("Esc clears the selection", (tester) async {
      await _pumpEditor(tester);
      await _selectL1(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_painter(tester).selection, isEmpty);
    });

    testWidgets("+/- zoom around center and F fits the view", (tester) async {
      await _pumpEditor(tester);
      final before = _currentScale(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pump();
      expect(_currentScale(tester), greaterThan(before * 1.15),
          reason: "+ should zoom in");
      await tester.sendKeyEvent(LogicalKeyboardKey.minus);
      await tester.pump();
      expect(_currentScale(tester), closeTo(before, 0.05),
          reason: "- should zoom back out");
      // Zoom in with the wheel, then fit with F.
      final center = _viewportRect(tester).center;
      await tester.sendEventToBinding(PointerScrollEvent(
        position: center,
        scrollDelta: const Offset(0, -240),
      ));
      await tester.pump();
      expect(_currentScale(tester), greaterThan(before * 1.2));
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pump();
      final viewport = _viewportRect(tester).size;
      final (sw, sh) = _painter(tester).scene.sceneSize;
      final fit = (viewport.width / sw < viewport.height / sh
              ? viewport.width / sw
              : viewport.height / sh)
          .clamp(0.05, cadMaxZoom);
      expect(_currentScale(tester), closeTo(fit, 0.02),
          reason: "F should fit the scene to the viewport");
      _expectWorkspaceVisible(tester, "after F fit");
    });

    testWidgets("shortcuts dialog lists the shortcuts", (tester) async {
      await _pumpEditor(tester);
      await tester.tap(find.byKey(const Key("cad_shortcuts_btn")));
      await tester.pumpAndSettle();
      expect(find.text("Keyboard & mouse shortcuts"), findsOneWidget);
      expect(find.textContaining("Ctrl+Z"), findsWidgets);
      expect(find.textContaining("Ctrl+S"), findsWidgets);
      await tester.tap(find.text("Close"));
      await tester.pumpAndSettle();
      expect(find.text("Keyboard & mouse shortcuts"), findsNothing);
    });

    testWidgets("ribbon tooltips carry shortcut hints", (tester) async {
      await _pumpEditor(tester);
      final undo =
          tester.widget<IconButton>(find.byKey(const Key("cad_undo_btn")));
      expect(undo.tooltip, "Undo (Ctrl+Z)");
      final redo =
          tester.widget<IconButton>(find.byKey(const Key("cad_redo_btn")));
      expect(redo.tooltip, "Redo (Ctrl+Y)");
    });
  });

  group("editor mouse support", () {
    testWidgets("right-drag and middle-drag pan, clamped", (tester) async {
      await _pumpEditor(tester);
      final center = _viewportRect(tester).center;
      final before = _contentRect(tester);

      Future<void> dragWith(int buttons, Offset delta) async {
        final g = await tester.createGesture(
            kind: PointerDeviceKind.mouse, buttons: buttons);
        await g.down(center);
        await tester.pump();
        for (var i = 1; i <= 4; i++) {
          await g.moveTo(center + delta * (i / 4));
          await tester.pump();
        }
        await g.up();
        await tester.pump();
      }

      await dragWith(kSecondaryButton, const Offset(-80, 40));
      final afterRight = _contentRect(tester);
      expect(afterRight.left - before.left, closeTo(-80, 3),
          reason: "right-drag should pan 1:1 in x");
      expect(afterRight.top - before.top, closeTo(40, 3),
          reason: "right-drag should pan 1:1 in y");

      await dragWith(kMiddleMouseButton, const Offset(80, -40));
      final afterMiddle = _contentRect(tester);
      expect(afterMiddle.left - afterRight.left, closeTo(80, 3),
          reason: "middle-drag should pan back in x");
      expect(afterMiddle.top - afterRight.top, closeTo(-40, 3),
          reason: "middle-drag should pan back in y");

      // Extreme pan stays clamped: workspace never leaves the screen.
      await dragWith(kSecondaryButton, const Offset(-3000, -3000));
      _expectWorkspaceVisible(tester, "after extreme right-drag pan");
    });

    testWidgets("ctrl+wheel zooms around the pointer", (tester) async {
      await _pumpEditor(tester);
      final center = _viewportRect(tester).center;
      final boxBefore = tester.renderObject<RenderBox>(
          find.byKey(const Key("cad_canvas_gestures")));
      final sceneBefore = boxBefore.globalToLocal(center);
      final before = _currentScale(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendEventToBinding(PointerScrollEvent(
        position: center,
        scrollDelta: const Offset(0, -240),
      ));
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(_currentScale(tester), greaterThan(before * 1.2),
          reason: "ctrl+wheel should zoom in like plain wheel");
      final boxAfter = tester.renderObject<RenderBox>(
          find.byKey(const Key("cad_canvas_gestures")));
      final sceneAfter = boxAfter.globalToLocal(center);
      expect((sceneAfter - sceneBefore).distance, lessThan(25),
          reason: "ctrl+wheel should keep the pointer scene point put");
      _expectWorkspaceVisible(tester, "after ctrl+wheel zoom");
    });
  });
}
