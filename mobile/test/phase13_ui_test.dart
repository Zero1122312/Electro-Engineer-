import "package:electro_engineer/core/calc/photometry.dart";
import "package:electro_engineer/core/drawing/plan_repository.dart";
import "package:electro_engineer/core/l10n/app_strings.dart";
import "package:electro_engineer/core/lighting/lighting_design.dart";
import "package:electro_engineer/core/lighting/luminaire_models.dart";
import "package:electro_engineer/core/lighting/luminaire_repository.dart";
import "package:electro_engineer/core/lighting/luminaire_seed.dart";
import "package:electro_engineer/features/drawing/drawing_editor_screen.dart";
import "package:electro_engineer/features/lighting/lighting_pdf.dart";
import "package:electro_engineer/features/lighting/daylight_screen.dart";
import "package:electro_engineer/features/lighting/photometry_import_screen.dart";
import "package:electro_engineer/features/lighting/point_grid_screen.dart";
import "package:electro_engineer/features/lighting/widgets/heatmap.dart";
import "package:electro_engineer/features/lighting/widgets/room3d_view.dart";
import "package:electro_engineer/features/lighting/widgets/ugr_card.dart";
import "package:cupertino_ui/cupertino_ui.dart";
import "package:flutter_localizations/flutter_localizations.dart"
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import "package:flutter_localizations/flutter_localizations.dart" as floc
    show GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:flutter_test/flutter_test.dart";
import "package:shared_preferences/shared_preferences.dart";

/// Phase 13 UI tests: 3D false-colour view, isolux overlay, IES/LDT
/// import flow, daylight screen and the UGR card.

const _en = AppStrings(AppStrings.en);

LightingOutcome _outcome() => calculatePointGrid(
      lengthM: 6,
      widthM: 4,
      ceilingM: 3.2,
      workplaneM: 0.8,
      luminaire: seedLuminaireById["led_panel_600x600_36w"]!,
      rows: 2,
      cols: 3,
      maintenanceFactor: 0.8,
      reflectanceSet: "70/50/20",
    );

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 420,
  Brightness brightness = Brightness.light,
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localeCodeProvider.overrideWith((ref) => "en"),
        ...overrides,
      ],
      child: MaterialApp(
        theme: ThemeData(brightness: brightness, useMaterial3: true),
        locale: const Locale("en"),
        supportedLocales: const [Locale("ar"), Locale("en")],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          floc.GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          floc.GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

/// Pump a full screen (its own Scaffold) as the app home.
Future<void> _pumpScreen(
  WidgetTester tester,
  Widget screen, {
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1000, 1800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localeCodeProvider.overrideWith((ref) => "en"),
        ...overrides,
      ],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        locale: const Locale("en"),
        supportedLocales: const [Locale("ar"), Locale("en")],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          floc.GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          floc.GlobalCupertinoLocalizations.delegate,
        ],
        // material_ui Material ancestor for material_ui fields
        // (NumberField) inside flutter/material screens, on all routes.
        builder: (context, child) => Material(child: child!),
        home: screen,
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group("Room3DView", () {
    testWidgets("paints at multiple azimuths/elevations and sizes",
        (tester) async {
      final outcome = _outcome();
      final lum = seedLuminaireById["led_panel_600x600_36w"]!;
      for (final (az, el, w) in [
        (0.0, 15.0, 320.0),
        (35.0, 35.0, 420.0),
        (120.0, 75.0, 600.0),
        (270.0, 45.0, 420.0),
      ]) {
        await _pump(
          tester,
          Room3DView(
            outcome: outcome,
            luminaire: lum,
            ceilingM: 3.2,
            workplaneM: 0.8,
            strings: _en,
            initialAzimuth: az,
            initialElevation: el,
          ),
          width: w,
        );
        // Legend shows min/max lux labels.
        expect(find.textContaining("lx"), findsWidgets);
        expect(find.text(_en.t("room3d_walls_note")), findsOneWidget);
      }
    });

    testWidgets("drag rotates without error", (tester) async {
      await _pump(
        tester,
        Room3DView(
          outcome: _outcome(),
          luminaire: seedLuminaireById["led_panel_600x600_36w"]!,
          ceilingM: 3.2,
          strings: _en,
        ),
      );
      await tester.drag(find.byType(Room3DView), const Offset(120, -40));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.textContaining("lx"), findsWidgets);
    });

    testWidgets("dark theme paints", (tester) async {
      await _pump(
        tester,
        Room3DView(
          outcome: _outcome(),
          luminaire: seedLuminaireById["led_panel_600x600_36w"]!,
          ceilingM: 3.2,
          strings: _en,
        ),
        brightness: Brightness.dark,
      );
      expect(find.byType(CustomPaint), findsWidgets);
    });

    test("wall grids are capped at 12x6 and quads sort far-first", () {
      final outcome = _outcome();
      final lum = seedLuminaireById["led_panel_600x600_36w"]!;
      final grid = wallLuxGrid3d(
        wall: "north",
        luminaire: lum,
        positions: outcome.positions,
        lengthM: 6,
        widthM: 4,
        ceilingM: 3.2,
      );
      expect(grid.length, lessThanOrEqualTo(6));
      expect(grid.first.length, lessThanOrEqualTo(12));
      final (mn, mx) = gridMinMax3d(outcome.grid);
      final quads = buildRoom3DQuads(
        outcome: outcome,
        wallGrids: {"north": grid, "east": grid},
        ceilingM: 3.2,
        workplaneM: 0.8,
        azimuthDeg: 35,
        elevationDeg: 35,
        minLux: mn,
        maxLux: mx,
      );
      expect(quads, isNotEmpty);
      for (var i = 1; i < quads.length; i++) {
        expect(quads[i - 1].depth, greaterThanOrEqualTo(quads[i].depth));
      }
      final (xs, ys, _) = downsampleGrid3d(outcome);
      expect(xs.length, lessThanOrEqualTo(40));
      expect(ys.length, lessThanOrEqualTo(40));
    });
  });

  group("Isolux overlay", () {
    testWidgets("heatmap with isolux paints", (tester) async {
      await _pump(
        tester,
        LuxHeatmap(outcome: _outcome(), showIsolux: true, showValues: false),
      );
      expect(find.byType(LuxHeatmap), findsOneWidget);
    });

    test("isoluxSegments returns labelled contours", () {
      final outcome = _outcome();
      final (mn, mx) = gridMinMax3d(outcome.grid);
      final levels = isoluxLevels(mn, mx);
      expect(levels.length, 5);
      final contours =
          isoluxSegments(outcome.grid, outcome.gridX, outcome.gridY, levels);
      expect(contours, isNotEmpty);
      expect(
        contours.any((c) => c.segments.isNotEmpty),
        isTrue,
      );
    });
  });

  group("Photometry import", () {
    testWidgets("IES sample previews flux and saves to the repository",
        (tester) async {
      final repo = InMemoryLuminaireRepository();
      await _pumpScreen(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                      builder: (_) => const PhotometryImportScreen()),
                ),
                child: const Text("open"),
              ),
            ),
          ),
        ),
        overrides: [
          luminaireRepositoryProvider.overrideWithValue(repo),
        ],
      );
      await tester.tap(find.text("open"));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key("photometry_sample_ies")));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key("photometry_preview")), findsOneWidget);
      final fluxText =
          tester.widget<Text>(find.byKey(const Key("photometry_total_flux")));
      expect(fluxText.data, contains("lm"));
      final flux = double.parse(
          RegExp(r"[\d.]+").firstMatch(fluxText.data!)!.group(0)!);
      expect(flux, greaterThan(0));

      await tester.ensureVisible(find.byKey(const Key("photometry_save")));
      await tester.tap(find.byKey(const Key("photometry_save")));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(repo.stored.length, 1);
      expect(repo.stored.first.photometry, isNotNull);
      expect(repo.stored.first.custom, isTrue);
      expect(repo.stored.first.lumens, greaterThan(0));
    });

    testWidgets("LDT sample previews", (tester) async {
      final repo = InMemoryLuminaireRepository();
      await _pumpScreen(
        tester,
        const PhotometryImportScreen(),
        overrides: [
          luminaireRepositoryProvider.overrideWithValue(repo),
        ],
      );
      await tester.tap(find.byKey(const Key("photometry_sample_ldt")));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key("photometry_preview")), findsOneWidget);
      expect(find.textContaining("lm"), findsWidgets);
    });

    testWidgets("invalid text shows a validation error", (tester) async {
      await _pumpScreen(tester, const PhotometryImportScreen());
      await tester.enterText(
          find.byKey(const Key("photometry_text")), "not a photometry file");
      await tester.tap(find.byKey(const Key("photometry_parse")));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("photometry_error")), findsOneWidget);
      expect(find.byKey(const Key("photometry_preview")), findsNothing);
    });
  });

  group("Daylight", () {
    testWidgets("calculates DF for default inputs", (tester) async {
      await _pumpScreen(tester, const DaylightScreen());
      await tester.ensureVisible(find.byKey(const Key("daylight_calculate")));
      await tester.tap(find.byKey(const Key("daylight_calculate")));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final chip = find.byKey(const Key("daylight_df_avg"));
      expect(chip, findsOneWidget);
      final label = tester
          .widget<Text>(find.descendant(of: chip, matching: find.byType(Text)));
      final df = double.parse(
          RegExp(r"[\d.]+").firstMatch(label.data!)!.group(0)!);
      expect(df, greaterThan(0));
      expect(df, lessThan(20));
    });
  });

  group("UGR", () {
    testWidgets("UgrCard renders max vs limit", (tester) async {
      final outcome = _outcome();
      final (ugr, error) = tryCalculateUgr(
        _en,
        lengthM: 6,
        widthM: 4,
        ceilingM: 3.2,
        workplaneM: 0.8,
        luminaire: seedLuminaireById["led_panel_600x600_36w"]!,
        positions: outcome.positions,
        spaceType: "office",
      );
      expect(error, isNull);
      expect(ugr, isNotNull);
      expect(ugr!.values["ugr_max"], isNotNull);
      await _pump(tester, UgrCard(result: ugr, strings: _en));
      expect(find.byKey(const Key("ugr_card")), findsOneWidget);
      expect(find.textContaining("UGR"), findsWidgets);
    });

    testWidgets("point-grid results include the UGR card", (tester) async {
      await _pumpScreen(tester, const PointGridScreen());
      await tester.ensureVisible(find.text(_en.t("calculate")));
      await tester.tap(find.text(_en.t("calculate")));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byKey(const Key("ugr_card")),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key("ugr_card")), findsOneWidget);
      expect(find.textContaining("UGR"), findsWidgets);
    });
  });

  group("Lighting PDF (Phase 13 pages)", () {
    test("builds a PDF with 3D + isolux + UGR sections", () async {
      final outcome = _outcome();
      final lum = seedLuminaireById["led_panel_600x600_36w"]!;
      final (ugr, _) = tryCalculateUgr(
        _en,
        lengthM: 6,
        widthM: 4,
        ceilingM: 3.2,
        workplaneM: 0.8,
        luminaire: lum,
        positions: outcome.positions,
        spaceType: "office",
      );
      final bytes = await lightingPdfBytes(
        outcome,
        "Point-by-point",
        _en,
        luminaire: lum,
        ceilingM: 3.2,
        workplaneM: 0.8,
        ugrResult: ugr,
      );
      expect(bytes.length, greaterThan(2000));
      expect(String.fromCharCodes(bytes.take(4)), "%PDF");
    });
  });

  group("Drawing DXF import", () {
    const dxfMm = "0\nSECTION\n2\nHEADER\n9\n\$INSUNITS\n70\n4\n"
        "0\nENDSEC\n0\nSECTION\n2\nENTITIES\n"
        "0\nLWPOLYLINE\n8\nA-WALL\n90\n4\n70\n1\n"
        "10\n0\n20\n0\n10\n6000\n20\n0\n"
        "10\n6000\n20\n4000\n10\n0\n20\n4000\n"
        "0\nENDSEC\n0\nEOF\n";

    testWidgets("imports background and adds detected rooms",
        (tester) async {
      final planRepo = InMemoryPlanRepository();
      final stored = StoredPlan(
          id: "t1", plan: samplePlan(), updatedAt: DateTime(2026, 12, 4));
      await planRepo.saveAll([stored]);
      await _pumpScreen(
        tester,
        DrawingEditorScreen(stored: stored),
        overrides: [
          planRepositoryProvider.overrideWithValue(planRepo),
        ],
      );
      await tester.ensureVisible(find.byKey(const Key("drawing_dxf_import")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key("drawing_dxf_import")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key("dxf_text")));
      await tester.pumpAndSettle();
      tester.testTextInput.enterText(dxfMm);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key("dxf_import_btn")));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Summary dialog: 4 segments, 1 detected room.
      expect(find.byKey(const Key("dxf_add_rooms")), findsOneWidget);
      expect(find.text(_en.t("dxf_segments")), findsOneWidget);
      await tester.tap(find.byKey(const Key("dxf_add_rooms")));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final plans = await planRepo.loadAll();
      expect(plans.single.plan.rooms.length, 2);
      final bg = plans.single.plan.toJson()["background"];
      expect(bg, isNotNull);
      expect(((bg as Map)["segments"] as List).length, 4);
    });

    testWidgets("placed imported luminaire embeds its JSON in the plan",
        (tester) async {
      // Seed the repository with an imported (photometry) luminaire.
      final imported = Luminaire.fromJson(Map<String, dynamic>.from(
          calculatePhotometryImport(text: sampleIes, filename: "s.ies")
              .details["luminaire"] as Map));
      expect(imported.photometry, isNotNull);
      final lumRepo = InMemoryLuminaireRepository();
      await lumRepo.saveCustom([imported]);
      final planRepo = InMemoryPlanRepository();
      final stored = StoredPlan(
          id: "t1", plan: samplePlan(), updatedAt: DateTime(2026, 12, 4));
      await planRepo.saveAll([stored]);
      await _pumpScreen(
        tester,
        DrawingEditorScreen(stored: stored),
        overrides: [
          planRepositoryProvider.overrideWithValue(planRepo),
          luminaireRepositoryProvider.overrideWithValue(lumRepo),
        ],
      );
      // Choose the imported luminaire in the placement picker.
      await tester.tap(find.byKey(const Key("drawing_luminaire_pick")));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining("Synthetic panel").last);
      await tester.pumpAndSettle();
      // Tap the room centre (3 m, 2 m) on the plan canvas.
      final canvas = find
          .descendant(
            of: find.byType(InteractiveViewer),
            matching: find.byType(GestureDetector),
          )
          .last;
      final topLeft = tester.getTopLeft(canvas);
      await tester.tapAt(topLeft + const Offset(220, 160));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final plans = await planRepo.loadAll();
      final devices = plans.single.plan.toJson()["devices"] as List;
      final placed = devices
          .map((d) => Map<String, dynamic>.from(d as Map))
          .where((d) => d["luminaire"] != null)
          .toList();
      expect(placed, isNotEmpty);
      final lumJson =
          Map<String, dynamic>.from(placed.first["luminaire"] as Map);
      expect(lumJson["photometry"], isNotNull);
      expect(lumJson["id"], imported.id);
    });
  });
}
