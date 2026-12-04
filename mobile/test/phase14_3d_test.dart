import "dart:ui" as ui;

import "package:electro_engineer/core/l10n/app_strings.dart";
import "package:electro_engineer/core/lighting/lighting_design.dart";
import "package:electro_engineer/core/lighting/luminaire_models.dart";
import "package:electro_engineer/core/lighting/luminaire_seed.dart";
import "package:electro_engineer/core/visuals/visual_style.dart";
import "package:electro_engineer/features/lighting/widgets/room3d_view.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

/// Phase 14 tests: realistic shaded 3D mode, orbit controls
/// (viewpoints, pan), wall-height truncation and the section cut.

const _en = AppStrings(AppStrings.en);

Luminaire get _lum => seedLuminaireById["led_panel_600x600_36w"]!;

LightingOutcome _outcome() => calculatePointGrid(
      lengthM: 6,
      widthM: 4,
      ceilingM: 3.2,
      workplaneM: 0.8,
      luminaire: _lum,
      rows: 2,
      cols: 3,
      maintenanceFactor: 0.8,
      reflectanceSet: "70/50/20",
    );

Map<String, List<List<(double, double, double)>>> _wallGrids(
        LightingOutcome outcome) =>
    {
      for (final wall in const ["north", "south", "east", "west"])
        wall: wallLuxGrid3d(
          wall: wall,
          luminaire: _lum,
          positions: outcome.positions,
          lengthM: outcome.lengthM,
          widthM: outcome.widthM,
          ceilingM: 3.2,
          maintenanceFactor: 0.8,
        )
    };

const _palette = VisualPalette(
  primary: Colors.blue,
  secondary: Colors.teal,
  tertiary: Colors.deepPurple,
  surface: Colors.white,
  surfaceMuted: Color(0xFFEEEEEE),
  outline: Colors.grey,
  text: Colors.black,
  mutedText: Colors.black54,
  error: Colors.red,
  success: Colors.green,
  warning: Colors.amber,
  brightness: Brightness.light,
);

Room3DPainter _painterFor(
  LightingOutcome outcome, {
  Room3DMode mode = Room3DMode.realistic,
  double azimuth = 35,
  double elevation = 35,
  double? wallHeightM,
  bool section = false,
  Offset pan = Offset.zero,
  Map<String, List<List<(double, double, double)>>>? wallGrids,
}) {
  final (mn, mx) = gridMinMax3d(outcome.grid);
  return Room3DPainter(
    outcome: outcome,
    luminaire: _lum,
    wallGrids: wallGrids ?? _wallGrids(outcome),
    ceilingM: 3.2,
    workplaneM: 0.8,
    azimuth: azimuth,
    elevation: elevation,
    zoom: 1,
    minLux: mn,
    maxLux: mx,
    palette: _palette,
    mode: mode,
    wallHeightM: wallHeightM,
    section: section,
    pan: pan,
  );
}

void _paintOnce(Room3DPainter painter, Size size) {
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), size);
  recorder.endRecording().dispose();
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 420,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness, useMaterial3: true),
      home: Scaffold(body: SizedBox(width: width, child: child)),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Room3DPainter _canvasPainter(WidgetTester tester) {
  final paint =
      tester.widget<CustomPaint>(find.byKey(const Key("room3d_canvas")));
  return paint.painter! as Room3DPainter;
}

Widget _view({
  Room3DMode initialMode = Room3DMode.falseColour,
  bool showControls = true,
  double azimuth = 35,
  double elevation = 35,
  Key? key,
}) =>
    Room3DView(
      key: key,
      outcome: _outcome(),
      luminaire: _lum,
      ceilingM: 3.2,
      workplaneM: 0.8,
      strings: _en,
      initialAzimuth: azimuth,
      initialElevation: elevation,
      initialMode: initialMode,
      showControls: showControls,
    );

double _maxZ(List<Room3DQuad> quads) => quads
    .expand((q) => q.points)
    .map((p) => p.$3)
    .fold(0.0, (a, b) => a > b ? a : b);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group("Realistic shading helpers", () {
    test("shading factor maps 0..1000 lx to 0.25..1.0", () {
      expect(shadingFactor3d(0), 0.25);
      expect(shadingFactor3d(500), closeTo(0.625, 1e-9));
      expect(shadingFactor3d(1000), 1.0);
      expect(shadingFactor3d(5000), 1.0);
      expect(shadingFactor3d(-10), 0.25);
    });

    test("shaded colour reaches the base colour at 1000 lx", () {
      expect(shadedColor3d(room3dFloorBase, 1000), room3dFloorBase);
      expect(
        shadedColor3d(room3dFloorBase, 0).computeLuminance(),
        lessThan(shadedColor3d(room3dFloorBase, 500).computeLuminance()),
      );
    });

    test("glow radius scales with flux and clamps to 6..28 px", () {
      expect(glowRadiusPx3d(0), 6);
      expect(glowRadiusPx3d(3600), closeTo(18, 1e-9));
      expect(glowRadiusPx3d(100000), 28);
    });

    test("CCT tint is warm at 2700 K and cool at 6500 K", () {
      int channel(Color c, int shift) => (c.toARGB32() >> shift) & 0xFF;
      final warm = cctTint3d(2700);
      final cool = cctTint3d(6500);
      expect(channel(warm, 16), greaterThan(channel(warm, 0)));
      expect(channel(cool, 0), greaterThan(channel(cool, 16)));
    });

    test("section clips the effective wall height at 1.2 m", () {
      expect(effectiveWallHeight3d(3.2, false), 3.2);
      expect(effectiveWallHeight3d(3.2, true), room3dSectionHeightM);
      expect(effectiveWallHeight3d(0.8, true), 0.8);
    });

    test("grid means", () {
      expect(meanLux3d(const []), 0);
      expect(
          meanLux3d(const [
            [100.0, 300.0]
          ]),
          200);
      expect(wallMeanLux3d(null, fallback: 42), 42);
      expect(
          wallMeanLux3d(const [
            [(0.0, 0.0, 100.0), (0.0, 0.0, 300.0)]
          ]),
          200);
    });
  });

  group("Realistic quads", () {
    test("floor, two walls and ceiling, sorted far-first", () {
      final outcome = _outcome();
      final quads = buildRealisticRoom3DQuads(
        outcome: outcome,
        wallGrids: _wallGrids(outcome),
        ceilingM: 3.2,
        azimuthDeg: 35,
        elevationDeg: 35,
      );
      final kinds = quads.map((q) => q.kind).toList();
      expect(kinds, contains("floor"));
      expect(kinds, contains("ceiling"));
      expect(kinds.where((k) => k.startsWith("wall:")).length, 2);
      for (var i = 1; i < quads.length; i++) {
        expect(quads[i - 1].depth, greaterThanOrEqualTo(quads[i].depth));
      }
      final floor = quads.firstWhere((q) => q.kind == "floor");
      expect(
          floor.color, shadedColor3d(room3dFloorBase, meanLux3d(outcome.grid)));
      final ceiling = quads.firstWhere((q) => q.kind == "ceiling");
      expect(ceiling.points.every((p) => p.$3 == 3.2), isTrue);
      expect(
          _maxZ(quads.where((q) => q.kind.startsWith("wall:")).toList()), 3.2);
    });

    test("walls shade by their own mean vertical illuminance", () {
      final outcome = _outcome();
      List<List<(double, double, double)>> flat(double lux) => [
            [(0.0, 0.0, lux)]
          ];
      final quads = buildRealisticRoom3DQuads(
        outcome: outcome,
        wallGrids: {"north": flat(1000), "west": flat(0)},
        ceilingM: 3.2,
        azimuthDeg: 35,
        elevationDeg: 35,
      );
      final north = quads.firstWhere((q) => q.kind == "wall:north");
      final west = quads.firstWhere((q) => q.kind == "wall:west");
      expect(north.color, room3dWallBase);
      expect(west.color.computeLuminance(),
          lessThan(north.color.computeLuminance()));
    });

    test("wall height and section truncate realistic walls", () {
      final outcome = _outcome();
      final grids = _wallGrids(outcome);
      final truncated = buildRealisticRoom3DQuads(
        outcome: outcome,
        wallGrids: grids,
        ceilingM: 3.2,
        azimuthDeg: 35,
        elevationDeg: 35,
        wallHeightM: 1.0,
      );
      expect(_maxZ(truncated.where((q) => q.kind.startsWith("wall:")).toList()),
          closeTo(1.0, 1e-9));
      final sectioned = buildRealisticRoom3DQuads(
        outcome: outcome,
        wallGrids: grids,
        ceilingM: 3.2,
        azimuthDeg: 35,
        elevationDeg: 35,
        wallHeightM: 3.2,
        section: true,
      );
      expect(_maxZ(sectioned.where((q) => q.kind.startsWith("wall:")).toList()),
          closeTo(room3dSectionHeightM, 1e-9));
    });

    test("false-colour wall bands truncate too (regression + Phase 14)", () {
      final outcome = _outcome();
      final (mn, mx) = gridMinMax3d(outcome.grid);
      final full = buildRoom3DQuads(
        outcome: outcome,
        wallGrids: _wallGrids(outcome),
        ceilingM: 3.2,
        workplaneM: 0.8,
        azimuthDeg: 35,
        elevationDeg: 35,
        minLux: mn,
        maxLux: mx,
      );
      expect(_maxZ(full), closeTo(3.2, 1e-9));
      final cut = buildRoom3DQuads(
        outcome: outcome,
        wallGrids: _wallGrids(outcome),
        ceilingM: 3.2,
        workplaneM: 0.8,
        azimuthDeg: 35,
        elevationDeg: 35,
        minLux: mn,
        maxLux: mx,
        wallHeightM: 1.0,
      );
      expect(_maxZ(cut), closeTo(1.0, 1e-9));
      expect(cut.length, lessThan(full.length));
    });
  });

  group("Room3DPainter", () {
    test("realistic painter renders at Top/Front/Corner viewpoints", () {
      final outcome = _outcome();
      for (final (az, el) in [(0.0, 85.0), (0.0, 8.0), (45.0, 35.0)]) {
        final painter = _painterFor(outcome, azimuth: az, elevation: el);
        _paintOnce(painter, const Size(420, 340));
        _paintOnce(painter, const Size(320, 240));
      }
    });

    test("false-colour painter still renders (regression)", () {
      final outcome = _outcome();
      _paintOnce(
        _painterFor(outcome, mode: Room3DMode.falseColour),
        const Size(420, 340),
      );
    });

    test("section painter renders with the cut at 1.2 m", () {
      final outcome = _outcome();
      final painter = _painterFor(outcome, wallHeightM: 3.2, section: true);
      expect(painter.effectiveWallHeightM, room3dSectionHeightM);
      _paintOnce(painter, const Size(420, 340));
      _paintOnce(
        _painterFor(outcome,
            mode: Room3DMode.falseColour, wallHeightM: 3.2, section: true),
        const Size(420, 340),
      );
    });

    test("pan offset moves the projection origin by the same delta", () {
      final outcome = _outcome();
      const size = Size(420, 340);
      final base = _painterFor(outcome);
      final panned = _painterFor(outcome, pan: const Offset(30, 20));
      final a = base.projectPoint(size, 3, 2, 0.8);
      final b = panned.projectPoint(size, 3, 2, 0.8);
      expect(b.dx - a.dx, closeTo(30, 1e-9));
      expect(b.dy - a.dy, closeTo(20, 1e-9));
      expect(
          panned.fitFor(size).$2 - base.fitFor(size).$2, const Offset(30, 20));
    });

    test("shouldRepaint tracks mode, pan, wall height and section", () {
      final outcome = _outcome();
      final grids = _wallGrids(outcome);
      final a = _painterFor(outcome, wallGrids: grids);
      expect(_painterFor(outcome, wallGrids: grids).shouldRepaint(a), isFalse);
      expect(
          _painterFor(outcome, mode: Room3DMode.falseColour, wallGrids: grids)
              .shouldRepaint(a),
          isTrue);
      expect(
          _painterFor(outcome, pan: const Offset(5, 0), wallGrids: grids)
              .shouldRepaint(a),
          isTrue);
      expect(
          _painterFor(outcome, wallHeightM: 2.0, wallGrids: grids)
              .shouldRepaint(a),
          isTrue);
      expect(
          _painterFor(outcome, section: true, wallGrids: grids)
              .shouldRepaint(a),
          isTrue);
    });
  });

  group("Room3DView controls", () {
    testWidgets("realistic mode renders at the three viewpoints",
        (tester) async {
      for (final (az, el) in [(0.0, 85.0), (0.0, 8.0), (45.0, 35.0)]) {
        await _pump(
          tester,
          _view(
              key: ValueKey("vp-$az-$el"),
              initialMode: Room3DMode.realistic,
              azimuth: az,
              elevation: el),
        );
        final painter = _canvasPainter(tester);
        expect(painter.mode, Room3DMode.realistic);
        expect(painter.azimuth, az);
        expect(painter.elevation, el);
        expect(find.text("1000 lx"), findsOneWidget);
      }
    });

    testWidgets("mode toggle switches the painter mode", (tester) async {
      await _pump(tester, _view());
      expect(_canvasPainter(tester).mode, Room3DMode.falseColour);
      expect(find.byType(SegmentedButton<Room3DMode>), findsOneWidget);

      await tester.tap(find.text(_en.t("view3d_realistic")));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_canvasPainter(tester).mode, Room3DMode.realistic);

      await tester.tap(find.text(_en.t("view3d_false_colour")));
      await tester.pumpAndSettle();
      expect(_canvasPainter(tester).mode, Room3DMode.falseColour);
    });

    testWidgets("viewpoint buttons set azimuth/elevation", (tester) async {
      await _pump(tester, _view());
      await tester.tap(find.byKey(const Key("room3d_view_top")));
      await tester.pumpAndSettle();
      var painter = _canvasPainter(tester);
      expect(painter.elevation, 85);
      expect(painter.azimuth, 0);

      await tester.tap(find.byKey(const Key("room3d_view_front")));
      await tester.pumpAndSettle();
      painter = _canvasPainter(tester);
      expect(painter.elevation, 8);
      expect(painter.azimuth, 0);

      await tester.tap(find.byKey(const Key("room3d_view_corner")));
      await tester.pumpAndSettle();
      painter = _canvasPainter(tester);
      expect(painter.elevation, 35);
      expect(painter.azimuth, 45);
    });

    testWidgets("wall-height slider and section toggle reach the painter",
        (tester) async {
      await _pump(tester, _view(initialMode: Room3DMode.realistic));
      expect(_canvasPainter(tester).wallHeightM, 3.2);

      await tester.drag(
          find.byKey(const Key("room3d_wall_slider")), const Offset(-50, 0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      var painter = _canvasPainter(tester);
      expect(painter.wallHeightM, lessThan(3.2));
      expect(painter.wallHeightM, greaterThan(0.4));
      expect(painter.effectiveWallHeightM, painter.wallHeightM);

      await tester.tap(find.byKey(const Key("room3d_section_switch")));
      await tester.pumpAndSettle();
      painter = _canvasPainter(tester);
      expect(painter.section, isTrue);
      expect(
        painter.effectiveWallHeightM,
        painter.wallHeightM! < room3dSectionHeightM
            ? painter.wallHeightM
            : room3dSectionHeightM,
      );
    });

    testWidgets("section clips full-height walls at 1.2 m", (tester) async {
      await _pump(tester, _view());
      await tester.tap(find.byKey(const Key("room3d_section_switch")));
      await tester.pumpAndSettle();
      final painter = _canvasPainter(tester);
      expect(painter.section, isTrue);
      expect(painter.effectiveWallHeightM, room3dSectionHeightM);
    });

    testWidgets("single-finger drag orbits", (tester) async {
      await _pump(tester, _view());
      await tester.drag(
          find.byKey(const Key("room3d_canvas")), const Offset(80, 0));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_canvasPainter(tester).azimuth, isNot(35));
    });

    testWidgets("two-finger drag pans the projection origin", (tester) async {
      await _pump(tester, _view());
      final center = tester.getCenter(find.byKey(const Key("room3d_canvas")));
      final g1 =
          await tester.startGesture(center + const Offset(-30, 0), pointer: 1);
      final g2 =
          await tester.startGesture(center + const Offset(30, 0), pointer: 2);
      await g1.moveBy(const Offset(30, 12));
      await tester.pump();
      await g2.moveBy(const Offset(30, 12));
      await tester.pump();
      final painter = _canvasPainter(tester);
      expect(painter.pan, isNot(Offset.zero));
      await g1.up();
      await g2.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets("false-colour default keeps the lux legend (regression)",
        (tester) async {
      await _pump(tester, _view());
      expect(_canvasPainter(tester).mode, Room3DMode.falseColour);
      expect(find.textContaining("lx"), findsWidgets);
      expect(find.text(_en.t("room3d_walls_note")), findsOneWidget);
      expect(find.text(_en.t("room3d_workplane_note")), findsOneWidget);
    });

    testWidgets("showControls false hides controls but keeps the mode",
        (tester) async {
      await _pump(
        tester,
        _view(initialMode: Room3DMode.realistic, showControls: false),
      );
      expect(find.byType(SegmentedButton<Room3DMode>), findsNothing);
      expect(find.byType(Slider), findsNothing);
      expect(_canvasPainter(tester).mode, Room3DMode.realistic);
    });

    testWidgets("realistic mode paints in dark theme at 320 dp",
        (tester) async {
      await _pump(
        tester,
        _view(initialMode: Room3DMode.realistic),
        width: 320,
        brightness: Brightness.dark,
      );
      expect(find.byKey(const Key("room3d_canvas")), findsOneWidget);
    });
  });
}
