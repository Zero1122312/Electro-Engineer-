// Phase 16 Lighting Studio Pro UI tests: room tracing on the CAD
// canvas, Philips catalog filters/search/detail sheet, lighting
// advisor NEED MORE -> Apply -> PASS, DWG header detection, scale
// calibration rescale, and the lighting report PDF bytes.
import "dart:convert";

import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";

import "package:electro_engineer/core/calc/drawing.dart";
import "package:electro_engineer/core/calc/lighting_advisor.dart";
import "package:electro_engineer/core/drawing/plan_repository.dart";
import "package:electro_engineer/core/l10n/app_strings.dart";
import "package:electro_engineer/core/lighting/luminaire_models.dart";
import "package:electro_engineer/core/lighting/luminaire_seed.dart";
import "package:electro_engineer/features/drawing/cad/cad_canvas.dart";
import "package:electro_engineer/features/drawing/cad/cad_tools.dart";
import "package:electro_engineer/features/drawing/cad/lighting_report_pdf.dart";
import "package:electro_engineer/features/drawing/cad/luminaire_catalog.dart";
import "package:electro_engineer/features/drawing/drawing_editor_screen.dart";

const _en = AppStrings(AppStrings.en);

FloorPlan _plan({List<PlanDevice> devices = const []}) => FloorPlan(
      name: "16 lighting studio",
      rooms: const [
        PlanRoom(
          id: "R1",
          name: "Office",
          lengthM: 6,
          widthM: 4,
          ceilingHeightM: 3.0,
          workingPlaneHeightM: 0.75,
          useType: "office",
          targetLux: 500,
          u0Target: 0.6,
        ),
      ],
      panels: const [PlanPanel(id: "P1", name: "DB-1", x: 0.5, y: 0.5)],
      circuits: const [
        PlanCircuit(id: "C1", panelId: "P1", name: "Lighting", breakerInA: 16),
      ],
      devices: devices,
    );

Future<void> _pumpEditor(WidgetTester tester, FloorPlan plan) async {
  // Tall viewport: the advisor panel shares the centre column, so
  // the canvas needs enough height for the whole 560 px scene to
  // stay tappable at identity zoom.
  tester.view.physicalSize = const Size(1400, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final repo = InMemoryPlanRepository();
  final stored =
      StoredPlan(id: "t16", plan: plan, updatedAt: DateTime(2026, 12, 5));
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

/// Scene mapping for the 6x4 room at the origin: bounds
/// (-2,-2,8,6), 60 px/m, origin 40.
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

Luminaire _fakeLuminaire({
  required String id,
  required String nameEn,
  String brand = "generic",
  bool custom = false,
  String verificationStatus = "typical_photometry",
  String sourceUrl = "",
  double beamAngleDeg = 0,
  String ipRating = "",
  List<double> cctOptionsK = const [],
  double ugrRating = 0,
}) =>
    Luminaire(
      id: id,
      nameEn: nameEn,
      nameAr: nameEn,
      luminaireType: "panel",
      lumens: 3600,
      watts: 36,
      cctK: 4000,
      cri: 80,
      distribution: "cosine",
      intensityTable: tableForDistribution("cosine"),
      lengthMm: 600,
      widthMm: 600,
      heightMm: 40,
      verificationStatus: verificationStatus,
      custom: custom,
      brand: brand,
      sourceUrl: sourceUrl,
      beamAngleDeg: beamAngleDeg,
      ipRating: ipRating,
      cctOptionsK: cctOptionsK,
      ugrRating: ugrRating,
    );

void main() {
  group("Room tracing (Phase 16)", () {
    testWidgets("trace a 6x4 rectangle, finish, create -> area 24 m2",
        (tester) async {
      await _pumpEditor(tester, _plan());
      final traceBtn = find.byKey(const Key("cad_tool_trace_room"));
      await tester.ensureVisible(traceBtn);
      await tester.pumpAndSettle();
      await tester.tap(traceBtn);
      await tester.pumpAndSettle();

      await _tapPlan(tester, 0.5, 0.5);
      await _tapPlan(tester, 6.5, 0.5);
      expect(find.byKey(const Key("cad_finish_trace")), findsNothing);
      await _tapPlan(tester, 6.5, 4.5);
      await _tapPlan(tester, 0.5, 4.5);
      expect(find.byKey(const Key("cad_finish_trace")), findsOneWidget);
      expect(_painter(tester).tracePoints, hasLength(4));

      await tester.tap(find.byKey(const Key("cad_finish_trace")));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("cad_trace_dialog")), findsOneWidget);
      expect(find.byKey(const Key("cad_trace_space_type")), findsOneWidget);
      expect(find.byKey(const Key("cad_trace_ceiling")), findsOneWidget);

      await tester.tap(find.byKey(const Key("cad_trace_create")));
      await tester.pumpAndSettle();

      final rooms = _painter(tester).state.plan.rooms;
      expect(rooms, hasLength(2));
      final traced = rooms.last;
      expect(traced.polygon, isNotNull);
      expect(traced.areaM2, closeTo(24, 1e-9));
      expect(traced.lengthM, closeTo(6, 1e-9));
      expect(traced.widthM, closeTo(4, 1e-9));
      expect(traced.useType, "office");
      expect(traced.targetLux, 500);
      expect(traced.u0Target, 0.6);
      expect(_painter(tester).selection, contains(selRoom(traced.id)));
      expect(find.byKey(const Key("cad_finish_trace")), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets("cancel trace clears the corners", (tester) async {
      await _pumpEditor(tester, _plan());
      final traceBtn = find.byKey(const Key("cad_tool_trace_room"));
      await tester.ensureVisible(traceBtn);
      await tester.pumpAndSettle();
      await tester.tap(traceBtn);
      await tester.pumpAndSettle();
      await _tapPlan(tester, 1, 1);
      await _tapPlan(tester, 5, 1);
      await _tapPlan(tester, 5, 3);
      await tester.tap(find.byKey(const Key("cad_cancel_trace")));
      await tester.pumpAndSettle();
      expect(_painter(tester).tracePoints, isEmpty);
      expect(_painter(tester).state.plan.rooms, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    test("trace snap hits background endpoints and intersections", () {
      final st = CadState(
        plan: _plan().copyWith(
          background: const PlanBackground(segments: [
            PlanBackgroundSegment(x1: 0, y1: 0, x2: 6, y2: 0),
            PlanBackgroundSegment(x1: 6, y1: 0, x2: 6, y2: 4),
            PlanBackgroundSegment(x1: 3, y1: -1, x2: 3, y2: 2),
          ]),
        ),
      );
      // Near the (6,0) corner shared by two segments.
      expect(traceSnapPoint(st, 6.05, 0.05), (6.0, 0.0));
      // Near the crossing of segment 1 and the vertical segment.
      expect(traceSnapPoint(st, 3.04, 0.03), (3.0, 0.0));
      // Far from the background: grid snap (0.25 m).
      expect(traceSnapPoint(st, 1.13, 3.62), (1.25, 3.5));
    });
  });

  group("Scale calibration (Phase 16)", () {
    test("rescaleCadState scales plan-space geometry consistently", () {
      final st = CadState(
        plan: _plan(devices: const [
          PlanDevice(
              id: "L1",
              kind: "luminaire",
              roomId: "R1",
              circuitId: "C1",
              x: 3,
              y: 2,
              luminaireId: "led_panel_600x600_36w"),
        ]).copyWith(
          background: const PlanBackground(
            segments: [
              PlanBackgroundSegment(x1: 0, y1: 0, x2: 6, y2: 0),
            ],
            scale: 0.001,
          ),
          placedObjects: const [
            PlacedObject(id: "OBJ1", modelId: "desk", x: 2, y: 1),
          ],
        ),
      );
      rescaleCadState(st, 2);
      final room = st.plan.rooms.single;
      expect(room.lengthM, 12);
      expect(room.widthM, 8);
      expect(room.ceilingHeightM, 3.0); // vertical spec unchanged
      expect(st.plan.devices.single.x, 6);
      expect(st.plan.devices.single.y, 4);
      expect(st.plan.panels.single.x, 1);
      expect(st.plan.background!.segments.single.x2, 12);
      expect(st.plan.background!.scale, closeTo(0.002, 1e-12));
      expect(st.plan.placedObjects.single.x, 4);
      expect(st.plan.placedObjects.single.y, 2);
    });

    testWidgets("two-point calibration rescales the plan", (tester) async {
      await _pumpEditor(tester, _plan());
      final calibBtn = find.byKey(const Key("cad_calibrate"));
      await tester.ensureVisible(calibBtn);
      await tester.pumpAndSettle();
      await tester.tap(calibBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("cad_calibrate_chip")), findsOneWidget);

      await _tapPlan(tester, 0, 0);
      await _tapPlan(tester, 6, 0);
      expect(find.byKey(const Key("cad_calibrate_dialog")), findsOneWidget);

      await tester.enterText(
          find.byKey(const Key("cad_calibrate_distance")), "12");
      await tester.tap(find.byKey(const Key("cad_calibrate_apply")));
      await tester.pumpAndSettle();

      final room = _painter(tester).state.plan.rooms.single;
      expect(room.lengthM, closeTo(12, 1e-9));
      expect(room.widthM, closeTo(8, 1e-9));
      expect(find.textContaining("×2.000"), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group("Philips catalog (Phase 16)", () {
    final fakes = [
      _fakeLuminaire(
        id: "philips_panel",
        nameEn: "Philips Panel 600",
        brand: "philips",
        verificationStatus: "published_specs",
        sourceUrl: "https://www.signify.com/example-panel",
        beamAngleDeg: 110,
        ipRating: "IP40",
        cctOptionsK: const [3000, 4000],
        ugrRating: 19,
      ),
      _fakeLuminaire(id: "generic_panel", nameEn: "Generic Panel"),
      _fakeLuminaire(
        id: "imported_panel",
        nameEn: "Imported Panel",
        custom: true,
        verificationStatus: "manufacturer_file",
      ),
    ];

    Future<void> pumpCatalog(WidgetTester tester,
        void Function(Luminaire) onPick) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  key: const Key("open_catalog"),
                  onPressed: () => showLuminaireCatalogSheet(
                    context,
                    strings: _en,
                    luminaires: fakes,
                    onPick: onPick,
                  ),
                  child: const Text("Open"),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key("open_catalog")));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("cad_catalog_grid")), findsOneWidget);
    }

    testWidgets("Philips filter shows only Philips; search filters",
        (tester) async {
      await pumpCatalog(tester, (_) {});
      expect(find.byKey(const Key("cad_catalog_philips_panel")),
          findsOneWidget);
      expect(find.byKey(const Key("cad_catalog_generic_panel")),
          findsOneWidget);
      expect(find.byKey(const Key("cad_catalog_imported_panel")),
          findsOneWidget);

      await tester.tap(find.byKey(const Key("cad_catalog_filter_philips")));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("cad_catalog_philips_panel")),
          findsOneWidget);
      expect(find.byKey(const Key("cad_catalog_generic_panel")),
          findsNothing);
      expect(find.byKey(const Key("cad_catalog_imported_panel")),
          findsNothing);

      await tester.tap(find.byKey(const Key("cad_catalog_filter_imported")));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("cad_catalog_imported_panel")),
          findsOneWidget);
      expect(find.byKey(const Key("cad_catalog_philips_panel")),
          findsNothing);

      await tester.tap(find.byKey(const Key("cad_catalog_filter_all")));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key("cad_catalog_search")), "generic");
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("cad_catalog_generic_panel")),
          findsOneWidget);
      expect(find.byKey(const Key("cad_catalog_philips_panel")),
          findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets("detail sheet shows source and Use picks the luminaire",
        (tester) async {
      Luminaire? picked;
      await pumpCatalog(tester, (lum) => picked = lum);
      await tester.tap(find.byKey(const Key("cad_catalog_info_philips_panel")));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("cad_catalog_detail")), findsOneWidget);
      expect(find.text("https://www.signify.com/example-panel"),
          findsOneWidget);
      expect(find.textContaining("published specs"), findsOneWidget);
      expect(find.textContaining("110"), findsWidgets);
      final useBtn = find.byKey(const Key("cad_catalog_use"));
      await tester.ensureVisible(useBtn);
      await tester.pumpAndSettle();
      await tester.tap(useBtn);
      await tester.pumpAndSettle();
      expect(picked?.id, "philips_panel");
      expect(find.byKey(const Key("cad_catalog_detail")), findsNothing);
      expect(find.byKey(const Key("cad_catalog_grid")), findsNothing);
      expect(tester.takeException(), isNull);
    });

    test("filterCatalogLuminaires partitions brand groups", () {
      expect(
          filterCatalogLuminaires(fakes, "philips", "").map((l) => l.id),
          ["philips_panel"]);
      expect(
          filterCatalogLuminaires(fakes, "generic", "").map((l) => l.id),
          ["generic_panel"]);
      expect(
          filterCatalogLuminaires(fakes, "imported", "").map((l) => l.id),
          ["imported_panel"]);
      expect(filterCatalogLuminaires(fakes, "all", "panel"), hasLength(3));
      expect(filterCatalogLuminaires(fakes, "all", "zzz"), isEmpty);
    });
  });

  group("Lighting advisor (Phase 16)", () {
    testWidgets("1 panel -> NEED MORE, Apply -> 6 devices and PASS",
        (tester) async {
      await _pumpEditor(
        tester,
        _plan(devices: const [
          PlanDevice(
              id: "L1",
              kind: "luminaire",
              roomId: "R1",
              circuitId: "C1",
              x: 3,
              y: 2,
              luminaireId: "led_panel_600x600_36w"),
        ]),
      );
      expect(find.byKey(const Key("advisor_panel")), findsOneWidget);
      expect(find.byKey(const Key("advisor_verdict")), findsOneWidget);
      // Scoped to the verdict chip: the rooms-list status chip
      // shows the same verdict text.
      expect(
          find.descendant(
              of: find.byKey(const Key("advisor_verdict")),
              matching: find.text("NEED MORE")),
          findsOneWidget);
      expect(
          find.byKey(const Key("advisor_suggestion_need_more")),
          findsOneWidget);

      final applyBtn = find.byKey(const Key("advisor_apply_need_more"));
      await tester.ensureVisible(applyBtn);
      await tester.pumpAndSettle();
      await tester.tap(applyBtn);
      // Debounced advisor recompute (~300 ms) after the device change.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      final devices = _painter(tester)
          .state
          .plan
          .devices
          .where((d) => d.kind == "luminaire" && d.roomId == "R1")
          .toList();
      expect(devices, hasLength(6));
      expect(
          devices.every((d) => d.luminaireId == "led_panel_600x600_36w"),
          isTrue);
      expect(
          find.descendant(
              of: find.byKey(const Key("advisor_verdict")),
              matching: find.text("PASS")),
          findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const Key("advisor_verdict")),
              matching: find.text("NEED MORE")),
          findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets("rooms list shows the advisor status chip", (tester) async {
      await _pumpEditor(
        tester,
        _plan(devices: const [
          PlanDevice(
              id: "L1",
              kind: "luminaire",
              roomId: "R1",
              circuitId: "C1",
              x: 3,
              y: 2,
              luminaireId: "led_panel_600x600_36w"),
        ]),
      );
      expect(find.byKey(const Key("cad_rooms_panel")), findsOneWidget);
      expect(find.byKey(const Key("cad_room_tile_R1")), findsOneWidget);
      expect(find.byKey(const Key("cad_room_status_R1")), findsOneWidget);
      expect(find.textContaining("24.0 m²"), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group("roomLuxGrid multi-room filter (Phase 16 regression)", () {
    test("devices of other rooms do not leak into the grid", () {
      const office = PlanRoom(
        id: "R1",
        name: "Office",
        lengthM: 6,
        widthM: 4,
        ceilingHeightM: 3.0,
        workingPlaneHeightM: 0.75,
        useType: "office",
        targetLux: 500,
        u0Target: 0.6,
      );
      const kitchen = PlanRoom(
        id: "R2",
        name: "Kitchen",
        x: 6,
        lengthM: 4,
        widthM: 4,
        ceilingHeightM: 3.0,
        workingPlaneHeightM: 0.75,
        useType: "kitchen",
        targetLux: 300,
        u0Target: 0.6,
      );
      const devices = [
        PlanDevice(
          id: "L1",
          kind: "luminaire",
          roomId: "R1",
          x: 3,
          y: 2,
          luminaireId: "led_panel_600x600_36w",
        ),
        PlanDevice(
          id: "K1",
          kind: "luminaire",
          roomId: "R2",
          x: 7,
          y: 1,
          luminaireId: "led_downlight_12w",
        ),
        PlanDevice(
          id: "K2",
          kind: "luminaire",
          roomId: "R2",
          x: 9,
          y: 3,
          luminaireId: "led_downlight_12w",
        ),
      ];
      final outcome = roomLuxGrid(office, devices);
      expect(outcome, isNotNull);
      expect(outcome!.result.values["e_avg_lux"], greaterThan(0));
      expect(roomLuxGrid(kitchen, devices), isNotNull);
    });
  });

  group("DWG detection (Phase 16)", () {
    test("AC1032 header returns a version label", () {
      final label = dwgVersionLabel(
          [..."AC1032".codeUnits, 0, 1, 2, 3, 4, 5, 6, 7]);
      expect(label, isNotNull);
      expect(label, contains("AC1032"));
      expect(label, contains("2018"));
    });

    test("DXF text returns null", () {
      const dxf = "  0\nSECTION\n  2\nHEADER\n  9\n\$ACADVER\n  1\nAC1032\n";
      expect(dwgVersionLabel(utf8.encode(dxf)), isNull);
      expect(dwgVersionLabel(const []), isNull);
      expect(dwgVersionLabel("AC103".codeUnits), isNull);
      expect(dwgVersionLabel("AC9999".codeUnits), "AC9999");
    });
  });

  group("Lighting report PDF (Phase 16)", () {
    testWidgets("report bytes are a real PDF", (tester) async {
      final room = _plan().rooms.single;
      final panel = seedLuminaireById["led_panel_600x600_36w"]!;
      final advisor = lightingAdvisorCalc(
        lengthM: 6,
        widthM: 4,
        ceilingHeightM: 3.0,
        workingPlaneHeightM: 0.75,
        luminaire: panel,
        spaceType: "office",
        rows: 2,
        cols: 3,
      );
      expect(advisor.details["verdict"], "pass");
      final bytes = await tester.runAsync(() => buildLightingReportPdf(
            room: room,
            luminaire: panel,
            advisor: advisor,
            strings: _en,
          ));
      expect(bytes, isNotNull);
      expect(bytes!.length, greaterThan(1000));
      expect(String.fromCharCodes(bytes.take(4)), "%PDF");
    });

    testWidgets("Arabic report bytes are a real PDF", (tester) async {
      final room = _plan().rooms.single;
      final panel = seedLuminaireById["led_panel_600x600_36w"]!;
      final advisor = lightingAdvisorCalc(
        lengthM: 6,
        widthM: 4,
        ceilingHeightM: 3.0,
        workingPlaneHeightM: 0.75,
        luminaire: panel,
        spaceType: "office",
        rows: 1,
        cols: 1,
      );
      final bytes = await tester.runAsync(() => buildLightingReportPdf(
            room: room,
            luminaire: panel,
            advisor: advisor,
            strings: const AppStrings(AppStrings.ar),
          ));
      expect(bytes, isNotNull);
      expect(bytes!.length, greaterThan(1000));
      expect(String.fromCharCodes(bytes.take(4)), "%PDF");
    });
  });

  group("Phase 16 strings parity", () {
    test("every Phase 16 key exists in AR and EN", () {
      const keys = [
        "cad_tool_trace_room",
        "cad_finish_trace",
        "cad_trace_create",
        "cad_calibrate",
        "cad_rooms_title",
        "dwg_needs_converter",
        "photometry_pick_file",
        "cad_catalog_filter_philips",
        "cad_catalog_use",
        "catalog_photometry_published",
        "advisor_verdict_pass",
        "advisor_verdict_need_more",
        "advisor_apply",
        "advisor_report",
        "report_title",
        "report_compliance",
      ];
      for (final key in keys) {
        expect(AppStrings.ar.containsKey(key), isTrue, reason: "AR $key");
        expect(AppStrings.en.containsKey(key), isTrue, reason: "EN $key");
      }
    });
  });
}
